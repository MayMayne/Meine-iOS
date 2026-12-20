import SwiftUI
import UIKit
import WebKit

/// Thread-safe origin-indexed `localStorage` auth KV store bridged between `WKWebView` (`SourceWebViewSheet`)
/// and headless JS plugin runtimes (`VaxJSRuntime` & `VBookJSRuntime`), unlocking SPA token/gate sites (e.g. `HuaziDM` `hz_user_access`).
final class WebOriginStorageRegistry: @unchecked Sendable {
    static let shared = WebOriginStorageRegistry()

    private let lock = NSLock()
    private let defaultsKey = "meine.web.originStorage.v1"
    private var byHost: [String: [String: String]] = [:]

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: defaultsKey) as? [String: [String: String]] {
            byHost = saved
        }
    }

    static func normalizeHost(_ rawHostOrURL: String) -> String {
        let trimmed = rawHostOrURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !trimmed.isEmpty else { return "" }
        if let u = URL(string: trimmed), let h = u.host?.lowercased(), !h.isEmpty {
            return h.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
        return trimmed
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .split(separator: "/").first.map(String.init)?
            .split(separator: ":").first.map(String.init)?
            .trimmingCharacters(in: CharacterSet(charactersIn: ".")) ?? ""
    }

    static func registrableRootDomain(_ host: String) -> String {
        let clean = normalizeHost(host)
        let parts = clean.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return clean }
        let twoPartTLDs: Set<String> = ["co.uk", "com.vn", "net.vn", "org.vn", "io.vn", "id.vn", "com.cn", "co.jp", "co.kr", "com.tw", "com.hk", "dpdns.org", "workers.dev"]
        let lastTwo = "\(parts[parts.count - 2]).\(parts[parts.count - 1])"
        if twoPartTLDs.contains(lastTwo), parts.count >= 3 {
            return "\(parts[parts.count - 3]).\(lastTwo)"
        }
        return lastTwo
    }

    private static func isExcludedOriginHost(_ host: String) -> Bool {
        if host.isEmpty { return true }
        return host.contains("cloudflare.com")
            || host.contains("challenges.cloudflare")
            || host == "accounts.google.com"
            || host.contains("recaptcha")
            || host.contains("hcaptcha")
            || host.contains("turnstile")
    }

    func storeEntries(_ entries: [String: String], forHost rawHost: String) {
        let host = Self.normalizeHost(rawHost)
        guard !host.isEmpty, !Self.isExcludedOriginHost(host), !entries.isEmpty else { return }
        var filtered: [String: String] = [:]
        for (k, v) in entries {
            let cleanK = k.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanK.isEmpty, cleanK.count <= 128, v.utf8.count <= 8_192 else { continue }
            filtered[cleanK] = v
            if filtered.count >= 40 { break }
        }
        guard !filtered.isEmpty else { return }

        let root = Self.registrableRootDomain(host)
        var snapshotToSave: [String: [String: String]]?
        lock.lock()
        var bucket = byHost[host] ?? [:]
        for (k, v) in filtered { bucket[k] = v }
        if bucket.count > 48 {
            for k in Array(bucket.keys.prefix(bucket.count - 48)) {
                bucket.removeValue(forKey: k)
            }
        }
        byHost[host] = bucket
        if !root.isEmpty && root != host {
            var rootBucket = byHost[root] ?? [:]
            for (k, v) in filtered { rootBucket[k] = v }
            byHost[root] = rootBucket
        }
        snapshotToSave = byHost
        lock.unlock()

        if let snapshotToSave {
            UserDefaults.standard.set(snapshotToSave, forKey: defaultsKey)
        }
    }

    func value(forKey key: String, originURL rawOrigin: String) -> String? {
        let host = Self.normalizeHost(rawOrigin)
        guard !host.isEmpty, !key.isEmpty else { return nil }
        let noWWW = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        let root = Self.registrableRootDomain(host)
        lock.lock()
        defer { lock.unlock() }
        if let v = byHost[host]?[key] { return v }
        if let v = byHost[noWWW]?[key] { return v }
        if !root.isEmpty, let v = byHost[root]?[key] { return v }
        return nil
    }
}

/// Bridges cookies between in-app `WKWebView` (`WKHTTPCookieStore`) and `HTTPCookieStorage.shared` / `CloudHTTPAuthRegistry`
/// so solving Cloudflare Turnstile or signing into a web source immediately unlocks API & image fetches in Meine.
@MainActor
enum WebViewCookieBridge {
    nonisolated static let desktopSafariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.5 Safari/605.1.15"
    private nonisolated static let uaDefaultsKey = "meine.webview.uaByHost.v1"
    private nonisolated static let uaLock = NSLock()
    nonisolated(unsafe) private static var uaByHostCache: [String: String] = {
        (UserDefaults.standard.dictionary(forKey: "meine.webview.uaByHost.v1") as? [String: String]) ?? [:]
    }()

    /// Google Drive, MangaDex, and Vax Worker gateways manage their own cookies/User-Agent rules; freezing browser
    /// `Mozilla/5.0` UA into `CloudHTTPAuthRegistry` breaks `VaxPlayer` Workers, Google Drive, and MangaDex.
    nonisolated static func shouldSkipStaticRegistry(forHost host: String) -> Bool {
        let h = host.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
        if h.isEmpty { return true }
        if h.contains("vaxplugin") || h.contains("alokillgtv") { return true }
        let excluded = [
            "google.com", "googleusercontent.com", "googleapis.com", "gstatic.com",
            "mangadex.org", "mangadex.network", "workers.dev"
        ]
        return excluded.contains(where: { h == $0 || h.hasSuffix(".\($0)") })
    }

    nonisolated static func recordSyncedUserAgent(_ userAgent: String, forHosts hosts: [String]) {
        let cleanUA = userAgent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanUA.isEmpty else { return }
        var targets = Set<String>()
        for raw in hosts {
            let h = WebOriginStorageRegistry.normalizeHost(raw)
            guard !h.isEmpty, !shouldSkipStaticRegistry(forHost: h) else { continue }
            targets.insert(h)
            let root = WebOriginStorageRegistry.registrableRootDomain(h)
            if !root.isEmpty, !shouldSkipStaticRegistry(forHost: root) {
                targets.insert(root)
            }
        }
        guard !targets.isEmpty else { return }
        var snapshot: [String: String]?
        uaLock.lock()
        for t in targets {
            uaByHostCache[t] = cleanUA
        }
        snapshot = uaByHostCache
        uaLock.unlock()
        if let snapshot {
            UserDefaults.standard.set(snapshot, forKey: uaDefaultsKey)
        }
    }

    nonisolated static func syncedUserAgent(forHost rawHost: String?) -> String? {
        guard let rawHost else { return nil }
        let h = WebOriginStorageRegistry.normalizeHost(rawHost)
        guard !h.isEmpty, !shouldSkipStaticRegistry(forHost: h) else { return nil }
        let noWWW = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        let root = WebOriginStorageRegistry.registrableRootDomain(h)
        uaLock.lock()
        defer { uaLock.unlock() }
        if let exact = uaByHostCache[h] { return exact }
        if let stripped = uaByHostCache[noWWW] { return stripped }
        if !root.isEmpty, let parent = uaByHostCache[root] { return parent }
        return nil
    }

    static func syncFromWebView(
        websiteDataStore: WKWebsiteDataStore? = nil,
        for hosts: [String],
        activeUserAgent: String? = nil
    ) async {
        let store = websiteDataStore ?? .default()
        if let activeUserAgent, !activeUserAgent.isEmpty {
            recordSyncedUserAgent(activeUserAgent, forHosts: hosts)
        }
        let rawCookies = await store.httpCookieStore.allCookies()
        let now = Date()
        let cookies = rawCookies.filter { cookie in
            guard let expires = cookie.expiresDate else { return true }
            return expires > now
        }
        guard !cookies.isEmpty else { return }

        // Scope BOTH `HTTPCookieStorage.shared` and `CloudHTTPAuthRegistry` updates to the requested hosts (+ their registrable roots)
        // so unrelated domains never trigger redundant cookie writes or clobber CDN Referers.
        var targetHosts = Set<String>()
        for raw in hosts {
            let h = WebOriginStorageRegistry.normalizeHost(raw)
            guard !h.isEmpty, !shouldSkipStaticRegistry(forHost: h) else { continue }
            targetHosts.insert(h)
            let root = WebOriginStorageRegistry.registrableRootDomain(h)
            if !root.isEmpty, !shouldSkipStaticRegistry(forHost: root) {
                targetHosts.insert(root)
            }
        }

        let scopeToTargets = !hosts.isEmpty
        let shared = HTTPCookieStorage.shared
        for cookie in cookies {
            let domain = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
            guard !domain.isEmpty, !shouldSkipStaticRegistry(forHost: domain) else { continue }
            if scopeToTargets {
                let matchesTarget = targetHosts.contains { t in
                    t == domain || t.hasSuffix(".\(domain)") || domain.hasSuffix(".\(t)")
                }
                guard matchesTarget else { continue }
            }
            shared.setCookie(cookie)
        }

        for targetHost in targetHosts where !shouldSkipStaticRegistry(forHost: targetHost) {
            let matching = cookies.filter { cookie in
                let d = cookie.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                return !d.isEmpty && (targetHost == d || targetHost.hasSuffix(".\(d)") || d.hasSuffix(".\(targetHost)"))
            }
            let effectiveUA = activeUserAgent
                ?? syncedUserAgent(forHost: targetHost)
                ?? LiveMangaSourceEngine.browserUA
            var headersToRegister: [String: String] = [
                "User-Agent": effectiveUA
            ]
            if !matching.isEmpty {
                headersToRegister["Cookie"] = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            }
            if let probeURL = URL(string: "https://\(targetHost)/") {
                let existing = CloudHTTPAuthRegistry.shared.headers(for: probeURL)
                if let existingRef = existing["Referer"] ?? existing["referer"], !existingRef.isEmpty {
                    headersToRegister["Referer"] = existingRef
                } else {
                    headersToRegister["Referer"] = "https://\(targetHost)/"
                }
            } else {
                headersToRegister["Referer"] = "https://\(targetHost)/"
            }
            CloudHTTPAuthRegistry.shared.register(
                host: targetHost,
                headers: headersToRegister,
                allowHTTP: true
            )
        }
    }

    static func syncFromWebView(
        websiteDataStore: WKWebsiteDataStore? = nil,
        for host: String?,
        activeUserAgent: String? = nil
    ) async {
        await syncFromWebView(
            websiteDataStore: websiteDataStore,
            for: host.map { [$0] } ?? [],
            activeUserAgent: activeUserAgent
        )
    }

    /// Unified cache invalidation after solving Cloudflare Turnstile or signing into a source via `SourceWebViewSheet`.
    static func invalidateCachesAfterAuthSync(sourceID: String? = nil) {
        VaxJSRuntime.shared.clearHTTPAndContextCaches()
        VaxUpstreamEngine.clearDeadHosts()
        VBookJSRuntime.clearFastFetchCache()
        HentaiParkUpstreamEngine.clearTransientCaches()
        SharedDeadHostCache.shared.clearAll()
        Task {
            await EpisodeStreamPrewarmCache.shared.clearAll()
            if let sourceID, !sourceID.isEmpty {
                await BrowsePageCache.shared.clear(sourceID: sourceID)
                await SourceGenreCache.shared.clear(sourceID: sourceID)
            } else {
                await BrowsePageCache.shared.clearAll()
            }
            await WorkDetailCache.shared.clearAll()
            await VBookHomeTabCache.shared.clearAll()
            await MangaChapterPageCache.shared.clearAll()
        }
    }

    static func seedWebView(websiteDataStore: WKWebsiteDataStore? = nil, for url: URL) async {
        let store = websiteDataStore ?? .default()
        guard let existing = HTTPCookieStorage.shared.cookies(for: url), !existing.isEmpty else { return }
        for cookie in existing {
            await store.httpCookieStore.setCookie(cookie)
        }
    }

    private nonisolated static let clearanceCookieNames: Set<String> = [
        "cf_clearance", "__cf_bm", "cf_chl_2", "cf_chl_rc_ni"
    ]

    private nonisolated static func purgeSharedClearanceCookies(forNormalizedHost host: String) {
        for cookie in HTTPCookieStorage.shared.cookies ?? [] {
            let nameLow = cookie.name.lowercased()
            guard clearanceCookieNames.contains(nameLow) else { continue }
            let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !dom.isEmpty else { continue }
            if host == dom || host.hasSuffix("." + dom) || dom.hasSuffix("." + host) {
                HTTPCookieStorage.shared.deleteCookie(cookie)
            }
        }
    }

    private static func purgeWebKitClearanceCookies(forNormalizedHost host: String) async {
        let cookieStore = WKWebsiteDataStore.default().httpCookieStore
        let wkCookies = await cookieStore.allCookies()
        for cookie in wkCookies {
            let nameLow = cookie.name.lowercased()
            guard clearanceCookieNames.contains(nameLow) else { continue }
            let dom = cookie.domain.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            guard !dom.isEmpty else { continue }
            if host == dom || host.hasSuffix("." + dom) || dom.hasSuffix("." + host) {
                await cookieStore.deleteCookie(cookie)
            }
        }
    }

    /// Removes stale Cloudflare clearance cookies for `host` from `HTTPCookieStorage.shared`,
    /// `CloudHTTPAuthRegistry`, `ParkJSRuntimeHost`, and `WKWebsiteDataStore.default().httpCookieStore`
    /// before a fresh headless WebView CF retry.
    nonisolated static func purgeClearanceCookies(forHost rawHost: String?) {
        guard let host = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else { return }
        purgeSharedClearanceCookies(forNormalizedHost: host)
        CloudHTTPAuthRegistry.shared.clearCookieHeader(forHost: host)
        Task { @MainActor in
            ParkJSRuntimeHost.shared.purgeClearanceCookiesInMemory(forHost: host)
            await purgeWebKitClearanceCookies(forNormalizedHost: host)
        }
    }

    /// Async variant awaiting `HTTPCookieStorage.shared`, `CloudHTTPAuthRegistry`, `ParkJSRuntimeHost`,
    /// and `WKWebsiteDataStore.default().httpCookieStore` purges before launching a headless WebView challenge retry.
    static func purgeClearanceCookiesAsync(forHost rawHost: String?) async {
        guard let host = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else { return }
        purgeSharedClearanceCookies(forNormalizedHost: host)
        CloudHTTPAuthRegistry.shared.clearCookieHeader(forHost: host)
        ParkJSRuntimeHost.shared.purgeClearanceCookiesInMemory(forHost: host)
        await purgeWebKitClearanceCookies(forNormalizedHost: host)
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
            let effectiveUA = syncedUserAgent(forHost: domain) ?? LiveMangaSourceEngine.browserUA
            var hdrs: [String: String] = [
                "Cookie": headerValue,
                "User-Agent": effectiveUA
            ]
            if let probeURL = URL(string: "https://\(domain)/"),
               let existingRef = CloudHTTPAuthRegistry.shared.headers(for: probeURL)["Referer"],
               !existingRef.isEmpty {
                hdrs["Referer"] = existingRef
            } else {
                hdrs["Referer"] = "https://\(domain)/"
            }
            CloudHTTPAuthRegistry.shared.register(
                host: domain,
                headers: hdrs,
                allowHTTP: true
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
            let effectiveUA = syncedUserAgent(forHost: domain) ?? LiveMangaSourceEngine.browserUA
            var hdrs: [String: String] = [
                "Cookie": headerValue,
                "User-Agent": effectiveUA
            ]
            if let probeURL = URL(string: "https://\(domain)/"),
               let existingRef = CloudHTTPAuthRegistry.shared.headers(for: probeURL)["Referer"],
               !existingRef.isEmpty {
                hdrs["Referer"] = existingRef
            } else {
                hdrs["Referer"] = "https://\(domain)/"
            }
            CloudHTTPAuthRegistry.shared.register(
                host: domain,
                headers: hdrs,
                allowHTTP: true
            )
        }
    }

    /// Strips any stale MangaDex cookies from `HTTPCookieStorage.shared` and removes frozen static `Cookie` headers
    /// from `CloudHTTPAuthRegistry` for MangaDex, Google Drive, & Vax Workers — WITHOUT deleting live Google Drive session/confirm cookies!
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
            "drive.google.com", "drive.usercontent.google.com",
            "vaxplugin.alokillgtv.workers.dev", "tokenvip.alokillgtv04.workers.dev"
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

private final class FetcherOnceBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var pendingValue: T?
    private var finished = false

    func install(_ cont: CheckedContinuation<T, Never>) {
        let immediate: T? = lock.withLock {
            if finished {
                let val = pendingValue
                pendingValue = .none
                return val
            }
            continuation = cont
            return .none
        }
        if case .some(let val) = immediate {
            cont.resume(returning: val)
        }
    }

    func finish(_ value: T) {
        let cont: CheckedContinuation<T, Never>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            let c = continuation
            continuation = nil
            if c == nil {
                pendingValue = value
            }
            return c
        }
        cont?.resume(returning: value)
    }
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
        var leaseAcquiredAt: Date? = nil
        var lastUsedAt: Date = .distantPast
        private var navContinuation: CheckedContinuation<Bool, Never>?
        private var activeNavigation: WKNavigation?
        private var navGeneration: UInt64 = 0

        private var isExplicitlyStoppingNavigation = false

        init(index: Int, isCanvasSlot: Bool) {
            self.index = index
            self.isCanvasSlot = isCanvasSlot
            super.init()
        }

        private func resumeNavigationContinuation(returning value: Bool) {
            activeNavigation = nil
            isExplicitlyStoppingNavigation = false
            guard let cont = navContinuation else { return }
            navContinuation = nil
            cont.resume(returning: value)
        }

        func cancelPendingNavigation() {
            navGeneration &+= 1
            isExplicitlyStoppingNavigation = true
            webView?.stopLoading()
            resumeNavigationContinuation(returning: false)
        }

        func loadAndAwaitFinish(_ wv: WKWebView, request: URLRequest, timeoutSeconds: Double) async -> Bool {
            navGeneration &+= 1
            let gen = navGeneration
            resumeNavigationContinuation(returning: false)
            let timeoutNs = UInt64(max(0.6, timeoutSeconds) * 1_000_000_000)

            return await withTaskCancellationHandler {
                await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                    guard !Task.isCancelled, self.navGeneration == gen else {
                        cont.resume(returning: false)
                        return
                    }
                    self.isExplicitlyStoppingNavigation = false
                    self.navContinuation = cont
                    self.activeNavigation = wv.load(request)

                    Task { @MainActor [weak self, weak wv] in
                        try? await Task.sleep(nanoseconds: timeoutNs)
                        guard let self, self.navGeneration == gen, self.navContinuation != nil else { return }
                        self.isExplicitlyStoppingNavigation = true
                        wv?.stopLoading()
                        self.resumeNavigationContinuation(returning: false)
                    }
                }
            } onCancel: {
                Task { @MainActor [weak self, weak wv] in
                    guard let self, self.navGeneration == gen else { return }
                    self.isExplicitlyStoppingNavigation = true
                    wv?.stopLoading()
                    self.resumeNavigationContinuation(returning: false)
                }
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
            resumeNavigationContinuation(returning: true)
        }

        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
            guard activeNavigation == nil || navigation === activeNavigation else { return }
            if (error as NSError).code == NSURLErrorCancelled && !isExplicitlyStoppingNavigation { return }
            resumeNavigationContinuation(returning: false)
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            guard activeNavigation == nil || navigation === activeNavigation else { return }
            if (error as NSError).code == NSURLErrorCancelled && !isExplicitlyStoppingNavigation { return }
            resumeNavigationContinuation(returning: false)
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            resumeNavigationContinuation(returning: false)
        }
    }

    private struct SlotWaiter {
        let id: UUID
        let highPriority: Bool
        let wantCanvas: Bool
        let continuation: CheckedContinuation<WebViewSlot?, Never>
    }

    private static let maxSlotLeaseAge: TimeInterval = 35.0
    private let maxGeneralSlots = 3
    private var generalSlots: [WebViewSlot] = []
    private lazy var canvasSlot = WebViewSlot(index: 99, isCanvasSlot: true)
    private var waiters: [SlotWaiter] = []
    private var waiterTimeoutTasks: [UUID: Task<Void, Never>] = [:]
    private var inFlightHTMLByKey: [String: Task<HeadlessHTMLResult, Never>] = [:]
    private var inFlightJSONByKey: [String: Task<Data?, Never>] = [:]
    private var mediaAdBlockRuleList: WKContentRuleList?
    private var didCompileBlockRules = false
    private var scrapeBlockRuleList: WKContentRuleList?
    private var didCompileScrapeBlockRules = false
    private var browserAdBlockRuleList: WKContentRuleList?
    private var didCompileBrowserAdBlockRules = false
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
        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            guard didEnterBackground || tier >= .throttled else { return }
            Task { @MainActor [weak self] in
                self?.evictIdleWebViews(keepPrimaryGeneral: false)
            }
        }
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            Task { @MainActor [weak self] in
                self?.evictIdleWebViews(keepPrimaryGeneral: false)
            }
        }
    }

    func evictIdleWebViews(keepPrimaryGeneral: Bool = false) {
        for slot in generalSlots where !slot.isBusy {
            if keepPrimaryGeneral && slot.index == 0 { continue }
            slot.webView?.stopLoading()
            slot.webView?.loadHTMLString("", baseURL: nil)
            slot.webView?.navigationDelegate = nil
            slot.webView = nil
        }
        if !canvasSlot.isBusy && !keepPrimaryGeneral {
            canvasSlot.webView?.stopLoading()
            canvasSlot.webView?.loadHTMLString("", baseURL: nil)
            canvasSlot.webView?.navigationDelegate = nil
            canvasSlot.webView = nil
        }
    }

    private func reclaimStaleSlots(now: Date = Date()) {
        let allSlots = generalSlots + [canvasSlot]
        for slot in allSlots where slot.isBusy {
            let acquired = slot.leaseAcquiredAt ?? slot.lastUsedAt
            guard now.timeIntervalSince(acquired) > Self.maxSlotLeaseAge else { continue }
            slot.leaseSessionID = nil
            slot.leaseAcquiredAt = nil
            slot.cancelPendingNavigation()
            slot.webView?.stopLoading()
            slot.webView?.customUserAgent = LiveMangaSourceEngine.browserUA
            slot.webView?.loadHTMLString("", baseURL: nil)
            slot.isBusy = false
        }
    }

    private func cancelWaiter(id: UUID) {
        waiterTimeoutTasks.removeValue(forKey: id)?.cancel()
        if let idx = waiters.firstIndex(where: { $0.id == id }) {
            let waiter = waiters.remove(at: idx)
            waiter.continuation.resume(returning: nil)
        }
    }

    private func acquireSlot(wantCanvas: Bool = false, highPriority: Bool = false, timeout: Double = 6.0) async -> WebViewSlot? {
        if Task.isCancelled { return nil }
        let now = Date()
        reclaimStaleSlots(now: now)
        if wantCanvas {
            if !canvasSlot.isBusy {
                canvasSlot.isBusy = true
                canvasSlot.lastUsedAt = now
                canvasSlot.leaseAcquiredAt = now
                return canvasSlot
            }
        } else {
            if let free = generalSlots.first(where: { !$0.isBusy }) {
                free.isBusy = true
                free.lastUsedAt = now
                free.leaseAcquiredAt = now
                return free
            }
        }
        let waiterID = UUID()
        let queueTimeout = max(0.5, min(timeout, 6.0))
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                let checkNow = Date()
                reclaimStaleSlots(now: checkNow)
                if wantCanvas, !canvasSlot.isBusy {
                    canvasSlot.isBusy = true
                    canvasSlot.lastUsedAt = checkNow
                    canvasSlot.leaseAcquiredAt = checkNow
                    cont.resume(returning: canvasSlot)
                    return
                } else if !wantCanvas, let free = generalSlots.first(where: { !$0.isBusy }) {
                    free.isBusy = true
                    free.lastUsedAt = checkNow
                    free.leaseAcquiredAt = checkNow
                    cont.resume(returning: free)
                    return
                }
                let w = SlotWaiter(id: waiterID, highPriority: highPriority, wantCanvas: wantCanvas, continuation: cont)
                if highPriority, let firstLow = waiters.firstIndex(where: { !$0.highPriority }) {
                    waiters.insert(w, at: firstLow)
                } else {
                    waiters.append(w)
                }
                waiterTimeoutTasks[waiterID] = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(queueTimeout * 1_000_000_000))
                    self?.cancelWaiter(id: waiterID)
                }
            }
        } onCancel: {
            Task { @MainActor in
                self.cancelWaiter(id: waiterID)
            }
        }
    }

    private func releaseSlot(_ slot: WebViewSlot) {
        let now = Date()
        slot.leaseSessionID = nil
        slot.webView?.stopLoading()
        slot.webView?.customUserAgent = LiveMangaSourceEngine.browserUA
        slot.lastUsedAt = now
        if let idx = waiters.firstIndex(where: { $0.wantCanvas == slot.isCanvasSlot }) {
            let next = waiters.remove(at: idx)
            waiterTimeoutTasks.removeValue(forKey: next.id)?.cancel()
            slot.isBusy = true
            slot.leaseAcquiredAt = now
            next.continuation.resume(returning: slot)
        } else {
            // Immediately scrub loaded DOM so pirate/18+ ad timers, RAF loops, and background beacons stop executing!
            slot.webView?.loadHTMLString("", baseURL: nil)
            slot.leaseAcquiredAt = nil
            slot.isBusy = false
            let isCanvas = slot.isCanvasSlot
            let targetIdx = slot.index
            let idleSeconds: Double = {
                switch ThermalGovernor.currentTier {
                case .nominal: return (isCanvas || targetIdx > 0) ? 25.0 : 50.0
                case .moderate: return 15.0
                case .throttled, .critical: return 4.0
                }
            }()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(idleSeconds * 1_000_000_000))
                guard let self else { return }
                let targetSlot: WebViewSlot? = isCanvas
                    ? self.canvasSlot
                    : (targetIdx < self.generalSlots.count ? self.generalSlots[targetIdx] : nil)
                guard let s = targetSlot,
                      !s.isBusy,
                      Date().timeIntervalSince(s.lastUsedAt) >= max(2.0, idleSeconds - 1.0) else { return }
                s.webView?.stopLoading()
                s.webView?.navigationDelegate = nil
                s.webView = nil
            }
        }
    }

    private func callAsyncJSWithTimeout<T: Sendable>(
        _ wv: WKWebView,
        functionBody: String,
        arguments: [String: Any],
        timeoutSeconds: Double,
        as type: T.Type = T.self
    ) async -> T? {
        if Task.isCancelled { return nil }
        let clamped = max(0.4, timeoutSeconds)
        let box = FetcherOnceBox<T?>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<T?, Never>) in
                box.install(cont)
                let timer = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
                    box.finish(nil)
                }
                wv.callAsyncJavaScript(functionBody, arguments: arguments, in: nil, in: .page) { result in
                    timer.cancel()
                    if case .success(let val) = result {
                        box.finish(val as? T)
                    } else {
                        box.finish(nil)
                    }
                }
            }
        } onCancel: {
            box.finish(nil)
        }
    }

    private func awaitSharedTask<T: Sendable>(_ task: Task<T, Never>, onCancelValue: T) async -> T {
        if Task.isCancelled { return onCancelValue }
        let box = FetcherOnceBox<T>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<T, Never>) in
                box.install(cont)
                Task { @MainActor in
                    let value = await task.value
                    box.finish(value)
                }
            }
        } onCancel: {
            box.finish(onCancelValue)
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

    /// Aggressive subresource blocker for non-canvas HTML/JSON headless scrapes: blocks external images, stylesheets,
    /// fonts, media, and ad trackers (while keeping Cloudflare/CAPTCHA challenge domains untouched).
    private func ensureScrapeBlockRuleList() async -> WKContentRuleList? {
        if didCompileScrapeBlockRules { return scrapeBlockRuleList }
        didCompileScrapeBlockRules = true
        let rulesJSON = """
        [
          {"trigger":{"url-filter":"^https?://.*","resource-type":["image","style-sheet","font","media"],"unless-domain":["*cloudflare.com","*hcaptcha.com","*recaptcha.net","*gstatic.com"]},"action":{"type":"block"}},
          {"trigger":{"url-filter":"^https?://([^/]*\\\\.)?(googlesyndication|doubleclick|google-analytics|googletagmanager|facebook\\\\.net|connect\\\\.facebook|adsrvr|adnxs|popads|popcash|exoclick|juicyads|trafficjunky|mgid|taboola|outbrain|yandex\\\\.ru|mc\\\\.yandex|disqus\\\\.com|disquscdn\\\\.com|histats|onesignal|clarity\\\\.ms)/"},"action":{"type":"block"}}
        ]
        """
        scrapeBlockRuleList = await withCheckedContinuation { cont in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "meine.headless.scrape.fastblock.v1",
                encodedContentRuleList: rulesJSON
            ) { list, _ in
                cont.resume(returning: list)
            }
        }
        return scrapeBlockRuleList
    }

    /// Ad- and tracker-only content rule list for the interactive `SourceWebViewSheet` browser.
    /// Unlike `ensureScrapeBlockRuleList`, keeps images, stylesheets, fonts, and media intact for normal browsing and playback.
    func sharedBrowserAdBlockRuleList() async -> WKContentRuleList? {
        if didCompileBrowserAdBlockRules { return browserAdBlockRuleList }
        didCompileBrowserAdBlockRules = true
        let rulesJSON = """
        [
          {"trigger":{"url-filter":"^https?://([^/]*\\\\.)?(googlesyndication|doubleclick|google-analytics|googletagmanager|facebook\\\\.net|connect\\\\.facebook|adsrvr|adnxs|popads|popcash|exoclick|juicyads|trafficjunky|mgid|taboola|outbrain|yandex\\\\.ru|mc\\\\.yandex|disqus\\\\.com|disquscdn\\\\.com|histats|onesignal|clarity\\\\.ms)/"},"action":{"type":"block"}}
        ]
        """
        browserAdBlockRuleList = await withCheckedContinuation { cont in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "meine.browser.adblock.v1",
                encodedContentRuleList: rulesJSON
            ) { list, _ in
                cont.resume(returning: list)
            }
        }
        return browserAdBlockRuleList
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
        if attachBlockRules {
            let rules = slot.isCanvasSlot
                ? await ensureMediaAdBlockRuleList()
                : await ensureScrapeBlockRuleList()
            if let rules {
                cfg.userContentController.add(rules)
            }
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
                    var c = this.canvas;
                    if (c) {
                      c.__meineDrawCount = (c.__meineDrawCount || 0) + 1;
                      if (arguments.length === 9 && (Math.abs(Number(arguments[1]) - Number(arguments[5])) > 1 || Math.abs(Number(arguments[2]) - Number(arguments[6])) > 1)) {
                        c.__meineScrambled = true;
                        if (window.__meineCanvasUrls) window.__meineCanvasUrls.delete(c);
                      }
                    }
                    var img = arguments[0];
                    var src = img && (img.currentSrc || img.src || img.__v7Url);
                    if (typeof src === 'string' && /^https?:/.test(src)) {
                      var norm = normalizeURL(src);
                      pushURL(norm);
                      if (c && !c.__meineScrambled && !window.__meineCanvasUrls.has(c)) {
                        window.__meineCanvasUrls.set(c, norm);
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
            // Capture dynamic XHR / fetch / <video>.src / <source>.src URLs & expose Android vBook `window.Cache` for Engine.newBrowser()
            let netSniffJS = """
            (function(){
              if (!window.Cache) {
                window.Cache = {
                  _m: {},
                  putVariable: function(k, v) {
                    this._m[String(k)] = (v === undefined || v === null) ? '' : String(v);
                  },
                  getVariable: function(k) {
                    var sk = String(k);
                    return Object.prototype.hasOwnProperty.call(this._m, sk) ? this._m[sk] : '';
                  }
                };
              }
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
                    try {
                      var u = typeof input === 'string' ? input : (input && (typeof input.url === 'string' ? input.url : (typeof input.href === 'string' ? input.href : '')));
                      recordU(u);
                    } catch(e) {}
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
        let lowerHTML = html.prefix(16_000).lowercased().replacingOccurrences(of: "/challenge-platform/scripts/jsd/", with: "")
        if lowerTitle.contains("just a moment")
            || lowerTitle.contains("one moment, please")
            || lowerTitle.contains("attention required")
            || lowerTitle.contains("verify you are human")
            || lowerTitle.contains("checking your browser")
            || lowerTitle.contains("ddos-guard")
            || lowerTitle.contains("please wait")
            || lowerTitle.contains("xác minh truy cập")
            || lowerTitle.contains("xác thực truy cập")
            || lowerTitle.contains("đang kiểm tra")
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
            || lowerHTML.contains("xác thực truy cập")
            || lowerHTML.contains("wp-manga-images-protection")
            || lowerHTML.contains("wpmip-silent") {
            return true
        }
        return false
    }

    /// Coalesces identical concurrent offscreen HTML loads and executes across up to 3 isolated `WKWebView` slots.
    func fetchRenderedHTML(url: URL, referer: String? = nil, timeout: Double = 8.0) async -> HeadlessHTMLResult {
        let coalesceKey = "\(url.absoluteString)|\(referer ?? "")"
        let task: Task<HeadlessHTMLResult, Never>
        if let existing = inFlightHTMLByKey[coalesceKey] {
            task = existing
        } else {
            let created = Task<HeadlessHTMLResult, Never> { @MainActor [weak self] in
                guard let self else { return .failed("Đã huỷ yêu cầu tải trang.") }
                defer { self.inFlightHTMLByKey.removeValue(forKey: coalesceKey) }
                return await self.performFetchRenderedHTML(url: url, referer: referer, timeout: timeout)
            }
            inFlightHTMLByKey[coalesceKey] = created
            task = created
        }
        return await awaitSharedTask(task, onCancelValue: .failed("Đã huỷ yêu cầu tải trang."))
    }

    private func performFetchRenderedHTML(url: URL, referer: String?, timeout: Double) async -> HeadlessHTMLResult {
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false, timeout: timeout) else {
            return .failed("Đã huỷ yêu cầu tải trang.")
        }
        defer { releaseSlot(slot) }

        let overallDeadline = Date().addingTimeInterval(max(3.5, timeout))
        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        if let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: url.host), !syncedUA.isEmpty {
            wv.customUserAgent = syncedUA
        } else {
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
        }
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
            await WebViewCookieBridge.syncFromWebView(
                for: [host, url.host].compactMap { $0 },
                activeUserAgent: wv.customUserAgent ?? LiveMangaSourceEngine.browserUA
            )
        }
        if snap.hitChallenge {
            return .needsInteractiveChallenge(URL(string: snap.finalURL) ?? url)
        }
        if snap.html.isEmpty {
            return .failed("Trang web không trả về nội dung HTML.")
        }
        return .html(snap.html, URL(string: snap.finalURL) ?? url)
    }

    private func collectPageSnapshot(
        from wv: WKWebView,
        fallbackURL: URL,
        overallDeadline: Date,
        allowMinimalDocument: Bool = false
    ) async -> BrowserSnapshot {
        let pollStart = Date()
        var previousElemCount = -1
        var previousTextLen = -1
        var stablePolls = 0

        // Lightweight readiness check: avoids serializing multi-hundred-KB `outerHTML` over WebKit XPC on every poll tick!
        let readinessJS = """
        (function(){
          var body = document.body;
          var rawText = body && body.innerText ? body.innerText.trim() : '';
          var textLen = rawText.length;
          var linkCount = body ? body.querySelectorAll('a[href]').length : 0;
          var elemCount = document.getElementsByTagName('*').length;
          var hasMedia = !!document.querySelector('iframe, video');
          var hasChallengeEl = !!document.querySelector('#challenge-running, #challenge-form, #cf-please-wait, #turnstile-wrapper, #cf-wrapper, #challenge-stage');
          var hasCaptchaWidget = !!document.querySelector('.cf-turnstile, .g-recaptcha, .h-captcha, iframe[src*="challenges.cloudflare.com"]');
          var hasChallengeScript = false;
          var cScripts = document.querySelectorAll('script[src*="challenges.cloudflare.com"], script[src*="challenge-platform"], script[src*="ddos-guard"]');
          for (var ci = 0; ci < cScripts.length; ci++) {
            var src = String(cScripts[ci].getAttribute('src') || '').toLowerCase();
            if (src && !src.includes('/challenge-platform/scripts/jsd/')) {
              hasChallengeScript = true;
              break;
            }
          }
          var lowTitle = String(document.title || '').toLowerCase();
          var hasChallengeTitle = lowTitle.includes('just a moment') || lowTitle.includes('attention required') || lowTitle.includes('checking your browser') || lowTitle.includes('one more step');
          var isPopulated = textLen > 200 && linkCount >= 3 && elemCount >= 24;
          var hasChallengeDOM = hasChallengeEl || hasChallengeTitle || ((hasCaptchaWidget || hasChallengeScript) && !isPopulated);
          var hasInlineStream = false;
          if (!hasMedia && document.readyState === 'complete' && textLen <= 80) {
            try {
              var scripts = document.scripts;
              for (var i = 0; i < scripts.length && i < 24; i++) {
                var sc = scripts[i].textContent || '';
                if (sc.indexOf('.m3u8') !== -1 || sc.indexOf('streamfree') !== -1) { hasInlineStream = true; break; }
              }
            } catch(e) {}
          }
          return [
            document.readyState || '',
            document.title || '',
            textLen,
            linkCount,
            elemCount,
            hasMedia || hasInlineStream,
            hasChallengeDOM,
            rawText.slice(0, 4096)
          ];
        })();
        """

        while Date() < overallDeadline {
            if Task.isCancelled { break }
            if let arr = try? await wv.evaluateJavaScript(readinessJS) as? [Any], arr.count >= 8 {
                let readyState = (arr[0] as? String) ?? ""
                let title = (arr[1] as? String) ?? ""
                let textLen = (arr[2] as? NSNumber)?.intValue ?? 0
                let linkCount = (arr[3] as? NSNumber)?.intValue ?? 0
                let elemCount = (arr[4] as? NSNumber)?.intValue ?? 0
                let hasMediaOrStream = (arr[5] as? NSNumber)?.boolValue ?? false
                let hasChallengeDOM = (arr[6] as? NSNumber)?.boolValue ?? false
                let textSample = (arr[7] as? String) ?? ""

                let challenge = hasChallengeDOM || Self.looksLikeInteractiveChallenge(html: textSample, title: title)
                if !challenge && (readyState == "complete" || readyState == "interactive") {
                    if allowMinimalDocument && readyState == "complete" {
                        break
                    }
                    if textLen > 80 && linkCount >= 1 && elemCount >= 12 {
                        break
                    }
                    if readyState == "complete" && hasMediaOrStream {
                        break
                    }
                    if readyState == "complete" && elemCount >= 8 && abs(elemCount - previousElemCount) <= 2 && abs(textLen - previousTextLen) < 32 {
                        stablePolls += 1
                    } else {
                        stablePolls = 0
                    }
                    previousElemCount = elemCount
                    previousTextLen = textLen
                    if stablePolls >= 2 && Date().timeIntervalSince(pollStart) >= 0.85 {
                        break
                    }
                }
            }
            let remaining = overallDeadline.timeIntervalSinceNow
            if remaining <= 0.1 { break }
            try? await Task.sleep(nanoseconds: UInt64(min(0.28, remaining) * 1_000_000_000))
        }

        // Single final snapshot capture: serialize full `outerHTML` + discovered media URLs ONCE!
        let captureJS = """
        (function(){
          var medias = Array.isArray(window.__meineNetUrls) ? window.__meineNetUrls.slice(0, 120) : [];
          try {
            document.querySelectorAll('video[src], video source[src], audio[src], iframe[src]').forEach(function(el){
              var s = el.currentSrc || el.src || el.getAttribute('src');
              if (s && /^https?:/i.test(s) && medias.indexOf(s) === -1) medias.push(s);
            });
          } catch(e) {}
          return [
            document.title || '',
            document.documentElement ? document.documentElement.outerHTML : '',
            medias
          ];
        })();
        """

        var lastTitle = ""
        var lastHTML = ""
        var captured: [String] = []
        if !Task.isCancelled,
           let finalArr = try? await wv.evaluateJavaScript(captureJS) as? [Any],
           finalArr.count >= 3 {
            lastTitle = (finalArr[0] as? String) ?? ""
            lastHTML = (finalArr[1] as? String) ?? ""
            captured = (finalArr[2] as? [String]) ?? []
        }
        let finalURL = wv.url ?? fallbackURL
        let challenge = Self.looksLikeInteractiveChallenge(html: lastHTML, title: lastTitle)
        return BrowserSnapshot(
            html: lastHTML,
            finalURL: finalURL.absoluteString,
            capturedURLs: captured,
            jsResult: nil,
            hitChallenge: challenge
        )
    }

    // MARK: - Stateful Leased Browser Session for `Engine.newBrowser()` (`launch / loadHtml -> callJs -> getVariable -> waitUrl -> html -> close`)

    func openBrowserSession(sessionID: String, url: URL, userAgent: String?, referer: String?, timeout: Double) async -> BrowserSnapshot? {
        // When a plugin launches `about:blank` (e.g. Cứu Truyện `image_decode.js`), use a valid HTTPS base origin via `loadHTMLString`
        // so `window.localStorage` / `document.cookie` never throw opaque-origin `SecurityError` and exit in < 100ms!
        if url.absoluteString.lowercased().hasPrefix("about:") {
            let originCandidate = referer.flatMap(URL.init(string:)).flatMap { $0.host != nil ? $0 : nil }
                ?? URL(string: "https://cuutruyen.net/")!
            return await openBrowserHTMLSession(
                sessionID: sessionID,
                html: "<!doctype html><html><head></head><body></body></html>",
                baseURL: originCandidate,
                userAgent: userAgent,
                timeout: min(timeout, 1.5)
            )
        }

        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false, timeout: timeout) else { return nil }
        slot.leaseSessionID = sessionID
        let overallDeadline = Date().addingTimeInterval(max(2.5, timeout))
        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        if let ua = userAgent, !ua.isEmpty {
            wv.customUserAgent = ua
        } else if let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: url.host) {
            wv.customUserAgent = syncedUA
        } else {
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
        }
        await WebViewCookieBridge.seedWebView(for: url)
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }

        var req = URLRequest(url: url)
        let navBudget = max(1.5, min(overallDeadline.timeIntervalSinceNow - 0.8, min(timeout * 0.7, 5.5)))
        req.timeoutInterval = navBudget
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await slot.loadAndAwaitFinish(wv, request: req, timeoutSeconds: navBudget)
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }
        let snap = await collectPageSnapshot(from: wv, fallbackURL: url, overallDeadline: overallDeadline)
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }
        if let host = URL(string: snap.finalURL)?.host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 }, activeUserAgent: wv.customUserAgent)
        }
        return snap
    }

    func openBrowserHTMLSession(
        sessionID: String,
        html: String,
        baseURL: URL?,
        userAgent: String?,
        timeout: Double
    ) async -> BrowserSnapshot? {
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false, timeout: timeout) else { return nil }
        slot.leaseSessionID = sessionID
        let validBase: URL = {
            if let baseURL, let scheme = baseURL.scheme?.lowercased(), (scheme == "https" || scheme == "http"), baseURL.host != nil {
                return baseURL
            }
            return URL(string: "https://example.com/")!
        }()
        let overallDeadline = Date().addingTimeInterval(max(1.2, timeout))
        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        if let ua = userAgent, !ua.isEmpty {
            wv.customUserAgent = ua
        } else if let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: validBase.host) {
            wv.customUserAgent = syncedUA
        } else {
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
        }
        await WebViewCookieBridge.seedWebView(for: validBase)
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }

        _ = wv.loadHTMLString(html, baseURL: validBase)
        let navBudget = max(0.35, min(overallDeadline.timeIntervalSinceNow - 0.2, min(timeout * 0.65, 3.5)))
        await slot.awaitAnyPendingNavigation(timeoutSeconds: navBudget)
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }
        let snap = await collectPageSnapshot(
            from: wv,
            fallbackURL: validBase,
            overallDeadline: overallDeadline,
            allowMinimalDocument: true
        )
        if Task.isCancelled {
            wv.stopLoading()
            if slot.leaseSessionID == sessionID { releaseSlot(slot) }
            return nil
        }
        if let host = validBase.host, host != "example.com" {
            await WebViewCookieBridge.syncFromWebView(for: [host], activeUserAgent: wv.customUserAgent)
        }
        return snap
    }

    func evaluateBrowserSessionJS(sessionID: String, script: String, waitSeconds: Double) async -> BrowserSnapshot? {
        guard let slot = generalSlots.first(where: { $0.isBusy && $0.leaseSessionID == sessionID }),
              let wv = slot.webView else {
            return nil
        }
        let fallbackURL = wv.url ?? URL(string: "https://example.com/")!
        let trimmedScript = script.trimmingCharacters(in: .whitespacesAndNewlines)
        var jsOut: String? = nil
        if !trimmedScript.isEmpty {
            let wrappedJS = """
            (function(){
              var __src = \(Self.jsQuotedString(trimmedScript));
              try {
                var __r;
                try {
                  __r = (0, eval)(__src);
                } catch (__se) {
                  if (__se && __se.name === 'SyntaxError') {
                    __r = (new Function(__src))();
                  } else {
                    throw __se;
                  }
                }
                if (__r === undefined || __r === null) return '';
                if (typeof __r === 'string') return __r;
                return JSON.stringify(__r);
              } catch (e) {
                return '';
              }
            })();
            """
            let rawVal = try? await wv.evaluateJavaScript(wrappedJS)
            jsOut = (rawVal as? String) ?? (rawVal.map { "\($0)" })
        }
        await slot.awaitAnyPendingNavigation(timeoutSeconds: min(max(waitSeconds, 0.12), 5.0))
        var snap = await collectPageSnapshot(
            from: wv,
            fallbackURL: fallbackURL,
            overallDeadline: Date().addingTimeInterval(min(max(waitSeconds * 0.5, 0.45), 3.0)),
            allowMinimalDocument: true
        )
        snap.jsResult = jsOut
        if let host = fallbackURL.host, host != "example.com" {
            await WebViewCookieBridge.syncFromWebView(for: [host], activeUserAgent: wv.customUserAgent)
        }
        return snap
    }

    func getBrowserSessionVariable(sessionID: String, key: String) async -> String {
        guard let slot = generalSlots.first(where: { $0.isBusy && $0.leaseSessionID == sessionID }),
              let wv = slot.webView else {
            return ""
        }
        let js = "(window.Cache && typeof window.Cache.getVariable === 'function') ? String(window.Cache.getVariable(\(Self.jsQuotedString(key))) || '') : ''"
        return (try? await wv.evaluateJavaScript(js) as? String) ?? ""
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

    /// Coalesces identical concurrent JSON fetches through WebKit (`fetch(url, { credentials: 'include' })`) from their same-origin context.
    func fetchJSONViaWebView(url: URL, origin: URL, timeout: Double = 8.0) async -> Data? {
        let coalesceKey = "\(url.absoluteString)|\(origin.absoluteString)"
        let task: Task<Data?, Never>
        if let existing = inFlightJSONByKey[coalesceKey] {
            task = existing
        } else {
            let created = Task<Data?, Never> { @MainActor [weak self] in
                guard let self else { return nil }
                defer { self.inFlightJSONByKey.removeValue(forKey: coalesceKey) }
                return await self.performFetchJSONViaWebView(url: url, origin: origin, timeout: timeout)
            }
            inFlightJSONByKey[coalesceKey] = created
            task = created
        }
        return await awaitSharedTask(task, onCancelValue: nil)
    }

    private func performFetchJSONViaWebView(url: URL, origin: URL, timeout: Double) async -> Data? {
        let totalBudget = max(2.0, timeout)
        let overallDeadline = Date().addingTimeInterval(totalBudget)
        guard let slot = await acquireSlot(wantCanvas: false, highPriority: false, timeout: totalBudget) else { return nil }
        defer { releaseSlot(slot) }

        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        if let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: origin.host ?? url.host), !syncedUA.isEmpty {
            wv.customUserAgent = syncedUA
        } else {
            wv.customUserAgent = LiveMangaSourceEngine.browserUA
        }
        defer { wv.stopLoading() }
        await WebViewCookieBridge.seedWebView(for: origin)
        if Task.isCancelled { return nil }

        if wv.url?.host?.lowercased() != origin.host?.lowercased() {
            let originRemaining = overallDeadline.timeIntervalSinceNow - 1.0
            guard originRemaining > 0.6 else { return nil }
            let originLoadBudget = min(originRemaining, min(totalBudget * 0.55, 4.5))
            var originReq = URLRequest(url: origin)
            originReq.timeoutInterval = originLoadBudget
            _ = await slot.loadAndAwaitFinish(wv, request: originReq, timeoutSeconds: originLoadBudget)
            if Task.isCancelled { return nil }
            let pollBudget = min(2.5, max(0.0, overallDeadline.timeIntervalSinceNow - 1.0))
            if pollBudget > 0.15 {
                let deadline = Date().addingTimeInterval(pollBudget)
                let singlePollJS = "[document.title || '', document.documentElement ? document.documentElement.outerHTML.slice(0, 8000) : '']"
                while Date() < deadline {
                    if Task.isCancelled { return nil }
                    if let pair = try? await wv.evaluateJavaScript(singlePollJS) as? [Any], pair.count >= 2 {
                        let title = (pair[0] as? String) ?? ""
                        let html = (pair[1] as? String) ?? ""
                        if !Self.looksLikeInteractiveChallenge(html: html, title: title) && !html.isEmpty {
                            break
                        }
                    }
                    let remaining = deadline.timeIntervalSinceNow
                    if remaining <= 0.08 { break }
                    try? await Task.sleep(nanoseconds: UInt64(min(0.28, remaining) * 1_000_000_000))
                }
            }
            if let host = origin.host {
                await WebViewCookieBridge.syncFromWebView(for: host, activeUserAgent: wv.customUserAgent)
            }
        }

        let fetchBudget = min(min(totalBudget, 8.0), max(0.0, overallDeadline.timeIntervalSinceNow))
        guard fetchBudget >= 0.6, !Task.isCancelled else { return nil }
        let timeoutMs = Int(fetchBudget * 1000.0)
        let jsBody = """
        const controller = new AbortController();
        const timer = setTimeout(() => controller.abort(), timeoutMs);
        try {
          const resp = await fetch(targetURL, { credentials: 'include', headers: { 'Accept': 'application/json' }, signal: controller.signal });
          if (!resp.ok) return null;
          return await resp.text();
        } catch (e) {
          return null;
        } finally {
          clearTimeout(timer);
        }
        """
        guard let rawText = await callAsyncJSWithTimeout(
            wv,
            functionBody: jsBody,
            arguments: ["targetURL": url.absoluteString, "timeoutMs": timeoutMs],
            timeoutSeconds: min(min(totalBudget, 8.0), fetchBudget + 0.2),
            as: String.self
        ),
              !rawText.isEmpty,
              !Self.looksLikeInteractiveChallenge(html: rawText, title: ""),
              let data = rawText.data(using: .utf8) else {
            return nil
        }
        return data
    }

    /// Renders a chapter page in a persistent reusable offscreen `WKWebView` with `Image.src` + `CanvasRenderingContext2D.drawImage`
    func extractChapterImagesViaWebView(url: URL, referer: String? = nil, timeout: Double = 14.0) async -> [String] {
        let totalBudget = max(3.5, timeout)
        let overallDeadline = Date().addingTimeInterval(totalBudget)
        guard let slot = await acquireSlot(wantCanvas: true, highPriority: true, timeout: totalBudget) else { return [] }
        defer { releaseSlot(slot) }

        let wv = await ensureWebView(for: slot, attachBlockRules: true)
        defer {
            wv.stopLoading()
            _ = wv.loadHTMLString("", baseURL: nil)
        }
        await WebViewCookieBridge.seedWebView(for: url)
        if Task.isCancelled { return [] }

        let navBudget = max(1.5, min(overallDeadline.timeIntervalSinceNow - 1.5, min(totalBudget * 0.5, 6.5)))
        var req = URLRequest(url: url)
        req.timeoutInterval = navBudget
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        _ = await slot.loadAndAwaitFinish(wv, request: req, timeoutSeconds: navBudget)
        if Task.isCancelled { return [] }

        // If the site served a tiny inline JS cookie challenge (`document.cookie = ...; location.reload()`),
        // give WebKit a brief window to complete the reload before walking chapter image slots.
        let initialLen = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.innerHTML.length : 0")) as? Int ?? 0
        let challengeWindow = min(2.6, max(0.0, overallDeadline.timeIntervalSinceNow - 1.5))
        if initialLen > 0 && initialLen < 5_000 && challengeWindow > 0.3 {
            let deadline = Date().addingTimeInterval(challengeWindow)
            while Date() < deadline && !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 250_000_000)
                let curLen = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.innerHTML.length : 0")) as? Int ?? 0
                if curLen >= 6_000 { break }
            }
        }
        if Task.isCancelled { return [] }
        let remainingScrollSec = overallDeadline.timeIntervalSinceNow
        guard remainingScrollSec > 0.5 else { return [] }
        let maxScrollMs = Int(max(500.0, min(9500.0, remainingScrollSec * 1000.0)))

        // Walk reader slots in exact DOM order with adaptive quiescence (exits in <1.5s once all slots resolve, 9s hard cap)
        let scrollAndCollectJS = """
        return await new Promise((resolve) => {
          const sleep = (ms) => new Promise(r => setTimeout(r, ms));
          const isValidCanvasDataURI = (u) => {
            return typeof u === 'string' && u.length > 256 && /^data:image\\/(jpeg|jpg|png|webp);base64,/i.test(u);
          };
          const isGarbage = (u) => {
            if (!u || typeof u !== 'string') return true;
            if (isValidCanvasDataURI(u)) return false;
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
              if (el.naturalWidth < 180 && (el.naturalHeight === 0 || el.naturalHeight < 180)) return true;
              if (el.naturalWidth <= 96 && el.naturalHeight <= 96) return true;
            } else if (el.width > 0 && el.width < 120 && el.height > 0 && el.height < 120) {
              return true;
            }
            return false;
          };
          const exportCanvasIfReady = (c) => {
            if (!c || c.tagName !== 'CANVAS') return null;
            if (!(c.width >= 180 && c.height >= 180 && (c.__meineDrawCount || 0) > 0)) return null;
            try {
              const dataUri = c.toDataURL('image/jpeg', 0.92);
              if (isValidCanvasDataURI(dataUri)) return dataUri;
            } catch(e) {}
            return null;
          };
          const slotUrl = (el) => {
            if (!el || !el.isConnected || isExcludedNode(el)) return null;
            if (el.tagName === 'CANVAS' && el.__meineScrambled) {
              const unscrambled = exportCanvasIfReady(el);
              if (unscrambled) return unscrambled;
            }
            if (typeof el.__v7Url === 'string' && !isGarbage(el.__v7Url)) {
              return el.__v7Url.startsWith('//') ? ((location.protocol || 'https:') + el.__v7Url) : el.__v7Url.trim();
            }
            const bindings = window.__meineCanvasUrls;
            if (!el.__meineScrambled && bindings && bindings.has(el)) {
              const bound = bindings.get(el);
              if (!isGarbage(bound)) return bound;
            }
            if (el.tagName === 'CANVAS') {
              const fallbackCanvas = exportCanvasIfReady(el);
              if (fallbackCanvas) return fallbackCanvas;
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
            if (inner.tagName === 'CANVAS' && inner.__meineScrambled) {
              const innerUnscrambled = exportCanvasIfReady(inner);
              if (innerUnscrambled) return innerUnscrambled;
            }
            if (typeof inner.__v7Url === 'string' && !isGarbage(inner.__v7Url)) {
              return inner.__v7Url.startsWith('//') ? ((location.protocol || 'https:') + inner.__v7Url) : inner.__v7Url.trim();
            }
            if (!inner.__meineScrambled && bindings && bindings.has(inner)) {
              const b = bindings.get(inner);
              if (!isGarbage(b)) return b;
            }
            if (inner.tagName === 'CANVAS') {
              const innerFallback = exportCanvasIfReady(inner);
              if (innerFallback) return innerFallback;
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
            const budgetMs = (typeof maxScrollMs === 'number' && maxScrollMs > 0) ? maxScrollMs : 9500;
            const containerWaitMs = Math.min(3500, Math.floor(budgetMs * 0.4));
            let container = findContainer();
            while ((!container || container.querySelectorAll('img, canvas, .lazy[data-src]').length < 2) && Date.now() - startedAt < containerWaitMs) {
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
              const hasCanvasSlots = unresolved.some((idx) => slots[idx] && (slots[idx].tagName === 'CANVAS' || (slots[idx].querySelector && slots[idx].querySelector('canvas'))));
              const quiescenceLimit = hasCanvasSlots ? 3000 : 1200;
              if (unresolved.length > 0 && !(slots.length >= 2 && out.length >= slots.length)) {
                for (let k = 0; k < unresolved.length; k++) {
                  if (Date.now() - startedAt > budgetMs) break;
                  if (out.length >= 4 && Date.now() - lastGainAt > quiescenceLimit) break;
                  const i = unresolved[k];
                  const el = slots[i];
                  let found = slotUrl(el);
                  if (!found) {
                    const slotStart = Date.now();
                    const slotCap = (el && el.tagName === 'CANVAS') ? 1100 : 550;
                    while (el.isConnected && Date.now() - slotStart < slotCap && Date.now() - startedAt < budgetMs) {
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
        let collected = await callAsyncJSWithTimeout(
            wv,
            functionBody: scrollAndCollectJS,
            arguments: ["maxScrollMs": maxScrollMs],
            timeoutSeconds: max(0.8, remainingScrollSec),
            as: [String].self
        ) ?? []

        if let host = (wv.url ?? url).host {
            await WebViewCookieBridge.syncFromWebView(for: [host, url.host].compactMap { $0 }, activeUserAgent: wv.customUserAgent)
        }
        let effectiveRef = referer ?? url.absoluteString
        return collected.map { rawItem in
            if rawItem.lowercased().hasPrefix("data:image/") {
                return rawItem
            }
            return MangaImageURLUpgrader.upgrade(rawItem, referer: effectiveRef).primaryURL
        }
    }
}

struct SourceWebViewPayload: Identifiable, Hashable {
    let id = UUID()
    let url: URL
    let title: String
}

/// Tachimanga-inspired in-app `WKWebView` browser with matched/togglable `User-Agent`, Cloudflare cookie + `localStorage` sync,
/// OAuth popup support (`window.opener` preserved), ad/gambling redirect blocking, and live `.m3u8`/`.mp4` stream detection.
struct SourceWebViewSheet: View {
    let url: URL
    let title: String
    var chapters: [CatalogItem] = []
    var activeChapterID: String? = nil
    var sourceID: String? = nil
    var onSelectChapter: (@MainActor (CatalogItem) -> Void)? = nil
    var onPlayDetectedStream: (@MainActor (URL, [String: String]) -> Void)? = nil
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
              !finalHost.contains("facebook."),
              !finalHost.contains("discord."),
              !finalHost.contains("apple.com"),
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
                        Text("Đã đồng bộ phiên, cookie & bộ nhớ trang về Meine")
                            .font(.caption.weight(.semibold))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }

                if let errMsg = controller.loadErrorMessage, !errMsg.isEmpty {
                    HStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(errMsg)
                            .font(.caption.weight(.medium))
                            .lineLimit(2)
                            .foregroundStyle(.primary)
                        Spacer()
                        Button {
                            HapticTap.light()
                            controller.retry(fallbackURL: url)
                        } label: {
                            Text("Thử lại")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 5)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                }

                ZStack(alignment: .bottom) {
                    SourceWKWebViewRepresentable(initialURL: url, controller: controller)
                        .ignoresSafeArea(edges: .bottom)

                    if let popupWV = controller.popupWebView {
                        VStack(spacing: 0) {
                            HStack(spacing: 10) {
                                Image(systemName: "lock.shield")
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                Text(controller.popupTitle.isEmpty ? "Cửa sổ đăng nhập / xác thực" : controller.popupTitle)
                                    .font(.caption.weight(.semibold))
                                    .lineLimit(1)
                                Spacer()
                                Button {
                                    HapticTap.light()
                                    controller.closePopupWebView()
                                } label: {
                                    Label("Đóng", systemImage: "xmark.circle.fill")
                                        .font(.caption.weight(.semibold))
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Color.primary.opacity(0.08), in: Capsule())
                                }
                                .buttonStyle(.plain)
                            }
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.regularMaterial)

                            Divider().opacity(0.3)

                            SourcePopupWKWebViewRepresentable(webView: popupWV)
                                .id(ObjectIdentifier(popupWV))
                                .ignoresSafeArea(edges: .bottom)
                        }
                        .background(Color(uiColor: .systemBackground))
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    VStack(spacing: 8) {
                        if let detectedURL = controller.detectedStreamURL,
                           let playCallback = onPlayDetectedStream {
                            Button {
                                HapticTap.selection()
                                let hosts = activeHosts
                                let headers = controller.buildPromotedStreamHeaders(for: detectedURL)
                                didNotifyOnClose = true
                                controller.setAutoScroll(false)
                                Task { @MainActor in
                                    await controller.harvestLocalStorageAndSyncCookies(
                                        hosts: hosts,
                                        sourceID: sourceID,
                                        invalidateCaches: true
                                    )
                                    await persistRedirectedMirrorIfNeeded()
                                    onCookiesSynced?()
                                    playCallback(detectedURL, headers)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 8) {
                                    Image(systemName: "play.tv.fill")
                                        .font(.subheadline.weight(.bold))
                                    Text(HLSAdCleaner.isHLSURL(detectedURL) ? "Phát luồng HLS bằng Meine" : "Phát video gốc bằng Meine")
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.white)
                                .padding(.horizontal, 16)
                                .frame(minHeight: 42)
                                .background(Color(hex: "#177A94"), in: Capsule())
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.24), lineWidth: 0.75))
                                .shadow(color: .black.opacity(0.22), radius: 10, y: 4)
                            }
                            .buttonStyle(.plain)
                        }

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
                        }
                    }
                    .padding(.bottom, 12)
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
                        controller.closePopupWebView()
                        Task {
                            await controller.harvestLocalStorageAndSyncCookies(
                                hosts: hosts,
                                sourceID: sourceID,
                                invalidateCaches: true
                            )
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
                        HapticTap.selection()
                        controller.toggleDesktopMode(fallbackHosts: activeHosts)
                    } label: {
                        Image(systemName: controller.isDesktopMode ? "desktopcomputer" : "iphone")
                    }
                    .accessibilityLabel(controller.isDesktopMode ? "Đang dùng giao diện Máy tính" : "Đang dùng giao diện Điện thoại")

                    Button {
                        let hosts = activeHosts
                        Task {
                            await controller.harvestLocalStorageAndSyncCookies(
                                hosts: hosts,
                                sourceID: sourceID,
                                invalidateCaches: true
                            )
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
            controller.closePopupWebView()
            guard !didNotifyOnClose else { return }
            let hosts = activeHosts
            let sid = sourceID
            let callback = onCookiesSynced
            let ua = controller.activeUserAgent
            Task { @MainActor in
                await WebViewCookieBridge.syncFromWebView(for: hosts, activeUserAgent: ua)
                WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sid)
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

private final class WeakSourceWebMessageProxy: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) {
        self.target = target
    }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

private final class WeakSourceDisplayLinkProxy: NSObject {
    weak var target: SourceWebViewController?
    init(target: SourceWebViewController) {
        self.target = target
    }
    @objc func tick(_ link: CADisplayLink) {
        MainActor.assumeIsolated {
            if let target {
                target.handleAutoScrollTick(link)
            } else {
                link.invalidate()
            }
        }
    }
}

private final class AutoScrollDisplayLinkBox: @unchecked Sendable {
    var displayLink: CADisplayLink?
    var lifecycleObservers: [NSObjectProtocol] = []

    func invalidate() {
        displayLink?.invalidate()
        displayLink = nil
    }

    deinit {
        displayLink?.invalidate()
        displayLink = nil
        let nc = NotificationCenter.default
        for obs in lifecycleObservers {
            nc.removeObserver(obs)
        }
        lifecycleObservers.removeAll()
    }
}

private struct SourcePopupWKWebViewRepresentable: UIViewRepresentable {
    let webView: WKWebView
    func makeUIView(context: Context) -> WKWebView { webView }
    func updateUIView(_ uiView: WKWebView, context: Context) {}
}

@MainActor
final class SourceWebViewController: NSObject, ObservableObject, WKNavigationDelegate, WKUIDelegate, WKScriptMessageHandler {
    fileprivate static let streamHandlerName = "meineSourceStream"

    @Published var canGoBack = false
    @Published var canGoForward = false
    @Published var isLoading = false
    @Published var loadErrorMessage: String? = nil
    @Published var estimatedProgress: Double = 0
    @Published var pageTitle: String = ""
    @Published var currentURL: URL?
    @Published var isAutoScrolling = false
    @Published var autoScrollSpeed: Double = 56
    @Published var isDesktopMode = false
    @Published var detectedStreamURL: URL?
    @Published fileprivate var popupWebView: WKWebView?
    @Published fileprivate var popupTitle: String = ""

    private var detectedStreamScore: Int = 0
    private var detectedExtraHeaders: [String: String] = [:]
    weak var webView: WKWebView?
    private var observations: [NSKeyValueObservation] = []
    private var popupTitleObservation: NSKeyValueObservation?
    private let autoScrollBox = AutoScrollDisplayLinkBox()
    private var subpixelCarry: Double = 0

    override init() {
        super.init()
        let nc = NotificationCenter.default
        let bgObs = nc.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.autoScrollBox.displayLink?.isPaused = true
            }
        }
        let fgObs = nc.addObserver(
            forName: UIApplication.didBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.autoScrollBox.displayLink?.isPaused = !self.isAutoScrolling
            }
        }
        autoScrollBox.lifecycleObservers = [bgObs, fgObs]
    }

    deinit {
        autoScrollBox.invalidate()
    }

    var activeUserAgent: String {
        isDesktopMode ? WebViewCookieBridge.desktopSafariUA : LiveMangaSourceEngine.browserUA
    }

    func configureInitialUserAgent(for initialURL: URL) -> String {
        if let savedUA = WebViewCookieBridge.syncedUserAgent(forHost: initialURL.host),
           savedUA == WebViewCookieBridge.desktopSafariUA {
            isDesktopMode = true
        } else {
            isDesktopMode = false
        }
        return activeUserAgent
    }

    func toggleDesktopMode(fallbackHosts: [String]) {
        isDesktopMode.toggle()
        let ua = activeUserAgent
        webView?.customUserAgent = ua
        popupWebView?.customUserAgent = ua
        WebViewCookieBridge.recordSyncedUserAgent(ua, forHosts: fallbackHosts)
        webView?.reload()
    }

    func closePopupWebView() {
        popupTitleObservation = nil
        popupWebView?.stopLoading()
        popupWebView = nil
        popupTitle = ""
    }

    func attach(_ webView: WKWebView) {
        self.webView = webView
        webView.navigationDelegate = self
        webView.uiDelegate = self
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
                    if view.url != self.currentURL {
                        self.detectedStreamURL = nil
                        self.detectedStreamScore = 0
                        self.detectedExtraHeaders.removeAll()
                    }
                    self.currentURL = view.url
                }
            }
        ]
    }

    static func makeAuthorizedRequest(for url: URL) -> URLRequest {
        var req = URLRequest(url: url)
        for (k, v) in CloudHTTPAuthRegistry.shared.headers(for: url) where !v.isEmpty {
            let lk = k.lowercased()
            if lk == "user-agent" || lk == "cookie" { continue }
            req.setValue(v, forHTTPHeaderField: k)
        }
        return req
    }

    func load(_ url: URL) {
        loadErrorMessage = nil
        detectedStreamURL = nil
        detectedStreamScore = 0
        detectedExtraHeaders.removeAll()
        webView?.load(Self.makeAuthorizedRequest(for: url))
    }

    func buildPromotedStreamHeaders(for streamURL: URL) -> [String: String] {
        var hdrs: [String: String] = [:]
        for (k, v) in detectedExtraHeaders where !v.isEmpty {
            hdrs[k] = v
        }
        hdrs["User-Agent"] = activeUserAgent
        if let refURL = currentURL, let scheme = refURL.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
            let refOrigin = "\(scheme)://\(refURL.host ?? "")"
            if hdrs["Referer"] == nil && hdrs["referer"] == nil {
                hdrs["Referer"] = refURL.absoluteString
            }
            if hdrs["Origin"] == nil && hdrs["origin"] == nil, !(refURL.host ?? "").isEmpty {
                hdrs["Origin"] = refOrigin
            }
        }
        if let cookies = HTTPCookieStorage.shared.cookies(for: streamURL), !cookies.isEmpty {
            let cookieStr = cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
            if !cookieStr.isEmpty {
                hdrs["Cookie"] = cookieStr
            }
        }
        return hdrs
    }

    func harvestLocalStorageAndSyncCookies(
        hosts: [String],
        sourceID: String? = nil,
        invalidateCaches: Bool = false
    ) async {
        let harvestJS = """
        (function(){
          try {
            var ls = window.localStorage;
            if (!ls) return {};
            var len = ls.length;
            var out = {};
            var count = 0;
            var rx = /(token|auth|session|cookie|user|access|jwt|login|member|vip|cf_|clearance|verify|pass)/i;
            for (var i = 0; i < len && count < 40; i++) {
              var k = ls.key(i);
              if (!k) continue;
              if (len <= 24 || rx.test(k)) {
                var v = ls.getItem(k);
                if (typeof v === 'string' && v.length <= 8192) {
                  out[k] = v;
                  count++;
                }
              }
            }
            return out;
          } catch(e) {
            return {};
          }
        })();
        """
        for candidateWV in [popupWebView, webView].compactMap({ $0 }) {
            if let pageHost = candidateWV.url?.host,
               let dict = try? await candidateWV.evaluateJavaScript(harvestJS) as? [String: String],
               !dict.isEmpty {
                WebOriginStorageRegistry.shared.storeEntries(dict, forHost: pageHost)
            }
        }
        var allHosts = hosts
        if let ph = popupWebView?.url?.host {
            allHosts.append(ph)
        }
        await WebViewCookieBridge.syncFromWebView(for: allHosts, activeUserAgent: activeUserAgent)
        if invalidateCaches {
            WebViewCookieBridge.invalidateCachesAfterAuthSync(sourceID: sourceID)
        }
    }

    func setAutoScroll(_ enabled: Bool) {
        isAutoScrolling = enabled
        subpixelCarry = 0
        if enabled {
            if autoScrollBox.displayLink == nil {
                let proxy = WeakSourceDisplayLinkProxy(target: self)
                let link = CADisplayLink(target: proxy, selector: #selector(WeakSourceDisplayLinkProxy.tick(_:)))
                link.preferredFrameRateRange = CAFrameRateRange(minimum: 60, maximum: 120, preferred: 120)
                link.add(to: .main, forMode: .common)
                autoScrollBox.displayLink = link
            }
            autoScrollBox.displayLink?.isPaused = false
        } else {
            autoScrollBox.invalidate()
        }
    }

    func adjustAutoScrollSpeed(by delta: Double) {
        autoScrollSpeed = min(max(autoScrollSpeed + delta, 16), 200)
    }

    fileprivate func handleAutoScrollTick(_ link: CADisplayLink) {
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
    func reload() {
        loadErrorMessage = nil
        webView?.reload()
    }
    func retry(fallbackURL: URL) {
        loadErrorMessage = nil
        if let existing = webView?.url,
           let scheme = existing.scheme?.lowercased(),
           (scheme == "http" || scheme == "https") {
            webView?.reload()
        } else {
            load(fallbackURL)
        }
    }
    func stopLoading() { webView?.stopLoading() }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == Self.streamHandlerName,
              let body = message.body as? [String: Any],
              let rawURL = body["url"] as? String,
              let candURL = URL(string: rawURL),
              let scheme = candURL.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              !CinemaWebPlayerView.isBlockedAdOrRedirectURL(candURL),
              !LiveMangaSourceEngine.isBlockedSentinelStreamURL(rawURL) else {
            return
        }
        let score = (body["score"] as? Int) ?? 50
        if score >= detectedStreamScore {
            detectedStreamScore = score
            detectedStreamURL = candURL
            if let hdrs = body["headers"] as? [String: String] {
                for (k, v) in hdrs where !v.isEmpty {
                    detectedExtraHeaders[k] = v
                }
            }
        }
    }

    func webView(
        _ webView: WKWebView,
        decidePolicyFor navigationAction: WKNavigationAction
    ) async -> WKNavigationActionPolicy {
        guard let targetURL = navigationAction.request.url else {
            return .cancel
        }
        let scheme = targetURL.scheme?.lowercased() ?? ""
        if scheme == "about" || scheme == "blob" || scheme == "data" {
            return .allow
        }
        guard scheme == "http" || scheme == "https" else {
            return .cancel
        }
        if CinemaWebPlayerView.isBlockedAdOrRedirectURL(targetURL) {
            return .cancel
        }
        return .allow
    }

    private static func isIgnorableNavigationError(_ error: Error) -> Bool {
        let nsErr = error as NSError
        if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled {
            return true
        }
        // WebKitErrorFrameLoadInterruptedByPolicyChange (102)
        if nsErr.domain == "WebKitErrorDomain" && nsErr.code == 102 {
            return true
        }
        return false
    }

    func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) {
        if webView === self.webView {
            self.loadErrorMessage = nil
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, !Self.isIgnorableNavigationError(error) else { return }
        self.isLoading = false
        self.loadErrorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, !Self.isIgnorableNavigationError(error) else { return }
        self.isLoading = false
        self.loadErrorMessage = error.localizedDescription
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let host = webView.url?.host
        if webView === self.webView {
            self.loadErrorMessage = nil
            self.currentURL = webView.url
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            await self.harvestLocalStorageAndSyncCookies(
                hosts: [host].compactMap { $0 },
                invalidateCaches: false
            )
        }
    }

    // MARK: - WKUIDelegate (OAuth/SSO Popups Preserving `window.opener` + Native JS Dialogs)

    private static func isLikelyAuthOrDialogPopup(targetURL: URL?, openerURL: URL?, windowFeatures: WKWindowFeatures) -> Bool {
        guard let targetURL else {
            // `window.open('', 'oauth', 'width=500,height=600')` starts at nil / about:blank before JS assigns location
            return windowFeatures.width != nil || windowFeatures.height != nil
        }
        let scheme = targetURL.scheme?.lowercased() ?? ""
        if scheme == "about" { return true }
        guard scheme == "http" || scheme == "https" else { return false }
        let host = (targetURL.host ?? "").lowercased()
        let path = targetURL.path.lowercased()
        if host.contains("accounts.google.")
            || host.contains("appleid.apple.com")
            || host.contains("discord.com")
            || host.contains("facebook.com")
            || host.contains("github.com")
            || host.contains("cloudflare.com")
            || host.contains("auth0.com")
            || host.contains("clerk.") {
            return true
        }
        if path.contains("/oauth")
            || path.contains("/auth")
            || path.contains("/login")
            || path.contains("/signin")
            || path.contains("/sso")
            || path.contains("/verify")
            || path.contains("/challenge") {
            return true
        }
        if let openerHost = openerURL?.host?.lowercased(), !openerHost.isEmpty {
            let sameRoot = WebOriginStorageRegistry.registrableRootDomain(host) == WebOriginStorageRegistry.registrableRootDomain(openerHost)
            if sameRoot && (windowFeatures.width != nil || windowFeatures.height != nil) {
                return true
            }
        }
        return false
    }

    func webView(
        _ webView: WKWebView,
        createWebViewWith configuration: WKWebViewConfiguration,
        for navigationAction: WKNavigationAction,
        windowFeatures: WKWindowFeatures
    ) -> WKWebView? {
        let targetURL = navigationAction.request.url
        if let targetURL, CinemaWebPlayerView.isBlockedAdOrRedirectURL(targetURL) {
            return nil
        }
        // 1) OAuth / SSO / Auth dialog popup: mount child WKWebView with WebKit's exact `configuration` so `window.opener.postMessage` works!
        if Self.isLikelyAuthOrDialogPopup(targetURL: targetURL, openerURL: webView.url, windowFeatures: windowFeatures) {
            closePopupWebView()
            configuration.allowsInlineMediaPlayback = true
            let child = WKWebView(frame: .zero, configuration: configuration)
            child.customUserAgent = activeUserAgent
            child.navigationDelegate = self
            child.uiDelegate = self
            popupTitle = targetURL?.host ?? "Xác thực"
            popupTitleObservation = child.observe(\.title, options: [.new]) { [weak self] view, _ in
                Task { @MainActor [weak self, weak view] in
                    guard let self, let view else { return }
                    let t = (view.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !t.isEmpty { self.popupTitle = t }
                }
            }
            popupWebView = child
            return child
        }
        // 2) Same-root user-tapped `<a target="_blank">` link: navigate in main WebView
        if let targetURL,
           let scheme = targetURL.scheme?.lowercased(),
           (scheme == "http" || scheme == "https"),
           let openerHost = webView.url?.host {
            let sameRoot = WebOriginStorageRegistry.registrableRootDomain(targetURL.host ?? "")
                == WebOriginStorageRegistry.registrableRootDomain(openerHost)
            if sameRoot || navigationAction.navigationType == .linkActivated {
                if sameRoot {
                    webView.load(navigationAction.request)
                }
            }
        }
        // 3) Cross-origin non-auth popunders (click-hijack ads): silently block!
        return nil
    }

    func webViewDidClose(_ webView: WKWebView) {
        if webView === popupWebView {
            let host = webView.url?.host
            closePopupWebView()
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.harvestLocalStorageAndSyncCookies(
                    hosts: [host, self.currentURL?.host].compactMap { $0 },
                    invalidateCaches: true
                )
            }
        }
    }

    private func topPresentingViewController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let activeScene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        guard var top = activeScene?.windows.first(where: \.isKeyWindow)?.rootViewController
                ?? activeScene?.windows.first?.rootViewController else {
            return nil
        }
        while let presented = top.presentedViewController {
            top = presented
        }
        return top
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptAlertPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping () -> Void
    ) {
        guard let presenter = topPresentingViewController() else {
            completionHandler()
            return
        }
        let alert = UIAlertController(title: webView.url?.host ?? "Thông báo", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "OK", style: .default) { _ in completionHandler() })
        presenter.present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptConfirmPanelWithMessage message: String,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (Bool) -> Void
    ) {
        guard let presenter = topPresentingViewController() else {
            completionHandler(true)
            return
        }
        let alert = UIAlertController(title: webView.url?.host ?? "Xác nhận", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "Đồng ý", style: .default) { _ in completionHandler(true) })
        presenter.present(alert, animated: true)
    }

    func webView(
        _ webView: WKWebView,
        runJavaScriptTextInputPanelWithPrompt prompt: String,
        defaultText: String?,
        initiatedByFrame frame: WKFrameInfo,
        completionHandler: @escaping (String?) -> Void
    ) {
        guard let presenter = topPresentingViewController() else {
            completionHandler(defaultText)
            return
        }
        let alert = UIAlertController(title: webView.url?.host ?? "Nhập thông tin", message: prompt, preferredStyle: .alert)
        alert.addTextField { tf in tf.text = defaultText }
        alert.addAction(UIAlertAction(title: "Huỷ", style: .cancel) { _ in completionHandler(nil) })
        alert.addAction(UIAlertAction(title: "OK", style: .default) { [weak alert] _ in
            completionHandler(alert?.textFields?.first?.text)
        })
        presenter.present(alert, animated: true)
    }

    fileprivate static let streamSnifferUserScript: String = """
    (function(){
      if (window.__meineSrcStreamHooked) return;
      window.__meineSrcStreamHooked = true;
      var bestScore = 0;
      var adRx = /(\\/ads?\\/|preroll|midroll|vast|imasdk|doubleclick|googlesyndication|adsterra|exoclick|popads|blankvd\\.mp4)/i;
      var childVariantRx = /(chunklist|360p|480p|720p|1080p|audio[_-]|sub[_-]|segment)/i;
      function maskFn(patched, orig) {
        try {
          Object.defineProperty(patched, 'toString', {
            value: function() { return Function.prototype.toString.call(orig); },
            configurable: true
          });
        } catch(e) {}
        return patched;
      }
      function scoreMedia(u) {
        if (!u || typeof u !== 'string') return 0;
        if (!/^https?:\\/\\//i.test(u)) return 0;
        if (adRx.test(u)) return 0;
        var low = u.toLowerCase();
        if (/master[^\\/]*\\.m3u8/i.test(low)) return 100;
        if (/\\.m3u8(\\?|#|$)/i.test(low)) return childVariantRx.test(low) ? 72 : 88;
        if (/\\.(mp4|m4v)(\\?|#|$)/i.test(low)) return 65;
        return 0;
      }
      function report(rawU, hdrs) {
        try {
          if (!rawU) return;
          var abs = new URL(String(rawU), document.baseURI || location.href).href;
          var sc = scoreMedia(abs);
          if (sc <= 0 || sc < bestScore) return;
          bestScore = sc;
          if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\(streamHandlerName)) {
            window.webkit.messageHandlers.\(streamHandlerName).postMessage({ url: abs, score: sc, headers: hdrs || {} });
          }
        } catch(e) {}
      }
      try {
        if (typeof window.fetch === 'function') {
          var origFetch = window.fetch;
          window.fetch = maskFn(function(input, init) {
            try {
              var u = typeof input === 'string' ? input : (input && (typeof input.url === 'string' ? input.url : (typeof input.href === 'string' ? input.href : '')));
              var h = {};
              if (init && init.headers && typeof init.headers === 'object') {
                if (typeof init.headers.forEach === 'function') {
                  init.headers.forEach(function(v, k) { if (/^(authorization|x-)/i.test(k)) h[k] = String(v); });
                } else {
                  for (var k in init.headers) if (/^(authorization|x-)/i.test(k)) h[k] = String(init.headers[k]);
                }
              }
              report(u, h);
            } catch(e) {}
            return origFetch.apply(this, arguments);
          }, origFetch);
        }
      } catch(e) {}
      try {
        var origOpen = XMLHttpRequest.prototype.open;
        var origSetHdr = XMLHttpRequest.prototype.setRequestHeader;
        var origSend = XMLHttpRequest.prototype.send;
        XMLHttpRequest.prototype.open = maskFn(function(m, u) {
          this.__meineU = u;
          this.__meineH = {};
          return origOpen.apply(this, arguments);
        }, origOpen);
        XMLHttpRequest.prototype.setRequestHeader = maskFn(function(k, v) {
          try { if (this.__meineH && /^(authorization|x-)/i.test(k)) this.__meineH[String(k)] = String(v); } catch(e) {}
          return origSetHdr.apply(this, arguments);
        }, origSetHdr);
        XMLHttpRequest.prototype.send = maskFn(function() {
          try { if (this.__meineU) report(this.__meineU, this.__meineH); } catch(e) {}
          return origSend.apply(this, arguments);
        }, origSend);
      } catch(e) {}
      document.addEventListener('loadedmetadata', function(ev) {
        var t = ev && ev.target;
        if (t && (t.tagName === 'VIDEO' || t.tagName === 'AUDIO')) {
          report(t.currentSrc || t.src, {});
        }
      }, true);
    })();
    """
}

private struct SourceWKWebViewRepresentable: UIViewRepresentable {
    let initialURL: URL
    let controller: SourceWebViewController

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.preferences.javaScriptCanOpenWindowsAutomatically = false
        let ucc = WKUserContentController()
        ucc.add(WeakSourceWebMessageProxy(target: controller), name: SourceWebViewController.streamHandlerName)
        ucc.addUserScript(WKUserScript(
            source: SourceWebViewController.streamSnifferUserScript,
            injectionTime: .atDocumentStart,
            forMainFrameOnly: false
        ))
        cfg.userContentController = ucc
        let webView = WKWebView(frame: .zero, configuration: cfg)
        webView.customUserAgent = controller.configureInitialUserAgent(for: initialURL)
        webView.allowsBackForwardNavigationGestures = true
        controller.attach(webView)
        Task { @MainActor in
            if let adRules = await HeadlessWebViewFetcher.shared.sharedBrowserAdBlockRuleList() {
                webView.configuration.userContentController.add(adRules)
            }
            await WebViewCookieBridge.seedWebView(for: initialURL)
            webView.load(SourceWebViewController.makeAuthorizedRequest(for: initialURL))
        }
        return webView
    }

    func updateUIView(_ uiView: WKWebView, context: Context) {}

    static func dismantleUIView(_ uiView: WKWebView, coordinator: Coordinator) {
        uiView.stopLoading()
        uiView.navigationDelegate = nil
        uiView.uiDelegate = nil
        uiView.configuration.userContentController.removeScriptMessageHandler(forName: SourceWebViewController.streamHandlerName)
    }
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

    private var previewURL: URL? {
        if let url = GoogleDriveAuthSession.previewURL(fileID: fileID, resourceKey: resourceKey) {
            return url
        }
        let encodedID = fileID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        guard !encodedID.isEmpty,
              let fallback = URL(string: "https://drive.google.com/file/d/\(encodedID)/preview") else {
            return nil
        }
        return fallback
    }

    private var externalViewURL: URL? {
        let encodedID = fileID.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        guard !encodedID.isEmpty else { return previewURL }
        var comps = URLComponents(string: "https://drive.google.com/file/d/\(encodedID)/view")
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

                if let url = previewURL {
                    GoogleDriveWKWebViewRepresentable(
                        initialURL: url,
                        controller: controller,
                        enableInlinePlayback: true
                    )
                    .background(Color.black)
                    .ignoresSafeArea(edges: .bottom)
                } else {
                    ContentUnavailableView(
                        "Liên kết Google Drive không hợp lệ",
                        systemImage: "exclamationmark.triangle",
                        description: Text("Mã tệp không hợp lệ để mở trình phát xem trước.")
                    )
                }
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

                    if let extURL = externalViewURL {
                        Button {
                            openURL(extURL)
                        } label: {
                            Image(systemName: "safari")
                        }
                        .accessibilityLabel("Mở bằng Safari / Drive")
                    }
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

