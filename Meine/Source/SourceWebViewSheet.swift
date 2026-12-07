import SwiftUI
import WebKit

/// Bridges cookies between in-app `WKWebView` (`WKHTTPCookieStore`) and `HTTPCookieStorage.shared` / `CloudHTTPAuthRegistry`
/// so solving Cloudflare Turnstile or signing into a web source immediately unlocks API & image fetches in Meine.
@MainActor
enum WebViewCookieBridge {
    /// Google Drive and MangaDex manage their own cookies/User-Agent rules; freezing stale WebView cookies
    /// or browser `Mozilla/5.0` UA into `CloudHTTPAuthRegistry` causes Google Drive 403/HTML loops and MangaDex bot challenges.
    nonisolated static func shouldSkipStaticRegistry(forHost host: String) -> Bool {
        let h = host.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        if h.isEmpty { return true }
        let excluded = [
            "google.com", "googleusercontent.com", "googleapis.com", "gstatic.com",
            "mangadex.org", "mangadex.network"
        ]
        return excluded.contains(where: { h == $0 || h.hasSuffix(".\($0)") })
    }

    static func syncFromWebView(
        websiteDataStore: WKWebsiteDataStore? = nil,
        for hosts: [String]
    ) async {
        let store = websiteDataStore ?? .default()
        let rawCookies = await store.httpCookieStore.allCookies()
        let now = Date()
        let cookies = rawCookies.filter { cookie in
            guard let expires = cookie.expiresDate else { return true }
            return expires > now
        }
        guard !cookies.isEmpty else { return }
        let shared = HTTPCookieStorage.shared
        var groupedByDomain: [String: [HTTPCookie]] = [:]
        for cookie in cookies {
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !domain.isEmpty else { continue }
            if !shouldSkipStaticRegistry(forHost: domain) {
                shared.setCookie(cookie)
            }
            groupedByDomain[domain, default: []].append(cookie)
        }

        var targetHosts = Set(
            hosts
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty }
        )
        for domain in groupedByDomain.keys {
            targetHosts.insert(domain)
        }

        for targetHost in targetHosts where !shouldSkipStaticRegistry(forHost: targetHost) {
            let matching = cookies.filter { cookie in
                let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                return !d.isEmpty && (targetHost == d || targetHost.hasSuffix(".\(d)"))
            }
            if !matching.isEmpty {
                let headerValue = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                CloudHTTPAuthRegistry.shared.register(
                    host: targetHost,
                    headers: [
                        "Cookie": headerValue,
                        "User-Agent": LiveMangaSourceEngine.browserUA,
                        "Referer": "https://\(targetHost)/"
                    ]
                )
            }
        }
    }

    static func syncFromWebView(websiteDataStore: WKWebsiteDataStore? = nil, for host: String?) async {
        await syncFromWebView(websiteDataStore: websiteDataStore, for: host.map { [$0] } ?? [])
    }

    static func seedWebView(websiteDataStore: WKWebsiteDataStore? = nil, for url: URL) async {
        let store = websiteDataStore ?? .default()
        guard let existing = HTTPCookieStorage.shared.cookies(for: url), !existing.isEmpty else { return }
        for cookie in existing {
            await store.httpCookieStore.setCookie(cookie)
        }
    }

    /// Ultra-fast cold-launch cookie hydration reading ONLY `HTTPCookieStorage.shared` (0ms, zero WebKit daemon boot!).
    /// Because `syncCookiesFromWebView` mirrors every WebView cookie into `HTTPCookieStorage.shared`, cold start stays instant.
    nonisolated static func hydrateSharedHTTPCookiesFast() {
        let sharedCookies = HTTPCookieStorage.shared.cookies ?? []
        let now = Date()
        let validCookies = sharedCookies.filter { cookie in
            guard let expires = cookie.expiresDate else { return true }
            return expires > now
        }
        guard !validCookies.isEmpty else { return }

        var byDomain: [String: [HTTPCookie]] = [:]
        for cookie in validCookies {
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !domain.isEmpty, !shouldSkipStaticRegistry(forHost: domain) else { continue }
            byDomain[domain, default: []].append(cookie)
        }
        for (domain, domainCookies) in byDomain {
            let headerValue = domainCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            CloudHTTPAuthRegistry.shared.register(
                host: domain,
                headers: [
                    "Cookie": headerValue,
                    "User-Agent": LiveMangaSourceEngine.browserUA,
                    "Referer": "https://\(domain)/"
                ]
            )
        }
    }

    /// Re-hydrates all persisted `WKWebView` + `HTTPCookieStorage` cookies into `CloudHTTPAuthRegistry`
    /// (called lazily when WebView is opened or Cloudflare clearance is needed).
    static func hydrateAllPersistedCookies(websiteDataStore: WKWebsiteDataStore? = nil) async {
        let store = websiteDataStore ?? .default()
        let wkCookies = await store.httpCookieStore.allCookies()
        let sharedCookies = HTTPCookieStorage.shared.cookies ?? []

        var mergedByKey: [String: HTTPCookie] = [:]
        for c in sharedCookies {
            mergedByKey["\(c.domain.lowercased())|\(c.path)|\(c.name)"] = c
        }
        for c in wkCookies {
            HTTPCookieStorage.shared.setCookie(c)
            mergedByKey["\(c.domain.lowercased())|\(c.path)|\(c.name)"] = c
        }

        let now = Date()
        let validCookies = mergedByKey.values.filter { cookie in
            guard let expires = cookie.expiresDate else { return true }
            return expires > now
        }
        guard !validCookies.isEmpty else { return }

        var byDomain: [String: [HTTPCookie]] = [:]
        for cookie in validCookies {
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !domain.isEmpty, !shouldSkipStaticRegistry(forHost: domain) else { continue }
            byDomain[domain, default: []].append(cookie)
        }

        for (domain, domainCookies) in byDomain {
            let headerValue = domainCookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            CloudHTTPAuthRegistry.shared.register(
                host: domain,
                headers: [
                    "Cookie": headerValue,
                    "User-Agent": LiveMangaSourceEngine.browserUA,
                    "Referer": "https://\(domain)/"
                ]
            )
        }
    }

    /// Summarizes stored cookies matching any of the given hosts for `SourceDetailManagementView`.
    static func cookieSummary(
        forHosts hosts: [String],
        websiteDataStore: WKWebsiteDataStore? = nil
    ) async -> (count: Int, domains: [String]) {
        let store = websiteDataStore ?? .default()
        let normalized = Set(hosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        guard !normalized.isEmpty else { return (0, []) }
        let wkCookies = await store.httpCookieStore.allCookies()
        let sharedCookies = HTTPCookieStorage.shared.cookies ?? []

        var matchedKeys = Set<String>()
        var matchedDomains = Set<String>()
        for cookie in wkCookies + sharedCookies {
            let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !d.isEmpty else { continue }
            if normalized.contains(where: { $0 == d || $0.hasSuffix(".\(d)") || d.hasSuffix(".\($0)") }) {
                matchedKeys.insert("\(d)|\(cookie.path)|\(cookie.name)")
                matchedDomains.insert(d)
            }
        }
        return (matchedKeys.count, matchedDomains.sorted())
    }

    /// Clears persisted `WKWebView` + `HTTPCookieStorage` cookies and strips `Cookie` headers for the specified hosts.
    static func clearCookies(
        forHosts hosts: [String],
        websiteDataStore: WKWebsiteDataStore? = nil
    ) async {
        let store = websiteDataStore ?? .default()
        let normalized = Set(hosts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }.filter { !$0.isEmpty })
        guard !normalized.isEmpty else { return }

        let wkCookies = await store.httpCookieStore.allCookies()
        for cookie in wkCookies {
            let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !d.isEmpty else { continue }
            if normalized.contains(where: { $0 == d || $0.hasSuffix(".\(d)") || d.hasSuffix(".\($0)") }) {
                await store.httpCookieStore.deleteCookie(cookie)
            }
        }
        for cookie in HTTPCookieStorage.shared.cookies ?? [] {
            let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !d.isEmpty else { continue }
            if normalized.contains(where: { $0 == d || $0.hasSuffix(".\(d)") || d.hasSuffix(".\($0)") }) {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
        for host in normalized {
            CloudHTTPAuthRegistry.shared.clearCookieHeader(forHost: host)
        }
    }
}

struct SourceWebViewPayload: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let title: String
}

/// Tachimanga-inspired in-app `WKWebView` browser with matched `browserUA`, Cloudflare cookie sync,
/// navigation toolbar (Back / Forward / Reload / Open in Safari / Done), and strict HTTP(S) scheme filtering.
struct SourceWebViewSheet: View {
    let url: URL
    let title: String
    var onCookiesSynced: (@MainActor () -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var controller = SourceWebViewController()
    @State private var syncedBanner = false
    @State private var didNotifyOnClose = false

    private var activeHosts: [String] {
        [controller.currentURL?.host, url.host].compactMap { $0 }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isLoading {
                    ProgressView(value: max(0.08, controller.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                }

                if syncedBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(.green)
                        Text("Đã đồng bộ phiên & cookie trình duyệt về Meine")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }

                SourceWKWebViewRepresentable(initialURL: url, controller: controller)
                    .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle(controller.pageTitle.isEmpty ? title : controller.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Xong") {
                        let hosts = activeHosts
                        didNotifyOnClose = true
                        Task {
                            await WebViewCookieBridge.syncFromWebView(for: hosts)
                            onCookiesSynced?()
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }

                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        let hosts = activeHosts
                        Task {
                            await WebViewCookieBridge.syncFromWebView(for: hosts)
                            syncedBanner = true
                            onCookiesSynced?()
                            try? await Task.sleep(nanoseconds: 1_500_000_000)
                            syncedBanner = false
                        }
                    } label: {
                        Image(systemName: "checkmark.shield")
                    }
                    .accessibilityLabel("Đồng bộ cookie xác thực")
                }

                ToolbarItemGroup(placement: .bottomBar) {
                    Button {
                        controller.goBack()
                    } label: {
                        Image(systemName: "chevron.backward")
                    }
                    .disabled(!controller.canGoBack)

                    Button {
                        controller.goForward()
                    } label: {
                        Image(systemName: "chevron.forward")
                    }
                    .disabled(!controller.canGoForward)

                    Spacer()

                    Text(controller.currentURL?.host ?? url.host ?? "")
                        .font(.caption2.monospaced())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)

                    Spacer()

                    Button {
                        if controller.isLoading {
                            controller.stopLoading()
                        } else {
                            controller.reload()
                        }
                    } label: {
                        Image(systemName: controller.isLoading ? "xmark" : "arrow.clockwise")
                    }

                    Button {
                        openURL(controller.currentURL ?? url)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Mở bằng Safari")
                }
            }
        }
        .onDisappear {
            guard !didNotifyOnClose else { return }
            let hosts = activeHosts
            let callback = onCookiesSynced
            Task { @MainActor in
                await WebViewCookieBridge.syncFromWebView(for: hosts)
                callback?()
            }
        }
    }
}

@MainActor
final class SourceWebViewController: NSObject, ObservableObject, WKNavigationDelegate {
    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var estimatedProgress: Double = 0
    @Published var pageTitle: String = ""
    @Published var currentURL: URL?

    weak var webView: WKWebView?
    private var observations: [NSKeyValueObservation] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
        webView.navigationDelegate = self
        observations.removeAll()
        observations = [
            webView.observe(\.canGoBack, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.canGoBack = view.canGoBack
                }
            },
            webView.observe(\.canGoForward, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.canGoForward = view.canGoForward
                }
            },
            webView.observe(\.isLoading, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.isLoading = view.isLoading
                }
            },
            webView.observe(\.estimatedProgress, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.estimatedProgress = view.estimatedProgress
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.pageTitle = view.title ?? ""
                }
            },
            webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.currentURL = view.url
                }
            }
        ]
    }

    func goBack() { webView?.goBack() }
    func goForward() { webView?.goForward() }
    func reload() { webView?.reload() }
    func stopLoading() { webView?.stopLoading() }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let targetURL = navigationAction.request.url else {
            return .cancel
        }
        let scheme = targetURL.scheme?.lowercased() ?? ""
        return (scheme == "http" || scheme == "https" || scheme == "about") ? .allow : .cancel
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let host = webView.url?.host
        self.currentURL = webView.url
        Task { @MainActor in
            await WebViewCookieBridge.syncFromWebView(for: host)
        }
    }
}

private struct SourceWKWebViewRepresentable: UIViewRepresentable {
    let initialURL: URL
    let controller: SourceWebViewController

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = LiveMangaSourceEngine.browserUA
        webView.allowsBackForwardNavigationGestures = true
        controller.attach(webView)
        Task { @MainActor in
            await WebViewCookieBridge.seedWebView(for: initialURL)
            webView.load(URLRequest(url: initialURL))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}
