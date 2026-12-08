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
final class HeadlessWebViewFetcher: NSObject, WKNavigationDelegate {
    static let shared = HeadlessWebViewFetcher()

    private var webView: WKWebView?
    private var isBusy = false
    private var waiters: [CheckedContinuation<Void, Never>] = []
    private var navContinuation: CheckedContinuation<Bool, Never>?

    private override init() {
        super.init()
    }

    private func acquireLock() async {
        if !isBusy {
            isBusy = true
            return
        }
        await withCheckedContinuation { cont in
            waiters.append(cont)
        }
    }

    private func releaseLock() {
        if !waiters.isEmpty {
            let next = waiters.removeFirst()
            next.resume()
        } else {
            isBusy = false
        }
    }

    private func ensureWebView(withCanvasHook: Bool) -> WKWebView {
        if let existing = webView, !withCanvasHook {
            return existing
        }
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = .all
        if withCanvasHook {
            let hookJS = """
            (function(){
              if (window.__meineHooked) return;
              window.__meineHooked = true;
              window.__meineImgs = [];
              window.__meineCanvasUrls = new Map();
              function upgradeURL(u) {
                return (typeof u === 'string' && u.startsWith('http://')) ? ('https://' + u.slice(7)) : u;
              }
              function pushURL(u) {
                if (!u || typeof u !== 'string') return;
                u = upgradeURL(u.trim());
                if (!u.startsWith('http://') && !u.startsWith('https://')) return;
                if (window.__meineImgs.indexOf(u) === -1) window.__meineImgs.push(u);
              }
              try {
                var desc = Object.getOwnPropertyDescriptor(HTMLImageElement.prototype, 'src');
                if (desc && desc.set) {
                  Object.defineProperty(HTMLImageElement.prototype, 'src', {
                    get: desc.get,
                    set: function(v) {
                      var up = upgradeURL(v);
                      pushURL(up);
                      return desc.set.call(this, up);
                    },
                    configurable: true
                  });
                }
              } catch(e) {}
              try {
                var origSetAttr = Element.prototype.setAttribute;
                Element.prototype.setAttribute = function(k, v) {
                  if (this.tagName === 'IMG' && (k === 'src' || k === 'data-src' || k === 'data-original')) {
                    v = upgradeURL(v);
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
                    var src = img && (img.currentSrc || img.src);
                    if (typeof src === 'string' && /^https?:/.test(src)) {
                      var up = upgradeURL(src);
                      pushURL(up);
                      if (this.canvas && !window.__meineCanvasUrls.has(this.canvas)) {
                        window.__meineCanvasUrls.set(this.canvas, up);
                      }
                    }
                  } catch(e) {}
                  return origDraw.apply(this, arguments);
                };
              } catch(e) {}
            })();
            """
            let script = WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            cfg.userContentController.addUserScript(script)
            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
            wv.navigationDelegate = self
            return wv
        }
        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
        wv.customUserAgent = LiveMangaSourceEngine.browserUA
        wv.navigationDelegate = self
        self.webView = wv
        return wv
    }

    private func loadAndAwaitFinish(_ wv: WKWebView, request: URLRequest, timeoutSeconds: Double) async -> Bool {
        await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                await withCheckedContinuation { cont in
                    self.navContinuation?.resume(returning: false)
                    self.navContinuation = cont
                    wv.load(request)
                }
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(max(1.0, timeoutSeconds) * 1_000_000_000))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            self.navContinuation?.resume(returning: false)
            self.navContinuation = nil
            return first
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        navContinuation?.resume(returning: true)
        navContinuation = nil
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        navContinuation?.resume(returning: false)
        navContinuation = nil
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        navContinuation?.resume(returning: false)
        navContinuation = nil
    }

    nonisolated static func looksLikeInteractiveChallenge(html: String, title: String) -> Bool {
        let lowerTitle = title.lowercased()
        let lowerHTML = html.prefix(16_000).lowercased()
        if lowerTitle.contains("just a moment") || lowerTitle.contains("attention required") || lowerTitle.contains("verify you are human") {
            return true
        }
        if lowerHTML.contains("cf-turnstile")
            || lowerHTML.contains("challenges.cloudflare.com")
            || lowerHTML.contains("challenge-platform")
            || lowerHTML.contains("g-recaptcha")
            || lowerHTML.contains("h-captcha") {
            return true
        }
        return false
    }

    /// Loads `url` in an offscreen `WKWebView`, waits for DOM/JS rendering (and passive non-interactive redirects),
    /// syncs cookies to `WebViewCookieBridge`, and returns the rendered HTML or `.needsInteractiveChallenge` if human verification is required.
    func fetchRenderedHTML(url: URL, referer: String? = nil, timeout: Double = 10.0) async -> HeadlessHTMLResult {
        await acquireLock()
        defer { releaseLock() }

        let wv = ensureWebView(withCanvasHook: false)
        await WebViewCookieBridge.seedWebView(for: url)

        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await loadAndAwaitFinish(wv, request: req, timeoutSeconds: min(timeout, 9.0))

        // Poll briefly for SPA hydration / passive JS redirect (never clicks or interacts with CAPTCHAs)
        let deadline = Date().addingTimeInterval(min(5.5, max(2.0, timeout - 3.5)))
        var lastHTML = ""
        var lastTitle = ""
        var finalURL = wv.url ?? url

        while Date() < deadline {
            lastTitle = (try? await wv.evaluateJavaScript("document.title || ''") as? String) ?? ""
            lastHTML = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.outerHTML : ''") as? String) ?? ""
            finalURL = wv.url ?? url
            let challenge = Self.looksLikeInteractiveChallenge(html: lastHTML, title: lastTitle)
            if !challenge && lastHTML.count > 600 {
                break
            }
            try? await Task.sleep(nanoseconds: 550_000_000)
        }

        if let host = finalURL.host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 })
        }

        if Self.looksLikeInteractiveChallenge(html: lastHTML, title: lastTitle) {
            return .needsInteractiveChallenge(finalURL)
        }
        if lastHTML.isEmpty {
            return .failed("Trang web không trả về nội dung HTML.")
        }
        return .html(lastHTML, finalURL)
    }

    /// Fetches a JSON endpoint through WebKit (`fetch(url, { credentials: 'include' })`) from its same-origin context
    /// so Cloudflare TLS-fingerprinted APIs (e.g. `hetcuutruyen.net/api/v2`) succeed seamlessly when cookies are present!
    func fetchJSONViaWebView(url: URL, origin: URL, timeout: Double = 10.0) async -> Data? {
        await acquireLock()
        defer { releaseLock() }

        let wv = ensureWebView(withCanvasHook: false)
        await WebViewCookieBridge.seedWebView(for: origin)

        if wv.url?.host?.lowercased() != origin.host?.lowercased() {
            var originReq = URLRequest(url: origin)
            originReq.timeoutInterval = min(timeout, 7.0)
            _ = await loadAndAwaitFinish(wv, request: originReq, timeoutSeconds: min(timeout, 7.0))
            let deadline = Date().addingTimeInterval(4.0)
            while Date() < deadline {
                let title = (try? await wv.evaluateJavaScript("document.title || ''") as? String) ?? ""
                let html = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.outerHTML.slice(0, 8000) : ''") as? String) ?? ""
                if !Self.looksLikeInteractiveChallenge(html: html, title: title) && !html.isEmpty {
                    break
                }
                try? await Task.sleep(nanoseconds: 500_000_000)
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

    /// Renders a chapter page in a dedicated offscreen `WKWebView` with `Image.src` + `CanvasRenderingContext2D.drawImage`
    /// `Map` bindings (matching Keiyoushi's `dualeo_hook.js` + `dualeo_pages.js`), walks reader slots in DOM order,
    /// and returns all real decoded manga page URLs!
    func extractChapterImagesViaWebView(url: URL, referer: String? = nil, timeout: Double = 18.0) async -> [String] {
        await acquireLock()
        defer { releaseLock() }

        let wv = ensureWebView(withCanvasHook: true)
        defer {
            wv.stopLoading()
            wv.navigationDelegate = nil
        }
        await WebViewCookieBridge.seedWebView(for: url)

        var req = URLRequest(url: url)
        req.timeoutInterval = timeout
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await loadAndAwaitFinish(wv, request: req, timeoutSeconds: min(timeout, 9.0))

        // Walk reader slots in exact DOM order, checking Weak/Map canvas bindings & sibling replacements (Keiyoushi pattern)
        let scrollAndCollectJS = """
        return await new Promise((resolve) => {
          const sleep = (ms) => new Promise(r => setTimeout(r, ms));
          const isGarbage = (u) => {
            if (!u || typeof u !== 'string') return true;
            const low = u.trim().toLowerCase();
            if (!low.startsWith('http://') && !low.startsWith('https://')) return true;
            return low.includes('upbia') || low.includes('banner') || low.includes('logo')
              || low.includes('avatar') || low.includes('icon') || low.includes('ads')
              || low.includes('donate') || low.includes('discord') || low.includes('blank.gif')
              || low.endsWith('.gif') || low.endsWith('.svg');
          };
          const imageSrc = (el) => {
            const raw = el.currentSrc || el.src || el.getAttribute('data-original') || el.getAttribute('data-src') || '';
            return isGarbage(raw) ? null : raw.trim();
          };
          const slotUrl = (el) => {
            if (!el || !el.isConnected) return null;
            const bindings = window.__meineCanvasUrls;
            if (bindings && bindings.has(el)) {
              const bound = bindings.get(el);
              if (!isGarbage(bound)) return bound;
            }
            if (typeof el.naturalWidth === 'number') {
              if (el.naturalWidth === 0 && el.width > 0 && el.width < 120) return null;
              const direct = imageSrc(el);
              if (direct) return direct;
            }
            if (!el.querySelector) return null;
            const inner = el.querySelector('img, canvas');
            if (!inner) return null;
            if (bindings && bindings.has(inner)) {
              const b = bindings.get(inner);
              if (!isGarbage(b)) return b;
            }
            return typeof inner.naturalWidth === 'number' ? imageSrc(inner) : null;
          };
          const findContainer = () => {
            const known = document.querySelector('.content_view_chap, .reading-detail, .reading-content, #readerarea, .chapter-content, .chapter_content');
            if (known && known.querySelectorAll('img, canvas').length >= 2) return known;
            let best = null;
            let bestCount = 3;
            document.querySelectorAll('img, canvas').forEach((el) => {
              const parent = el.parentElement;
              if (!parent || parent === document.body || parent === document.documentElement) return;
              const count = parent.querySelectorAll('img, canvas').length;
              if (count > bestCount) { best = parent; bestCount = count; }
            });
            return best;
          };
          const run = async () => {
            const startedAt = Date.now();
            let container = findContainer();
            while ((!container || container.querySelectorAll('img, canvas').length < 2) && Date.now() - startedAt < 5000) {
              await sleep(250);
              container = findContainer();
            }
            const out = [];
            const seen = new Set();
            const push = (u) => {
              if (!isGarbage(u) && !seen.has(u)) { seen.add(u); out.push(u); }
            };
            if (container) {
              const slots = [];
              container.querySelectorAll('img, canvas').forEach((el) => {
                if (!el.querySelector('img, canvas')) slots.push(el);
              });
              const after = slots.map((el) => el.nextElementSibling);
              for (let i = 0; i < slots.length; i++) {
                if (Date.now() - startedAt > 11000) break;
                const el = slots[i];
                let found = slotUrl(el);
                if (!found) {
                  const slotStart = Date.now();
                  while (el.isConnected && Date.now() - slotStart < 900) {
                    try { el.scrollIntoView({ block: 'center' }); } catch(e) {}
                    await sleep(120);
                    found = slotUrl(el);
                    if (found) break;
                  }
                }
                if (!found && !el.isConnected && after[i] && after[i].isConnected) {
                  const cand = after[i].previousElementSibling;
                  if (cand && cand !== el) found = slotUrl(cand);
                }
                if (found) push(found);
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
        return collected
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
