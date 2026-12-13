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
            let domain = c.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !domain.isEmpty else { continue }
            if !shouldSkipStaticRegistry(forHost: domain) {
                HTTPCookieStorage.shared.setCookie(c)
                mergedByKey["\(c.domain.lowercased())|\(c.path)|\(c.name)"] = c
            }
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

    /// Strips any stale MangaDex cookies from `HTTPCookieStorage.shared` and removes frozen static `Cookie` headers
    /// from `CloudHTTPAuthRegistry` for MangaDex & Google Drive — WITHOUT deleting live Google Drive session/confirm cookies!
    nonisolated static func purgeForbiddenSharedCookies() {
        let shared = HTTPCookieStorage.shared
        for cookie in shared.cookies ?? [] {
            let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            if d == "mangadex.org" || d.hasSuffix(".mangadex.org") || d.hasSuffix(".mangadex.network") {
                shared.deleteCookie(cookie)
            }
        }
        for host in [
            "api.mangadex.org", "mangadex.org", "uploads.mangadex.org",
            "drive.google.com", "drive.usercontent.google.com"
        ] {
            CloudHTTPAuthRegistry.shared.clearCookieHeader(forHost: host)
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

// MARK: - Offscreen Headless WKWebView Fetcher (JS/SPA Rendering, Canvas Page Capture & WebKit JSON Fetch)

enum HeadlessHTMLResult: Sendable {
    case html(String, URL)
    case needsInteractiveChallenge(URL)
    case failed(String)
}

/// Reusable offscreen `WKWebView` engine with serialized execution so JS-rendered manga sites,
/// WebKit-gated JSON APIs, and `<canvas>`/obfuscated chapters (e.g. Dưa Leo Truyện) load seamlessly
/// while cleanly surfacing interactive CAPTCHA challenges to `SourceWebViewSheet` without ever bypassing them.
@MainActor
final class HeadlessWebViewFetcher: NSObject {
    static let shared = HeadlessWebViewFetcher()

    struct BrowserSnapshot: Sendable {
        var html: String
        var finalURL: String
        var capturedURLs: [String]
        var jsResult: String?
        var hitChallenge: Bool
    }

    private final class WebViewSlot: NSObject, WKNavigationDelegate {
        let index: Int
        let isCanvasSlot: Bool
        var webView: WKWebView?
        var isBusy: Bool = false
        var leaseSessionID: String? = nil
        var lastUsedAt: Date = .distantPast
        private var navContinuation: CheckedContinuation<Bool, Never>?
        private var activeNavigation: WKNavigation?
        private var navGeneration: UInt64 = 0

        init(index: Int, isCanvasSlot: Bool) {
            self.index = index
            self.isCanvasSlot = isCanvasSlot
            super.init()
        }

        func loadAndAwaitFinish(_ wv: WKWebView, request: URLRequest, timeoutSeconds: Double) async -> Bool {
            navGeneration &+= 1
            let gen = navGeneration
            return await withTaskGroup(of: Bool.self) { group in
                group.addTask { @MainActor in
                    await withCheckedContinuation { cont in
                        self.navContinuation?.resume(returning: false)
                        self.navContinuation = cont
                        self.activeNavigation = wv.load(request)
                    }
                }
                group.addTask {
                    try? await Task.sleep(nanoseconds: UInt64(max(0.6, timeoutSeconds) * 1_000_000_000))
                    return false
                }
                let first = await group.next() ?? false
                group.cancelAll()
                if self.navGeneration == gen {
                    self.navContinuation?.resume(returning: false)
                    self.navContinuation = nil
                    self.activeNavigation = nil
                }
                return first
            }
        }

        func awaitAnyPendingNavigation(timeoutSeconds: Double) async {
            guard timeoutSeconds > 0.05, let wv = webView else { return }
            let start = Date()
            let deadline = start.addingTimeInterval(timeoutSeconds)
            // Wait briefly for JS form.submit() / window.location assignment to start loading
            try? await Task.sleep(nanoseconds: UInt64(min(0.20, timeoutSeconds) * 1_000_000_000))
            while wv.isLoading && Date() < deadline && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 120_000_000)
            }
        }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            guard activeNavigation == nil || navigation === activeNavigation else { return }
            activeNavigation = nil
            navContinuation?.resume(returning: true)
            navContinuation = nil
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard activeNavigation == nil || navigation === activeNavigation else { return }
            if (error as NSError).code == NSURLErrorCancelled { return }
            activeNavigation = nil
            navContinuation?.resume(returning: false)
            navContinuation = nil
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard activeNavigation == nil || navigation === activeNavigation else { return }
            if (error as NSError).code == NSURLErrorCancelled { return }
            activeNavigation = nil
            navContinuation?.resume(returning: false)
            navContinuation = nil
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            activeNavigation = nil
            navContinuation?.resume(returning: false)
            navContinuation = nil
        }
    }

    private struct SlotWaiter {
        let id: UUID
        let highPriority: Bool
        let wantCanvas: Bool
        let continuation: CheckedContinuation<WebViewSlot?, Never>
    }

    private let maxGeneralSlots = 3
    private var generalSlots: [WebViewSlot] = []
    private lazy var canvasSlot = WebViewSlot(index: 99, isCanvasSlot: true)
    private var waiters: [SlotWaiter] = []
    private var inFlightHTMLByKey: [String: Task<HeadlessHTMLResult, Never>] = [:]
    private var mediaAdBlockRuleList: WKContentRuleList?
    private var didCompileBlockRules = false
    private var memoryObserver: NSObjectProtocol?

    private override init() {
        super.init()
        generalSlots = (0..<maxGeneralSlots).map { WebViewSlot(index: $0, isCanvasSlot: false) }
        memoryObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.evictIdleWebViews(keepPrimaryGeneral: false)
            }
        }
    }

    func evictIdleWebViews(keepPrimaryGeneral: Bool = true) {
        for slot in generalSlots where !slot.isBusy {
            if keepPrimaryGeneral && slot.index == 0 { continue }
            slot.webView?.stopLoading()
            slot.webView?.navigationDelegate = nil
            slot.webView = nil
        }
        if !canvasSlot.isBusy && !keepPrimaryGeneral {
            canvasSlot.webView?.stopLoading()
            canvasSlot.webView?.navigationDelegate = nil
            canvasSlot.webView = nil
        }
    }

    private func cancelWaiter(id: UUID) {
        if let idx = waiters.firstIndex(where: { $0.id == id }) {
            let waiter = waiters.remove(at: idx)
            waiter.continuation.resume(returning: nil)
        }
    }

    private func acquireSlot(wantCanvas: Bool = false, highPriority: Bool = false) async -> WebViewSlot? {
        if Task.isCancelled { return nil }
        if wantCanvas {
            if !canvasSlot.isBusy {
                canvasSlot.isBusy = true
                canvasSlot.lastUsedAt = Date()
                return canvasSlot
            }
        } else {
            if let free = generalSlots.first(where: { !$0.isBusy }) {
                free.isBusy = true
                free.lastUsedAt = Date()
                return free
            }
        }
        let waiterID = UUID()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                if wantCanvas, !canvasSlot.isBusy {
                    canvasSlot.isBusy = true
                    canvasSlot.lastUsedAt = Date()
                    cont.resume(returning: canvasSlot)
                    return
                } else if !wantCanvas, let free = generalSlots.first(where: { !$0.isBusy }) {
                    free.isBusy = true
                    free.lastUsedAt = Date()
                    cont.resume(returning: free)
                    return
                }
                let w = SlotWaiter(id: waiterID, highPriority: highPriority, wantCanvas: wantCanvas, continuation: cont)
                if highPriority, let firstLow = waiters.firstIndex(where: { !$0.highPriority }) {
                    waiters.insert(w, at: firstLow)
                } else {
                    waiters.append(w)
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelWaiter(id: waiterID)
            }
        }
    }

    private func releaseSlot(_ slot: WebViewSlot) {
        slot.leaseSessionID = nil
        slot.lastUsedAt = Date()
        if let idx = waiters.firstIndex(where: { $0.wantCanvas == slot.isCanvasSlot }) {
            let next = waiters.remove(at: idx)
            next.continuation.resume(returning: slot)
        } else {
            slot.isBusy = false
            // Schedule lazy teardown for extra slots (1..2) after 30s idle to conserve WebContent XPC memory
            if !slot.isCanvasSlot && slot.index > 0 {
                let targetIdx = slot.index
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: 30_000_000_000)
                    guard let self, targetIdx < self.generalSlots.count else { return }
                    let s = self.generalSlots[targetIdx]
                    if !s.isBusy, Date().timeIntervalSince(s.lastUsedAt) >= 29.0 {
                        s.webView?.stopLoading()
                        s.webView?.navigationDelegate = nil
                        s.webView = nil
                    }
                }
            }
        }
    }

    private func ensureMediaAdBlockRuleList() async -> WKContentRuleList? {
        if didCompileBlockRules { return mediaAdBlockRuleList }
        didCompileBlockRules = true
        let rulesJSON = """
        [
          {"trigger":{"url-filter":".*","resource-type":["font","media"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://([^/]*\\\\.)?(googlesyndication|doubleclick|google-analytics|googletagmanager|facebook\\\\.net|connect\\\\.facebook|adsrvr|adnxs|popads|popcash|exoclick|juicyads|trafficjunky|mgid|taboola|outbrain|yandex\\\\.ru|mc\\\\.yandex|disqus\\\\.com|disquscdn\\\\.com|histats|onesignal|clarity\\\\.ms)/"},"action":{"type":"block"}}
        ]
        """
        mediaAdBlockRuleList = await withCheckedContinuation { cont in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "meine.headless.chapter.fastblock.v1",
                encodedContentRuleList: rulesJSON
            ) { list, _ in
                cont.resume(returning: list)
            }
        }
        return mediaAdBlockRuleList
    }

    private func ensureWebView(for slot: WebViewSlot, attachBlockRules: Bool = false) async -> WKWebView {
        if let existing = slot.webView {
            existing.navigationDelegate = slot
            return existing
        }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = .all
        if attachBlockRules, let rules = await ensureMediaAdBlockRuleList() {
            cfg.userContentController.add(rules)
        }

        if slot.isCanvasSlot {
            let hookJS = """
            (function(){
              if (window.__meineHooked) return;
              window.__meineHooked = true;
              window.__meineImgs = [];
              window.__meineCanvasUrls = new Map();
              function normalizeURL(u) {
                if (typeof u !== 'string') return u;
                var t = u.trim();
                if (t.startsWith('//')) return (location.protocol || 'https:') + t;
                return t;
              }
              function pushURL(u) {
                if (!u || typeof u !== 'string') return;
                u = normalizeURL(u);
                if (!u.startsWith('http://') && !u.startsWith('https://')) return;
                if (window.__meineImgs.indexOf(u) === -1) window.__meineImgs.push(u);
              }
              try {
                var desc = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, 'src');
                if (desc && desc.set) {
                  Object.defineProperty(HTMLImageElement.prototype, 'src', {
                    get: desc.get,
                    set: function(v) {
                      var norm = normalizeURL(v);
                      pushURL(norm);
                      return desc.set.call(this, norm);
                    },
                    configurable: true
                  });
                }
              } catch(e) {}
              try {
                var origSetAttr = Element.prototype.setAttribute;
                Element.prototype.setAttribute = function(k, v) {
                  if (this.tagName === 'IMG' && (k === 'src' || k === 'data-src' || k === 'data-original')) {
                    v = normalizeURL(v);
                    pushURL(v);
                  }
                  return origSetAttr.call(this, k, v);
                };
              } catch(e) {}
              try {
                var origDraw = CanvasRenderingContext2D.prototype.drawImage;
                CanvasRenderingContext2D.prototype.drawImage = function() {
                  try {
                    var img = arguments[0];
                    var src = img && (img.currentSrc || img.src || img.__v7Url);
                    if (typeof src === 'string' && /^https?:/.test(src)) {
                      var norm = normalizeURL(src);
                      pushURL(norm);
                      if (this.canvas && !window.__meineCanvasUrls.has(this.canvas)) {
                        window.__meineCanvasUrls.set(this.canvas, norm);
                      }
                    }
                  } catch(e) {}
                  return origDraw.apply(this, arguments);
                };
              } catch(e) {}
            })();
            """
            cfg.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        } else {
            // Capture dynamic XHR / fetch / <video>.src / <source>.src URLs for Engine.newBrowser().waitUrl(pattern)
            let netSniffJS = """
            (function(){
              if (window.__meineNetSniffed) return;
              window.__meineNetSniffed = true;
              window.__meineNetUrls = [];
              function recordU(u) {
                if (!u || typeof u !== 'string') return;
                try { u = new URL(u, document.baseURI || location.href).href; } catch(e) {}
                if (!/^https?:/i.test(u)) return;
                if (/\\.(jpg|jpeg|png|webp|gif|svg|ico|woff2?|ttf|css)(\\?|$)/i.test(u)) return;
                if (window.__meineNetUrls.indexOf(u) === -1 && window.__meineNetUrls.length < 160) {
                  window.__meineNetUrls.push(u);
                }
              }
              try {
                var origFetch = window.fetch;
                if (origFetch) {
                  window.fetch = function(input, init) {
                    try { recordU(typeof input === 'string' ? input : (input && input.url)); } catch(e) {}
                    return origFetch.apply(this, arguments);
                  };
                }
              } catch(e) {}
              try {
                var origOpen = XMLHttpRequest.prototype.open;
                XMLHttpRequest.prototype.open = function(m, u) {
                  try { recordU(String(u || '')); } catch(e) {}
                  return origOpen.apply(this, arguments);
                };
              } catch(e) {}
              try {
                var vDesc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
                if (vDesc && vDesc.set) {
                  Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                    get: vDesc.get,
                    set: function(v) { recordU(v); return vDesc.set.call(this, v); },
                    configurable: true
                  });
                }
              } catch(e) {}
            })();
            """
            cfg.userContentController.addUserScript(WKUserScript(source: netSniffJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        }

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 1280, height: 900), configuration: cfg)
        wv.customUserAgent = LiveMangaSourceEngine.browserUA
        wv.navigationDelegate = slot
        slot.webView = wv
        return wv
    }

    nonisolated static func looksLikeInteractiveChallenge(html: String, title: String) -> Bool {
        let lowerTitle = title.lowercased()
        let lowerHTML = html.prefix(16_000).lowercased()
        if lowerTitle.contains("just a moment")
            || lowerTitle.contains("one moment, please")
            || lowerTitle.contains("attention required")
            || lowerTitle.contains("verify you are human")
            || lowerTitle.contains("checking your browser")
            || lowerTitle.contains("ddos-guard")
            || lowerTitle.contains("please wait")
            || lowerTitle.contains("xác minh truy cập")
            || lowerTitle.contains("xác thực truy cập")
            || lowerTitle.contains("security check") {
            return true
        }
        if lowerHTML.contains("cf-turnstile")
            || lowerHTML.contains("challenges.cloudflare.com")
            || lowerHTML.contains("challenge-platform")
            || lowerHTML.contains("g-recaptcha")
            || lowerHTML.contains("h-captcha")
            || lowerHTML.contains("ddos-guard")
            || lowerHTML.contains("one moment, please")
            || lowerHTML.contains("checking your browser")
            || lowerHTML.contains("xác minh truy cập")
            || lowerHTML.contains("xác thực truy cập") {
            return true
        }
        return false
    }

    /// Coalesces identical concurrent offscreen HTML loads and executes across up to 3 isolated `WKWebView` slots.
    func fetchRenderedHTML(url: URL, referer: String? = nil, timeout: Double = 8.0) async -> HeadlessHTMLResult {
        let coalesceKey = "\(url.absoluteString)|\(referer ?? "")"
        if let existing = inFlightHTMLByKey[coalesceKey] {
            return await existing.value
        }
        let task = Task<HeadlessHTMLResult, Never> { @MainActor in
            await self.performFetchRenderedHTML(url: url, referer: referer, timeout: timeout)
        }
        inFlightHTMLByKey[coalesceKey] = task
        let result = await task.value
        inFlightHTMLByKey.removeValue(forKey: coalesceKey)
        return result
    }

    private func performFetchRenderedHTML(url: URL, referer: String?, timeout: Double) async -> HeadlessHTMLResult {
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false) else {
            return .failed("Đã huỷ yêu cầu tải trang.")
        }
        defer { releaseSlot(slot) }

        let overallDeadline = Date().addingTimeInterval(max(3.5, timeout))
        let wv = await ensureWebView(for: slot, attachBlockRules: false)
        defer { wv.stopLoading() }
        await WebViewCookieBridge.seedWebView(for: url)
        if Task.isCancelled { return .failed("Đã huỷ yêu cầu tải trang.") }

        var req = URLRequest(url: url)
        let navBudget = max(1.8, min(overallDeadline.timeIntervalSinceNow - 1.0, min(timeout * 0.65, 5.5)))
        req.timeoutInterval = navBudget
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await slot.loadAndAwaitFinish(wv, request: req, timeoutSeconds: navBudget)

        let snap = await collectPageSnapshot(from: wv, fallbackURL: url, overallDeadline: overallDeadline)
        if let host = URL(string: snap.finalURL)?.host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 })
        }
        if snap.hitChallenge {
            return .needsInteractiveChallenge(URL(string: snap.finalURL) ?? url)
        }
        if snap.html.isEmpty {
            return .failed("Trang web không trả về nội dung HTML.")
        }
        return .html(snap.html, URL(string: snap.finalURL) ?? url)
    }

    private func collectPageSnapshot(from wv: WKWebView, fallbackURL: URL, overallDeadline: Date) async -> BrowserSnapshot {
        var lastHTML = ""
        var lastTitle = ""
        var finalURL = wv.url ?? fallbackURL
        var captured: [String] = []
        let pollStart = Date()
        var previousHTMLCount = -1
        var stablePolls = 0

        let probeJS = """
        (function(){
          var body = document.body;
          var textLen = body && body.innerText ? body.innerText.trim().length : 0;
          var linkCount = body ? body.querySelectorAll('a[href]').length : 0;
          var medias = Array.isArray(window.__meineNetUrls) ? window.__meineNetUrls.slice(0, 120) : [];
          try {
            document.querySelectorAll('video[src], video source[src], audio[src], iframe[src]').forEach(function(el){
              var s = el.currentSrc || el.src || el.getAttribute('src');
              if (s && /^https?:/i.test(s) && medias.indexOf(s) === -1) medias.push(s);
            });
          } catch(e) {}
          return [
            document.readyState || '',
            document.title || '',
            textLen,
            linkCount,
            document.documentElement ? document.documentElement.outerHTML : '',
            medias
          ];
        })();
        """

        while Date() < overallDeadline {
            if Task.isCancelled { break }
            if let arr = try? await wv.evaluateJavaScript(probeJS) as? [Any], arr.count >= 6 {
                let readyState = (arr[0] as? String) ?? ""
                lastTitle = (arr[1] as? String) ?? ""
                let textLen = (arr[2] as? NSNumber)?.intValue ?? 0
                let linkCount = (arr[3] as? NSNumber)?.intValue ?? 0
                lastHTML = (arr[4] as? String) ?? ""
                captured = (arr[5] as? [String]) ?? captured
                finalURL = wv.url ?? fallbackURL

                let challenge = Self.looksLikeInteractiveChallenge(html: lastHTML, title: lastTitle)
                if !challenge && (readyState == "complete" || readyState == "interactive") {
                    if textLen > 80 && linkCount >= 1 && lastHTML.count > 600 {
                        break
                    }
                    if readyState == "complete" && lastHTML.count > 400 && abs(lastHTML.count - previousHTMLCount) < 32 {
                        stablePolls += 1
                    } else {
                        stablePolls = 0
                    }
                    previousHTMLCount = lastHTML.count
                    if stablePolls >= 2 && Date().timeIntervalSince(pollStart) >= 0.85 {
                        break
                    }
                }
            }
            let remaining = overallDeadline.timeIntervalSinceNow
            if remaining <= 0.1 { break }
            try? await Task.sleep(nanoseconds: UInt64(min(0.28, remaining) * 1_000_000_000))
        }

        let challenge = Self.looksLikeInteractiveChallenge(html: lastHTML, title: lastTitle)
        return BrowserSnapshot(
            html: lastHTML,
            finalURL: finalURL.absoluteString,
            capturedURLs: captured,
            jsResult: nil,
            hitChallenge: challenge
        )
    }

    // MARK: - Stateful Leased Browser Session for `Engine.newBrowser()` (`launch -> callJs -> waitUrl -> html -> close`)

    func openBrowserSession(sessionID: String, url: URL, userAgent: String?, referer: String?, timeout: Double) async -> BrowserSnapshot? {
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false) else { return nil }
        slot.leaseSessionID = sessionID
        let overallDeadline = Date().addingTimeInterval(max(2.5, timeout))
        let wv = await ensureWebView(for: slot, attachBlockRules: false)
        if let ua = userAgent, !ua.isEmpty {
            wv.customUserAgent = ua
        } else {
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
        }
        await WebViewCookieBridge.seedWebView(for: url)
        if Task.isCancelled {
            wv.stopLoading()
            releaseSlot(slot)
            return nil
        }

        var req = URLRequest(url: url)
        let navBudget = max(1.5, min(overallDeadline.timeIntervalSinceNow - 0.8, min(timeout * 0.7, 5.5)))
        req.timeoutInterval = navBudget
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await slot.loadAndAwaitFinish(wv, request: req, timeoutSeconds: navBudget)
        let snap = await collectPageSnapshot(from: wv, fallbackURL: url, overallDeadline: overallDeadline)
        if let host = URL(string: snap.finalURL)?.host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 })
        }
        return snap
    }

    func evaluateBrowserSessionJS(sessionID: String, script: String, waitSeconds: Double) async -> BrowserSnapshot? {
        guard let slot = generalSlots.first(where: { $0.isBusy && $0.leaseSessionID == sessionID }),
              let wv = slot.webView else {
            return nil
        }
        let fallbackURL = wv.url ?? URL(string: "about:blank")!
        let wrappedJS = """
        (function(){
          try {
            var __r = eval(\(Self.jsQuotedString(script)));
            if (__r === undefined || __r === null) return '';
            if (typeof __r === 'string') return __r;
            return JSON.stringify(__r);
          } catch (e) {
            return '';
          }
        })();
        """
        let rawVal = try? await wv.evaluateJavaScript(wrappedJS)
        let jsOut = (rawVal as? String) ?? (rawVal.map { "\($0)" })
        await slot.awaitAnyPendingNavigation(timeoutSeconds: min(max(waitSeconds, 0.15), 5.0))
        var snap = await collectPageSnapshot(
            from: wv,
            fallbackURL: fallbackURL,
            overallDeadline: Date().addingTimeInterval(min(max(waitSeconds * 0.5, 0.6), 3.0))
        )
        snap.jsResult = jsOut
        return snap
    }

    func closeBrowserSession(sessionID: String) {
        for slot in generalSlots where slot.isBusy && slot.leaseSessionID == sessionID {
            slot.webView?.stopLoading()
            slot.webView?.customUserAgent = LiveMangaSourceEngine.browserUA
            releaseSlot(slot)
        }
    }

    private static func jsQuotedString(_ s: String) -> String {
        if let data = try? JSONSerialization.data(withJSONObject: [s]),
           let json = String(data: data, encoding: .utf8),
           json.count >= 2 {
            return String(json.dropFirst().dropLast())
        }
        return "\"\""
    }

    /// Fetches a JSON endpoint through WebKit (`fetch(url, { credentials: 'include' })`) from its same-origin context
    func fetchJSONViaWebView(url: URL, origin: URL, timeout: Double = 8.0) async -> Data? {
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false) else { return nil }
        defer { releaseSlot(slot) }

        let wv = await ensureWebView(for: slot, attachBlockRules: false)
        defer { wv.stopLoading() }
        await WebViewCookieBridge.seedWebView(for: origin)
        if Task.isCancelled { return nil }

        if wv.url?.host?.lowercased() != origin.host?.lowercased() {
            var originReq = URLRequest(url: origin)
            originReq.timeoutInterval = min(timeout, 6.0)
            _ = await slot.loadAndAwaitFinish(wv, request: originReq, timeoutSeconds: min(timeout, 6.0))
            let deadline = Date().addingTimeInterval(3.5)
            while Date() < deadline {
                if Task.isCancelled { return nil }
                let title = (try? await wv.evaluateJavaScript("document.title || ''") as? String) ?? ""
                let html = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.outerHTML.slice(0, 8000) : ''") as? String) ?? ""
                if !Self.looksLikeInteractiveChallenge(html: html, title: title) && !html.isEmpty {
                    break
                }
                try? await Task.sleep(nanoseconds: 350_000_000)
            }
            if let host = origin.host {
                await WebViewCookieBridge.syncFromWebView(for: host)
            }
        }

        let jsBody = """
        const resp = await fetch(targetURL, { credentials: 'include', headers: { 'Accept': 'application/json' } });
        if (!resp.ok) return null;
        return await resp.text();
        """
        guard let rawText = try? await wv.callAsyncJavaScript(
            jsBody,
            arguments: ["targetURL": url.absoluteString],
            in: nil,
            contentWorld: .page
        ) as? String,
              !rawText.isEmpty,
              let data = rawText.data(using: .utf8) else {
            return nil
        }
        return data
    }

    /// Renders a chapter page in a persistent reusable offscreen `WKWebView` with `Image.src` + `CanvasRenderingContext2D.drawImage`
    func extractChapterImagesViaWebView(url: URL, referer: String? = nil, timeout: Double = 14.0) async -> [String] {
        guard let slot = await acquireSlot(wantCanvas: true, highPriority: true) else { return [] }
        defer { releaseSlot(slot) }

        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        defer {
            wv.stopLoading()
            _ = wv.loadHTMLString("", baseURL: nil)
        }
        await WebViewCookieBridge.seedWebView(for: url)
        if Task.isCancelled { return [] }

        var req = URLRequest(url: url)
        req.timeoutInterval = min(timeout, 7.0)
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await slot.loadAndAwaitFinish(wv, request: req, timeoutSeconds: min(timeout, 6.5))

        // Walk reader slots in exact DOM order with adaptive quiescence (exits in <1.5s once all slots resolve, 9s hard cap)
        let scrollAndCollectJS = """
        return await new Promise((resolve) => {
          const sleep = (ms) => new Promise(r => setTimeout(r, ms));
          const isGarbage = (u) => {
            if (!u || typeof u !== 'string') return true;
            const low = u.trim().toLowerCase();
            if (!low.startsWith('http://') && !low.startsWith('https://')) return true;
            let path = low;
            let file = '';
            try {
              const parsed = new URL(low);
              path = parsed.pathname.toLowerCase();
              const parts = path.split('/').filter(Boolean);
              file = parts.length ? parts[parts.length - 1] : '';
            } catch(e) {}
            if (path.endsWith('.gif') || path.endsWith('.svg') || path.endsWith('.ico')) return true;
            if (/(^|\\/)(ads?|adverts?|banners?|avatars?|logos?|icons?|sponsors?|badges?|comments?|stickers?|emojis?|memes?|thumbs?)\\//.test(path)) return true;
            if (/^(logo|avatar|icon|banner|ad|ads|blank|loading|spinner|placeholder|donate|discord|sticker|emoji|meme)[._-]/.test(file)) return true;
            return low.includes('upbia') || low.includes('donate') || low.includes('discord')
              || low.includes('blank.gif') || low.includes('googlesyndication') || low.includes('doubleclick')
              || low.includes('gravatar.com') || low.includes('fbcdn.net') || low.includes('tenor.com')
              || low.includes('giphy.com') || low.includes('googleusercontent.com/a/')
              || low.includes('/uploads/user');
          };
          const isExcludedNode = (el) => {
            if (!el || !el.closest) return false;
            if (el.closest('header, footer, nav, aside, [id*="comment" i], [class*="comment" i], [id*="disqus"], [class*="disqus"], [class*="related" i], [class*="recommend" i], [class*="sidebar" i], [class*="avatar" i], [class*="ads" i], [class*="banner" i], [class*="popup" i], [class*="modal" i], [class*="widget" i]')) {
              return true;
            }
            try {
              const cs = window.getComputedStyle(el);
              if (cs && (cs.display === 'none' || cs.visibility === 'hidden' || parseFloat(cs.opacity) === 0)) return true;
            } catch(e) {}
            return false;
          };
          const bestFromSrcset = (ss) => {
            if (!ss || typeof ss !== 'string') return '';
            let bestU = '';
            let bestScore = -1;
            const entries = ss.split(',');
            for (let i = 0; i < entries.length; i++) {
              const part = (entries[i] || '').trim();
              if (!part) continue;
              const toks = part.split(/\\s+/).filter(Boolean);
              if (!toks.length) continue;
              const u = toks[0];
              if (!u || u.startsWith('data:')) continue;
              let score = 1 + i * 0.01;
              if (toks.length >= 2) {
                const d = toks[1].toLowerCase();
                if (d.endsWith('w')) {
                  const w = parseFloat(d.slice(0, -1));
                  if (!isNaN(w) && w > 0) score = w;
                } else if (d.endsWith('x')) {
                  const x = parseFloat(d.slice(0, -1));
                  if (!isNaN(x) && x > 0) score = x * 1000;
                }
              }
              if (score >= bestScore) {
                bestScore = score;
                bestU = u;
              }
            }
            return bestU;
          };
          const resolveAbs = (u) => {
            let s = (u || '').trim();
            if (!s) return '';
            if (s.startsWith('//')) s = (location.protocol || 'https:') + s;
            try { return new URL(s, location.href).href; } catch(e) { return s; }
          };
          const lazyAttrSrc = (el) => {
            if (!el || !el.getAttribute) return null;
            let raw = el.getAttribute('data-original') || el.getAttribute('data-full-url') || el.getAttribute('data-large-file') || el.getAttribute('data-orig-file') || el.getAttribute('data-src') || el.getAttribute('data-lazy-src') || el.getAttribute('data-lazy') || el.getAttribute('data-url') || el.getAttribute('data-cfsrc') || el.getAttribute('data-cdn') || el.getAttribute('data-sv1') || el.getAttribute('data-sv2') || '';
            if (!raw) {
              raw = bestFromSrcset(el.getAttribute('data-srcset') || '') || bestFromSrcset(el.getAttribute('srcset') || '');
            }
            if (!raw && el.parentElement && el.parentElement.tagName === 'PICTURE') {
              const sources = el.parentElement.querySelectorAll('source');
              for (let sIdx = 0; sIdx < sources.length; sIdx++) {
                const sCand = bestFromSrcset(sources[sIdx].getAttribute('data-srcset') || sources[sIdx].getAttribute('srcset') || '');
                if (sCand && !isGarbage(sCand)) { raw = sCand; break; }
              }
            }
            raw = resolveAbs(raw);
            return (!raw || isGarbage(raw)) ? null : raw;
          };
          const imageSrc = (el) => {
            if (isExcludedNode(el)) return null;
            const lazy = lazyAttrSrc(el);
            if (lazy) return lazy;
            let raw = el.__v7Url || bestFromSrcset(el.srcset || '') || el.currentSrc || el.src || '';
            if (!raw && el.style && el.style.backgroundImage) {
              const m = el.style.backgroundImage.match(/url\\(["']?([^"')]+)["']?\\)/i);
              if (m && m[1]) raw = m[1];
            }
            raw = resolveAbs(raw);
            return (!raw || isGarbage(raw)) ? null : raw;
          };
          const isTinyLoadedThumbnail = (el) => {
            if (!el || typeof el.naturalWidth !== 'number') return false;
            if (el.naturalWidth > 0) {
              // Preserve horizontally sliced webtoon strips (e.g. 720x64) where width >= 220 even if height is small!
              if (el.naturalWidth < 180 && (el.naturalHeight === 0 || el.naturalHeight < 180)) return true;
              if (el.naturalWidth <= 96 && el.naturalHeight <= 96) return true;
            } else if (el.width > 0 && el.width < 120 && el.height > 0 && el.height < 120) {
              return true;
            }
            return false;
          };
          const slotUrl = (el) => {
            if (!el || !el.isConnected || isExcludedNode(el)) return null;
            if (typeof el.__v7Url === 'string' && !isGarbage(el.__v7Url)) {
              return el.__v7Url.startsWith('//') ? ((location.protocol || 'https:') + el.__v7Url) : el.__v7Url.trim();
            }
            const bindings = window.__meineCanvasUrls;
            if (bindings && bindings.has(el)) {
              const bound = bindings.get(el);
              if (!isGarbage(bound)) return bound;
            }
            const lazyDirect = lazyAttrSrc(el);
            if (lazyDirect) return lazyDirect;
            if (typeof el.naturalWidth === 'number') {
              if (isTinyLoadedThumbnail(el)) return null;
              const direct = imageSrc(el);
              if (direct) return direct;
            }
            if (!el.querySelector) return null;
            const inner = el.querySelector('img, canvas');
            if (!inner || isExcludedNode(inner)) return null;
            if (typeof inner.__v7Url === 'string' && !isGarbage(inner.__v7Url)) {
              return inner.__v7Url.startsWith('//') ? ((location.protocol || 'https:') + inner.__v7Url) : inner.__v7Url.trim();
            }
            if (bindings && bindings.has(inner)) {
              const b = bindings.get(inner);
              if (!isGarbage(b)) return b;
            }
            const innerLazy = lazyAttrSrc(inner);
            if (innerLazy) return innerLazy;
            if (typeof inner.naturalWidth === 'number') {
              if (isTinyLoadedThumbnail(inner)) return null;
              return imageSrc(inner);
            }
            return null;
          };
          const findContainer = () => {
            const known = document.querySelector('#image-container, #vungdoc, .vung_doc, .content_view_chap, .reading-detail, .reading-content, #readerarea, .chapter-content, .chapter_content, #chapter_content, .read-content, .view-content, .manga-reading-content, .chapter-images, .list-image-detail, .box_doc, .chapter-c, .box_view, .view_chap, .content_chap, .reader-content, .story-see-content, .viewer-cnt, .comic_wraCon, div[class*="xem_anhtruyen"]');
            if (known && !isExcludedNode(known) && known.querySelectorAll('img, canvas, .lazy[data-src]').length >= 2) return known;
            let best = null;
            let bestCount = 3;
            document.querySelectorAll('img, canvas, .lazy[data-src]').forEach((el) => {
              if (isExcludedNode(el)) return;
              const parent = el.parentElement;
              if (!parent || parent === document.body || parent === document.documentElement || isExcludedNode(parent)) return;
              const count = parent.querySelectorAll('img, canvas, .lazy[data-src]').length;
              if (count > bestCount) { best = parent; bestCount = count; }
            });
            return best;
          };
          const run = async () => {
            const startedAt = Date.now();
            let container = findContainer();
            while ((!container || container.querySelectorAll('img, canvas, .lazy[data-src]').length < 2) && Date.now() - startedAt < 3500) {
              await sleep(160);
              container = findContainer();
            }
            const out = [];
            const seen = new Set();
            const push = (u) => {
              if (!isGarbage(u) && !seen.has(u)) { seen.add(u); out.push(u); }
            };
            if (container) {
              const slots = [];
              container.querySelectorAll('img, canvas, .lazy[data-src]').forEach((el) => {
                if (!el.querySelector('img, canvas')) slots.push(el);
              });
              const after = slots.map((el) => el.nextElementSibling);
              let lastGainAt = Date.now();
              // Fast pass 1: immediately harvest all statically-present or already-drawn slots in 0ms!
              let unresolved = [];
              for (let i = 0; i < slots.length; i++) {
                const found = slotUrl(slots[i]);
                if (found) {
                  push(found);
                  lastGainAt = Date.now();
                } else {
                  unresolved.push(i);
                }
              }
              // Fast pass 2: only scroll & wait for truly lazy/canvas unresolved slots, extending quiescence when <canvas> slots exist
              const hasCanvasSlots = unresolved.some((idx) => slots[idx] && (slots[idx].tagName === 'CANVAS' || (slots[idx].querySelector && slots[idx].querySelector('canvas'))));
              const quiescenceLimit = hasCanvasSlots ? 3000 : 1200;
              if (unresolved.length > 0 && !(slots.length >= 2 && out.length >= slots.length)) {
                for (let k = 0; k < unresolved.length; k++) {
                  if (Date.now() - startedAt > 9500) break;
                  if (out.length >= 4 && Date.now() - lastGainAt > quiescenceLimit) break;
                  const i = unresolved[k];
                  const el = slots[i];
                  let found = slotUrl(el);
                  if (!found) {
                    const slotStart = Date.now();
                    const slotCap = (el && el.tagName === 'CANVAS') ? 1100 : 550;
                    while (el.isConnected && Date.now() - slotStart < slotCap && Date.now() - startedAt < 9500) {
                      try { el.scrollIntoView({ block: 'center' }); } catch(e) {}
                      await sleep(90);
                      found = slotUrl(el);
                      if (found) break;
                    }
                  }
                  if (!found && !el.isConnected && after[i] && after[i].isConnected) {
                    const cand = after[i].previousElementSibling;
                    if (cand && cand !== el) found = slotUrl(cand);
                  }
                  if (found) {
                    push(found);
                    lastGainAt = Date.now();
                  }
                }
              }
            }
            if (out.length < 2 && Array.isArray(window.__meineImgs)) {
              window.__meineImgs.forEach(push);
            }
            resolve(out);
          };
          run().catch(() => {
            const fallback = Array.isArray(window.__meineImgs) ? window.__meineImgs.filter(u => !isGarbage(u)) : [];
            resolve(fallback);
          });
        });
        """
        let collected = (try? await wv.callAsyncJavaScript(
            scrollAndCollectJS,
            arguments: [:],
            in: nil,
            contentWorld: .page
        ) as? [String]) ?? []

        if let host = (wv.url ?? url).host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 })
        }
        let effectiveRef = referer ?? url.absoluteString
        return collected.map { MangaImageURLUpgrader.upgrade($0, referer: effectiveRef).primaryURL }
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
    var chapters: [CatalogItem] = []
    var activeChapterID: String? = nil
    var onSelectChapter: (@MainActor (CatalogItem) -> Void)? = nil
    var onCookiesSynced: (@MainActor () -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var controller = SourceWebViewController()
    @State private var syncedBanner = false
    @State private var didNotifyOnClose = false
    @State private var showChapterPopover = false
    @State private var chapterDescending = false
    @State private var selectedChapterID: String?

    private var activeHosts: [String] {
        [controller.currentURL?.host, url.host].compactMap { $0 }
    }

    private var effectiveActiveChapterID: String? {
        selectedChapterID ?? activeChapterID
    }

    private func persistRedirectedMirrorIfNeeded() async {
        guard let finalURL = controller.currentURL,
              let origHost = url.host?.lowercased(),
              let finalHost = finalURL.host?.lowercased(),
              origHost != finalHost,
              !finalHost.contains("cloudflare"),
              !finalHost.contains("google."),
              !finalHost.contains("captcha") else { return }
        await LiveMangaSourceEngine.recordRuntimeMirrorRedirect(from: url, to: finalURL)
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

                ZStack(alignment: .bottom) {
                    SourceWKWebViewRepresentable(initialURL: url, controller: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if controller.isAutoScrolling {
                        HStack(spacing: 4) {
                            Button {
                                HapticTap.selection()
                                controller.adjustAutoScrollSpeed(by: -14)
                            } label: {
                                Image(systemName: "minus")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Giảm tốc độ tự cuộn")

                            Button {
                                HapticTap.light()
                                controller.setAutoScroll(false)
                            } label: {
                                HStack(spacing: 5) {
                                    Image(systemName: "pause.fill")
                                        .font(.caption2.weight(.bold))
                                    Text("\(Int(controller.autoScrollSpeed)) pt/s")
                                        .font(.caption.monospacedDigit().weight(.semibold))
                                }
                                .padding(.horizontal, 10)
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dừng tự cuộn")

                            Button {
                                HapticTap.selection()
                                controller.adjustAutoScrollSpeed(by: 14)
                            } label: {
                                Image(systemName: "plus")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Tăng tốc độ tự cuộn")
                        }
                        .foregroundStyle(.primary)
                        .background(.ultraThinMaterial, in: Capsule())
                        .overlay(Capsule().strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.75))
                        .shadow(color: .black.opacity(0.14), radius: 10, y: 5)
                        .padding(.bottom, 12)
                    }
                }
            }
            .navigationTitle(controller.pageTitle.isEmpty ? title : controller.pageTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Xong") {
                        let hosts = activeHosts
                        didNotifyOnClose = true
                        controller.setAutoScroll(false)
                        Task {
                            await WebViewCookieBridge.syncFromWebView(for: hosts)
                            await persistRedirectedMirrorIfNeeded()
                            onCookiesSynced?()
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    if chapters.count > 1 {
                        Button {
                            HapticTap.light()
                            showChapterPopover = true
                        } label: {
                            Image(systemName: "list.bullet")
                        }
                        .accessibilityLabel("Danh sách chương")
                        .popover(isPresented: $showChapterPopover, arrowEdge: .top) {
                            webViewChapterPopover
                                .presentationCompactAdaptation(.popover)
                        }
                    }

                    Button {
                        let hosts = activeHosts
                        Task {
                            await WebViewCookieBridge.syncFromWebView(for: hosts)
                            await persistRedirectedMirrorIfNeeded()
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
                        HapticTap.selection()
                        controller.setAutoScroll(!controller.isAutoScrolling)
                    } label: {
                        Image(systemName: controller.isAutoScrolling ? "pause.circle.fill" : "timer")
                    }
                    .accessibilityLabel(controller.isAutoScrolling ? "Dừng tự cuộn" : "Tự động cuộn")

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
            controller.setAutoScroll(false)
            guard !didNotifyOnClose else { return }
            let hosts = activeHosts
            let callback = onCookiesSynced
            Task { @MainActor in
                await WebViewCookieBridge.syncFromWebView(for: hosts)
                await persistRedirectedMirrorIfNeeded()
                callback?()
            }
        }
    }

    private var webViewChapterPopover: some View {
        let ordered = chapterDescending ? Array(chapters.reversed()) : chapters
        let activeID = effectiveActiveChapterID
        let activeOrdinal = chapters.firstIndex(where: { $0.id == activeID }).map { $0 + 1 }
        return VStack(spacing: 0) {
            HStack(spacing: 8) {
                Text(activeOrdinal != nil ? "Chương \(activeOrdinal!)/\(chapters.count)" : "Chương (\(chapters.count))")
                    .font(.subheadline.monospacedDigit().weight(.semibold))
                    .foregroundStyle(.primary)
                Spacer()
                Button {
                    HapticTap.selection()
                    chapterDescending.toggle()
                } label: {
                    Image(systemName: "arrow.up.arrow.down")
                        .font(.subheadline.weight(.semibold))
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Đổi thứ tự chương")
            }
            .padding(.leading, 16)
            .padding(.trailing, 6)
            .padding(.top, 6)

            Divider().opacity(0.35)

            ScrollViewReader { proxy in
                List(ordered, id: \.id) { chap in
                    let isCurrent = chap.id == activeID
                    Button {
                        HapticTap.selection()
                        selectedChapterID = chap.id
                        showChapterPopover = false
                        onSelectChapter?(chap)
                        if let raw = chap.detailURL ?? chap.streamURL,
                           let nextURL = URL(string: raw),
                           let scheme = nextURL.scheme?.lowercased(),
                           (scheme == "http" || scheme == "https") {
                            controller.load(nextURL)
                        }
                    } label: {
                        HStack(spacing: 10) {
                            Image(systemName: isCurrent ? "checkmark" : "circle")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(isCurrent ? Color(hex: "#177A94") : .secondary)
                                .frame(width: 18)
                            Text(chap.title)
                                .font(.subheadline.weight(isCurrent ? .semibold : .regular))
                                .foregroundStyle(isCurrent ? Color(hex: "#177A94") : .primary)
                                .lineLimit(1)
                            Spacer(minLength: 4)
                        }
                        .frame(height: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .listRowInsets(EdgeInsets(top: 2, leading: 14, bottom: 2, trailing: 14))
                    .listRowBackground(
                        isCurrent
                            ? Color(hex: "#177A94").opacity(0.14)
                            : Color.clear
                    )
                    .id(chap.id)
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .meineCenterActiveItem(
                    proxy: proxy,
                    id: activeID,
                    totalCount: ordered.count,
                    trigger: "\(activeID ?? "")-\(chapterDescending)",
                    reduceMotion: reduceMotion
                )
            }
        }
        .frame(width: 304, height: min(420, CGFloat(max(ordered.count, 3)) * 50 + 58))
        .background(.ultraThinMaterial)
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
    @Published var isAutoScrolling = false
    @Published var autoScrollSpeed: Double = 56

    weak var webView: WKWebView?
    private var observations: [NSKeyValueObservation] = []
    private var displayLink: CADisplayLink?
    private var subpixelCarry: Double = 0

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

    func load(_ url: URL) {
        webView?.load(URLRequest(url: url))
    }

    func setAutoScroll(_ enabled: Bool) {
        isAutoScrolling = enabled
        subpixelCarry = 0
        if enabled {
            if displayLink == nil {
                let link = CADisplayLink(target: self, selector: #selector(handleAutoScrollTick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                displayLink = link
            }
        } else {
            displayLink?.invalidate()
            displayLink = nil
        }
    }

    func adjustAutoScrollSpeed(by delta: Double) {
        autoScrollSpeed = min(max(autoScrollSpeed + delta, 16), 200)
    }

    @objc private func handleAutoScrollTick(_ link: CADisplayLink) {
        guard isAutoScrolling, let sv = webView?.scrollView else { return }
        if sv.isTracking || sv.isDragging || sv.isDecelerating || sv.isZooming || sv.isZoomBouncing {
            subpixelCarry = 0
            return
        }
        let rawDt = link.targetTimestamp - link.timestamp
        let dt = min(max(rawDt > 0 ? rawDt : (1.0 / 60.0), 1.0 / 240.0), 0.05)
        let maxOffsetY = max(-sv.adjustedContentInset.top, sv.contentSize.height - sv.bounds.height + sv.adjustedContentInset.bottom)
        guard sv.contentSize.height > sv.bounds.height + 2 else { return }
        let currentY = Double(sv.contentOffset.y)
        if currentY >= Double(maxOffsetY) - 0.75 {
            setAutoScroll(false)
            return
        }
        let zoomFactor = 1.0 / sqrt(max(1.0, Double(sv.zoomScale)))
        let totalDelta = autoScrollSpeed * zoomFactor * dt + subpixelCarry
        let scale = Double(sv.window?.screen.scale ?? 3.0)
        let quantized = floor(totalDelta * scale) / scale
        guard quantized > 0 else {
            subpixelCarry = totalDelta
            return
        }
        subpixelCarry = totalDelta - quantized
        sv.contentOffset = CGPoint(x: sv.contentOffset.x, y: CGFloat(min(Double(maxOffsetY), currentY + quantized)))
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

// MARK: - Dedicated Google Drive Sign-In & Preview Player Sheets (Isolated WKWebsiteDataStore)

@MainActor
enum GoogleDriveWebDataStoreHelper {
    static let mobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let desktopSafariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    static func dataStore() -> WKWebsiteDataStore {
        WKWebsiteDataStore(forIdentifier: GoogleDriveAuthSession.webDataStoreUUID)
    }

    @discardableResult
    static func syncCookiesToSession() async -> Bool {
        let cookies = await dataStore().httpCookieStore.allCookies()
        return GoogleDriveAuthSession.shared.syncFromWebViewCookies(cookies)
    }

    static func clearWebDataStoreAndSignOut() async {
        GoogleDriveAuthSession.shared.signOut()
        try? await WKWebsiteDataStore.remove(forIdentifier: GoogleDriveAuthSession.webDataStoreUUID)
    }
}

@MainActor
final class GoogleDriveWebController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate {
    @Published var isLoading = false
    @Published var estimatedProgress: Double = 0
    @Published var currentURL: URL?
    @Published var pageTitle: String = ""
    @Published var useDesktopUA = false

    weak var webView: WKWebView?
    var onNavigationFinished: (@MainActor (URL?) -> Void)?
    private var observations: [NSKeyValueObservation] = []

    func attach(_ webView: WKWebView) {
        self.webView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
        observations.removeAll()
        observations = [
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
            webView.observe(\.url, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.currentURL = view.url
                }
            },
            webView.observe(\.title, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    self.pageTitle = view.title ?? ""
                }
            }
        ]
    }

    func toggleDesktopUA() {
        useDesktopUA.toggle()
        webView?.customUserAgent = useDesktopUA
            ? GoogleDriveWebDataStoreHelper.desktopSafariUA
            : GoogleDriveWebDataStoreHelper.mobileSafariUA
        webView?.reload()
    }

    func reload() { webView?.reload() }
    func stopLoading() { webView?.stopLoading() }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let url = navigationAction.request.url else { return .cancel }
        let scheme = url.scheme?.lowercased() ?? ""
        return (scheme == "http" || scheme == "https" || scheme == "about") ? .allow : .cancel
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        if let url = navigationAction.request.url,
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            webView.load(navigationAction.request)
        }
        return nil
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        currentURL = webView.url
        onNavigationFinished?(webView.url)
    }
}

private struct GoogleDriveWKWebViewRepresentable: UIViewRepresentable {
    let initialURL: URL
    let controller: GoogleDriveWebController
    let enableInlinePlayback: Bool

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = GoogleDriveWebDataStoreHelper.dataStore()
        cfg.allowsInlineMediaPlayback = enableInlinePlayback
        cfg.allowsAirPlayForMediaPlayback = enableInlinePlayback
        cfg.allowsPictureInPictureMediaPlayback = enableInlinePlayback
        cfg.mediaTypesRequiringUserActionForPlayback = enableInlinePlayback ? [] : .all
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = controller.useDesktopUA
            ? GoogleDriveWebDataStoreHelper.desktopSafariUA
            : GoogleDriveWebDataStoreHelper.mobileSafariUA
        webView.allowsBackForwardNavigationGestures = true
        webView.isOpaque = false
        webView.backgroundColor = enableInlinePlayback ? .black : .systemBackground
        controller.attach(webView)
        webView.load(URLRequest(url: initialURL))
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

/// Dedicated in-app Google Drive Sign-In sheet syncing cookies strictly to `GoogleDriveAuthSession.shared`
/// (Keychain-persisted, process-isolated) so signed-in playback bypasses Google's 24h anonymous quota wall.
struct GoogleDriveSignInSheet: View {
    var onSignedIn: (@MainActor () -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var controller = GoogleDriveWebController()
    @State private var didCompleteSignIn = false
    @State private var statusBanner: String?

    private static let loginURL = URL(string: "https://accounts.google.com/ServiceLogin?continue=https%3A%2F%2Fdrive.google.com%2Fdrive%2Fmy-drive")!

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isLoading {
                    ProgressView(value: max(0.08, controller.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                }

                if let statusBanner {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.shield.fill")
                            .foregroundStyle(.green)
                        Text(statusBanner)
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }

                GoogleDriveWKWebViewRepresentable(
                    initialURL: Self.loginURL,
                    controller: controller,
                    enableInlinePlayback: false
                )
                .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle("Đăng nhập Google Drive")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Xong") {
                        Task {
                            let ok = await GoogleDriveWebDataStoreHelper.syncCookiesToSession()
                            if ok && !didCompleteSignIn {
                                didCompleteSignIn = true
                                onSignedIn?()
                            }
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        controller.toggleDesktopUA()
                    } label: {
                        Image(systemName: controller.useDesktopUA ? "iphone" : "desktopcomputer")
                    }
                    .accessibilityLabel(controller.useDesktopUA ? "Dùng trình duyệt Mobile" : "Dùng trình duyệt Desktop")

                    Button {
                        openURL(controller.currentURL ?? Self.loginURL)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Mở bằng Safari")
                }
            }
            .onAppear {
                controller.onNavigationFinished = { url in
                    let host = (url?.host ?? "").lowercased()
                    guard host == "drive.google.com" || host.hasSuffix(".drive.google.com") else { return }
                    Task { @MainActor in
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        let signedIn = await GoogleDriveWebDataStoreHelper.syncCookiesToSession()
                        if signedIn && !didCompleteSignIn {
                            didCompleteSignIn = true
                            statusBanner = "Đã đăng nhập Google Drive — đang phát lại..."
                            onSignedIn?()
                            try? await Task.sleep(nanoseconds: 650_000_000)
                            dismiss()
                        }
                    }
                }
            }
            .onDisappear {
                guard !didCompleteSignIn else { return }
                let callback = onSignedIn
                Task { @MainActor in
                    let ok = await GoogleDriveWebDataStoreHelper.syncCookiesToSession()
                    if ok { callback?() }
                }
            }
        }
    }
}

/// Embedded Google Drive `/file/d/<id>/preview` player sheet sharing the exact same isolated `WKWebsiteDataStore`
/// as `GoogleDriveSignInSheet` — guaranteed 1-tap playback whenever Drive's direct `/download` quota is enforced.
struct GoogleDrivePreviewPlayerSheet: View {
    let fileID: String
    let resourceKey: String?
    let title: String

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @StateObject private var controller = GoogleDriveWebController()
    @State private var showSignIn = false
    @State private var isSignedIn = GoogleDriveAuthSession.shared.hasSignedInSession

    private var previewURL: URL {
        GoogleDriveAuthSession.previewURL(fileID: fileID, resourceKey: resourceKey)
            ?? URL(string: "https://drive.google.com/file/d/\(fileID)/preview")!
    }

    private var externalViewURL: URL {
        var comps = URLComponents(string: "https://drive.google.com/file/d/\(fileID)/view")
        if let rk = resourceKey, !rk.isEmpty {
            comps?.queryItems = [URLQueryItem(name: "resourcekey", value: rk)]
        }
        return comps?.url ?? previewURL
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if controller.isLoading {
                    ProgressView(value: max(0.08, controller.estimatedProgress))
                        .progressViewStyle(.linear)
                        .tint(.accentColor)
                }

                GoogleDriveWKWebViewRepresentable(
                    initialURL: previewURL,
                    controller: controller,
                    enableInlinePlayback: true
                )
                .background(Color.black)
                .ignoresSafeArea(edges: .bottom)
            }
            .navigationTitle(title.isEmpty ? "Trình phát Google Drive" : title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Xong") { dismiss() }
                        .fontWeight(.semibold)
                }

                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button {
                        showSignIn = true
                    } label: {
                        Image(systemName: isSignedIn ? "person.crop.circle.badge.checkmark" : "person.crop.circle.badge.plus")
                            .foregroundStyle(isSignedIn ? .green : .primary)
                    }
                    .accessibilityLabel("Đăng nhập Google Drive")

                    Button {
                        controller.reload()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                    }
                    .accessibilityLabel("Tải lại")

                    Button {
                        openURL(externalViewURL)
                    } label: {
                        Image(systemName: "safari")
                    }
                    .accessibilityLabel("Mở bằng Safari / Drive")
                }
            }
            .sheet(isPresented: $showSignIn) {
                GoogleDriveSignInSheet {
                    isSignedIn = GoogleDriveAuthSession.shared.hasSignedInSession
                    controller.reload()
                }
            }
        }
    }
}

