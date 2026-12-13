import SwiftUI
import UIKit
import WebKit

/// Full-bleed inline WKWebView video player matching vBook Android's `type: "webview"` playback spec.
/// Supports:
/// 1) Inline HTML `<iframe>`/`<video>` payloads (e.g. Phim AI Hot YouTube embeds)
/// 2) Cross-origin iframe embeds requiring `Referer` via `loadHTMLString(wrapper, baseURL: referer)` (e.g. HHPanda `streamfree.vip`)
/// 3) Same-origin full watch pages with AES-GCM/MSE JS players loaded via `URLRequest` (e.g. RoPhim)
struct CinemaWebPlayerView: UIViewRepresentable {
    let candidate: VBookUpstreamEngine.VBookWebPlayerCandidate
    let reloadToken: Int
    @Binding var isLoading: Bool

    static func shouldWrapInIframe(embedURL: URL, baseURL: URL?) -> Bool {
        guard let embedHost = embedURL.host?.lowercased() else { return false }
        if let baseHost = baseURL?.host?.lowercased(), !baseHost.isEmpty {
            let normEmbed = embedHost.hasPrefix("www.") ? String(embedHost.dropFirst(4)) : embedHost
            let normBase = baseHost.hasPrefix("www.") ? String(baseHost.dropFirst(4)) : baseHost
            // Cross-origin embed (e.g. streamfree.vip from hhpanda.st) MUST be wrapped in iframe with loadHTMLString(baseURL: referer)
            // so WKWebView sends the exact Referer header without CORS/403 issues.
            if normEmbed != normBase {
                return true
            }
        }
        let path = embedURL.path.lowercased()
        return path.contains("/embed") || path.contains("/player") || path.contains("iframe")
    }

    static func isVerticalShortEmbed(_ raw: String) -> Bool {
        let low = raw.lowercased()
        return low.contains("/shorts/") || low.contains("tiktok.com") || low.contains("91porna")
    }

    static func buildWrapperHTML(innerHTML: String, isVerticalShort: Bool = false) -> String {
        let portraitRule: String = isVerticalShort
            ? """
            @media (orientation: portrait) {
                iframe, video {
                    width: 100% !important; height: 100% !important;
                }
            }
            """
            : """
            @media (orientation: portrait) {
                iframe, video {
                    width: 100% !important;
                    height: auto !important;
                    aspect-ratio: 16 / 9;
                    max-height: 100% !important;
                    flex: 0 0 auto;
                }
            }
            """
        return """
        <!DOCTYPE html>
        <html>
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1,maximum-scale=1,user-scalable=no,viewport-fit=cover">
        <meta name="referrer" content="unsafe-url">
        <style>
        html, body {
            margin: 0; padding: 0; width: 100%; height: 100%;
            background: #000 !important; overflow: hidden;
            display: flex; align-items: center; justify-content: center;
        }
        iframe, video {
            width: 100%; height: 100%; border: 0; background: #000;
        }
        \(portraitRule)
        </style>
        </head>
        <body>\(innerHTML)</body>
        </html>
        """
    }

    static func buildIframeTag(for urlString: String) -> String {
        var finalURL = urlString
        if var comps = URLComponents(string: urlString) {
            let items = comps.queryItems ?? []
            let hasAutoplay = items.contains { $0.name.caseInsensitiveCompare("autoplay") == .orderedSame }
            let signedKeys: Set<String> = ["sig", "signature", "token", "hash", "md5", "expires", "policy", "key", "auth"]
            let isPreSigned = items.contains { signedKeys.contains($0.name.lowercased()) }
            if !hasAutoplay && !isPreSigned {
                var updated = items
                updated.append(URLQueryItem(name: "autoplay", value: "1"))
                comps.queryItems = updated
                if let built = comps.string {
                    finalURL = built
                }
            }
        }
        let escaped = finalURL
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return #"<iframe src="\#(escaped)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen referrerpolicy="unsafe-url"></iframe>"#
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false

        // Scope pure-black backdrop strictly to top frame or dedicated video player frames (never Turnstile/auth/modal child iframes).
        let backdropJS = """
        (function(){
          try {
            var host = (location.hostname || '').toLowerCase();
            if (host.indexOf('challenges.cloudflare') !== -1 || host.indexOf('accounts.google') !== -1 || host.indexOf('recaptcha') !== -1 || host.indexOf('hcaptcha') !== -1) return;
            var isTop = (window === window.top);
            var hasVideo = !!document.querySelector('video, .jwplayer, .plyr, .artplayer-app, .video-js, #player');
            if (!isTop && !hasVideo) return;
            var st = document.createElement('style');
            st.textContent = 'html, body { background-color: #000 !important; }';
            (document.head || document.documentElement).appendChild(st);
          } catch(e) {}
        })();
        """
        config.userContentController.addUserScript(
            WKUserScript(source: backdropJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator

        let ua = candidate.headers["User-Agent"]
            ?? candidate.headers["user-agent"]
            ?? "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
        webView.customUserAgent = ua

        loadCandidate(into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        if context.coordinator.lastLoadedKey != key {
            loadCandidate(into: webView, coordinator: context.coordinator)
        }
    }

    private func loadCandidate(into webView: WKWebView, coordinator: Coordinator) {
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        coordinator.lastLoadedKey = key
        DispatchQueue.main.async {
            coordinator.isLoading.wrappedValue = true
        }

        let refererStr = candidate.headers["Referer"] ?? candidate.headers["referer"] ?? candidate.baseURL
        let baseURL = refererStr.flatMap(URL.init(string:))

        // 1) Explicit inline HTML (e.g. Phim AI Hot YouTube iframe)
        if let rawHTML = candidate.html, !rawHTML.isEmpty {
            webView.scrollView.contentInset = .zero
            let isVert = Self.isVerticalShortEmbed(rawHTML)
            let fullHTML = rawHTML.lowercased().contains("<html")
                ? rawHTML
                : Self.buildWrapperHTML(innerHTML: rawHTML, isVerticalShort: isVert)
            webView.loadHTMLString(fullHTML, baseURL: baseURL)
            return
        }

        guard let urlStr = candidate.url, let targetURL = URL(string: urlStr) else {
            DispatchQueue.main.async { coordinator.isLoading.wrappedValue = false }
            return
        }

        // 2) Cross-origin iframe embed (e.g. HHPanda streamfree.vip needing Referer: https://hhpanda.st/)
        if let baseURL, Self.shouldWrapInIframe(embedURL: targetURL, baseURL: baseURL) {
            webView.scrollView.contentInset = .zero
            let isVert = Self.isVerticalShortEmbed(urlStr)
            let iframeHTML = Self.buildWrapperHTML(innerHTML: Self.buildIframeTag(for: urlStr), isVerticalShort: isVert)
            webView.loadHTMLString(iframeHTML, baseURL: baseURL)
            return
        }

        // 3) Same-origin full watch page (e.g. RoPhim /xem-phim/...) — add top safe-area inset so CinemaPlayerView's top bar doesn't occlude page player controls
        webView.scrollView.contentInset = UIEdgeInsets(top: 52, left: 0, bottom: 0, right: 0)
        var req = URLRequest(url: targetURL)
        req.timeoutInterval = 25
        for (k, v) in candidate.headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        webView.load(req)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.loadHTMLString("", baseURL: nil)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let isLoading: Binding<Bool>
        var lastLoadedKey: String = ""

        init(isLoading: Binding<Bool>) {
            self.isLoading = isLoading
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        // Block popup ad windows cleanly
        func webView(
            _ webView: WKWebView,
            createWebViewWith configuration: WKWebViewConfiguration,
            for navigationAction: WKNavigationAction,
            windowFeatures: WKWindowFeatures
        ) -> WKWebView? {
            nil
        }
    }
}
