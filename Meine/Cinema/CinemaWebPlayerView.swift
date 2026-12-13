import SwiftUI
import UIKit
import WebKit

/// Full-bleed inline WKWebView video player matching vBook Android's `type: "webview"` playback spec.
/// Supports:
/// 1) ITP-safe first-party top-level `URLRequest` loading with `Referer` header (unblocking Hydrax `streamfree.vip` & Google Drive cookies/WebSockets/CacheStorage)
/// 2) Automatic 1-shot `loadHTMLString(wrapper, baseURL: referer)` fallback ONLY on HTTP 403 for non-Drive/non-YouTube cross-origin embed hosts
/// 3) Inline HTML `<iframe>`/`<video>` payloads and automatic native `AVPlayer`/`VLCKit` stream promotion on `<video>` error or 6s stall at `t == 0`
struct CinemaWebPlayerView: UIViewRepresentable {
    static let ios18MobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_5 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Mobile/15E148 Safari/604.1"
    private static let snifferHandlerName = "meineWebStreamSniffer"

    let candidate: VBookUpstreamEngine.VBookWebPlayerCandidate
    let reloadToken: Int
    @Binding var isLoading: Bool
    var onPromoteToNativeStream: ((URL, [String: String]) -> Void)? = nil

    init(
        candidate: VBookUpstreamEngine.VBookWebPlayerCandidate,
        reloadToken: Int,
        isLoading: Binding<Bool>,
        onPromoteToNativeStream: ((URL, [String: String]) -> Void)? = nil
    ) {
        self.candidate = candidate
        self.reloadToken = reloadToken
        self._isLoading = isLoading
        self.onPromoteToNativeStream = onPromoteToNativeStream
    }

    /// Enforces genuine iOS 18 Mobile Safari User-Agent whenever candidate headers supply a mismatched desktop/Android/Chrome UA
    /// so `navigator.userAgent`, `navigator.platform === "iPhone"`, and `window.ManagedMediaSource` match 100% (unblocking Hydrax `streamfree.vip`).
    static func effectiveMobileSafariUserAgent(from headers: [String: String]) -> String {
        let rawUA = (headers["User-Agent"] ?? headers["user-agent"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawUA.isEmpty else { return ios18MobileSafariUA }
        let mismatchTokens = ["Android", "Windows", "X11", "Linux", "Chrome/", "CrOS", "Macintosh"]
        if mismatchTokens.contains(where: { rawUA.range(of: $0, options: .caseInsensitive) != nil }) {
            return ios18MobileSafariUA
        }
        return rawUA
    }

    static func isGoogleDriveHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low == "drive.google.com"
            || low.hasSuffix(".drive.google.com")
            || low == "docs.google.com"
            || low.hasSuffix(".docs.google.com")
    }

    static func isYouTubeHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low == "youtube.com"
            || low.hasSuffix(".youtube.com")
            || low == "youtube-nocookie.com"
            || low.hasSuffix(".youtube-nocookie.com")
            || low == "youtu.be"
    }

    static func isMSEWebSocketEmbedHost(_ host: String) -> Bool {
        let low = host.lowercased()
        return low.contains("streamfree.")
            || low.contains("strmfree.")
            || low.contains("hydrax.")
            || low.contains("playhydrax.")
            || low.contains("abyss")
            || low == "short.ink"
            || low.hasSuffix(".short.ink")
            || low == "short.icu"
            || low.hasSuffix(".short.icu")
    }

    static func shouldOmitAutoplayMutation(for url: URL, existingQueryItems: [URLQueryItem]) -> Bool {
        if !existingQueryItems.isEmpty {
            return true
        }
        let host = (url.host ?? "").lowercased()
        if isGoogleDriveHost(host)
            || isMSEWebSocketEmbedHost(host)
            || host == "ok.ru"
            || host.hasSuffix(".ok.ru") {
            return true
        }
        return false
    }

    static func shouldWrapInIframe(embedURL: URL, baseURL: URL?) -> Bool {
        guard let embedHost = embedURL.host?.lowercased(), !embedHost.isEmpty else { return false }
        // ONLY Google Drive loads directly as a top-level URLRequest; cross-origin & embed hosts wrap in <iframe> on first load!
        if isGoogleDriveHost(embedHost) {
            return false
        }
        let pathLow = embedURL.path.lowercased()
        if isMSEWebSocketEmbedHost(embedHost)
            || embedHost.contains("123embed")
            || embedHost == "ok.ru"
            || embedHost.hasSuffix(".ok.ru")
            || embedHost.contains("vidsrc")
            || embedHost.contains("2embed")
            || embedHost.contains("multiembed")
            || embedHost.contains("filemoon")
            || embedHost.contains("voe.sx")
            || embedHost.contains("dood")
            || embedHost.contains("d000d")
            || embedHost.contains("streamtape")
            || embedHost.contains("mixdrop") {
            return true
        }
        if isYouTubeHost(embedHost) && (pathLow.contains("/embed") || embedHost == "youtu.be") {
            return true
        }
        if let baseHost = baseURL?.host?.lowercased(), !baseHost.isEmpty {
            let normEmbed = embedHost.hasPrefix("www.") ? String(embedHost.dropFirst(4)) : embedHost
            let normBase = baseHost.hasPrefix("www.") ? String(baseHost.dropFirst(4)) : baseHost
            if normEmbed != normBase {
                return true
            }
        }
        return pathLow.contains("/embed") || pathLow.contains("/player") || pathLow.contains("iframe")
    }

    /// Always produces a valid `https://` origin URL for `loadHTMLString(..., baseURL:)` (falling back to `https://\(targetHost)/`).
    static func validHTTPSRefererOriginURL(rawReferer: String?, fallbackTargetURL: URL?) -> URL {
        if let raw = rawReferer?.trimmingCharacters(in: .whitespacesAndNewlines),
           !raw.isEmpty,
           let parsed = URL(string: raw),
           let host = parsed.host?.lowercased(),
           !host.isEmpty {
            if parsed.scheme?.lowercased() == "https", let port = parsed.port {
                if let built = URL(string: "https://\(host):\(port)/") {
                    return built
                }
            }
            if let built = URL(string: "https://\(host)/") {
                return built
            }
        }
        if let targetHost = fallbackTargetURL?.host?.lowercased(),
           !targetHost.isEmpty,
           let built = URL(string: "https://\(targetHost)/") {
            return built
        }
        return URL(string: "https://localhost/")!
    }

    static func isBlockedAdOrRedirectURL(_ url: URL) -> Bool {
        let scheme = (url.scheme ?? "").lowercased()
        let allowedSchemes: Set<String> = ["https", "http", "about", "blob", "data"]
        guard allowedSchemes.contains(scheme) else { return true }
        guard let host = url.host?.lowercased(), !host.isEmpty else { return false }
        let blockedTokens: [String] = [
            "apps.apple.com", "itunes.apple.com", "play.google.com",
            "doubleclick.net", "googlesyndication.com", "googleadservices.com", "adservice.google",
            "popads.", "popcash.", "propellerads.", "onclickads.", "exoclick.", "juicyads.",
            "trafficjunky.", "tsyndicate.", "adsterra.", "hilltopads.", "clickadu.", "galaksion.",
            "bet88", "8xbet", "fb88", "fun88", "kubet", "jun88", "new88", "hi88",
            "789bet", "shbet", "f8bet", "go88", "sunwin", "rikvip", "1xbet", "okvip", "mb66"
        ]
        if blockedTokens.contains(where: { host.contains($0) }) {
            return true
        }
        return false
    }

    static func isVerticalShortEmbed(_ raw: String) -> Bool {
        let low = raw.lowercased()
        return low.contains("/shorts/") || low.contains("tiktok.com") || low.contains("91porna")
    }

    static func buildWrapperHTML(
        innerHTML: String,
        isVerticalShort: Bool = false,
        referrerPolicy: String = "unsafe-url"
    ) -> String {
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
        <meta name="referrer" content="\(referrerPolicy)">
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
        let parsedURL = URL(string: urlString)
        if let parsed = parsedURL,
           var comps = URLComponents(string: urlString) {
            let items = comps.queryItems ?? []
            if !shouldOmitAutoplayMutation(for: parsed, existingQueryItems: items) {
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
        }
        let isYT = isYouTubeHost(parsedURL?.host ?? "")
        let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
        let escaped = finalURL
            .replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "\"", with: "&quot;")
        return #"<iframe src="\#(escaped)" referrerpolicy="\#(refPolicy)" allow="autoplay; fullscreen; encrypted-media; picture-in-picture" allowfullscreen></iframe>"#
    }

    private static func candidateRefererString(from candidate: VBookUpstreamEngine.VBookWebPlayerCandidate) -> String? {
        if let r = candidate.headers["Referer"], !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return r
        }
        if let r = candidate.headers["referer"], !r.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return r
        }
        return candidate.baseURL
    }

    private static func refererOriginString(from rawReferer: String?) -> String? {
        guard let raw = rawReferer?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
              let url = URL(string: raw),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              (scheme == "https" || scheme == "http") else {
            return nil
        }
        if let port = url.port {
            return "\(scheme)://\(host):\(port)/"
        }
        return "\(scheme)://\(host)/"
    }

    private static func jsStringLiteral(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty,
              let data = try? JSONEncoder().encode(raw),
              let encoded = String(data: data, encoding: .utf8) else {
            return "\"\""
        }
        return encoded
    }

    static func buildDocumentStartBootstrapJS(expectedRefererOrigin: String?) -> String {
        let refLiteral = jsStringLiteral(expectedRefererOrigin)
        return """
        (function(){
          try {
            if (window.__meineMediaBootstrapInstalled) return;
            window.__meineMediaBootstrapInstalled = true;

            var host = (location.hostname || '').toLowerCase();
            var isProtectedMSEHost = (
              host.indexOf('streamfree.') !== -1 ||
              host.indexOf('strmfree.') !== -1 ||
              host.indexOf('hydrax.') !== -1 ||
              host.indexOf('playhydrax.') !== -1 ||
              host.indexOf('abyss') !== -1 ||
              host === 'short.ink' || host.slice(-10) === '.short.ink' ||
              host === 'short.icu' || host.slice(-10) === '.short.icu'
            );

            // One-shot initial auto-unmute so Mobile Safari autoplay never leaves embedded videos silent,
            // while respecting any subsequent manual mute taps by the user!
            function autoUnmuteVideoOnce(video) {
              if (!video || video.__meineUnmutedOnce) return;
              video.__meineUnmutedOnce = true;
              try {
                if (video.muted || video.volume === 0) {
                  video.muted = false;
                  video.removeAttribute('muted');
                  if (video.volume === 0) { video.volume = 1.0; }
                }
              } catch (e) {}
            }

            function applyInlineVideoAttrs(el) {
              if (!el || el.nodeType !== 1) return;
              try {
                el.playsInline = true;
                el.setAttribute('playsinline', '');
                el.setAttribute('webkit-playsinline', '');
                el.disableRemotePlayback = true;
                el.setAttribute('disableremoteplayback', '');
              } catch (e) {}
              if (!el.__meineUnmuteHooked) {
                el.__meineUnmuteHooked = true;
                el.addEventListener('play', function() { autoUnmuteVideoOnce(el); }, true);
                el.addEventListener('playing', function() { autoUnmuteVideoOnce(el); }, true);
              }
            }

            document.addEventListener('play', function(ev) {
              var t = ev && ev.target;
              if (t && (t.tagName || '').toLowerCase() === 'video') {
                applyInlineVideoAttrs(t);
                autoUnmuteVideoOnce(t);
              }
            }, true);
            document.addEventListener('playing', function(ev) {
              var t = ev && ev.target;
              if (t && (t.tagName || '').toLowerCase() === 'video') {
                applyInlineVideoAttrs(t);
                autoUnmuteVideoOnce(t);
              }
            }, true);

            // CRITICAL: On protected MSE/WebSocket embed hosts (streamfree / Hydrax / Abyss / short.ink),
            // NEVER assign window.MediaSource = window.ManagedMediaSource (Object.freeze anti-tamper checks!)
            // and NEVER monkey-patch Document.prototype.referrer / createElement / HTMLMediaElement.prototype!
            if (isProtectedMSEHost) {
              var scanLite = function(root) {
                try {
                  if (!root || !root.querySelectorAll) return;
                  var vids = root.querySelectorAll('video');
                  for (var i = 0; i < vids.length; i++) { applyInlineVideoAttrs(vids[i]); }
                } catch (e) {}
              };
              if (typeof MutationObserver !== 'undefined') {
                var moLite = new MutationObserver(function(muts) {
                  for (var i = 0; i < muts.length; i++) {
                    var added = muts[i].addedNodes;
                    if (!added) continue;
                    for (var j = 0; j < added.length; j++) {
                      var n = added[j];
                      if (!n || n.nodeType !== 1) continue;
                      if ((n.tagName || '').toLowerCase() === 'video') applyInlineVideoAttrs(n);
                      else scanLite(n);
                    }
                  }
                });
                if (document.documentElement) {
                  moLite.observe(document.documentElement, { childList: true, subtree: true });
                  scanLite(document.documentElement);
                } else {
                  document.addEventListener('DOMContentLoaded', function() {
                    if (document.documentElement) {
                      moLite.observe(document.documentElement, { childList: true, subtree: true });
                      scanLite(document.documentElement);
                    }
                  }, { once: true });
                }
              }
              return;
            }

            // 1) Polyfill MediaSource -> ManagedMediaSource on standard embeds when MediaSource is absent
            if (typeof window.MediaSource === 'undefined' && typeof window.ManagedMediaSource !== 'undefined') {
              try { window.MediaSource = window.ManagedMediaSource; } catch (e) {}
            }

            // 2) Preserve expected document.referrer when top-level navigation omits or strips it
            var expectedRef = \(refLiteral);
            if (expectedRef && (!document.referrer || document.referrer === '')) {
              try {
                var origRefGetter = Object.getOwnPropertyDescriptor(Document.prototype, 'referrer');
                Object.defineProperty(Document.prototype, 'referrer', {
                  configurable: true,
                  get: function() {
                    var realRef = origRefGetter && origRefGetter.get ? origRefGetter.get.call(this) : '';
                    return (realRef && realRef.length > 0) ? realRef : expectedRef;
                  }
                });
              } catch (e) {}
            }

            // 3) Stream URL recognizer + promotion messenger
            var lastDirectStreamURL = '';
            var promotedOnce = false;

            function normalizeStreamCandidate(raw) {
              if (!raw || typeof raw !== 'string') return '';
              var s = raw.trim();
              if (!s || s.indexOf('blob:') === 0 || s.indexOf('data:') === 0 || s.indexOf('javascript:') === 0) return '';
              try { s = new URL(s, location.href).href; } catch (e) {}
              if (!/^https?:\\/\\//i.test(s)) return '';
              var low = s.toLowerCase();
              if (low.indexOf('blankvd.mp4') !== -1 || low.indexOf('example.com/qa.mp4') !== -1) return '';
              if (/\\.(?:m3u8|mp4|m4v|mov)(?:$|[?#&])/i.test(low) ||
                  low.indexOf('googlevideo.com/videoplayback') !== -1 ||
                  low.indexOf('mime=video/') !== -1 ||
                  low.indexOf('format=m3u8') !== -1) {
                return s;
              }
              return '';
            }

            function recordCandidate(raw) {
              var clean = normalizeStreamCandidate(raw);
              if (clean) { lastDirectStreamURL = clean; }
              return clean;
            }

            function reportPromotion(url, reason) {
              if (promotedOnce) return;
              var clean = recordCandidate(url) || lastDirectStreamURL;
              if (!clean) return;
              promotedOnce = true;
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(snifferHandlerName)) {
                  window.webkit.messageHandlers.\(snifferHandlerName).postMessage({
                    url: clean,
                    reason: reason || 'fallback',
                    pageURL: String(location.href || '')
                  });
                }
              } catch (e) {}
            }

            // 4) Unlock iPhone ManagedMediaSource + auto-unmute + native stream promotion watchdog
            function prepareVideoElement(el) {
              if (!el || el.nodeType !== 1) return el;
              applyInlineVideoAttrs(el);

              if (!el.__meineVideoHooked) {
                el.__meineVideoHooked = true;
                var stallTimer = null;
                var clearStall = function() {
                  if (stallTimer) { clearTimeout(stallTimer); stallTimer = null; }
                };
                var resolveElStream = function() {
                  var direct = recordCandidate(el.currentSrc) || recordCandidate(el.src);
                  if (!direct) {
                    var sources = el.querySelectorAll ? el.querySelectorAll('source[src]') : [];
                    for (var i = 0; i < sources.length; i++) {
                      direct = recordCandidate(sources[i].getAttribute('src') || sources[i].src);
                      if (direct) break;
                    }
                  }
                  return direct || lastDirectStreamURL;
                };
                var armStallWatchdog = function() {
                  clearStall();
                  stallTimer = setTimeout(function() {
                    try {
                      var stream = resolveElStream();
                      if (stream && (el.currentTime || 0) === 0 && (el.readyState < 2 || el.error || el.networkState === 3)) {
                        reportPromotion(stream, 'stalled_6s');
                      }
                    } catch (e) {}
                  }, 6000);
                };

                el.addEventListener('error', function() {
                  var stream = resolveElStream();
                  if (stream) { reportPromotion(stream, 'video_error'); }
                }, true);
                el.addEventListener('stalled', function() {
                  if ((el.currentTime || 0) === 0) { armStallWatchdog(); }
                }, true);
                el.addEventListener('loadstart', function() {
                  resolveElStream();
                  if ((el.currentTime || 0) === 0) { armStallWatchdog(); }
                }, true);
                el.addEventListener('playing', function() {
                  if ((el.currentTime || 0) > 0 || el.readyState >= 3) { clearStall(); }
                }, true);
                el.addEventListener('timeupdate', function() {
                  if ((el.currentTime || 0) > 0.05) { clearStall(); }
                }, true);
              }
              return el;
            }

            var origCreateElement = Document.prototype.createElement;
            if (origCreateElement) {
              Document.prototype.createElement = function(tagName) {
                var el = origCreateElement.apply(this, arguments);
                if (tagName && String(tagName).toLowerCase() === 'video') {
                  prepareVideoElement(el);
                }
                return el;
              };
            }

            if (typeof HTMLMediaElement !== 'undefined') {
              var origLoad = HTMLMediaElement.prototype.load;
              if (origLoad) {
                HTMLMediaElement.prototype.load = function() {
                  prepareVideoElement(this);
                  recordCandidate(this.currentSrc || this.src);
                  return origLoad.apply(this, arguments);
                };
              }
              var origPlay = HTMLMediaElement.prototype.play;
              if (origPlay) {
                HTMLMediaElement.prototype.play = function() {
                  prepareVideoElement(this);
                  recordCandidate(this.currentSrc || this.src);
                  return origPlay.apply(this, arguments);
                };
              }
              var srcDesc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
              if (srcDesc && srcDesc.set) {
                Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                  configurable: true,
                  enumerable: srcDesc.enumerable,
                  get: srcDesc.get,
                  set: function(val) {
                    prepareVideoElement(this);
                    recordCandidate(val);
                    return srcDesc.set.call(this, val);
                  }
                });
              }
            }

            var origSetAttr = Element.prototype.setAttribute;
            if (origSetAttr) {
              Element.prototype.setAttribute = function(name, value) {
                if (name && String(name).toLowerCase() === 'src') {
                  var tag = (this.tagName || '').toLowerCase();
                  if (tag === 'video' || tag === 'source') {
                    if (tag === 'video') prepareVideoElement(this);
                    else if (this.parentElement && (this.parentElement.tagName || '').toLowerCase() === 'video') {
                      prepareVideoElement(this.parentElement);
                    }
                    recordCandidate(String(value || ''));
                  }
                }
                return origSetAttr.apply(this, arguments);
              };
            }

            recordCandidate(location.href);

            var scanExisting = function(root) {
              try {
                if (!root || !root.querySelectorAll) return;
                var vids = root.querySelectorAll('video');
                for (var i = 0; i < vids.length; i++) { prepareVideoElement(vids[i]); }
              } catch (e) {}
            };

            if (typeof MutationObserver !== 'undefined') {
              var mo = new MutationObserver(function(muts) {
                for (var i = 0; i < muts.length; i++) {
                  var added = muts[i].addedNodes;
                  if (!added) continue;
                  for (var j = 0; j < added.length; j++) {
                    var n = added[j];
                    if (!n || n.nodeType !== 1) continue;
                    var t = (n.tagName || '').toLowerCase();
                    if (t === 'video') prepareVideoElement(n);
                    else if (t === 'source') {
                      recordCandidate(n.getAttribute('src') || n.src);
                      if (n.parentElement && (n.parentElement.tagName || '').toLowerCase() === 'video') {
                        prepareVideoElement(n.parentElement);
                      }
                    } else {
                      scanExisting(n);
                    }
                  }
                }
              });
              if (document.documentElement) {
                mo.observe(document.documentElement, { childList: true, subtree: true });
                scanExisting(document.documentElement);
              } else {
                document.addEventListener('DOMContentLoaded', function() {
                  if (document.documentElement) {
                    mo.observe(document.documentElement, { childList: true, subtree: true });
                    scanExisting(document.documentElement);
                  }
                }, { once: true });
              }
            }
          } catch (e) {}
        })();
        """
    }

    private static var backdropUserScript: WKUserScript {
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
        return WKUserScript(source: backdropJS, injectionTime: .atDocumentEnd, forMainFrameOnly: false)
    }

    private static func refreshUserScripts(on controller: WKUserContentController, expectedRefererOrigin: String?) {
        controller.removeAllUserScripts()
        controller.addUserScript(
            WKUserScript(
                source: buildDocumentStartBootstrapJS(expectedRefererOrigin: expectedRefererOrigin),
                injectionTime: .atDocumentStart,
                forMainFrameOnly: false
            )
        )
        controller.addUserScript(backdropUserScript)
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isLoading: $isLoading, onPromoteToNativeStream: onPromoteToNativeStream)
    }

    func makeUIView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.allowsInlineMediaPlayback = true
        config.mediaTypesRequiringUserActionForPlayback = []
        config.allowsPictureInPictureMediaPlayback = true
        config.allowsAirPlayForMediaPlayback = true
        config.preferences.javaScriptCanOpenWindowsAutomatically = false
        config.preferences.isElementFullscreenEnabled = true

        let refererStr = Self.candidateRefererString(from: candidate)
        Self.refreshUserScripts(
            on: config.userContentController,
            expectedRefererOrigin: Self.refererOriginString(from: refererStr) ?? refererStr
        )
        config.userContentController.add(
            WeakScriptMessageProxy(delegate: context.coordinator),
            name: Self.snifferHandlerName
        )

        let webView = WKWebView(frame: .zero, configuration: config)
        webView.isOpaque = false
        webView.backgroundColor = .black
        webView.scrollView.backgroundColor = .black
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.navigationDelegate = context.coordinator
        webView.uiDelegate = context.coordinator
        context.coordinator.webView = webView

        webView.customUserAgent = Self.effectiveMobileSafariUserAgent(from: candidate.headers)

        loadCandidate(into: webView, coordinator: context.coordinator)
        return webView
    }

    func updateUIView(_ webView: WKWebView, context: Context) {
        context.coordinator.onPromoteToNativeStream = onPromoteToNativeStream
        context.coordinator.webView = webView
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        if context.coordinator.lastLoadedKey != key {
            loadCandidate(into: webView, coordinator: context.coordinator)
        }
    }

    private func loadCandidate(into webView: WKWebView, coordinator: Coordinator) {
        let key = "\(candidate.url ?? "")|\(candidate.html ?? "")|\(reloadToken)"
        coordinator.lastLoadedKey = key
        coordinator.didPromoteCurrentKey = false
        coordinator.didAttemptIframe403Fallback = false
        coordinator.activeCandidateHeaders = candidate.headers

        let enforcedUA = Self.effectiveMobileSafariUserAgent(from: candidate.headers)
        if webView.customUserAgent != enforcedUA {
            webView.customUserAgent = enforcedUA
        }

        let refererStr = Self.candidateRefererString(from: candidate)
        let rawRefererURL = refererStr.flatMap(URL.init(string:))
        coordinator.expectedReferer = refererStr

        let targetURLFromCandidate: URL? = {
            guard let urlStr = candidate.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !urlStr.isEmpty else { return nil }
            return URL(string: urlStr)
        }()
        let validHTTPSOrigin = Self.validHTTPSRefererOriginURL(
            rawReferer: refererStr,
            fallbackTargetURL: targetURLFromCandidate
        )
        coordinator.fallbackBaseURL = validHTTPSOrigin

        Self.refreshUserScripts(
            on: webView.configuration.userContentController,
            expectedRefererOrigin: Self.refererOriginString(from: refererStr) ?? validHTTPSOrigin.absoluteString
        )

        DispatchQueue.main.async {
            coordinator.isLoading.wrappedValue = true
        }

        // 1) Explicit inline HTML (e.g. Phim AI Hot YouTube iframe)
        if let rawHTML = candidate.html, !rawHTML.isEmpty {
            coordinator.pendingEmbedURL = nil
            coordinator.isLoadedViaIframeWrapper = true
            coordinator.wrapperBaseURL = validHTTPSOrigin
            coordinator.allowNextWrapperMainFrameLoad = true
            webView.scrollView.contentInset = .zero
            let isVert = Self.isVerticalShortEmbed(rawHTML)
            let isYT = rawHTML.lowercased().contains("youtube.com") || rawHTML.lowercased().contains("youtu.be")
            let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
            let fullHTML = rawHTML.lowercased().contains("<html")
                ? rawHTML
                : Self.buildWrapperHTML(innerHTML: rawHTML, isVerticalShort: isVert, referrerPolicy: refPolicy)
            webView.loadHTMLString(fullHTML, baseURL: validHTTPSOrigin)
            return
        }

        guard let targetURL = targetURLFromCandidate else {
            coordinator.pendingEmbedURL = nil
            coordinator.isLoadedViaIframeWrapper = false
            coordinator.wrapperBaseURL = nil
            coordinator.allowNextWrapperMainFrameLoad = false
            DispatchQueue.main.async { coordinator.isLoading.wrappedValue = false }
            return
        }

        coordinator.pendingEmbedURL = targetURL

        // 2) Cross-origin & iframe-only embed hosts (streamfree.vip / Hydrax / Abyss / YouTube embed / Vidsrc / etc.):
        //    Load via loadHTMLString(iframeWrapper, baseURL: validHTTPSOrigin) ON THE FIRST LOAD (never wait for HTTP 403!).
        if Self.shouldWrapInIframe(embedURL: targetURL, baseURL: rawRefererURL) {
            let urlStr = targetURL.absoluteString
            let isVert = Self.isVerticalShortEmbed(urlStr)
            let isYT = Self.isYouTubeHost(targetURL.host ?? "")
            let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
            let iframeHTML = Self.buildWrapperHTML(
                innerHTML: Self.buildIframeTag(for: urlStr),
                isVerticalShort: isVert,
                referrerPolicy: refPolicy
            )
            coordinator.isLoadedViaIframeWrapper = true
            coordinator.wrapperBaseURL = validHTTPSOrigin
            coordinator.allowNextWrapperMainFrameLoad = true
            webView.scrollView.contentInset = .zero
            webView.loadHTMLString(iframeHTML, baseURL: validHTTPSOrigin)
            return
        }

        // 3) Direct top-level URLRequest ONLY for Google Drive (`drive.google.com`, `docs.google.com`) or same-origin full watch pages.
        coordinator.isLoadedViaIframeWrapper = false
        coordinator.wrapperBaseURL = nil
        coordinator.allowNextWrapperMainFrameLoad = false
        let isGoogleDrive = Self.isGoogleDriveHost(targetURL.host ?? "")
        webView.scrollView.contentInset = isGoogleDrive
            ? .zero
            : UIEdgeInsets(top: 52, left: 0, bottom: 0, right: 0)

        var req = URLRequest(url: targetURL)
        req.timeoutInterval = 25
        for (k, v) in candidate.headers {
            let low = k.lowercased()
            if low == "user-agent" {
                continue
            }
            if low == "accept-encoding", v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                continue
            }
            req.setValue(v, forHTTPHeaderField: k)
        }
        req.setValue(enforcedUA, forHTTPHeaderField: "User-Agent")
        if req.value(forHTTPHeaderField: "Referer") == nil, let refererStr, !refererStr.isEmpty {
            req.setValue(refererStr, forHTTPHeaderField: "Referer")
        }
        webView.load(req)
    }

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: Self.snifferHandlerName)
        uiView.configuration.userContentController.removeAllUserScripts()
        uiView.loadHTMLString("", baseURL: nil)
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
    }

    private final class WeakScriptMessageProxy: NSObject, WKScriptMessageHandler {
        weak var delegate: WKScriptMessageHandler?

        init(delegate: WKScriptMessageHandler) {
            self.delegate = delegate
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            delegate?.userContentController(userContentController, didReceive: message)
        }
    }

    final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
        let isLoading: Binding<Bool>
        var onPromoteToNativeStream: ((URL, [String: String]) -> Void)?
        weak var webView: WKWebView?
        var lastLoadedKey: String = ""
        var pendingEmbedURL: URL?
        var fallbackBaseURL: URL?
        var expectedReferer: String?
        var activeCandidateHeaders: [String: String] = [:]
        var isLoadedViaIframeWrapper = false
        var wrapperBaseURL: URL?
        var allowNextWrapperMainFrameLoad = false
        var didAttemptIframe403Fallback = false
        var didPromoteCurrentKey = false

        init(
            isLoading: Binding<Bool>,
            onPromoteToNativeStream: ((URL, [String: String]) -> Void)?
        ) {
            self.isLoading = isLoading
            self.onPromoteToNativeStream = onPromoteToNativeStream
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == CinemaWebPlayerView.snifferHandlerName,
                  !didPromoteCurrentKey,
                  onPromoteToNativeStream != nil else { return }
            let rawURLStr: String
            var pageURLStr: String?
            if let dict = message.body as? [String: Any], let u = dict["url"] as? String {
                rawURLStr = u.trimmingCharacters(in: .whitespacesAndNewlines)
                pageURLStr = (dict["pageURL"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            } else if let s = message.body as? String {
                rawURLStr = s.trimmingCharacters(in: .whitespacesAndNewlines)
            } else {
                return
            }
            guard !rawURLStr.isEmpty,
                  let streamURL = URL(string: rawURLStr),
                  let scheme = streamURL.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  !LiveMangaSourceEngine.isBlockedSentinelStreamURL(rawURLStr) else {
                return
            }

            didPromoteCurrentKey = true
            let wv = message.webView ?? self.webView
            let activeUA = wv?.customUserAgent ?? CinemaWebPlayerView.effectiveMobileSafariUserAgent(from: activeCandidateHeaders)
            let activePageRef: String = {
                if let p = pageURLStr, p.hasPrefix("http") { return p }
                if let cur = wv?.url?.absoluteString, cur.hasPrefix("http") { return cur }
                return expectedReferer ?? streamURL.absoluteString
            }()
            let baseHeadersSnapshot = activeCandidateHeaders
            let promoteCallback = onPromoteToNativeStream
            let keyAtCapture = lastLoadedKey

            guard let cookieStore = wv?.configuration.websiteDataStore.httpCookieStore else {
                promoteStream(
                    streamURL: streamURL,
                    cookiePairs: [],
                    referer: activePageRef,
                    userAgent: activeUA,
                    baseHeaders: baseHeadersSnapshot,
                    expectedKey: keyAtCapture,
                    callback: promoteCallback
                )
                return
            }

            let targetHost = (streamURL.host ?? "").lowercased()
            let pageHost = (URL(string: activePageRef)?.host ?? "").lowercased()
            cookieStore.getAllCookies { [weak self] cookies in
                let now = Date()
                var pairs: [String] = []
                var seenNames = Set<String>()
                for cookie in cookies {
                    if let exp = cookie.expiresDate, exp <= now { continue }
                    let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
                    guard !dom.isEmpty else { continue }
                    let matchesStream = !targetHost.isEmpty && (targetHost == dom || targetHost.hasSuffix(".\(dom)"))
                    let matchesPage = !pageHost.isEmpty && (pageHost == dom || pageHost.hasSuffix(".\(dom)"))
                    if matchesStream || matchesPage {
                        if seenNames.insert(cookie.name).inserted {
                            pairs.append("\(cookie.name)=\(cookie.value)")
                        }
                        HTTPCookieStorage.shared.setCookie(cookie)
                    }
                }
                DispatchQueue.main.async {
                    self?.promoteStream(
                        streamURL: streamURL,
                        cookiePairs: pairs,
                        referer: activePageRef,
                        userAgent: activeUA,
                        baseHeaders: baseHeadersSnapshot,
                        expectedKey: keyAtCapture,
                        callback: promoteCallback
                    )
                }
            }
        }

        private func promoteStream(
            streamURL: URL,
            cookiePairs: [String],
            referer: String,
            userAgent: String,
            baseHeaders: [String: String],
            expectedKey: String,
            callback: ((URL, [String: String]) -> Void)?
        ) {
            guard expectedKey == lastLoadedKey, let callback else { return }
            var merged: [String: String] = [:]
            for (k, v) in baseHeaders where !v.isEmpty {
                if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                   v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                merged[k] = v
            }
            merged["User-Agent"] = userAgent
            if !referer.isEmpty {
                merged["Referer"] = referer
                if let refURL = URL(string: referer), let sch = refURL.scheme, let h = refURL.host {
                    merged["Origin"] = refURL.port.map { "\(sch)://\(h):\($0)" } ?? "\(sch)://\(h)"
                }
            }
            if !cookiePairs.isEmpty {
                merged["Cookie"] = cookiePairs.joined(separator: "; ")
            }
            if let host = streamURL.host?.lowercased(), !host.isEmpty {
                CloudHTTPAuthRegistry.shared.register(
                    host: host,
                    headers: merged,
                    allowHTTP: streamURL.scheme?.lowercased() == "http"
                )
            }
            CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL.absoluteString, headers: merged)
            callback(streamURL, merged)
        }

        private func matchesWrapperBaseOrigin(_ url: URL) -> Bool {
            guard let base = wrapperBaseURL else { return false }
            let s1 = (url.scheme ?? "").lowercased()
            let s2 = (base.scheme ?? "").lowercased()
            let h1 = (url.host ?? "").lowercased()
            let h2 = (base.host ?? "").lowercased()
            guard s1 == s2, !h1.isEmpty, h1 == h2, url.port == base.port else { return false }
            let p = url.path
            return (p.isEmpty || p == "/") && (url.query == nil || url.query?.isEmpty == true)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping (WKNavigationActionPolicy) -> Void
        ) {
            guard let reqURL = navigationAction.request.url else {
                decisionHandler(.cancel)
                return
            }
            // 1) Block ad/gambling/app-store redirect schemes & known malicious ad domains
            if CinemaWebPlayerView.isBlockedAdOrRedirectURL(reqURL) {
                decisionHandler(.cancel)
                return
            }
            // 2) Block target="_blank" popup navigations
            if navigationAction.targetFrame == nil {
                decisionHandler(.cancel)
                return
            }
            // 3) When loaded via <iframe> wrapper, lock the main frame strictly to `wrapperBaseURL`
            //    so `window.top.location` / `<a target="_top">` ad hijacks are 100% cancelled without needing `sandbox`!
            if isLoadedViaIframeWrapper, navigationAction.targetFrame?.isMainFrame == true {
                let scheme = (reqURL.scheme ?? "").lowercased()
                if scheme == "about" || scheme == "data" {
                    decisionHandler(.allow)
                    return
                }
                if allowNextWrapperMainFrameLoad && matchesWrapperBaseOrigin(reqURL) {
                    allowNextWrapperMainFrameLoad = false
                    decisionHandler(.allow)
                    return
                }
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationResponse: WKNavigationResponse,
            decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void
        ) {
            // Backup 1-shot iframe wrapper fallback if a same-origin watch page returns HTTP 403 on a non-Drive host
            if navigationResponse.isForMainFrame,
               !isLoadedViaIframeWrapper,
               !didAttemptIframe403Fallback,
               let http = navigationResponse.response as? HTTPURLResponse,
               http.statusCode == 403,
               let targetURL = pendingEmbedURL,
               let host = targetURL.host,
               !CinemaWebPlayerView.isGoogleDriveHost(host) {
                didAttemptIframe403Fallback = true
                decisionHandler(.cancel)
                let baseURL = fallbackBaseURL ?? CinemaWebPlayerView.validHTTPSRefererOriginURL(
                    rawReferer: expectedReferer,
                    fallbackTargetURL: targetURL
                )
                let urlStr = targetURL.absoluteString
                let isVert = CinemaWebPlayerView.isVerticalShortEmbed(urlStr)
                let isYT = CinemaWebPlayerView.isYouTubeHost(host)
                let refPolicy = isYT ? "strict-origin-when-cross-origin" : "unsafe-url"
                let iframeHTML = CinemaWebPlayerView.buildWrapperHTML(
                    innerHTML: CinemaWebPlayerView.buildIframeTag(for: urlStr),
                    isVerticalShort: isVert,
                    referrerPolicy: refPolicy
                )
                isLoadedViaIframeWrapper = true
                wrapperBaseURL = baseURL
                allowNextWrapperMainFrameLoad = true
                DispatchQueue.main.async {
                    webView.scrollView.contentInset = .zero
                    webView.loadHTMLString(iframeHTML, baseURL: baseURL)
                }
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = true }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled && (didAttemptIframe403Fallback || isLoadedViaIframeWrapper) {
                return
            }
            DispatchQueue.main.async { self.isLoading.wrappedValue = false }
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled && (didAttemptIframe403Fallback || isLoadedViaIframeWrapper) {
                return
            }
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
