import Foundation
import Network
import CryptoKit

// MARK: - Tuned High-Throughput Network Pools & Cloud Drive Auth Registry

/// Prevents sensitive credentials (`Authorization`, `Cookie`, API keys) from leaking across origins
/// or over HTTPS -> HTTP downgrades during HTTP 30x redirects.
final class SafeRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = SafeRedirectDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let oldURL = task.currentRequest?.url ?? task.originalRequest?.url,
              let newURL = request.url else {
            completionHandler(request)
            return
        }
        let oldScheme = oldURL.scheme?.lowercased() ?? ""
        let newScheme = newURL.scheme?.lowercased() ?? ""
        guard newScheme == "https" || newScheme == "http" else {
            completionHandler(nil)
            return
        }
        let oldHost = oldURL.host?.lowercased() ?? ""
        let newHost = newURL.host?.lowercased() ?? ""
        let sameOrigin = oldScheme == newScheme
            && oldHost == newHost
            && Self.effectivePort(of: oldURL) == Self.effectivePort(of: newURL)
        let isDowngrade = (oldScheme == "https" && newScheme == "http")
        let isPreAuthDownload = Self.isPreAuthenticatedCloudDownloadURL(newURL)
        if sameOrigin && !isDowngrade && !isPreAuthDownload {
            completionHandler(request)
            return
        }
        var sanitized = request
        if sanitized.value(forHTTPHeaderField: "Range") == nil,
           let origRange = task.originalRequest?.value(forHTTPHeaderField: "Range") {
            sanitized.setValue(origRange, forHTTPHeaderField: "Range")
        }
        if sanitized.value(forHTTPHeaderField: "Accept-Encoding") == nil,
           let origAE = task.originalRequest?.value(forHTTPHeaderField: "Accept-Encoding") {
            sanitized.setValue(origAE, forHTTPHeaderField: "Accept-Encoding")
        }
        if sanitized.value(forHTTPHeaderField: "User-Agent") == nil,
           let origUA = task.originalRequest?.value(forHTTPHeaderField: "User-Agent") {
            sanitized.setValue(origUA, forHTTPHeaderField: "User-Agent")
        }
        if !isDowngrade {
            if sanitized.value(forHTTPHeaderField: "Referer") == nil,
               let origRef = task.originalRequest?.value(forHTTPHeaderField: "Referer") {
                sanitized.setValue(origRef, forHTTPHeaderField: "Referer")
            }
            if sanitized.value(forHTTPHeaderField: "Origin") == nil,
               let origOrigin = task.originalRequest?.value(forHTTPHeaderField: "Origin") {
                sanitized.setValue(origOrigin, forHTTPHeaderField: "Origin")
            }
        }
        if let newURL = sanitized.url, CloudMediaTypeSniffer.isGoogleHTTPSHost(newURL) {
            sanitized.assumesHTTP3Capable = true
        }
        sanitized.setValue(nil, forHTTPHeaderField: "Authorization")
        sanitized.setValue(nil, forHTTPHeaderField: "x-goog-api-key")
        sanitized.setValue(nil, forHTTPHeaderField: "x-api-key")
        let keepCookie = !isDowngrade && (sameOrigin || Self.isTrustedSameProviderCDNRedirect(from: oldHost, to: newHost))
        if !keepCookie {
            sanitized.setValue(nil, forHTTPHeaderField: "Cookie")
        }
        completionHandler(sanitized)
    }

    /// Detects pre-authenticated cloud download URLs (OneDrive `download.aspx?tempauth=`, S3/GCS/Azure SAS, Live CDN)
    /// that reject any `Authorization: Bearer/Badger` header with HTTP 400/401 even on same-origin redirects.
    static func isPreAuthenticatedCloudDownloadURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let query = (url.query ?? "").lowercased()
        if path.contains("download.aspx") || query.contains("tempauth=") { return true }
        if query.contains("x-amz-signature=") || query.contains("x-goog-signature=") { return true }
        if query.contains("sig=") && query.contains("sv=") { return true }
        if host.hasSuffix(".files.1drv.com") || host.hasSuffix(".storage.live.com") { return true }
        return false
    }

    static func isTrustedSameProviderCDNRedirect(from oldHost: String, to newHost: String) -> Bool {
        if (oldHost == "www.dropbox.com" || oldHost == "dropbox.com" || oldHost.hasSuffix(".dropbox.com"))
            && (newHost.hasSuffix(".dropboxusercontent.com") || newHost.hasSuffix(".dropbox.com")) {
            return true
        }
        if (oldHost == "drive.google.com" || oldHost == "www.googleapis.com" || oldHost.hasSuffix(".google.com") || oldHost.hasSuffix(".googleusercontent.com"))
            && (newHost.hasSuffix(".googleusercontent.com") || newHost == "drive.google.com" || newHost == "drive.usercontent.google.com" || newHost.hasSuffix(".usercontent.google.com")) {
            return true
        }
        if oldHost.hasSuffix(".sharepoint.com") && newHost.hasSuffix(".sharepoint.com") {
            return true
        }
        if (oldHost == "gofile.io" || oldHost.hasSuffix(".gofile.io"))
            && (newHost == "gofile.io" || newHost.hasSuffix(".gofile.io")) {
            return true
        }
        return false
    }

    private static func effectivePort(of url: URL) -> Int {
        if let port = url.port { return port }
        return url.scheme?.lowercased() == "https" ? 443 : 80
    }
}

enum MeineNetwork {
    /// Dedicated API / Cloud Drive / Source session with shared cookie jar (synced with in-app WebView for Cloudflare clearance).
    static let apiSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 16 * 1024 * 1024, diskCapacity: 64 * 1024 * 1024)
        cfg.requestCachePolicy = .useProtocolCachePolicy
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 60
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    /// Isolated cover image session (`urlCache = nil` because `ThumbnailDiskCache` handles disk caching without double SQLite writes).
    static let imageSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 30
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    /// Dedicated Manga page download pool (`urlCache = nil`, backed by actor-free `MangaPageDiskCache`, synced cookies for WebView bypass).
    static let mangaPageSession: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 15
        cfg.timeoutIntervalForResource = 45
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    /// Zero-disk, zero-cookie ephemeral session for AI APIs, OAuth tokens, Alist login, and Linked Cloud Storage uploads.
    static let ephemeralSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.httpCookieStorage = nil
        cfg.httpShouldSetCookies = false
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpMaximumConnectionsPerHost = 8
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 120
        cfg.waitsForConnectivity = false
        return URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()
}

/// Process-isolated, Keychain-persisted Google Drive cookie session shared exclusively across signed-in
/// Drive streaming, downloads, audio cache, and the dedicated in-app Google Drive `WKWebsiteDataStore`.
/// Never touches `HTTPCookieStorage.shared` and never gets wiped by `resetPublicDriveCookies()`.
final class GoogleDriveAuthSession: @unchecked Sendable {
    static let shared = GoogleDriveAuthSession()

    /// Dedicated iOS 17+ `WKWebsiteDataStore(forIdentifier:)` UUID shared ONLY between
    /// `GoogleDriveSignInSheet` and `GoogleDrivePreviewPlayerSheet`.
    static let webDataStoreUUID = UUID(uuidString: "5E8A1C7F-9A4B-4D2C-8F1E-6A3B2D4C5E6F")!

    private static let keychainAccount = "gdrive.auth.cookies.v1"

    private struct PersistedCookieDTO: Codable, Sendable {
        let name: String
        let value: String
        let domain: String
        let path: String
        let expiresAt: Double?
        let isSecure: Bool
        let isHTTPOnly: Bool
        let sameSitePolicy: String?
    }

    /// ONE process-private in-memory `HTTPCookieStorage` extracted from `URLSessionConfiguration.ephemeral`.
    let cookieStorage: HTTPCookieStorage = {
        let cfg = URLSessionConfiguration.ephemeral
        return cfg.httpCookieStorage ?? HTTPCookieStorage.shared
    }()

    /// Shared `URLSession` backed by `cookieStorage` for signed-in Google Drive downloads, archives, novels, and audio cache.
    let dataSession: URLSession

    private let lock = NSLock()
    private let persistQueue = DispatchQueue(label: "meine.gdrive.auth.persist", qos: .utility)
    private var pendingPersistWork: DispatchWorkItem?
    private var anonymousQuotaHits: [String: Date] = [:]

    private init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = cookieStorage
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 4
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 600
        self.dataSession = URLSession(configuration: cfg, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
        hydrateFromKeychain()
    }

    private static func isGoogleAuthDomain(_ domain: String) -> Bool {
        let d = domain.lowercased()
        return d == "google.com"
            || d.hasSuffix(".google.com")
            || d == "googleusercontent.com"
            || d.hasSuffix(".googleusercontent.com")
            || d == "googleapis.com"
            || d.hasSuffix(".googleapis.com")
    }

    private func hydrateFromKeychain() {
        guard let data = KeychainStore.get(account: Self.keychainAccount),
              let dtos = try? JSONDecoder().decode([PersistedCookieDTO].self, from: data) else {
            return
        }
        let now = Date()
        for dto in dtos {
            guard Self.isGoogleAuthDomain(dto.domain) else { continue }
            if let exp = dto.expiresAt, Date(timeIntervalSince1970: exp) <= now {
                continue
            }
            var props: [HTTPCookiePropertyKey: Any] = [
                .name: dto.name,
                .value: dto.value,
                .domain: dto.domain,
                .path: dto.path
            ]
            if let exp = dto.expiresAt {
                props[.expires] = Date(timeIntervalSince1970: exp)
            }
            if dto.isSecure {
                props[.secure] = "TRUE"
            }
            if let ss = dto.sameSitePolicy, !ss.isEmpty {
                props[.sameSitePolicy] = HTTPCookieStringPolicy(rawValue: ss)
            }
            if let cookie = HTTPCookie(properties: props) {
                cookieStorage.setCookie(cookie)
            }
        }
    }

    private func writeCurrentCookiesToKeychain() {
        let now = Date()
        let cookies = cookieStorage.cookies ?? []
        let dtos: [PersistedCookieDTO] = cookies.compactMap { c in
            guard Self.isGoogleAuthDomain(c.domain) else { return nil }
            if let exp = c.expiresDate, exp <= now { return nil }
            return PersistedCookieDTO(
                name: c.name,
                value: c.value,
                domain: c.domain,
                path: c.path,
                expiresAt: c.expiresDate?.timeIntervalSince1970,
                isSecure: c.isSecure,
                isHTTPOnly: c.isHTTPOnly,
                sameSitePolicy: c.sameSitePolicy?.rawValue
            )
        }
        if dtos.isEmpty {
            KeychainStore.remove(account: Self.keychainAccount)
            return
        }
        if let data = try? JSONEncoder().encode(dtos) {
            KeychainStore.set(data, account: Self.keychainAccount)
        }
    }

    /// Strict check: requires non-expired `SID` AND (`SAPISID` OR `__Secure-1PSID` OR `__Secure-3PSID`)
    /// on `.google.com`. Never fooled by anonymous `NID`, `SOCS`, or `CONSENT` cookies.
    var hasSignedInSession: Bool {
        let now = Date()
        let cookies = cookieStorage.cookies ?? []
        var hasSID = false
        var hasSecurePSIDOrSAPISID = false
        for c in cookies {
            let d = c.domain.lowercased()
            guard d == ".google.com" || d == "google.com" || d.hasSuffix(".google.com") else { continue }
            if let exp = c.expiresDate, exp <= now { continue }
            guard !c.value.isEmpty else { continue }
            if c.name == "SID" {
                hasSID = true
            } else if c.name == "SAPISID" || c.name == "__Secure-1PSID" || c.name == "__Secure-3PSID" {
                hasSecurePSIDOrSAPISID = true
            }
        }
        return hasSID && hasSecurePSIDOrSAPISID
    }

    /// Syncs cookies from `WKWebsiteDataStore.httpCookieStore` into the private `HTTPCookieStorage`
    /// and persists them immediately to Keychain. Returns true when a valid signed-in session is detected.
    @discardableResult
    func syncFromWebViewCookies(_ cookies: [HTTPCookie]) -> Bool {
        let now = Date()
        let googleCookies = cookies.filter { c in
            guard Self.isGoogleAuthDomain(c.domain) else { return false }
            if let exp = c.expiresDate, exp <= now { return false }
            return !c.value.isEmpty
        }
        for c in googleCookies {
            cookieStorage.setCookie(c)
        }
        writeCurrentCookiesToKeychain()
        let signedIn = hasSignedInSession
        if signedIn {
            Task {
                await DrivePublicResolver.invalidateAllCachedDirectURLs()
            }
        }
        return signedIn
    }

    /// Debounced Keychain persistence for rotated cookies (`__Secure-1PSIDTS`, `__Secure-3PSIDTS`, `DRIVE_STREAM`, etc.)
    /// updated natively by `URLSession` responses on signed-in Drive sessions.
    func persistCurrentCookiesDebounced() {
        persistQueue.async { [weak self] in
            guard let self else { return }
            self.pendingPersistWork?.cancel()
            let work = DispatchWorkItem { [weak self] in
                self?.writeCurrentCookiesToKeychain()
            }
            self.pendingPersistWork = work
            self.persistQueue.asyncAfter(deadline: .now() + 2.0, execute: work)
        }
    }

    /// Signs out of Google Drive in the app: clears private cookie storage, Keychain, quota hints, and cached direct URLs.
    /// UI callers should also remove the dedicated `WKWebsiteDataStore(forIdentifier: webDataStoreUUID)`.
    func signOut() {
        persistQueue.sync {
            pendingPersistWork?.cancel()
            pendingPersistWork = nil
        }
        for c in cookieStorage.cookies ?? [] {
            cookieStorage.deleteCookie(c)
        }
        KeychainStore.remove(account: Self.keychainAccount)
        clearAnonymousQuotaHits()
        Task {
            await DrivePublicResolver.invalidateAllCachedDirectURLs()
        }
    }

    func markAnonymousQuotaHit(fileID: String) {
        guard !fileID.isEmpty else { return }
        lock.lock()
        let now = Date()
        anonymousQuotaHits[fileID] = now.addingTimeInterval(30 * 60)
        if anonymousQuotaHits.count > 256 {
            anonymousQuotaHits = anonymousQuotaHits.filter { $0.value > now }
        }
        lock.unlock()
    }

    func didAnonymousHitQuota(fileID: String) -> Bool {
        guard !fileID.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        guard let exp = anonymousQuotaHits[fileID] else { return false }
        if Date() >= exp {
            anonymousQuotaHits.removeValue(forKey: fileID)
            return false
        }
        return true
    }

    func clearAnonymousQuotaHits() {
        lock.lock()
        anonymousQuotaHits.removeAll()
        lock.unlock()
    }

    /// Builds `https://drive.google.com/file/d/<fileID>/preview` preserving optional `?resourcekey=...`.
    static func previewURL(fileID: String, resourceKey: String? = nil) -> URL? {
        guard !fileID.isEmpty else { return nil }
        var comps = URLComponents(string: "https://drive.google.com/file/d/\(fileID)/preview")
        if let rk = resourceKey, !rk.isEmpty {
            comps?.queryItems = [URLQueryItem(name: "resourcekey", value: rk)]
        }
        return comps?.url
    }

    /// Identifies Google Drive quota, 403/401 permission, or rate-limit messages where Sign-In or Drive Preview recovers playback.
    static func isGoogleDriveQuotaOrAuthError(_ message: String?) -> Bool {
        guard let raw = message?.lowercased(), !raw.isEmpty else { return false }
        if raw.contains("onedrive") || raw.contains("sharepoint") || raw.contains("icloud") {
            return false
        }
        let mentionsGoogleDrive = raw.contains("google drive")
            || raw.contains("gdrive")
            || raw.range(of: #"\bdrive\b"#, options: .regularExpression) != nil
        guard mentionsGoogleDrive else { return false }
        return raw.contains("24 giờ")
            || raw.contains("quota")
            || raw.contains("giới hạn")
            || raw.contains("quyền truy cập")
            || raw.contains("401")
            || raw.contains("403")
            || raw.contains("429")
            || raw.contains("đăng nhập")
    }
}

struct CloudAuthCredentials: Codable, Sendable, Equatable {
    var username: String?
    var password: String?
    var token: String?
    var customHeaders: [String: String]?

    var isEmpty: Bool {
        (username?.isEmpty ?? true)
            && (password?.isEmpty ?? true)
            && (token?.isEmpty ?? true)
            && (customHeaders?.isEmpty ?? true)
    }

    func resolvedHTTPHeaders(preferBearer: Bool = true) -> [String: String] {
        var out = customHeaders ?? [:]
        if let token, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = token.trimmingCharacters(in: .whitespacesAndNewlines)
            if out["Authorization"] == nil {
                out["Authorization"] = preferBearer && !trimmed.contains(" ") ? "Bearer \(trimmed)" : trimmed
            }
        } else if let u = username, !u.isEmpty {
            let pair = "\(u):\(password ?? "")"
            if let data = pair.data(using: .utf8), out["Authorization"] == nil {
                out["Authorization"] = "Basic \(data.base64EncodedString())"
            }
        }
        return out
    }
}

/// Thread-safe registry mapping exact `(scheme, host, port)` origins and path-segment prefixes to runtime HTTP auth headers.
/// Prevents subdomain/host prefix spoofing (`https://nas.me` never matches `https://nas.me.evil.com`) and keeps secrets out of catalogs.
final class CloudHTTPAuthRegistry: @unchecked Sendable {
    static let shared = CloudHTTPAuthRegistry()

    private struct Entry {
        let prefixKey: String
        let scheme: String
        let host: String
        let port: Int
        let pathPrefix: String // "" for origin-wide, or normalized "/a/b" (no trailing slash)
        let pathPrefixWithSlash: String // "" or "/a/b/"
        let sourceID: String?
        let headers: [String: String]
    }

    private let lock = NSLock()
    private var entriesByHost: [String: [Entry]] = [:]
    private var credentialsCache: [String: CloudAuthCredentials?] = [:]
    private var registeredFingerprints: [String: Int] = [:]

    func register(urlPrefix: String, headers: [String: String], sourceID: String? = nil) {
        guard !headers.isEmpty, let parsed = Self.parsePrefix(urlPrefix) else { return }
        lock.lock()
        var bucket = entriesByHost[parsed.host] ?? []
        var mergedHeaders: [String: String] = [:]
        var preservedSourceID = sourceID
        if let existing = bucket.first(where: { $0.prefixKey == parsed.key }) {
            mergedHeaders = existing.headers
            if preservedSourceID == nil {
                preservedSourceID = existing.sourceID
            }
        }
        for (k, v) in headers {
            if let oldKey = mergedHeaders.keys.first(where: { $0.caseInsensitiveCompare(k) == .orderedSame }) {
                mergedHeaders.removeValue(forKey: oldKey)
            }
            mergedHeaders[k] = v
        }
        let newEntry = Entry(
            prefixKey: parsed.key,
            scheme: parsed.scheme,
            host: parsed.host,
            port: parsed.port,
            pathPrefix: parsed.pathPrefix,
            pathPrefixWithSlash: parsed.pathPrefix.isEmpty ? "" : "\(parsed.pathPrefix)/",
            sourceID: preservedSourceID,
            headers: mergedHeaders
        )
        bucket.removeAll { $0.prefixKey == newEntry.prefixKey }
        bucket.append(newEntry)
        bucket.sort {
            if $0.pathPrefix.count != $1.pathPrefix.count {
                return $0.pathPrefix.count > $1.pathPrefix.count
            }
            return $0.prefixKey.count > $1.prefixKey.count
        }
        entriesByHost[parsed.host] = bucket
        lock.unlock()
    }

    func register(host: String, headers: [String: String], allowHTTP: Bool = false, sourceID: String? = nil) {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty, !headers.isEmpty else { return }
        register(urlPrefix: "https://\(clean)", headers: headers, sourceID: sourceID)
        if allowHTTP {
            register(urlPrefix: "http://\(clean)", headers: headers, sourceID: sourceID)
        }
    }

    func unregister(urlPrefix: String) {
        guard let parsed = Self.parsePrefix(urlPrefix) else { return }
        lock.lock()
        if var bucket = entriesByHost[parsed.host] {
            bucket.removeAll { $0.prefixKey == parsed.key }
            if bucket.isEmpty {
                entriesByHost.removeValue(forKey: parsed.host)
            } else {
                entriesByHost[parsed.host] = bucket
            }
        }
        lock.unlock()
    }

    func clearCookieHeader(forHost host: String) {
        let clean = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !clean.isEmpty else { return }
        lock.lock()
        for key in Array(entriesByHost.keys) {
            guard key == clean || key.hasSuffix(".\(clean)") || clean.hasSuffix(".\(key)") else { continue }
            guard let bucket = entriesByHost[key] else { continue }
            let updated: [Entry] = bucket.compactMap { entry in
                var hdrs = entry.headers
                for hk in Array(hdrs.keys) where hk.caseInsensitiveCompare("Cookie") == .orderedSame {
                    hdrs.removeValue(forKey: hk)
                }
                guard !hdrs.isEmpty else { return nil }
                return Entry(
                    prefixKey: entry.prefixKey,
                    scheme: entry.scheme,
                    host: entry.host,
                    port: entry.port,
                    pathPrefix: entry.pathPrefix,
                    pathPrefixWithSlash: entry.pathPrefixWithSlash,
                    sourceID: entry.sourceID,
                    headers: hdrs
                )
            }
            if updated.isEmpty {
                entriesByHost.removeValue(forKey: key)
            } else {
                entriesByHost[key] = updated
            }
        }
        lock.unlock()
    }

    func clear(forSourceID sourceID: String) {
        lock.lock()
        registeredFingerprints.removeValue(forKey: sourceID)
        for key in Array(entriesByHost.keys) {
            guard var bucket = entriesByHost[key] else { continue }
            bucket.removeAll { $0.sourceID == sourceID }
            if bucket.isEmpty {
                entriesByHost.removeValue(forKey: key)
            } else {
                entriesByHost[key] = bucket
            }
        }
        lock.unlock()
    }

    func headers(for url: URL) -> [String: String] {
        guard let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return [:]
        }
        let port = url.port ?? (scheme == "https" ? 443 : 80)

        lock.lock()
        guard let bucket = entriesByHost[host], !bucket.isEmpty else {
            lock.unlock()
            return [:]
        }
        let targetPath = Self.normalizePath(url.path)
        let stripPreAuthHeader = SafeRedirectDelegate.isPreAuthenticatedCloudDownloadURL(url)
        for entry in bucket {
            guard entry.scheme == scheme, entry.port == port else { continue }
            if entry.pathPrefix.isEmpty
                || targetPath == entry.pathPrefix
                || targetPath.hasPrefix(entry.pathPrefixWithSlash) {
                var result = entry.headers
                if stripPreAuthHeader {
                    for k in Array(result.keys) where k.caseInsensitiveCompare("Authorization") == .orderedSame {
                        result.removeValue(forKey: k)
                    }
                }
                lock.unlock()
                return result
            }
        }
        lock.unlock()
        return [:]
    }

    func apply(to request: inout URLRequest) {
        guard let url = request.url else { return }
        let extra = headers(for: url)
        for (k, v) in extra where request.value(forHTTPHeaderField: k) == nil {
            request.setValue(v, forHTTPHeaderField: k)
        }
    }

    func avAssetOptions(for url: URL, base: [String: Any] = [:]) -> [String: Any] {
        let extra = headers(for: url)
        guard !extra.isEmpty else { return base }
        var opts = base
        var merged = (opts["AVURLAssetHTTPHeaderFieldsKey"] as? [String: String]) ?? [:]
        for (k, v) in extra where merged[k] == nil { merged[k] = v }
        opts["AVURLAssetHTTPHeaderFieldsKey"] = merged
        return opts
    }

    /// Resolves a VLCKit-compatible URL (embedding HTTP Basic credentials when needed) and valid VLCKit `:http-*` options.
    /// Note: Custom headers like `Authorization: Bearer` or `Cookie` are relayed via `LocalMediaHeaderProxy` since VLCKit 4 ignores `:http-header=`.
    func vlcMediaURLAndOptions(for url: URL) -> (url: URL, options: [String]) {
        guard !url.isFileURL else { return (url, []) }
        let extra = headers(for: url)
        var effectiveURL = url
        var opts: [String] = []
        var hasCustomUA = false
        for (k, v) in extra {
            let lower = k.lowercased()
            if lower == "authorization", v.lowercased().hasPrefix("basic ") {
                let b64 = String(v.dropFirst(6)).trimmingCharacters(in: .whitespacesAndNewlines)
                if let decodedData = Data(base64Encoded: b64),
                   let pair = String(data: decodedData, encoding: .utf8),
                   let colon = pair.firstIndex(of: ":"),
                   var comps = URLComponents(url: effectiveURL, resolvingAgainstBaseURL: false),
                   comps.user == nil {
                    comps.user = String(pair[..<colon])
                    comps.password = String(pair[pair.index(after: colon)...])
                    if let updated = comps.url { effectiveURL = updated }
                }
            } else if lower == "user-agent" {
                opts.append(":http-user-agent=\(v)")
                hasCustomUA = true
            } else if lower == "referer" || lower == "referrer" {
                opts.append(":http-referrer=\(v)")
            }
        }
        let scheme = (effectiveURL.scheme ?? "").lowercased()
        if scheme == "http" || scheme == "https" {
            if !hasCustomUA {
                opts.append(":http-user-agent=Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1")
            }
            opts.append(":http-forward-cookies")
        }
        return (effectiveURL, opts)
    }

    static func saveCredentials(_ creds: CloudAuthCredentials, forKey key: String) {
        let account = "cloud.auth.\(key)"
        if creds.isEmpty {
            KeychainStore.remove(account: account)
            shared.setCachedCredentials(nil, forKey: key)
            return
        }
        if let data = try? JSONEncoder().encode(creds) {
            KeychainStore.set(data, account: account)
            shared.setCachedCredentials(creds, forKey: key)
        }
    }

    static func loadCredentials(forKey key: String) -> CloudAuthCredentials? {
        if let cached = shared.cachedCredentialsLookup(forKey: key) {
            return cached
        }
        let decoded: CloudAuthCredentials? = KeychainStore.get(account: "cloud.auth.\(key)")
            .flatMap { try? JSONDecoder().decode(CloudAuthCredentials.self, from: $0) }
        shared.setCachedCredentials(decoded, forKey: key)
        return decoded
    }

    static func removeCredentials(forKey key: String) {
        KeychainStore.remove(account: "cloud.auth.\(key)")
        shared.setCachedCredentials(nil, forKey: key)
    }

    private func cachedCredentialsLookup(forKey key: String) -> CloudAuthCredentials?? {
        lock.lock()
        defer { lock.unlock() }
        return credentialsCache[key]
    }

    private func setCachedCredentials(_ creds: CloudAuthCredentials?, forKey key: String) {
        lock.lock()
        credentialsCache[key] = creds
        registeredFingerprints.removeValue(forKey: key)
        if let sep = key.range(of: "::") {
            let parentSourceID = String(key[..<sep.lowerBound])
            registeredFingerprints.removeValue(forKey: parentSourceID)
        }
        lock.unlock()
    }

    /// Registers Keychain credentials & custom headers for ALL upstream kinds (Cloud Drives, Dynamic REST/GraphQL,
    /// Scrapers, vBook JS, OPDS, IPTV, Xtream, Direct Media, Podcast RSS, Suwayomi, Stremio, and Manga sites).
    /// Memoized per `(sourceID, fingerprint)` so repeated browse/search/detail calls are O(1) zero-IPC no-ops!
    func registerFromManifest(_ source: SourceManifest) {
        let srcID = source.id.rawValue
        var hasher = Hasher()
        hasher.combine(source.upstreams.count)
        for up in source.upstreams {
            hasher.combine(up.id)
            hasher.combine(up.kind.rawValue)
            hasher.combine(up.config["url"]?.string)
            hasher.combine(up.config["baseURL"]?.string)
            hasher.combine(up.config["listURL"]?.string)
            hasher.combine(up.config["serverURL"]?.string)
            hasher.combine(up.config["torrServerURL"]?.string)
            let scopedKey = up.config["authKeychainID"]?.string ?? "\(srcID)::\(up.id)"
            hasher.combine(scopedKey)
            if let creds = Self.loadCredentials(forKey: scopedKey) {
                hasher.combine(creds.username)
                hasher.combine(creds.token)
                hasher.combine(creds.password)
            }
            if let hdrObj = up.config["headers"]?.object {
                for k in hdrObj.keys.sorted() {
                    hasher.combine(k)
                    hasher.combine(hdrObj[k]?.stringified)
                }
            }
        }
        hasher.combine(source.mirrors.count)
        let isStreamHeavy = source.upstreams.contains { $0.kind == .iptvM3U || $0.kind == .xtreamCodes || $0.kind == .directMedia }
        if isStreamHeavy {
            hasher.combine(source.catalog.count)
        }
        let fp = hasher.finalize()

        lock.lock()
        if registeredFingerprints[srcID] == fp {
            lock.unlock()
            return
        }
        lock.unlock()

        let urlKeys = [
            "url", "baseURL", "baseUrl", "listURL", "listUrl", "list_url", "catalogURL",
            "searchURL", "searchUrl", "detailURL", "detailUrl", "popularURL", "latestURL",
            "genreURL", "genresURL", "coverBaseURL", "streamBaseURL", "webURL", "serverURL", "torrServerURL", "sourceURL"
        ]
        for up in source.upstreams where up.kind != .local {
            let scopedKey = up.config["authKeychainID"]?.string ?? "\(srcID)::\(up.id)"
            let creds = Self.resolveCredentials(from: up.config, fallbackKey: scopedKey, secondaryFallbackKey: srcID)
            var hdrs: [String: String]
            if up.kind == .alist {
                // Alist uses raw JWT from `/api/auth/login` or explicit token — NEVER HTTP Basic auth from username/password!
                hdrs = creds.customHeaders ?? [:]
                if let tok = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines), !tok.isEmpty, hdrs["Authorization"] == nil {
                    hdrs["Authorization"] = tok
                }
            } else {
                hdrs = creds.resolvedHTTPHeaders(preferBearer: true)
            }
            // Google Drive: NEVER send an API key (`AIza...`) as `Authorization: Bearer` to drive.google.com,
            // and ALWAYS register OAuth Bearer tokens on `https://www.googleapis.com` so Drive API v3 streams work after app restart!
            if up.kind == .googleDrivePublic {
                let rawTok = (creds.token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if rawTok.hasPrefix("AIza") {
                    hdrs.removeValue(forKey: "Authorization")
                } else if !rawTok.isEmpty, let authVal = hdrs["Authorization"], !authVal.isEmpty {
                    register(urlPrefix: "https://www.googleapis.com", headers: ["Authorization": authVal], sourceID: srcID)
                    // NEVER leak OAuth Bearer onto `https://drive.google.com` or `drive.usercontent.google.com`!
                    hdrs.removeValue(forKey: "Authorization")
                }
            }
            // OneDrive / SharePoint: register Bearer ONLY on Graph & `<origin>/_api/v2.0`, NEVER root host,
            // so pre-authenticated `download.aspx?tempauth=` streams never get rejected with HTTP 401!
            if up.kind == .oneDrive, let authVal = hdrs["Authorization"], !authVal.isEmpty {
                register(urlPrefix: "https://graph.microsoft.com", headers: ["Authorization": authVal], sourceID: srcID)
                if let shareRaw = up.config["url"]?.string ?? up.config["baseURL"]?.string,
                   let shareURL = CloudDriveDetector.normalizedHTTPURL(from: shareRaw),
                   let origin = Self.originString(of: shareURL) {
                    register(urlPrefix: "\(origin)/_api/v2.0", headers: ["Authorization": authVal], sourceID: srcID)
                }
                hdrs.removeValue(forKey: "Authorization")
            }
            // Synthesize Nextcloud public share Basic Auth (`token:password`) on startup so cached streams never 401 after restart
            if up.kind == .nextcloudPublic, hdrs["Authorization"] == nil,
               let shareRaw = up.config["url"]?.string ?? up.config["baseURL"]?.string,
               let shareURL = CloudDriveDetector.normalizedHTTPURL(from: shareRaw),
               let dav = CloudDriveResolver.buildNextcloudPublicDAV(
                    from: shareURL,
                    password: creds.password,
                    explicitSubpath: up.config["path"]?.string ?? up.config["prefix"]?.string
               ) {
                for (k, v) in dav.headers where hdrs[k] == nil { hdrs[k] = v }
                if let davOrigin = Self.originString(of: dav.url) {
                    register(urlPrefix: davOrigin, headers: hdrs, sourceID: srcID)
                }
                register(urlPrefix: dav.url.absoluteString, headers: hdrs, sourceID: srcID)
            }
            if up.kind == .mangadex {
                register(host: "uploads.mangadex.org", headers: ["User-Agent": LiveMangaSourceEngine.mangaDexUA], sourceID: srcID)
            } else if up.kind == .cuutruyen {
                let rawBase = up.config["baseURL"]?.string ?? "https://cuutruyen.net/api/v2"
                let origin: String = {
                    if let u = URL(string: rawBase), let s = u.scheme, let h = u.host {
                        return "\(s)://\(h)"
                    }
                    return "https://cuutruyen.net"
                }()
                let ctHeaders = [
                    "Referer": "\(origin)/",
                    "Origin": origin,
                    "User-Agent": LiveMangaSourceEngine.browserUA
                ]
                register(host: "storage-bravo.cuutruyen.net", headers: ctHeaders, sourceID: srcID)
                register(host: "storage-alpha.cuutruyen.net", headers: ctHeaders, sourceID: srcID)
            }
            // Re-hydrate persisted per-channel IPTV/DirectMedia headers across ALL catalog items (not capped at 300!)
            if up.kind == .iptvM3U || up.kind == .xtreamCodes || up.kind == .directMedia {
                for item in source.catalog {
                    if let itemHdrs = item.httpHeaders, !itemHdrs.isEmpty, let streamStr = item.streamURL, !streamStr.isEmpty {
                        IPTVExtendedParser.registerStreamHeaders(itemHdrs, forStreamURL: streamStr)
                    }
                }
            }
            guard !hdrs.isEmpty else { continue }

            var rawURLs: [String] = []
            for key in urlKeys {
                if let val = up.config[key]?.string, !val.isEmpty {
                    rawURLs.append(val)
                }
            }
            if let mirrors = up.config["mirrors"]?.array {
                for m in mirrors {
                    if let s = m.string, !s.isEmpty { rawURLs.append(s) }
                }
            }
            for mirror in source.mirrors {
                rawURLs.append(mirror.absoluteString)
            }
            // Register source-level default headers across ALL unique IPTV/DirectMedia stream origins (host-deduped)
            if up.kind == .iptvM3U || up.kind == .xtreamCodes || up.kind == .directMedia {
                var seenStreamHosts = Set<String>()
                for item in source.catalog {
                    if let s = item.streamURL, !s.isEmpty,
                       let u = URL(string: s), let h = u.host?.lowercased(),
                       seenStreamHosts.insert(h).inserted {
                        rawURLs.append(s)
                    }
                }
            }

            var seenOrigins = Set<String>()
            for raw in rawURLs {
                let sanitized = raw
                    .replacingOccurrences(of: "{query}", with: "a")
                    .replacingOccurrences(of: "{q}", with: "a")
                    .replacingOccurrences(of: "{keyword}", with: "a")
                    .replacingOccurrences(of: "{page}", with: "1")
                    .replacingOccurrences(of: "{offset}", with: "0")
                    .replacingOccurrences(of: "{limit}", with: "24")
                    .replacingOccurrences(of: "{id}", with: "1")
                    .replacingOccurrences(of: "{slug}", with: "a")
                    .replacingOccurrences(of: "{genre}", with: "a")
                    .replacingOccurrences(of: "{genreSlug}", with: "a")
                    .replacingOccurrences(of: "{sort}", with: "a")
                guard let norm = CloudDriveDetector.normalizedHTTPURL(from: sanitized) else { continue }
                if let origin = Self.originString(of: norm), seenOrigins.insert(origin).inserted {
                    register(urlPrefix: origin, headers: hdrs, sourceID: srcID)
                }
                if up.kind.isCloudStorage {
                    register(urlPrefix: norm.absoluteString, headers: hdrs, sourceID: srcID)
                }
            }
        }

        lock.lock()
        registeredFingerprints[srcID] = fp
        lock.unlock()
    }

    static func resolveCredentials(
        from config: JSONValue,
        fallbackKey: String? = nil,
        secondaryFallbackKey: String? = nil
    ) -> CloudAuthCredentials {
        var creds = CloudAuthCredentials()
        if let explicitKey = config["authKeychainID"]?.string, !explicitKey.isEmpty,
           let stored = loadCredentials(forKey: explicitKey) {
            creds = stored
        } else if let key = fallbackKey, !key.isEmpty, let stored = loadCredentials(forKey: key) {
            creds = stored
        } else if let sec = secondaryFallbackKey, !sec.isEmpty, let stored = loadCredentials(forKey: sec) {
            creds = stored
        }
        if let u = config["username"]?.string ?? config["user"]?.string, !u.isEmpty { creds.username = u }
        if let p = config["password"]?.string ?? config["pass"]?.string, !p.isEmpty { creds.password = p }
        if let t = config["token"]?.string ?? config["apiKey"]?.string ?? config["accessToken"]?.string, !t.isEmpty { creds.token = t }
        if let hdrObj = config["headers"]?.object {
            var map = creds.customHeaders ?? [:]
            for (k, v) in hdrObj {
                if let s = v.stringified, !s.isEmpty { map[k] = s }
            }
            if !map.isEmpty { creds.customHeaders = map }
        }
        return creds
    }

    private static func originString(of url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        if let port = url.port { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }

    private static func normalizePath(_ rawPath: String) -> String {
        let lower = rawPath.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return lower.isEmpty ? "" : "/\(lower)"
    }

    private static func parsePrefix(_ raw: String) -> (key: String, scheme: String, host: String, port: Int, pathPrefix: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              let host = url.host?.lowercased(),
              scheme == "https" || scheme == "http" else {
            return nil
        }
        let port = url.port ?? (scheme == "https" ? 443 : 80)
        let pathPrefix = normalizePath(url.path)
        let key = "\(scheme)://\(host):\(port)\(pathPrefix)"
        return (key, scheme, host, port, pathPrefix)
    }
}

enum UpstreamMethodGroup: String, CaseIterable, Identifiable, Codable, Hashable, Sendable {
    case api
    case web
    case streamIPTV
    case cloudLocal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .api: return "API (REST · GraphQL · Addon)"
        case .web: return "Kho tiện ích (vBook · Mihon · Anikku)"
        case .streamIPTV: return "IPTV · Xtream & Link Trình phát"
        case .cloudLocal: return "Kho Lưu trữ Cloud & Tệp"
        }
    }

    var shortTitle: String {
        switch self {
        case .api: return "API"
        case .web: return "Kho tiện ích"
        case .streamIPTV: return "IPTV & Link"
        case .cloudLocal: return "Tệp & Cloud"
        }
    }

    var symbol: String {
        switch self {
        case .api: return "bolt.horizontal.circle.fill"
        case .web: return "puzzlepiece.extension.fill"
        case .streamIPTV: return "tv.and.mediabox"
        case .cloudLocal: return "externaldrive.badge.icloud"
        }
    }
}

enum UpstreamKind: String, Codable, Sendable, CaseIterable {
    case scraper, rest, graphql
    case googleDrivePublic, oneDrive, dropbox, webdav
    case nextcloudPublic, alist, s3Public, httpIndex, pcloudPublic, pixeldrain, gofile
    case yandexDisk, mediaFire
    case mangadex, otruyen, cuutruyen, wpManga, stremioAddon
    case opds, iptvM3U, podcastRSS, suwayomi
    case vbookJS, hentaiPark, vaxJS, xtreamCodes, directMedia, torrServer
    case local

    init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let raw = (try? c.decode(String.self))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if let exact = UpstreamKind(rawValue: raw) {
            self = exact
            return
        }
        switch raw.lowercased() {
        case "rest", "api", "http", "https", "json", "dynamic", "dynamicapi", "dynamic_api", "dynamic-api":
            self = .rest
        case "scraper", "html", "web", "scrape", "regex", "css":
            self = .scraper
        case "graphql", "gql":
            self = .graphql
        case "googledrivepublic", "googledrive", "google_drive", "google-drive", "gdrive", "drive":
            self = .googleDrivePublic
        case "onedrive", "one_drive", "one-drive", "sharepoint", "1drv":
            self = .oneDrive
        case "dropbox", "dbx":
            self = .dropbox
        case "webdav", "dav", "nas", "infinicloud", "koofr", "teracloud", "synology", "qnap":
            self = .webdav
        case "nextcloud", "nextcloudpublic", "nextcloud_public", "nextcloud-public", "owncloud", "owncloudpublic":
            self = .nextcloudPublic
        case "alist", "openlist", "alist_api", "alist-api":
            self = .alist
        case "s3", "s3public", "s3_public", "s3-public", "r2", "cloudflare_r2", "minio", "b2", "gcs", "spaces":
            self = .s3Public
        case "httpindex", "http_index", "http-index", "autoindex", "directory", "dirindex", "nginx", "apache", "rclone":
            self = .httpIndex
        case "pcloud", "pcloudpublic", "pcloud_public", "pcloud-public":
            self = .pcloudPublic
        case "pixeldrain", "pd":
            self = .pixeldrain
        case "gofile", "gofileio":
            self = .gofile
        case "yandex", "yandexdisk", "yandex_disk", "yandex-disk", "yadisk":
            self = .yandexDisk
        case "mediafire", "media_fire", "media-fire", "mf":
            self = .mediaFire
        case "mangadex", "mdex", "mangadexapi", "mangadex_api", "mangadex-api":
            self = .mangadex
        case "otruyen", "otruyenapi", "otruyen_api", "otruyen-api":
            self = .otruyen
        case "cuutruyen", "cuu_truyen", "cuu-truyen", "cuutruyenapi", "cuutruyen_api", "cuutruyen-api":
            self = .cuutruyen
        case "wpmanga", "wp_manga", "wp-manga", "madara", "mangascraper", "keiyoushi", "mihon":
            self = .wpManga
        case "vbook", "vbookjs", "vbook_js", "vbook-js", "vbookplugin", "nuvio", "nuviPlugin", "nuvio_plugin", "nuvioplugin":
            self = .vbookJS
        case "hentaipark", "hentai_park", "hentai-park", "park", "parkjs", "park_js":
            self = .hentaiPark
        case "vax", "vaxjs", "vax_js", "vax-js", "vaxplayer":
            self = .vaxJS
        case "stremio", "stremioaddon", "stremio_addon", "stremio-addon":
            self = .stremioAddon
        case "opds", "opds1", "opds2", "ebook", "calibre", "komga", "kavita":
            self = .opds
        case "iptv", "iptvm3u", "iptv_m3u", "m3u", "m3u8", "playlist":
            self = .iptvM3U
        case "xtream", "xtreamcodes", "xtream_codes", "xtream-codes":
            self = .xtreamCodes
        case "direct", "directmedia", "direct_media", "direct-media", "stream", "playerlink":
            self = .directMedia
        case "torrserver", "torr_server", "torr-server", "torr", "torrent":
            self = .torrServer
        case "podcast", "podcastrss", "podcast_rss", "rss", "atom", "audiofeed":
            self = .podcastRSS
        case "suwayomi", "tachidesk", "tachimangaserver":
            self = .suwayomi
        case "local", "folder", "files":
            self = .local
        default:
            self = .rest
        }
    }

    var methodGroup: UpstreamMethodGroup {
        switch self {
        case .rest, .graphql, .mangadex, .otruyen, .cuutruyen, .stremioAddon, .opds, .suwayomi:
            return .api
        case .scraper, .wpManga, .vbookJS, .hentaiPark, .vaxJS:
            return .web
        case .iptvM3U, .xtreamCodes, .directMedia, .podcastRSS, .torrServer:
            return .streamIPTV
        case .googleDrivePublic, .oneDrive, .dropbox, .webdav,
             .nextcloudPublic, .alist, .s3Public, .httpIndex,
             .pcloudPublic, .pixeldrain, .gofile, .yandexDisk, .mediaFire, .local:
            return .cloudLocal
        }
    }

    var isCloudStorage: Bool {
        switch self {
        case .googleDrivePublic, .oneDrive, .dropbox, .webdav,
             .nextcloudPublic, .alist, .s3Public, .httpIndex,
             .pcloudPublic, .pixeldrain, .gofile, .yandexDisk, .mediaFire:
            return true
        case .scraper, .rest, .graphql, .local,
             .mangadex, .otruyen, .cuutruyen, .wpManga, .vbookJS, .hentaiPark, .vaxJS, .stremioAddon,
             .opds, .iptvM3U, .xtreamCodes, .directMedia, .podcastRSS, .suwayomi, .torrServer:
            return false
        }
    }

    var hasExpiringDownloadURLs: Bool {
        switch self {
        case .oneDrive, .dropbox, .pcloudPublic, .gofile, .alist, .yandexDisk, .mediaFire:
            return true
        default:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .googleDrivePublic: return "Google Drive"
        case .oneDrive: return "OneDrive / SharePoint"
        case .dropbox: return "Dropbox"
        case .webdav: return "WebDAV / NAS"
        case .nextcloudPublic: return "Nextcloud / OwnCloud"
        case .alist: return "Alist / OpenList"
        case .s3Public: return "S3 / R2 / MinIO"
        case .httpIndex: return "Thư mục HTTP"
        case .pcloudPublic: return "pCloud"
        case .pixeldrain: return "Pixeldrain"
        case .gofile: return "Gofile"
        case .yandexDisk: return "Yandex Disk"
        case .mediaFire: return "MediaFire"
        case .mangadex: return "MangaDex API"
        case .otruyen: return "OTruyen API"
        case .cuutruyen: return "Cứu Truyện API"
        case .wpManga: return "Manga Web"
        case .vbookJS: return "Tiện ích vBook / Plugin"
        case .hentaiPark: return "Hentai-Park Plugin"
        case .vaxJS: return "Vax Plugin (JS)"
        case .stremioAddon: return "Stremio Addon"
        case .opds: return "OPDS Sách / Truyện chữ"
        case .iptvM3U: return "IPTV / M3U Playlist"
        case .xtreamCodes: return "IPTV Xtream Codes"
        case .directMedia: return "Link Trình phát trực tiếp"
        case .torrServer: return "TorrServer P2P"
        case .podcastRSS: return "Podcast / RSS Nhạc"
        case .suwayomi: return "Suwayomi Server"
        case .rest: return "REST API"
        case .graphql: return "GraphQL"
        case .scraper: return "Trang Web (CSS / HTML)"
        case .local: return "Thư mục máy"
        }
    }

    var symbol: String {
        switch self {
        case .googleDrivePublic: return "externaldrive.badge.icloud"
        case .oneDrive: return "cloud.fill"
        case .dropbox: return "shippingbox.fill"
        case .webdav: return "server.rack"
        case .nextcloudPublic: return "icloud.and.arrow.down"
        case .alist: return "square.stack.3d.forward.dottedline.fill"
        case .s3Public: return "cylinder.split.1x2.fill"
        case .httpIndex: return "folder.badge.gearshape"
        case .pcloudPublic: return "cloud.bolt.fill"
        case .pixeldrain: return "arrow.down.doc.fill"
        case .gofile: return "tray.and.arrow.down.fill"
        case .yandexDisk: return "externaldrive.connected.to.line.below.fill"
        case .mediaFire: return "flame.fill"
        case .mangadex, .otruyen, .cuutruyen, .wpManga: return "books.vertical.fill"
        case .vbookJS, .vaxJS: return "puzzlepiece.extension.fill"
        case .hentaiPark: return "sparkles.rectangle.stack.fill"
        case .stremioAddon: return "film.stack.fill"
        case .opds: return "book.closed.fill"
        case .iptvM3U: return "tv.fill"
        case .xtreamCodes: return "tv.and.mediabox"
        case .directMedia: return "play.tv.fill"
        case .torrServer: return "externaldrive.connected.to.line.below"
        case .podcastRSS: return "waveform.badge.mic"
        case .suwayomi: return "server.rack"
        case .rest, .graphql: return "bolt.horizontal.circle"
        case .scraper: return "globe"
        case .local: return "folder.fill"
        }
    }

    static var cloudStorageKinds: [UpstreamKind] {
        [
            .googleDrivePublic, .oneDrive, .dropbox, .webdav, .nextcloudPublic,
            .alist, .s3Public, .httpIndex, .pcloudPublic, .pixeldrain, .gofile,
            .yandexDisk, .mediaFire
        ]
    }
}

struct UpstreamDescriptor: Codable, Sendable, Equatable {
    var id: String
    var kind: UpstreamKind
    var config: JSONValue
    var name: String? = nil
    var category: String? = nil
    var isNSFW: Bool = false
    var enabled: Bool = true

    init(
        id: String,
        kind: UpstreamKind,
        config: JSONValue,
        name: String? = nil,
        category: String? = nil,
        isNSFW: Bool = false,
        enabled: Bool = true
    ) {
        self.id = id
        self.kind = kind
        self.config = config
        self.name = name
        self.category = category
        self.isNSFW = isNSFW
        self.enabled = enabled
    }

    private enum CodingKeys: String, CodingKey {
        case id, kind, type, config, name, title, category, group, isNSFW, nsfw, adult, enabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedKind: UpstreamKind
        if let k = try? c.decodeIfPresent(UpstreamKind.self, forKey: .kind) {
            decodedKind = k
        } else if let t = try? c.decodeIfPresent(UpstreamKind.self, forKey: .type) {
            decodedKind = t
        } else {
            decodedKind = .rest
        }
        kind = decodedKind
        let decodedID = (try? c.decodeIfPresent(String.self, forKey: .id))?.trimmingCharacters(in: .whitespacesAndNewlines)
        id = (decodedID?.isEmpty == false) ? decodedID! : "upstream-\(decodedKind.rawValue)"

        let topName = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .title))
        let topCategory = (try? c.decodeIfPresent(String.self, forKey: .category))
            ?? (try? c.decodeIfPresent(String.self, forKey: .group))
        let topNSFW = (try? c.decodeIfPresent(Bool.self, forKey: .isNSFW))
            ?? (try? c.decodeIfPresent(Bool.self, forKey: .nsfw))
            ?? (try? c.decodeIfPresent(Bool.self, forKey: .adult))
        let topEnabled = try? c.decodeIfPresent(Bool.self, forKey: .enabled)

        if let explicitConfig = try? c.decodeIfPresent(JSONValue.self, forKey: .config), explicitConfig != .null {
            config = explicitConfig
        } else if let whole = try? JSONValue(from: decoder), case .object(var dict) = whole {
            // Allow flat upstream objects (e.g. { "kind": "rest", "url": "...", "searchURL": "...", "mapping": {...} })
            dict.removeValue(forKey: "id")
            dict.removeValue(forKey: "kind")
            dict.removeValue(forKey: "type")
            dict.removeValue(forKey: "name")
            dict.removeValue(forKey: "category")
            dict.removeValue(forKey: "group")
            dict.removeValue(forKey: "isNSFW")
            dict.removeValue(forKey: "nsfw")
            dict.removeValue(forKey: "adult")
            dict.removeValue(forKey: "enabled")
            config = .object(dict)
        } else {
            config = .object([:])
        }

        let cleanName = (topName ?? config["name"]?.string ?? config["sourceName"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        name = (cleanName?.isEmpty == false) ? cleanName : nil

        let cleanCat = (topCategory ?? config["category"]?.string ?? config["group"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
        category = (cleanCat?.isEmpty == false) ? cleanCat : nil

        let cfgNSFW = config["isNSFW"]?.bool ?? config["nsfw"]?.bool ?? config["adult"]?.bool
        isNSFW = topNSFW ?? cfgNSFW ?? false
        enabled = topEnabled ?? config["enabled"]?.bool ?? true
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(kind, forKey: .kind)
        try c.encode(config, forKey: .config)
        try c.encodeIfPresent(name, forKey: .name)
        try c.encodeIfPresent(category, forKey: .category)
        if isNSFW { try c.encode(true, forKey: .isNSFW) }
        if !enabled { try c.encode(false, forKey: .enabled) }
    }

    var displayTitle: String {
        if let n = name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
            return n
        }
        if let sn = (config["name"]?.string ?? config["sourceName"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !sn.isEmpty {
            return sn
        }
        if let rawURL = primaryEndpointURL,
           let host = URL(string: rawURL.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host,
           !host.isEmpty {
            return host
        }
        return kind.displayName
    }

    var resolvedCategory: String {
        if let c = category?.trimmingCharacters(in: .whitespacesAndNewlines), !c.isEmpty {
            return c
        }
        return isNSFW ? "18+ (NSFW)" : kind.methodGroup.shortTitle
    }

    var primaryEndpointURL: String? {
        let keys = ["url", "listURL", "popularURL", "latestURL", "baseURL", "serverURL", "torrServerURL", "sourceURL", "pluginZipURL", "detailURL", "searchURL", "chaptersURL"]
        for k in keys {
            if let v = config[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !v.isEmpty {
                return v
            }
        }
        return nil
    }

    /// Swaps the domain or primary endpoint URL cleanly across sibling endpoints sharing the same old host,
    /// so users can update a broken domain in 1 tap without waiting for the source author.
    func replacingPrimaryURL(_ rawNewURL: String) -> UpstreamDescriptor {
        let trimmed = rawNewURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, var dict = config.object else { return self }

        let primaryKeys = ["url", "listURL", "popularURL", "latestURL", "baseURL", "serverURL", "torrServerURL", "sourceURL", "pluginZipURL"]
        let allEndpointKeys = primaryKeys + ["searchURL", "detailURL", "chaptersURL", "genreURL", "genresURL", "webURL", "coverBaseURL", "streamBaseURL"]

        let oldPrimaryStr = primaryEndpointURL ?? ""
        let oldHost = URL(string: oldPrimaryStr.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: ""))?.host?.lowercased()

        // Normalize bare domain input (e.g. "newdomain.com" -> "https://newdomain.com")
        let normalizedInput: String = {
            if trimmed.contains("://") { return trimmed }
            let oldScheme = URL(string: oldPrimaryStr)?.scheme ?? "https"
            return "\(oldScheme)://\(trimmed)"
        }()

        let newURL = URL(string: normalizedInput)
        let newHost = newURL?.host
        let newScheme = newURL?.scheme
        let isPureOriginOnly: Bool = {
            guard let newURL else { return !normalizedInput.contains("/") }
            return newURL.path.isEmpty || newURL.path == "/"
        }()

        var copy = self
        if let newHost, !newHost.isEmpty, let oldHost, !oldHost.isEmpty {
            // Update every endpoint field whose host matched the old domain!
            for k in allEndpointKeys {
                guard let existing = dict[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !existing.isEmpty else { continue }
                let existingCleaned = existing.replacingOccurrences(of: "{" , with: "__OPEN__").replacingOccurrences(of: "}", with: "__CLOSE__")
                if var comps = URLComponents(string: existingCleaned), comps.host?.lowercased() == oldHost {
                    comps.host = newHost
                    if let newScheme, !isPureOriginOnly || comps.scheme == nil {
                        comps.scheme = newScheme
                    } else if let newScheme, normalizedInput.contains("://") {
                        comps.scheme = newScheme
                    }
                    if !isPureOriginOnly, primaryKeys.contains(k), existing == oldPrimaryStr {
                        dict[k] = .string(normalizedInput)
                    } else if let rebuilt = comps.string {
                        dict[k] = .string(rebuilt.replacingOccurrences(of: "__OPEN__", with: "{").replacingOccurrences(of: "__CLOSE__", with: "}"))
                    }
                }
            }
        } else {
            for k in primaryKeys {
                if dict[k] != nil {
                    dict[k] = .string(normalizedInput)
                    break
                }
            }
            if dict.keys.allSatisfy({ !primaryKeys.contains($0) }) {
                dict["url"] = .string(normalizedInput)
            }
        }

        if let nameKey = copy.name, !nameKey.isEmpty { copy.name = nameKey }
        copy.config = .object(dict)
        return copy
    }
}

struct SDUIStatItem: Codable, Hashable, Sendable {
    var label: String
    var value: String
}

struct SourceManifest: Codable, Sendable, Equatable, Identifiable {
    var id: SourceID
    var name: String
    var version: String
    var updateURL: URL?
    var etag: String?
    var passwordProtected: Bool
    var design: SourceDesignTheme?
    var upstreams: [UpstreamDescriptor]
    var mirrors: [URL]
    var home: SDUINode?
    var catalog: [CatalogItem]

    init(
        id: SourceID,
        name: String,
        version: String = "1",
        updateURL: URL? = nil,
        etag: String? = nil,
        passwordProtected: Bool = false,
        design: SourceDesignTheme? = nil,
        upstreams: [UpstreamDescriptor] = [],
        mirrors: [URL] = [],
        home: SDUINode? = nil,
        catalog: [CatalogItem] = []
    ) {
        self.id = id
        self.name = name
        self.version = version
        self.updateURL = updateURL
        self.etag = etag
        self.passwordProtected = passwordProtected
        self.design = design
        self.upstreams = upstreams
        self.mirrors = mirrors
        self.home = home
        self.catalog = catalog
    }

    /// Returns only enabled upstreams honoring NSFW preference.
    func activeUpstreams(includeNSFW: Bool) -> [UpstreamDescriptor] {
        upstreams.filter { $0.enabled && (includeNSFW || !$0.isNSFW) }
    }

    var hasNSFWUpstreams: Bool {
        upstreams.contains(where: \.isNSFW)
    }

    func hasLiveAPISearch(includeNSFW: Bool = false) -> Bool {
        activeUpstreams(includeNSFW: includeNSFW).contains { up in
            switch up.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga, .vbookJS, .hentaiPark, .vaxJS, .stremioAddon, .suwayomi:
                return true
            default:
                let s = up.config["searchURL"]?.string
                    ?? up.config["searchUrl"]?.string
                    ?? up.config["search_url"]?.string
                return (s?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            }
        }
    }

    /// True if at least one upstream supports live remote search (REST/scraper `searchURL`, native Manga APIs, vBook JS, or Stremio Addon).
    var hasLiveAPISearch: Bool {
        hasLiveAPISearch(includeNSFW: true)
    }

    /// Distinct method groups present in this source (used to divide settings cleanly by method!).
    var methodGroups: [UpstreamMethodGroup] {
        var seen: [UpstreamMethodGroup] = []
        for up in upstreams {
            let g = up.kind.methodGroup
            if !seen.contains(g) { seen.append(g) }
        }
        return seen
    }

    /// True if this manifest fetches its catalog dynamically from any remote API, scraper, vBook JS, IPTV, TorrServer, or Cloud Drive upstream.
    var hasDynamicUpstream: Bool {
        upstreams.contains { $0.kind != .local && $0.kind != .directMedia }
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, title, version, updateURL, etag, passwordProtected, design, upstreams, api, mirrors, home, catalog, items
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)

        let rawName = (try? c.decodeIfPresent(String.self, forKey: .name))
            ?? (try? c.decodeIfPresent(String.self, forKey: .title))
            ?? ""
        let rawID: String = {
            if let sid = try? c.decodeIfPresent(SourceID.self, forKey: .id), !sid.rawValue.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return sid.rawValue.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if let intID = try? c.decodeIfPresent(Int.self, forKey: .id) {
                return "source.\(intID)"
            }
            let slug = rawName
                .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi"))
                .lowercased()
                .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "-", options: .regularExpression)
                .trimmingCharacters(in: CharacterSet(charactersIn: "-"))
            return slug.isEmpty ? "" : "custom.\(slug)"
        }()

        let cleanName = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawID.isEmpty || !cleanName.isEmpty else {
            throw DecodingError.keyNotFound(
                CodingKeys.id,
                DecodingError.Context(codingPath: decoder.codingPath, debugDescription: "Nguồn JSON cần có ít nhất trường 'id' hoặc 'name'.")
            )
        }
        id = SourceID(rawValue: rawID.isEmpty ? "custom.\(UUID().uuidString.prefix(8))" : rawID)
        name = cleanName.isEmpty ? id.rawValue : cleanName

        if let vStr = try? c.decodeIfPresent(String.self, forKey: .version), !vStr.isEmpty {
            version = vStr
        } else if let vInt = try? c.decodeIfPresent(Int.self, forKey: .version) {
            version = String(vInt)
        } else if let vDbl = try? c.decodeIfPresent(Double.self, forKey: .version) {
            version = String(vDbl)
        } else {
            version = "1"
        }

        if let rawUpdate = try? c.decodeIfPresent(String.self, forKey: .updateURL) {
            let trimmed = rawUpdate.trimmingCharacters(in: .whitespacesAndNewlines)
            updateURL = trimmed.isEmpty ? nil : URL(string: trimmed)
        } else {
            updateURL = try? c.decodeIfPresent(URL.self, forKey: .updateURL)
        }

        etag = try? c.decodeIfPresent(String.self, forKey: .etag)
        passwordProtected = (try? c.decodeIfPresent(Bool.self, forKey: .passwordProtected)) ?? false
        design = try? c.decodeIfPresent(SourceDesignTheme.self, forKey: .design)

        var parsedUpstreams = (try? c.decodeIfPresent([UpstreamDescriptor].self, forKey: .upstreams)) ?? []
        // Convenience top-level `"api": { "listURL": "...", "searchURL": "...", "mapping": {...} }`
        if let apiConfig = try? c.decodeIfPresent(JSONValue.self, forKey: .api), case .object(let dict) = apiConfig, !dict.isEmpty {
            parsedUpstreams.append(UpstreamDescriptor(id: "dynamic-api", kind: .rest, config: apiConfig))
        }
        upstreams = parsedUpstreams

        if let rawMirrors = try? c.decodeIfPresent([String].self, forKey: .mirrors) {
            mirrors = rawMirrors.compactMap { str in
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                return trimmed.isEmpty ? nil : URL(string: trimmed)
            }
        } else {
            mirrors = (try? c.decodeIfPresent([URL].self, forKey: .mirrors)) ?? []
        }

        home = try? c.decodeIfPresent(SDUINode.self, forKey: .home)

        if c.contains(.catalog) {
            catalog = (try c.decodeIfPresent([CatalogItem].self, forKey: .catalog)) ?? []
        } else if c.contains(.items) {
            catalog = (try c.decodeIfPresent([CatalogItem].self, forKey: .items)) ?? []
        } else {
            catalog = []
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(version, forKey: .version)
        try c.encodeIfPresent(updateURL, forKey: .updateURL)
        try c.encodeIfPresent(etag, forKey: .etag)
        try c.encode(passwordProtected, forKey: .passwordProtected)
        try c.encodeIfPresent(design, forKey: .design)
        try c.encode(upstreams, forKey: .upstreams)
        try c.encode(mirrors, forKey: .mirrors)
        try c.encodeIfPresent(home, forKey: .home)
        try c.encode(catalog, forKey: .catalog)
    }
}

struct SDUITabPage: Codable, Sendable, Equatable, Identifiable {
    var id: String
    var title: String
    var symbol: String?
    var children: [SDUINode]

    private enum CodingKeys: String, CodingKey {
        case id, title, symbol, children
    }

    init(id: String? = nil, title: String, symbol: String? = nil, children: [SDUINode]) {
        self.id = id ?? title.lowercased().replacingOccurrences(of: " ", with: "-")
        self.title = title
        self.symbol = symbol
        self.children = children
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let decodedTitle = try c.decodeIfPresent(String.self, forKey: .title) ?? "Tab"
        self.title = decodedTitle
        self.id = try c.decodeIfPresent(String.self, forKey: .id) ?? decodedTitle
        self.symbol = try c.decodeIfPresent(String.self, forKey: .symbol)
        self.children = try c.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
    }
}

indirect enum SDUINode: Codable, Sendable, Equatable {
    case vStack(children: [SDUINode], spacing: Double?)
    case hStack(children: [SDUINode], spacing: Double?)
    case zStack(children: [SDUINode])
    case scroll(axis: String, child: SDUINode)
    case glassCard(children: [SDUINode], cornerRadius: Double?)
    case text(value: String)
    case styledText(value: String, style: String?, colorHex: String?)
    case symbol(name: String)
    case mediaCard(itemID: String)
    case hero(itemIDs: [String], aspectRatio: Double?)
    case deckCarousel(itemIDs: [String])
    case editorialHeader(eyebrow: String?, title: String, subtitle: String?, align: String?)
    case sectionHeader(indexLabel: String?, title: String, subtitle: String?)
    case trackList(itemIDs: [String], showArtwork: Bool?)
    case statBar(items: [SDUIStatItem])
    case bannerCard(title: String, subtitle: String?, imageURL: String?, badge: String?, itemID: String?)
    case parallaxBanner(itemID: String, height: Double?)
    case segmentedPills(categories: [String])
    case filterSheetTrigger(label: String, tags: [String])
    case grid(columns: Int, children: [SDUINode])
    // SDUI v2 creative source-owner blocks
    case workShelf(title: String?, kind: String?, tag: String?, limit: Int?)
    case workGrid(columns: Int, kind: String?, tag: String?, limit: Int?)
    case bentoShowcase(itemIDs: [String])
    case spotlightHero(itemID: String?, height: Double?)
    case sourceTabs(tabs: [SDUITabPage])
    case continueRail(title: String?)
    case customBanner(title: String, subtitle: String?, imageURL: String?, accentHex: String?, actionItemID: String?)
    case genreStrip(genres: [String])
    case divider
    case spacer
    case unknown(type: String)

    private enum CodingKeys: String, CodingKey {
        case type, children, child, spacing, axis, cornerRadius, value, name
        case itemID, itemIDs, aspectRatio, height, categories, label, tags, columns
        case eyebrow, title, subtitle, align, indexLabel, showArtwork, items, style, colorHex, imageURL, badge
        case kind, tag, limit, tabs, accentHex, actionItemID, genres
    }

    init(from decoder: Decoder) throws {
        let box = try decoder.container(keyedBy: CodingKeys.self)
        let type = try box.decode(String.self, forKey: .type)
        switch type {
        case "vStack", "VStack":
            self = .vStack(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                spacing: try box.decodeIfPresent(Double.self, forKey: .spacing)
            )
        case "hStack", "HStack":
            self = .hStack(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                spacing: try box.decodeIfPresent(Double.self, forKey: .spacing)
            )
        case "zStack", "ZStack":
            self = .zStack(children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [])
        case "scroll", "ScrollContainer":
            let axis = try box.decodeIfPresent(String.self, forKey: .axis) ?? "horizontal"
            if let child = try box.decodeIfPresent(SDUINode.self, forKey: .child) {
                self = .scroll(axis: axis, child: child)
            } else {
                let children = try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
                self = .scroll(axis: axis, child: axis == "vertical" ? .vStack(children: children, spacing: 12) : .hStack(children: children, spacing: 12))
            }
        case "glassCard", "GlassCard":
            self = .glassCard(
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? [],
                cornerRadius: try box.decodeIfPresent(Double.self, forKey: .cornerRadius)
            )
        case "text":
            self = .text(value: try box.decodeIfPresent(String.self, forKey: .value) ?? "")
        case "styledText", "StyledText":
            self = .styledText(
                value: try box.decodeIfPresent(String.self, forKey: .value) ?? "",
                style: try box.decodeIfPresent(String.self, forKey: .style),
                colorHex: try box.decodeIfPresent(String.self, forKey: .colorHex)
            )
        case "symbol":
            self = .symbol(name: try box.decodeIfPresent(String.self, forKey: .name) ?? "circle")
        case "mediaCard", "MediaCard":
            self = .mediaCard(itemID: try box.decodeIfPresent(String.self, forKey: .itemID) ?? "")
        case "hero", "heroCarousel", "HeroCarousel":
            self = .hero(
                itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [],
                aspectRatio: try box.decodeIfPresent(Double.self, forKey: .aspectRatio)
            )
        case "deckCarousel", "DeckCarousel", "CardDeck":
            self = .deckCarousel(itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [])
        case "editorialHeader", "EditorialHeader":
            self = .editorialHeader(
                eyebrow: try box.decodeIfPresent(String.self, forKey: .eyebrow),
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                align: try box.decodeIfPresent(String.self, forKey: .align)
            )
        case "sectionHeader", "SectionHeader":
            self = .sectionHeader(
                indexLabel: try box.decodeIfPresent(String.self, forKey: .indexLabel),
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle)
            )
        case "trackList", "TrackList":
            self = .trackList(
                itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [],
                showArtwork: try box.decodeIfPresent(Bool.self, forKey: .showArtwork)
            )
        case "statBar", "StatBar":
            self = .statBar(items: try box.decodeIfPresent([SDUIStatItem].self, forKey: .items) ?? [])
        case "bannerCard", "BannerCard":
            self = .bannerCard(
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                imageURL: try box.decodeIfPresent(String.self, forKey: .imageURL),
                badge: try box.decodeIfPresent(String.self, forKey: .badge),
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID)
            )
        case "parallaxBanner", "ParallaxBanner":
            self = .parallaxBanner(
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID) ?? "",
                height: try box.decodeIfPresent(Double.self, forKey: .height)
            )
        case "segmentedPills", "SegmentedPills":
            self = .segmentedPills(categories: try box.decodeIfPresent([String].self, forKey: .categories) ?? [])
        case "filterSheetTrigger", "FilterSheetTrigger":
            self = .filterSheetTrigger(
                label: try box.decodeIfPresent(String.self, forKey: .label) ?? "Lọc",
                tags: try box.decodeIfPresent([String].self, forKey: .tags) ?? []
            )
        case "grid", "DynamicGrid":
            let cols = try box.decodeIfPresent(Int.self, forKey: .columns) ?? 2
            self = .grid(
                columns: min(6, max(1, cols)),
                children: try box.decodeIfPresent([SDUINode].self, forKey: .children) ?? []
            )
        case "workShelf", "WorkShelf":
            self = .workShelf(
                title: try box.decodeIfPresent(String.self, forKey: .title),
                kind: try box.decodeIfPresent(String.self, forKey: .kind),
                tag: try box.decodeIfPresent(String.self, forKey: .tag),
                limit: try box.decodeIfPresent(Int.self, forKey: .limit)
            )
        case "workGrid", "WorkGrid":
            let cols = try box.decodeIfPresent(Int.self, forKey: .columns) ?? 2
            self = .workGrid(
                columns: min(4, max(1, cols)),
                kind: try box.decodeIfPresent(String.self, forKey: .kind),
                tag: try box.decodeIfPresent(String.self, forKey: .tag),
                limit: try box.decodeIfPresent(Int.self, forKey: .limit)
            )
        case "bentoShowcase", "BentoShowcase":
            self = .bentoShowcase(itemIDs: try box.decodeIfPresent([String].self, forKey: .itemIDs) ?? [])
        case "spotlightHero", "SpotlightHero":
            self = .spotlightHero(
                itemID: try box.decodeIfPresent(String.self, forKey: .itemID),
                height: try box.decodeIfPresent(Double.self, forKey: .height)
            )
        case "sourceTabs", "SourceTabs":
            self = .sourceTabs(tabs: try box.decodeIfPresent([SDUITabPage].self, forKey: .tabs) ?? [])
        case "continueRail", "ContinueRail":
            self = .continueRail(title: try box.decodeIfPresent(String.self, forKey: .title))
        case "customBanner", "CustomBanner":
            self = .customBanner(
                title: try box.decodeIfPresent(String.self, forKey: .title) ?? "",
                subtitle: try box.decodeIfPresent(String.self, forKey: .subtitle),
                imageURL: try box.decodeIfPresent(String.self, forKey: .imageURL),
                accentHex: try box.decodeIfPresent(String.self, forKey: .accentHex),
                actionItemID: try box.decodeIfPresent(String.self, forKey: .actionItemID) ?? box.decodeIfPresent(String.self, forKey: .itemID)
            )
        case "genreStrip", "GenreStrip":
            self = .genreStrip(genres: try box.decodeIfPresent([String].self, forKey: .genres) ?? box.decodeIfPresent([String].self, forKey: .categories) ?? [])
        case "divider", "Divider":
            self = .divider
        case "spacer":
            self = .spacer
        default:
            self = .unknown(type: type)
        }
    }

    func encode(to encoder: Encoder) throws {
        var box = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .vStack(let children, let spacing):
            try box.encode("vStack", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(spacing, forKey: .spacing)
        case .hStack(let children, let spacing):
            try box.encode("hStack", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(spacing, forKey: .spacing)
        case .zStack(let children):
            try box.encode("zStack", forKey: .type)
            try box.encode(children, forKey: .children)
        case .scroll(let axis, let child):
            try box.encode("scroll", forKey: .type)
            try box.encode(axis, forKey: .axis)
            try box.encode(child, forKey: .child)
        case .glassCard(let children, let cornerRadius):
            try box.encode("glassCard", forKey: .type)
            try box.encode(children, forKey: .children)
            try box.encodeIfPresent(cornerRadius, forKey: .cornerRadius)
        case .text(let value):
            try box.encode("text", forKey: .type)
            try box.encode(value, forKey: .value)
        case .styledText(let value, let style, let colorHex):
            try box.encode("styledText", forKey: .type)
            try box.encode(value, forKey: .value)
            try box.encodeIfPresent(style, forKey: .style)
            try box.encodeIfPresent(colorHex, forKey: .colorHex)
        case .symbol(let name):
            try box.encode("symbol", forKey: .type)
            try box.encode(name, forKey: .name)
        case .mediaCard(let itemID):
            try box.encode("mediaCard", forKey: .type)
            try box.encode(itemID, forKey: .itemID)
        case .hero(let itemIDs, let aspectRatio):
            try box.encode("hero", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
            try box.encodeIfPresent(aspectRatio, forKey: .aspectRatio)
        case .deckCarousel(let itemIDs):
            try box.encode("deckCarousel", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
        case .editorialHeader(let eyebrow, let title, let subtitle, let align):
            try box.encode("editorialHeader", forKey: .type)
            try box.encodeIfPresent(eyebrow, forKey: .eyebrow)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(align, forKey: .align)
        case .sectionHeader(let indexLabel, let title, let subtitle):
            try box.encode("sectionHeader", forKey: .type)
            try box.encodeIfPresent(indexLabel, forKey: .indexLabel)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
        case .trackList(let itemIDs, let showArtwork):
            try box.encode("trackList", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
            try box.encodeIfPresent(showArtwork, forKey: .showArtwork)
        case .statBar(let items):
            try box.encode("statBar", forKey: .type)
            try box.encode(items, forKey: .items)
        case .bannerCard(let title, let subtitle, let imageURL, let badge, let itemID):
            try box.encode("bannerCard", forKey: .type)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(imageURL, forKey: .imageURL)
            try box.encodeIfPresent(badge, forKey: .badge)
            try box.encodeIfPresent(itemID, forKey: .itemID)
        case .parallaxBanner(let itemID, let height):
            try box.encode("parallaxBanner", forKey: .type)
            try box.encode(itemID, forKey: .itemID)
            try box.encodeIfPresent(height, forKey: .height)
        case .segmentedPills(let categories):
            try box.encode("segmentedPills", forKey: .type)
            try box.encode(categories, forKey: .categories)
        case .filterSheetTrigger(let label, let tags):
            try box.encode("filterSheetTrigger", forKey: .type)
            try box.encode(label, forKey: .label)
            try box.encode(tags, forKey: .tags)
        case .grid(let columns, let children):
            try box.encode("grid", forKey: .type)
            try box.encode(columns, forKey: .columns)
            try box.encode(children, forKey: .children)
        case .workShelf(let title, let kind, let tag, let limit):
            try box.encode("workShelf", forKey: .type)
            try box.encodeIfPresent(title, forKey: .title)
            try box.encodeIfPresent(kind, forKey: .kind)
            try box.encodeIfPresent(tag, forKey: .tag)
            try box.encodeIfPresent(limit, forKey: .limit)
        case .workGrid(let columns, let kind, let tag, let limit):
            try box.encode("workGrid", forKey: .type)
            try box.encode(columns, forKey: .columns)
            try box.encodeIfPresent(kind, forKey: .kind)
            try box.encodeIfPresent(tag, forKey: .tag)
            try box.encodeIfPresent(limit, forKey: .limit)
        case .bentoShowcase(let itemIDs):
            try box.encode("bentoShowcase", forKey: .type)
            try box.encode(itemIDs, forKey: .itemIDs)
        case .spotlightHero(let itemID, let height):
            try box.encode("spotlightHero", forKey: .type)
            try box.encodeIfPresent(itemID, forKey: .itemID)
            try box.encodeIfPresent(height, forKey: .height)
        case .sourceTabs(let tabs):
            try box.encode("sourceTabs", forKey: .type)
            try box.encode(tabs, forKey: .tabs)
        case .continueRail(let title):
            try box.encode("continueRail", forKey: .type)
            try box.encodeIfPresent(title, forKey: .title)
        case .customBanner(let title, let subtitle, let imageURL, let accentHex, let actionItemID):
            try box.encode("customBanner", forKey: .type)
            try box.encode(title, forKey: .title)
            try box.encodeIfPresent(subtitle, forKey: .subtitle)
            try box.encodeIfPresent(imageURL, forKey: .imageURL)
            try box.encodeIfPresent(accentHex, forKey: .accentHex)
            try box.encodeIfPresent(actionItemID, forKey: .actionItemID)
        case .genreStrip(let genres):
            try box.encode("genreStrip", forKey: .type)
            try box.encode(genres, forKey: .genres)
        case .divider:
            try box.encode("divider", forKey: .type)
        case .spacer:
            try box.encode("spacer", forKey: .type)
        case .unknown(let type):
            try box.encode(type, forKey: .type)
        }
    }
}

// MARK: - Work-First Grouping (Collapse Multi-Episode Series / Manga / Novels into 1 Clean Work Card)

struct CatalogWork: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var sourceID: SourceID
    var title: String
    var subtitle: String
    var kind: MediaKind
    var coverURL: String?
    var backdropURL: String?
    var synopsis: String?
    var year: String?
    var status: String?
    var rating: Double?
    var director: String?
    var author: String?
    var cast: [String]
    var genres: [String]
    var tags: [String]
    var episodes: [CatalogItem]
    var detailURL: String?

    var primaryItem: CatalogItem { episodes[0] }
    var isEpisodicSeries: Bool { episodes.count > 1 }

    var chapterCount: Int {
        if kind == .novel {
            return max(episodes.first?.chapters.count ?? 0, episodes.count)
        }
        return episodes.count
    }

    var countBadge: String? {
        switch kind {
        case .cinema, .shortFilm:
            let distinctEditions = Set(episodes.compactMap { $0.edition?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
            if distinctEditions.count > 1 {
                var maxPerEdition = 0
                for ed in distinctEditions {
                    let c = episodes.filter { $0.edition == ed }.count
                    if c > maxPerEdition { maxPerEdition = c }
                }
                if maxPerEdition <= 1 {
                    return "\(distinctEditions.count) bản"
                }
                return "\(maxPerEdition) tập · \(distinctEditions.count) bản"
            }
            return episodes.count > 1 ? "\(episodes.count) tập" : primaryItem.badge
        case .manga:
            return episodes.count > 1 ? "\(episodes.count) chương" : primaryItem.badge
        case .novel:
            let ch = chapterCount
            return ch > 1 ? "\(ch) chương" : primaryItem.badge
        case .music, .shorts:
            return primaryItem.badge
        }
    }

    /// Cinema, short films, manga, novels, and multi-track / deferred-detail audio works open `WorkDetailView` first; single playable songs & vertical shorts play immediately.
    var shouldOpenDetailView: Bool {
        switch kind {
        case .cinema, .shortFilm, .manga, .novel:
            return true
        case .music:
            if let d = detailURL, (d.hasPrefix("hentaipark://detail|") || d.hasPrefix("vbook://detail|")) {
                return true
            }
            if episodes.count > 1 { return true }
            return (primaryItem.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
                && (detailURL?.isEmpty == false)
        case .shorts:
            return false
        }
    }
}

enum CatalogWorkGrouper {
    private static let seriesSuffixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)\s*(?:[·•\-–—|:]\s*)?(?:tập|tap|chương|chuong|hồi|hoi|episode|ep\.?|chapter|ch\.?|part|phần|phan)\s*\d+.*$|\s+S\d{1,2}E\d{1,3}.*$"#
    )

    /// Strips episode / chapter suffixes (`· Tập 1`, `- Tập 02`, `Episode 1`, `Chương 3`, `S01E02`) to reveal the clean work title.
    static func normalizeSeriesTitle(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return raw }
        if let regex = seriesSuffixRegex {
            let ns = trimmed as NSString
            if let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
               match.range.location > 0 {
                let prefix = ns.substring(to: match.range.location)
                    .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "·•-–—|:")))
                if !prefix.isEmpty {
                    return prefix
                }
            }
        }
        return trimmed
    }

    static func group(items: [CatalogItem], sourceID: SourceID) -> [CatalogWork] {
        guard !items.isEmpty else { return [] }
        var order: [String] = []
        var buckets: [String: [CatalogItem]] = [:]

        for item in items {
            let key: String
            switch item.kind {
            case .cinema, .shortFilm, .manga, .novel:
                if let sid = item.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                    key = "series::\(item.kind.rawValue)::\(sid)"
                } else {
                    key = "item::\(item.id)"
                }
            case .music, .shorts:
                key = "item::\(item.id)"
            }
            if buckets[key] == nil {
                order.append(key)
                buckets[key] = [item]
            } else {
                buckets[key]?.append(item)
            }
        }

        return order.compactMap { key -> CatalogWork? in
            guard let rawGroup = buckets[key], !rawGroup.isEmpty else { return nil }
            return buildWork(from: rawGroup, sourceID: sourceID)
        }
    }

    static func work(forWorkID workID: String, in items: [CatalogItem], sourceID: SourceID) -> CatalogWork? {
        let grouped = group(items: items, sourceID: sourceID)
        if let exact = grouped.first(where: { $0.id == workID }) {
            return exact
        }
        if let containing = grouped.first(where: { $0.episodes.contains(where: { $0.id == workID }) }) {
            return containing
        }
        if let bySeries = grouped.first(where: { $0.primaryItem.seriesID == workID }) {
            return bySeries
        }
        return nil
    }

    static func buildWork(from rawGroup: [CatalogItem], sourceID: SourceID) -> CatalogWork {
        let sorted = rawGroup.sorted { lhs, rhs in
            let ls = lhs.season ?? 1
            let rs = rhs.season ?? 1
            if ls != rs { return ls < rs }
            let le = lhs.episode ?? Int.max
            let re = rhs.episode ?? Int.max
            if le != re { return le < re }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
        let first = sorted[0]
        let isSeries = sorted.count > 1 || (first.seriesID?.isEmpty == false && first.kind != .music && first.kind != .shorts)
        let workID: String = {
            if isSeries, let sid = first.seriesID?.trimmingCharacters(in: .whitespacesAndNewlines), !sid.isEmpty {
                return sid
            }
            return first.id
        }()

        let explicitSeriesTitle = sorted.compactMap { $0.seriesTitle?.trimmingCharacters(in: .whitespacesAndNewlines) }.first(where: { !$0.isEmpty })
        let title = explicitSeriesTitle ?? (sorted.count > 1 ? normalizeSeriesTitle(first.title) : first.title)

        let coverURL = sorted.compactMap(\.coverURL).first(where: { !$0.isEmpty })
        let backdropURL = sorted.compactMap(\.backdropURL).first(where: { !$0.isEmpty }) ?? coverURL
        let synopsis = sorted.compactMap(\.synopsis).first(where: { !$0.isEmpty })
        let year = sorted.compactMap(\.year).first(where: { !$0.isEmpty })
        let status = sorted.compactMap(\.status).first(where: { !$0.isEmpty })
        let director = sorted.compactMap(\.director).first(where: { !$0.isEmpty })
        let author = sorted.compactMap(\.author).first(where: { !$0.isEmpty })
        let detailURL = sorted.compactMap(\.detailURL).first(where: { !$0.isEmpty })

        let ratings = sorted.compactMap(\.rating)
        let avgRating = ratings.isEmpty ? nil : (ratings.reduce(0, +) / Double(ratings.count))

        var castSet = Set<String>()
        var cast: [String] = []
        var genreSet = Set<String>()
        var genres: [String] = []
        var tagSet = Set<String>()
        var tags: [String] = []
        for ep in sorted {
            for person in ep.cast where castSet.insert(person).inserted { cast.append(person) }
            for g in ep.genres where genreSet.insert(g).inserted { genres.append(g) }
            for t in ep.tags where tagSet.insert(t).inserted { tags.append(t) }
        }
        if genres.isEmpty {
            genres = tags.filter { $0 != first.kind.accessibilityName }
        }

        let subtitle: String = {
            if let author, !author.isEmpty { return author }
            if let director, !director.isEmpty { return director }
            if !genres.isEmpty { return genres.prefix(2).joined(separator: " · ") }
            return first.subtitle
        }()

        return CatalogWork(
            id: workID,
            sourceID: sourceID,
            title: title,
            subtitle: subtitle,
            kind: first.kind,
            coverURL: coverURL,
            backdropURL: backdropURL,
            synopsis: synopsis,
            year: year,
            status: status,
            rating: avgRating,
            director: director,
            author: author,
            cast: cast,
            genres: genres,
            tags: tags,
            episodes: sorted,
            detailURL: detailURL
        )
    }
}

enum ClipboardSourceDetector {
    static func detect(_ string: String) -> SourceManifest? {
        let cleaned = SourceImporter.sanitizeJSONInput(string)
        guard cleaned.contains("\"id\"") || cleaned.contains("\"name\""),
              cleaned.contains("\"upstreams\"") || cleaned.contains("\"catalog\"") || cleaned.contains("\"api\"") else {
            return nil
        }
        return try? SourceImporter.decode(cleaned)
    }
}

struct SourceImportDiagnosticError: LocalizedError, Equatable, Sendable {
    let reason: String
    var errorDescription: String? { reason }
}

enum SourceImporter {
    private static let fenceRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?m)^[ \t]*```(?:json|jsonc|yaml|yml)?[ \t]*\r?\n([\s\S]*?)^[ \t]*```[ \t]*$"#,
        options: [.caseInsensitive]
    )

    /// Sanitizes real-world pasted JSON from Markdown guides, iOS Notes, Safari, or TextEditor:
    /// strips UTF-8 BOM, extracts ```json fenced blocks, fixes iOS smart quotes (“ ”),
    /// removes JS-style comments without harming URLs (`https://...`), and trims trailing commas.
    static func sanitizeJSONInput(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\u{200B}", with: "")
            .replacingOccurrences(of: "\u{200C}", with: "")
            .replacingOccurrences(of: "\u{200D}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        // Extract fenced markdown block only when backticks are present (avoids multiline regex over huge raw JSON)
        if text.contains("```"),
           let fenceRegex,
           let match = fenceRegex.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
           match.numberOfRanges >= 2 {
            let inner = (text as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !inner.isEmpty {
                text = inner
            }
        }

        // Normalize iOS smart quotes (which SwiftUI TextEditor & Notes insert automatically)
        if text.contains("\u{201C}") || text.contains("\u{201D}") || text.contains("\u{201E}") || text.contains("\u{201F}")
            || text.contains("\u{00AB}") || text.contains("\u{00BB}") || text.contains("\u{2018}") || text.contains("\u{2019}") {
            text = text
                .replacingOccurrences(of: "\u{201C}", with: "\"")
                .replacingOccurrences(of: "\u{201D}", with: "\"")
                .replacingOccurrences(of: "\u{201E}", with: "\"")
                .replacingOccurrences(of: "\u{201F}", with: "\"")
                .replacingOccurrences(of: "\u{00AB}", with: "\"")
                .replacingOccurrences(of: "\u{00BB}", with: "\"")
                .replacingOccurrences(of: "\u{2018}", with: "'")
                .replacingOccurrences(of: "\u{2019}", with: "'")
        }

        // If user pasted prose + JSON object from a guide, slice from first `{` to last `}` when outer text isn't JSON/YAML
        if !text.hasPrefix("{") && !text.hasPrefix("["),
           let openIdx = text.firstIndex(of: "{"),
           let closeIdx = text.lastIndex(of: "}"),
           openIdx < closeIdx {
            let candidate = String(text[openIdx...closeIdx])
            if candidate.contains("\"") && candidate.contains(":") {
                text = candidate
            }
        }

        guard text.hasPrefix("{") || text.hasPrefix("[") else { return text }

        // Pass 1: UTF-8 byte-level string-aware `//` and `/* */` comment stripping (preserves `https://` & multibyte UTF-8)
        let bytes = Array(text.utf8)
        let bQuote: UInt8 = 0x22       // "
        let bBackslash: UInt8 = 0x5C   // \
        let bSlash: UInt8 = 0x2F       // /
        let bStar: UInt8 = 0x2A        // *
        let bComma: UInt8 = 0x2C       // ,
        let bCloseBrace: UInt8 = 0x7D  // }
        let bCloseBrack: UInt8 = 0x5D  // ]
        let bSpace: UInt8 = 0x20
        let bTab: UInt8 = 0x09
        let bLF: UInt8 = 0x0A
        let bCR: UInt8 = 0x0D

        var noComments: [UInt8] = []
        noComments.reserveCapacity(bytes.count)
        var inString = false
        var escaped = false
        var i = 0
        while i < bytes.count {
            let b = bytes[i]
            if inString {
                noComments.append(b)
                if escaped {
                    escaped = false
                } else if b == bBackslash {
                    escaped = true
                } else if b == bQuote {
                    inString = false
                }
                i += 1
                continue
            }
            if b == bQuote {
                inString = true
                noComments.append(b)
                i += 1
                continue
            }
            if b == bSlash, i + 1 < bytes.count, bytes[i + 1] == bSlash {
                i += 2
                while i < bytes.count && bytes[i] != bLF && bytes[i] != bCR {
                    i += 1
                }
                continue
            }
            if b == bSlash, i + 1 < bytes.count, bytes[i + 1] == bStar {
                i += 2
                while i + 1 < bytes.count && !(bytes[i] == bStar && bytes[i + 1] == bSlash) {
                    i += 1
                }
                i = min(bytes.count, i + 2)
                continue
            }
            if b == 0xC2, i + 1 < bytes.count, bytes[i + 1] == 0xA0 {
                noComments.append(bSpace)
                i += 2
                continue
            }
            if b == 0xE2, i + 2 < bytes.count, bytes[i + 1] == 0x80, bytes[i + 2] == 0xAF {
                noComments.append(bSpace)
                i += 3
                continue
            }
            noComments.append(b)
            i += 1
        }

        // Pass 2: UTF-8 byte-level string-aware trailing-comma removal
        var out: [UInt8] = []
        out.reserveCapacity(noComments.count)
        inString = false
        escaped = false
        i = 0
        while i < noComments.count {
            let b = noComments[i]
            if inString {
                out.append(b)
                if escaped {
                    escaped = false
                } else if b == bBackslash {
                    escaped = true
                } else if b == bQuote {
                    inString = false
                }
                i += 1
                continue
            }
            if b == bQuote {
                inString = true
                out.append(b)
                i += 1
                continue
            }
            if b == bComma {
                var look = i + 1
                while look < noComments.count && (noComments[look] == bSpace || noComments[look] == bTab || noComments[look] == bLF || noComments[look] == bCR) {
                    look += 1
                }
                if look < noComments.count && (noComments[look] == bCloseBrace || noComments[look] == bCloseBrack) {
                    i += 1
                    continue
                }
            }
            out.append(b)
            i += 1
        }
        return (String(bytes: out, encoding: .utf8) ?? text).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Fast-path decoder directly from raw UTF-8 `Data` (skips String allocation & multi-pass sanitizer on valid JSON).
    static func decode(data: Data) throws -> SourceManifest {
        guard !data.isEmpty else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn đang trống.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Slice off UTF-8 BOM (EF BB BF) so BOM-prefixed JSON files still hit the zero-copy fast path
        let jsonData: Data
        if data.count >= 3, data[data.startIndex] == 0xEF, data[data.startIndex + 1] == 0xBB, data[data.startIndex + 2] == 0xBF {
            jsonData = data.dropFirst(3)
        } else {
            jsonData = data
        }

        // Inspect first non-whitespace byte for direct zero-copy JSON decoding
        let firstByte = jsonData.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D })
        if firstByte == 0x7B { // '{'
            if let manifest = try? decoder.decode(SourceManifest.self, from: jsonData),
               !manifest.id.rawValue.isEmpty {
                return manifest
            }
        } else if firstByte == 0x5B { // '['
            if let items = try? decoder.decode([CatalogItem].self, from: jsonData), !items.isEmpty {
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: jsonData).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            }
        }

        // Fall back to sanitized text / JSONC / YAML decoding with full Vietnamese error diagnostics
        guard let text = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn không phải văn bản UTF-8 hợp lệ.")
        }
        return try decode(text)
    }

    static func decode(_ text: String) throws -> SourceManifest {
        // Zero-sanitize fast path when raw text is already clean JSON
        if let rawData = text.data(using: .utf8), !rawData.isEmpty {
            let firstByte = rawData.first(where: { $0 != 0x20 && $0 != 0x09 && $0 != 0x0A && $0 != 0x0D })
            let decoder = JSONDecoder()
            decoder.dateDecodingStrategy = .iso8601
            if firstByte == 0x7B,
               let manifest = try? decoder.decode(SourceManifest.self, from: rawData),
               !manifest.id.rawValue.isEmpty {
                return manifest
            }
            if firstByte == 0x5B,
               let items = try? decoder.decode([CatalogItem].self, from: rawData),
               !items.isEmpty {
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: rawData).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            }
        }

        let sanitized = sanitizeJSONInput(text)
        if !sanitized.hasPrefix("{") && !sanitized.hasPrefix("["),
           let converted = SimpleYAMLConverter.toJSONIfYAML(sanitized) {
            return try decodeJSON(converted)
        }
        return try decodeJSON(sanitized)
    }

    private static func decodeJSON(_ text: String) throws -> SourceManifest {
        guard let data = text.data(using: .utf8), !data.isEmpty else {
            throw SourceImportDiagnosticError(reason: "Nội dung nguồn đang trống hoặc không phải UTF-8 hợp lệ.")
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601

        // Support pasting a bare `[CatalogItem]` JSON array directly
        if text.hasPrefix("[") {
            do {
                let items = try decoder.decode([CatalogItem].self, from: data)
                guard !items.isEmpty else {
                    throw SourceImportDiagnosticError(reason: "Danh sách mục JSON đang trống.")
                }
                return SourceManifest(
                    id: SourceID(rawValue: "custom.list.\(StableHash.sha256Hex(of: text).prefix(12))"),
                    name: "Nguồn JSON (\(items.count) mục)",
                    version: "1.0",
                    catalog: items
                )
            } catch let err as SourceImportDiagnosticError {
                throw err
            } catch {
                throw SourceImportDiagnosticError(reason: describeDecodingError(error))
            }
        }

        do {
            let manifest = try decoder.decode(SourceManifest.self, from: data)
            guard !manifest.id.rawValue.isEmpty else {
                throw SourceImportDiagnosticError(reason: "Thiếu trường 'id' hoặc 'name' trong manifest nguồn.")
            }
            return manifest
        } catch let err as SourceImportDiagnosticError {
            if let nuvio = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data) {
                return nuvio
            }
            throw err
        } catch {
            if let nuvio = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data) {
                return nuvio
            }
            throw SourceImportDiagnosticError(reason: describeDecodingError(error))
        }
    }

    private static func describeDecodingError(_ error: Error) -> String {
        if let dec = error as? DecodingError {
            switch dec {
            case .keyNotFound(let key, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                let loc = path.isEmpty ? "gốc JSON" : path
                return "Thiếu trường bắt buộc '\(key.stringValue)' tại \(loc)."
            case .typeMismatch(let expected, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                return "Sai kiểu dữ liệu tại '\(path.isEmpty ? "gốc" : path)' (cần kiểu \(expected))."
            case .valueNotFound(_, let ctx):
                let path = ctx.codingPath.map(\.stringValue).joined(separator: ".")
                return "Giá trị bị null không hợp lệ tại '\(path)'."
            case .dataCorrupted(let ctx):
                if let underlying = ctx.underlyingError as NSError? {
                    let msg = underlying.userInfo["NSDebugDescription"] as? String ?? underlying.localizedDescription
                    return "Lỗi cú pháp JSON: \(msg)"
                }
                return "Lỗi cú pháp JSON: \(ctx.debugDescription)"
            @unknown default:
                return "Không thể phân tích JSON nguồn: \(dec.localizedDescription)"
            }
        }
        return "Không thể phân tích nguồn: \(error.localizedDescription)"
    }

    static func importRawJSON(_ text: String) throws -> SourceManifest { try decode(text) }

    static func importQRPayload(_ payload: String) throws -> SourceManifest {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") || trimmed.contains("```") {
            return try decode(trimmed)
        }
        if let data = Data(base64Encoded: trimmed), let text = String(data: data, encoding: .utf8) {
            return try decode(text)
        }
        throw SourceImportDiagnosticError(reason: "Mã QR không chứa dữ liệu nguồn Meine hợp lệ.")
    }

    static func importFile(_ url: URL) throws -> SourceManifest {
        let accessing = url.startAccessingSecurityScopedResource()
        defer { if accessing { url.stopAccessingSecurityScopedResource() } }
        let data = try Data(contentsOf: url)
        guard let text = String(data: data, encoding: .utf8) else {
            throw SourceImportDiagnosticError(reason: "Không đọc được tệp dưới dạng văn bản UTF-8.")
        }
        return try decode(text)
    }
}

/// Lightweight YAML front-loader for flat key-value Meine manifests.
enum SimpleYAMLConverter {
    static func toJSONIfYAML(_ text: String) -> String? {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        var dict: [String: Any] = [:]
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.isEmpty || line.hasPrefix("#") { continue }
            guard let colon = line.firstIndex(of: ":") else { return nil }
            let key = String(line[..<colon]).trimmingCharacters(in: .whitespaces)
            var value = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            if value.hasPrefix("\"") && value.hasSuffix("\"") && value.count >= 2 {
                value = String(value.dropFirst().dropLast())
            }
            if value == "true" {
                dict[key] = true
            } else if value == "false" {
                dict[key] = false
            } else if value == "[]" {
                dict[key] = [Any]()
            } else if !value.isEmpty {
                dict[key] = value
            }
        }
        guard dict["id"] != nil || dict["name"] != nil else { return nil }
        if dict["id"] == nil, let n = dict["name"] as? String {
            dict["id"] = "yaml.\(StableHash.sha256Hex(of: n).prefix(12))"
        }
        if dict["name"] == nil, let i = dict["id"] as? String {
            dict["name"] = i
        }
        if dict["upstreams"] == nil { dict["upstreams"] = [Any]() }
        if dict["mirrors"] == nil { dict["mirrors"] = [Any]() }
        if dict["catalog"] == nil { dict["catalog"] = [Any]() }
        guard let data = try? JSONSerialization.data(withJSONObject: dict),
              let json = String(data: data, encoding: .utf8) else { return nil }
        return json
    }
}

/// Pairs media entries with sidecar lyrics (`.lrc`, `.elrc`, `.lrcx`, `.yrc`, `.krc`, `.qrc`, `.ttml`, `.xml`),
/// subtitles (`.srt`, `.ass`, `.ssa`, `.vtt`, `.sbv`, `.smi`, `.sami`, `.sub`, `.dfxp`), and cover artwork
/// so sidecar files never appear as standalone cards.
enum MediaFolderGrouper {
    static let lyricSidecarExts: Set<String> = ["lrc", "elrc", "lrcx", "ttml", "xml", "yrc", "krc", "qrc"]
    static let subtitleSidecarExts: Set<String> = ["srt", "ass", "ssa", "vtt", "sbv", "smi", "sami", "sub", "dfxp"]
    static let coverSidecarExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "gif", "bmp", "tiff", "tif"]
    private static let doubleAudioExts: [String] = [".m4a", ".mp3", ".flac", ".wav", ".aac", ".alac", ".ogg", ".oga", ".opus", ".aiff", ".aif", ".wma", ".ape", ".wv", ".mka", ".caf"]

    /// Priority rank when multiple lyric files exist for the same track (word-synced formats outrank plain LRC).
    static func lyricFormatPriority(_ ext: String) -> Int {
        switch ext.lowercased() {
        case "ttml", "xml": return 6
        case "yrc": return 5
        case "qrc": return 5
        case "krc": return 5
        case "elrc", "lrcx": return 4
        case "lrc": return 3
        case "ass", "ssa": return 2
        case "srt", "vtt": return 1
        default: return 0
        }
    }

    struct RemoteFileEntry: Sendable, Hashable {
        var id: String
        var filename: String
        var url: String
        var mirrorURL: String?
        var subfolder: String? = nil
        var thumbnailURL: String? = nil
    }

    static func normalizedStem(_ filename: String) -> String {
        var base = (filename as NSString).deletingPathExtension
            .precomposedStringWithCanonicalMapping
            .trimmingCharacters(in: .whitespacesAndNewlines)
        // Strip double audio extensions on sidecars (e.g. "Song.m4a.lrc" -> "Song")
        let lowerAfterExt = base.lowercased()
        for aExt in doubleAudioExts {
            if lowerAfterExt.hasSuffix(aExt), base.count > aExt.count {
                base = String(base.dropLast(aExt.count))
                break
            }
        }
        // Strip common sidecar language/mode suffixes like ".vi", ".en", ".synced", ".karaoke"
        let lower = base.lowercased()
        for suffix in [".vi", ".vie", ".vn", ".en", ".eng", ".synced", ".sync", ".lyrics", ".lyric", ".karaoke", " (synced)", " [lrc]"] {
            if lower.hasSuffix(suffix), base.count > suffix.count {
                base = String(base.dropLast(suffix.count))
                break
            }
        }
        return normalizedStemSuffixPass(base)
    }

    private static let whitespaceRegex = try? NSRegularExpression(pattern: #"\s+"#)
    private static let discPrefixRegex = try? NSRegularExpression(pattern: #"^\d{1,2}[-.]\d{1,3}(?:[\s]*[._–—-]+[\s]*|\s+)"#)
    private static let bracketPrefixRegex = try? NSRegularExpression(pattern: #"^[\[\(]\d{1,3}[\]\)]\s*"#)
    private static let sepPrefixRegex = try? NSRegularExpression(pattern: #"^\d{1,3}[\s]*[._–—-]+[\s]*"#)
    private static let twoDigitSpaceRegex = try? NSRegularExpression(pattern: #"^\d{2,3}\s+"#)
    private static let twoDigitSepRegex = try? NSRegularExpression(pattern: #"^\d{2,3}(?:[\s]*[._–—-]+[\s]*|\s+)"#)
    private static let bracketNoiseRegex = try? NSRegularExpression(pattern: #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#)
    private static let nonAlnumRegex = try? NSRegularExpression(pattern: #"[^\p{L}\p{N}]+"#)
    private static let htmlEntityRegex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#)

    private static func regexReplace(_ text: String, regex: NSRegularExpression?, with template: String) -> String {
        guard let regex else { return text }
        let ns = text as NSString
        return regex.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    private static func normalizedStemSuffixPass(_ base: String) -> String {
        let step = base
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‘", with: "'")
            .replacingOccurrences(of: "–", with: "-")
            .replacingOccurrences(of: "—", with: "-")
            .replacingOccurrences(of: "_", with: " ")
        return regexReplace(step, regex: whitespaceRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
    }

    /// Secondary stem with leading disc/track numbers stripped ("1-01 Song" / "01 - Song" / "01 Nxde" -> "song" / "nxde")
    /// while preserving single-digit song titles like "0 ai nghĩ".
    static func strippedTrackPrefixStem(_ stem: String) -> String {
        // Disc-track prefixes like "1-01 ", "01-02 - ", "1.01 "
        let noDisc = regexReplace(stem, regex: discPrefixRegex, with: "")
        if noDisc != stem, !noDisc.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return noDisc.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Bracketed track prefixes like "[01] Song", "(01) Song"
        let noBracket = regexReplace(stem, regex: bracketPrefixRegex, with: "")
        if noBracket != stem, !noBracket.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return noBracket.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Standard "01 - Title" / "1. Title"
        let withSep = regexReplace(stem, regex: sepPrefixRegex, with: "")
        if withSep != stem, !withSep.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return withSep.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // Two-digit space prefix "01 Nxde" -> "nxde" (never strips single-digit "0 ai nghĩ")
        let twoDigit = regexReplace(stem, regex: twoDigitSpaceRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return twoDigit.isEmpty ? stem : twoDigit
    }

    /// Strips parenthetical/bracketed quality or version tags like "(Official Audio)", "[FLAC]", "(feat. ...)" for fuzzy matching.
    static func strippedBracketNoise(_ text: String) -> String {
        let withoutBrackets = regexReplace(text, regex: bracketNoiseRegex, with: "")
        let cleaned = regexReplace(withoutBrackets, regex: whitespaceRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? text : cleaned
    }

    /// Punctuation-insensitive, diacritic-folded key for resilient cross-platform filename pairing (macOS NFD vs Drive NFC).
    static func foldedAlphanumericKey(_ text: String) -> String {
        let base = text
            .precomposedStringWithCanonicalMapping
            .folding(options: [.diacriticInsensitive, .caseInsensitive, .widthInsensitive], locale: Locale(identifier: "vi"))
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        return regexReplace(base, regex: nonAlnumRegex, with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Generates all prioritized canonical matching keys for a filename (exact -> prefix-stripped -> title-only -> bracket-stripped -> folded).
    static func matchKeys(for filename: String) -> (strict: [String], fuzzy: [String]) {
        let stem = normalizedStem(filename)
        let stripped = strippedTrackPrefixStem(stem)
        let noBrackets = strippedBracketNoise(stripped)

        var strict: [String] = []
        func addStrict(_ k: String) {
            let clean = k.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty, !strict.contains(clean) { strict.append(clean) }
        }
        addStrict(stem)
        addStrict(stripped)
        addStrict(noBrackets)

        // If "Artist - Title" or "Title - Artist", also index the split components when unambiguous (>= 3 chars)
        let split = splitArtistAndTitle(stripped)
        if split.artist != nil {
            let tClean = strippedBracketNoise(split.title.lowercased())
            if tClean.count >= 3 { addStrict(tClean) }
            if let artClean = split.artist?.lowercased(), artClean.count >= 3 {
                // Also support reversed naming ("Title - Artist.lrc" vs "Artist - Title.m4a")
                addStrict("\(tClean) - \(artClean)")
            }
        }

        var fuzzy: [String] = []
        for s in strict {
            let f = foldedAlphanumericKey(s)
            if f.count >= 2, !fuzzy.contains(f) {
                fuzzy.append(f)
            }
        }
        return (strict, fuzzy)
    }

    private static func stripTwoDigitTrackPrefix(_ text: String) -> String {
        let noDisc = regexReplace(text, regex: discPrefixRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let candidate = noDisc.isEmpty ? text : noDisc
        let stripped = regexReplace(candidate, regex: twoDigitSepRegex, with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? candidate : stripped
    }

    static func splitArtistAndTitle(_ rawBase: String) -> (artist: String?, title: String) {
        let decoded = decodeHTMLEntities(rawBase).trimmingCharacters(in: .whitespacesAndNewlines)
        for sep in [" – ", " — ", " - "] {
            if let range = decoded.range(of: sep) {
                let left = String(decoded[..<range.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
                let right = stripTwoDigitTrackPrefix(String(decoded[range.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines))
                if !left.isEmpty, !right.isEmpty, left.count <= 60 {
                    // Avoid mistaking numeric disc/track prefix ("01 - Song" / "1-01 - Song") for artist
                    if left.allSatisfy({ $0.isNumber || $0 == "." || $0 == "-" }) {
                        return (nil, right)
                    }
                    return (left, right)
                }
            }
        }
        // Strip leading two-digit album track number ("01 Nxde" -> "Nxde") without touching single-digit titles like "0 AI NGHĨ"
        return (nil, stripTwoDigitTrackPrefix(decoded))
    }

    static func decodeHTMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var out = text
        for _ in 0..<3 {
            let before = out
            out = out
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&#39;", with: "'")
                .replacingOccurrences(of: "&apos;", with: "'")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&nbsp;", with: " ")
            if out.contains("&#"), let regex = htmlEntityRegex {
                let matches = regex.matches(in: out, range: NSRange(location: 0, length: (out as NSString).length)).reversed()
                for match in matches where match.numberOfRanges >= 2 {
                    let ns = out as NSString
                    let codeStr = ns.substring(with: match.range(at: 1))
                    let scalarVal: UInt32? = codeStr.lowercased().hasPrefix("x")
                        ? UInt32(codeStr.dropFirst(), radix: 16)
                        : UInt32(codeStr, radix: 10)
                    if let val = scalarVal, let scalar = UnicodeScalar(val) {
                        out = ns.replacingCharacters(in: match.range, with: String(Character(scalar)))
                    }
                }
            }
            if out == before { break }
        }
        return out
    }

    private static let sidecarOnlyFolderNames: Set<String> = [
        "lyrics", "lyric", "lrc", "sub", "subs", "subtitle", "subtitles",
        "phu de", "phụ đề", "vietsub", "cover", "covers", "artwork", "poster", "posters", "art"
    ]

    private static let genericVideoFilenames: Set<String> = [
        "movie", "full", "video", "film", "phim", "index", "main", "stream",
        "1080p", "720p", "480p", "2160p", "4k", "hd", "fhd", "vietsub", "raw", "bd", "bluray"
    ]

    private static func normalizeSubfolderPath(_ raw: String?) -> String {
        guard let raw else { return "" }
        let parts = raw
            .replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map { decodeHTMLEntities(String($0)).trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        return parts.joined(separator: "/")
    }

    private static func parentFolderPath(_ normalizedPath: String) -> String {
        guard !normalizedPath.isEmpty else { return "" }
        var parts = normalizedPath.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        guard parts.count > 1 else { return "" }
        parts.removeLast()
        return parts.joined(separator: "/")
    }

    private static func leafFolderName(_ normalizedPath: String) -> String? {
        guard !normalizedPath.isEmpty else { return nil }
        return normalizedPath.split(separator: "/", omittingEmptySubsequences: true).last.map(String.init)
    }

    private static func isSidecarOnlyFolder(_ normalizedPath: String) -> Bool {
        guard let leaf = leafFolderName(normalizedPath)?.lowercased().precomposedStringWithCanonicalMapping else {
            return false
        }
        return sidecarOnlyFolderNames.contains(leaf)
    }

    static func group(
        entries: [RemoteFileEntry],
        seriesID: String,
        sourceLabel: String
    ) -> [CatalogItem] {
        guard !entries.isEmpty else { return [] }

        // 1. Partition entries by normalized subfolder path, folding sidecar-only folders (e.g. `Lyrics/`, `Subs/`) up into their parent folder.
        var buckets: [String: [RemoteFileEntry]] = [:]
        var bucketOrder: [String] = []

        for rawEntry in entries {
            var entry = rawEntry
            entry.filename = decodeHTMLEntities(rawEntry.filename)
            let ext = (entry.filename as NSString).pathExtension.lowercased()
            var folderKey = normalizeSubfolderPath(entry.subfolder)

            let isSidecarFile = lyricSidecarExts.contains(ext)
                || subtitleSidecarExts.contains(ext)
                || coverSidecarExts.contains(ext)
                || ext == "txt"
            if isSidecarFile && isSidecarOnlyFolder(folderKey) {
                folderKey = parentFolderPath(folderKey)
            }

            if buckets[folderKey] == nil {
                bucketOrder.append(folderKey)
            }
            buckets[folderKey, default: []].append(entry)
        }

        bucketOrder.sort { lhs, rhs in
            if lhs.isEmpty != rhs.isEmpty { return lhs.isEmpty }
            return lhs.localizedStandardCompare(rhs) == .orderedAscending
        }

        // Collect optional root-level folder cover as a fallback if a subfolder has none.
        var rootFolderCover: RemoteFileEntry? = nil
        if let rootEntries = buckets[""] {
            for e in rootEntries {
                let ext = (e.filename as NSString).pathExtension.lowercased()
                if coverSidecarExts.contains(ext) {
                    let stem = normalizedStem(e.filename)
                    if stem == "cover" || stem == "folder" || stem == "poster" || stem == "artwork" || stem == "front" {
                        rootFolderCover = e
                        break
                    }
                }
            }
        }

        var allItems: [CatalogItem] = []
        allItems.reserveCapacity(entries.count)

        for folderKey in bucketOrder {
            guard let bucketEntries = buckets[folderKey], !bucketEntries.isEmpty else { continue }
            let leafName = leafFolderName(folderKey)
            let parentPath = parentFolderPath(folderKey)
            let parentName = leafFolderName(parentPath)

            let grouped = groupSingleBucket(
                entries: bucketEntries,
                folderKey: folderKey,
                leafFolderName: leafName,
                parentFolderName: parentName,
                rootSeriesID: seriesID,
                sourceLabel: sourceLabel,
                fallbackCover: folderKey.isEmpty ? nil : rootFolderCover
            )
            allItems.append(contentsOf: grouped)
        }

        return allItems
    }

    /// Incremental O(bucket) grouper used during recursive cloud/Drive scans so each completed subfolder
    /// re-groups ONLY its dirty bucket instead of re-parsing and hashing all accumulated files repeatedly.
    struct IncrementalSession: Sendable {
        let seriesID: String
        let sourceLabel: String
        private var buckets: [String: [RemoteFileEntry]] = [:]
        private var groupedByBucket: [String: [CatalogItem]] = [:]
        private var dirtyBuckets: Set<String> = []
        private var rootFolderCover: RemoteFileEntry? = nil

        init(seriesID: String, sourceLabel: String) {
            self.seriesID = seriesID
            self.sourceLabel = sourceLabel
        }

        mutating func ingest(_ rawEntries: [RemoteFileEntry]) -> Bool {
            var changed = false
            for rawEntry in rawEntries {
                var entry = rawEntry
                entry.filename = MediaFolderGrouper.decodeHTMLEntities(rawEntry.filename)
                let ext = (entry.filename as NSString).pathExtension.lowercased()
                var folderKey = MediaFolderGrouper.normalizeSubfolderPath(entry.subfolder)
                let isSidecar = MediaFolderGrouper.lyricSidecarExts.contains(ext)
                    || MediaFolderGrouper.subtitleSidecarExts.contains(ext)
                    || MediaFolderGrouper.coverSidecarExts.contains(ext)
                    || ext == "txt"
                if isSidecar && MediaFolderGrouper.isSidecarOnlyFolder(folderKey) {
                    folderKey = MediaFolderGrouper.parentFolderPath(folderKey)
                }

                var list = buckets[folderKey] ?? []
                if let existingIdx = list.firstIndex(where: { $0.id == entry.id }) {
                    let existing = list[existingIdx]
                    if entry.filename.count > existing.filename.count || (existing.subfolder == nil && entry.subfolder != nil) {
                        list[existingIdx] = entry
                        buckets[folderKey] = list
                        dirtyBuckets.insert(folderKey)
                        changed = true
                    }
                } else {
                    list.append(entry)
                    buckets[folderKey] = list
                    dirtyBuckets.insert(folderKey)
                    changed = true
                }

                if folderKey.isEmpty && MediaFolderGrouper.coverSidecarExts.contains(ext) {
                    let stem = MediaFolderGrouper.normalizedStem(entry.filename)
                    if stem == "cover" || stem == "folder" || stem == "poster" || stem == "artwork" || stem == "front" {
                        if rootFolderCover == nil {
                            rootFolderCover = entry
                            // Refresh non-root buckets lazily when a root poster appears
                            for k in buckets.keys where !k.isEmpty {
                                dirtyBuckets.insert(k)
                            }
                        }
                    }
                }
            }
            return changed
        }

        mutating func flushGroupedItems() -> [CatalogItem] {
            if !dirtyBuckets.isEmpty {
                let toProcess = dirtyBuckets
                dirtyBuckets.removeAll()
                for folderKey in toProcess {
                    guard let bucketEntries = buckets[folderKey], !bucketEntries.isEmpty else {
                        groupedByBucket.removeValue(forKey: folderKey)
                        continue
                    }
                    let leafName = MediaFolderGrouper.leafFolderName(folderKey)
                    let parentPath = MediaFolderGrouper.parentFolderPath(folderKey)
                    let parentName = MediaFolderGrouper.leafFolderName(parentPath)
                    groupedByBucket[folderKey] = MediaFolderGrouper.groupSingleBucket(
                        entries: bucketEntries,
                        folderKey: folderKey,
                        leafFolderName: leafName,
                        parentFolderName: parentName,
                        rootSeriesID: seriesID,
                        sourceLabel: sourceLabel,
                        fallbackCover: folderKey.isEmpty ? nil : rootFolderCover
                    )
                }
            }
            let sortedKeys = groupedByBucket.keys.sorted { lhs, rhs in
                if lhs.isEmpty != rhs.isEmpty { return lhs.isEmpty }
                return lhs.localizedStandardCompare(rhs) == .orderedAscending
            }
            var out: [CatalogItem] = []
            for key in sortedKeys {
                if let chunk = groupedByBucket[key] {
                    out.append(contentsOf: chunk)
                }
            }
            return out
        }
    }

    private static func groupSingleBucket(
        entries: [RemoteFileEntry],
        folderKey: String,
        leafFolderName: String?,
        parentFolderName: String?,
        rootSeriesID: String,
        sourceLabel: String,
        fallbackCover: RemoteFileEntry?
    ) -> [CatalogItem] {
        var lyricsByStrict: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var lyricsByFuzzy: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var subsByStrict: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var subsByFuzzy: [String: [(entry: RemoteFileEntry, ext: String)]] = [:]
        var coverByStrict: [String: RemoteFileEntry] = [:]
        var allImages: [RemoteFileEntry] = []
        var folderCover: RemoteFileEntry?
        var txtCandidates: [RemoteFileEntry] = []
        var primaries: [(entry: RemoteFileEntry, ext: String, kind: MediaKind)] = []

        func appendSidecar(
            _ map: inout [String: [(entry: RemoteFileEntry, ext: String)]],
            key: String,
            entry: RemoteFileEntry,
            ext: String
        ) {
            guard !key.isEmpty else { return }
            var bucket = map[key] ?? []
            if !bucket.contains(where: { $0.entry.url == entry.url }) {
                bucket.append((entry, ext))
                bucket.sort {
                    let p0 = lyricFormatPriority($0.ext)
                    let p1 = lyricFormatPriority($1.ext)
                    if p0 != p1 { return p0 > p1 }
                    return $0.entry.filename < $1.entry.filename
                }
                map[key] = bucket
            }
        }

        for entry in entries {
            let ext = (entry.filename as NSString).pathExtension.lowercased()

            if lyricSidecarExts.contains(ext) {
                let keys = matchKeys(for: entry.filename)
                for k in keys.strict { appendSidecar(&lyricsByStrict, key: k, entry: entry, ext: ext) }
                for k in keys.fuzzy { appendSidecar(&lyricsByFuzzy, key: k, entry: entry, ext: ext) }
                continue
            }
            if subtitleSidecarExts.contains(ext) {
                let keys = matchKeys(for: entry.filename)
                for k in keys.strict { appendSidecar(&subsByStrict, key: k, entry: entry, ext: ext) }
                for k in keys.fuzzy { appendSidecar(&subsByFuzzy, key: k, entry: entry, ext: ext) }
                continue
            }
            if coverSidecarExts.contains(ext) {
                allImages.append(entry)
                let stem = normalizedStem(entry.filename)
                if stem == "cover" || stem == "folder" || stem == "poster" || stem == "artwork" || stem == "front" {
                    folderCover = entry
                } else {
                    let keys = matchKeys(for: entry.filename)
                    for k in keys.strict {
                        if coverByStrict[k] == nil { coverByStrict[k] = entry }
                    }
                }
                continue
            }
            if ext == "txt" {
                txtCandidates.append(entry)
                continue
            }

            let kind: MediaKind
            if LocalFolderScanner.audioExts.contains(ext) {
                kind = .music
            } else if LocalFolderScanner.comicArchiveExts.contains(ext) {
                kind = .manga
            } else if LocalFolderScanner.novelExts.contains(ext) {
                kind = .novel
            } else if LocalFolderScanner.videoExts.contains(ext) {
                kind = .cinema
            } else {
                continue
            }
            primaries.append((entry, ext, kind))
        }

        // Pair `.txt` files that match a music track as lyric sidecars; expose unmatched `.txt` files as novels.
        if !txtCandidates.isEmpty {
            var musicStrictKeys = Set<String>()
            var musicFuzzyKeys = Set<String>()
            for row in primaries where row.kind == .music {
                let mk = matchKeys(for: row.entry.filename)
                musicStrictKeys.formUnion(mk.strict)
                musicFuzzyKeys.formUnion(mk.fuzzy)
            }
            for txt in txtCandidates {
                let keys = matchKeys(for: txt.filename)
                let matchesMusic = keys.strict.contains(where: { musicStrictKeys.contains($0) })
                    || keys.fuzzy.contains(where: { musicFuzzyKeys.contains($0) })
                if matchesMusic {
                    for k in keys.strict { appendSidecar(&lyricsByStrict, key: k, entry: txt, ext: "lrc") }
                    for k in keys.fuzzy { appendSidecar(&lyricsByFuzzy, key: k, entry: txt, ext: "lrc") }
                } else {
                    primaries.append((txt, "txt", .novel))
                }
            }
        }

        // Scoped seriesID for this subfolder bucket
        let subHash: String? = folderKey.isEmpty ? nil : String(StableHash.sha256Hex(of: folderKey.lowercased()).prefix(10))
        let scopedSeriesBase: String = subHash.map { "\(rootSeriesID)::sub::\($0)" } ?? rootSeriesID

        // If folder only had images (or images + info/readme .txt files on Google Drive), expose as a manga chapter item
        if allImages.count >= 2 && (primaries.isEmpty || primaries.allSatisfy { $0.ext == "txt" }) {
            var uniqueByID: [String: RemoteFileEntry] = [:]
            for v in allImages { uniqueByID[v.id] = v }
            let pages = uniqueByID.values.sorted {
                $0.filename.localizedStandardCompare($1.filename) == .orderedAscending
            }
            let parsedLeaf = leafFolderName.map { LocalFolderScanner.parseFilename($0) }
            let mangaSeriesID: String
            let mangaSeriesTitle: String?
            if let parentFolderName, !parentFolderName.isEmpty {
                let pHash = String(StableHash.sha256Hex(of: parentFolderPath(folderKey).lowercased()).prefix(10))
                mangaSeriesID = "\(rootSeriesID)::sub::\(pHash)"
                mangaSeriesTitle = parentFolderName
            } else {
                mangaSeriesID = scopedSeriesBase
                mangaSeriesTitle = leafFolderName
            }
            return [CatalogItem(
                id: "\(scopedSeriesBase)-manga",
                title: leafFolderName ?? sourceLabel,
                subtitle: "\(pages.count) trang",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: folderCover?.url ?? pages.first?.url,
                badge: "\(pages.count)p",
                pageURLs: pages.map(\.url),
                seriesID: mangaSeriesID,
                seriesTitle: mangaSeriesTitle,
                episode: parsedLeaf?.episode
            )]
        }

        guard !primaries.isEmpty else { return [] }

        // Sort primaries naturally: for cinema/episodes put Season+Episode ascending first, Specials after numbered, then natural filename order.
        let parsedByID: [String: LocalFolderScanner.ParsedFilename] = Dictionary(
            uniqueKeysWithValues: primaries.map { ($0.entry.id, LocalFolderScanner.parseFilename($0.entry.filename)) }
        )
        primaries.sort { lhs, rhs in
            if lhs.kind == .cinema && rhs.kind == .cinema {
                let pl = parsedByID[lhs.entry.id]
                let pr = parsedByID[rhs.entry.id]
                let lRank = (pl?.isSpecial == true && pl?.episode == nil) ? 1 : 0
                let rRank = (pr?.isSpecial == true && pr?.episode == nil) ? 1 : 0
                if lRank != rRank { return lRank < rRank }
                let ls = pl?.season ?? 0
                let rs = pr?.season ?? 0
                if ls != rs { return ls < rs }
                if let le = pl?.episode, let re = pr?.episode, le != re {
                    return le < re
                }
                if (pl?.episode != nil) != (pr?.episode != nil) {
                    return pl?.episode != nil
                }
            }
            return lhs.entry.filename.localizedStandardCompare(rhs.entry.filename) == .orderedAscending
        }

        let musicTotal = primaries.filter { $0.kind == .music }.count
        let cinemaTotal = primaries.filter { $0.kind == .cinema }.count
        // Determine whether root-level videos belong to the same episodic series vs unrelated standalone movies.
        let rootVideosAreEpisodic: Bool = {
            guard folderKey.isEmpty, cinemaTotal > 1 else { return false }
            let cinemaRows = primaries.filter { $0.kind == .cinema }
            let withEpisode = cinemaRows.filter { parsedByID[$0.entry.id]?.episode != nil || parsedByID[$0.entry.id]?.season != nil }.count
            return withEpisode * 2 >= cinemaTotal
        }()

        var musicIndex = 0
        let effectiveFolderCover = folderCover ?? fallbackCover

        return primaries.map { row in
            let base = (row.entry.filename as NSString).deletingPathExtension
            let keys = matchKeys(for: row.entry.filename)

            // Collect ALL matching lyric/subtitle files for music tracks (strict keys first, then fuzzy NFC/NFD fallback!)
            var allMusicSidecars: [(entry: RemoteFileEntry, ext: String)] = []
            if row.kind == .music {
                var seenURLs = Set<String>()
                var orderedBuckets: [[(entry: RemoteFileEntry, ext: String)]] = []
                for k in keys.strict {
                    if let hit = lyricsByStrict[k] { orderedBuckets.append(hit) }
                }
                for k in keys.strict {
                    if let hit = subsByStrict[k] { orderedBuckets.append(hit) }
                }
                if orderedBuckets.isEmpty {
                    for k in keys.fuzzy {
                        if let hit = lyricsByFuzzy[k] { orderedBuckets.append(hit) }
                    }
                    for k in keys.fuzzy {
                        if let hit = subsByFuzzy[k] { orderedBuckets.append(hit) }
                    }
                }
                for bucket in orderedBuckets {
                    for item in bucket where seenURLs.insert(item.entry.url).inserted {
                        allMusicSidecars.append(item)
                    }
                }
                allMusicSidecars.sort {
                    let p0 = lyricFormatPriority($0.ext)
                    let p1 = lyricFormatPriority($1.ext)
                    if p0 != p1 { return p0 > p1 }
                    return $0.entry.filename < $1.entry.filename
                }
            }

            let matchedLyric = allMusicSidecars.first
            let lyricOptions: [LyricTrackOption] = allMusicSidecars.map { pair in
                let fmt = LyricParser.formatFromFilename(pair.entry.filename) ?? .lrc
                let nameNoExt = (pair.entry.filename as NSString).deletingPathExtension.lowercased()
                let suffixTag: String
                if nameNoExt.hasSuffix(".vi") || nameNoExt.hasSuffix(".vie") {
                    suffixTag = " (VI)"
                } else if nameNoExt.hasSuffix(".en") || nameNoExt.hasSuffix(".eng") {
                    suffixTag = " (EN)"
                } else {
                    suffixTag = ""
                }
                return LyricTrackOption(
                    id: "remote:\(pair.entry.id)",
                    label: "\(fmt.badge)\(suffixTag) · \(sourceLabel)",
                    formatRaw: fmt.rawValue,
                    url: pair.entry.url,
                    inlineText: nil,
                    isEmbedded: false
                )
            }

            let matchedSub: (entry: RemoteFileEntry, ext: String)? = {
                guard row.kind == .cinema else { return nil }
                for k in keys.strict {
                    if let hit = subsByStrict[k]?.first { return hit }
                }
                for k in keys.fuzzy {
                    if let hit = subsByFuzzy[k]?.first { return hit }
                }
                return nil
            }()

            let matchedCover: RemoteFileEntry? = {
                for k in keys.strict {
                    if let hit = coverByStrict[k] { return hit }
                }
                return effectiveFolderCover
            }()

            var tags: [String] = [row.kind.accessibilityName]
            for sc in allMusicSidecars {
                let fmt = LyricParser.formatFromFilename(sc.entry.filename)
                let tag = fmt?.badge ?? sc.ext.uppercased()
                if !tag.isEmpty && !tags.contains(tag) {
                    tags.append(tag)
                }
            }
            if matchedSub != nil { tags.append("SUB") }

            var artist: String? = nil
            var album: String? = nil
            var cleanTitle = base
            var subtitle = sourceLabel
            var season: Int? = nil
            var ep: Int? = nil
            var epTotal: Int? = nil
            var resolvedSeriesID: String? = nil
            var resolvedSeriesTitle: String? = nil

            if row.kind == .music {
                musicIndex += 1
                ep = musicIndex
                epTotal = musicTotal
                let split = splitArtistAndTitle(base)
                artist = split.artist
                album = leafFolderName
                cleanTitle = split.title
                subtitle = split.artist ?? leafFolderName ?? row.ext.uppercased()
                resolvedSeriesID = "\(scopedSeriesBase)-music"
                resolvedSeriesTitle = leafFolderName
            } else if row.kind == .cinema {
                let parsed = parsedByID[row.entry.id] ?? LocalFolderScanner.parseFilename(row.entry.filename)
                cleanTitle = parsed.title
                season = parsed.season
                ep = parsed.episode
                if let leafFolderName, !leafFolderName.isEmpty {
                    resolvedSeriesID = scopedSeriesBase
                    resolvedSeriesTitle = leafFolderName
                    if cinemaTotal > 1 {
                        epTotal = cinemaTotal
                    } else {
                        // Single video inside a named movie folder (e.g. `Chuyến dã ngoại chỉ có 2 ta/Movie.mp4`):
                        // adopt the folder name if filename is generic so cards never show "Movie".
                        let loweredClean = cleanTitle.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
                        if genericVideoFilenames.contains(loweredClean) || loweredClean.count <= 3 {
                            cleanTitle = leafFolderName
                        }
                    }
                    subtitle = matchedSub != nil ? "Phụ đề · \(row.ext.uppercased())" : "\(row.ext.uppercased()) · \(sourceLabel)"
                } else {
                    if rootVideosAreEpisodic {
                        resolvedSeriesID = rootSeriesID
                        epTotal = cinemaTotal
                    } else {
                        // Unrelated standalone root movies stay separate works!
                        resolvedSeriesID = nil
                    }
                    subtitle = matchedSub != nil ? "Phụ đề · \(row.ext.uppercased())" : "\(row.ext.uppercased()) · \(sourceLabel)"
                }
            } else {
                // Manga archive (.cbz/.pdf) or Novel (.epub/.txt)
                let parsed = parsedByID[row.entry.id] ?? LocalFolderScanner.parseFilename(row.entry.filename)
                cleanTitle = parsed.title
                ep = parsed.episode
                if let leafFolderName, !leafFolderName.isEmpty {
                    resolvedSeriesID = scopedSeriesBase
                    resolvedSeriesTitle = leafFolderName
                } else {
                    resolvedSeriesID = nil
                }
                subtitle = leafFolderName ?? sourceLabel
            }

            let folderGenres: [String] = (row.kind == .cinema || row.kind == .shortFilm)
                ? MovieGenreNormalizer.extractFromFolderPath(folderKey, filename: row.entry.filename, kind: row.kind)
                : []

            return CatalogItem(
                id: row.entry.id,
                title: cleanTitle,
                subtitle: subtitle,
                kind: row.kind,
                symbol: row.kind.symbol,
                streamURL: row.entry.url,
                coverURL: matchedCover?.url ?? row.entry.thumbnailURL,
                genres: folderGenres,
                badge: row.ext.isEmpty ? "DRIVE" : row.ext.uppercased(),
                tags: tags,
                mirrors: row.entry.mirrorURL.map { [$0] } ?? [],
                lyricsURL: matchedLyric?.entry.url,
                lyricOptions: lyricOptions,
                subtitleURL: matchedSub?.entry.url,
                artist: artist,
                album: album,
                seriesID: resolvedSeriesID,
                seriesTitle: resolvedSeriesTitle,
                season: season,
                episode: ep,
                episodeTotal: epTotal
            )
        }
    }

    private static func containsHTMLEntity(_ s: String) -> Bool {
        guard s.contains("&") else { return false }
        return s.contains("&amp;") || s.contains("&quot;") || s.contains("&#")
            || s.contains("&lt;") || s.contains("&gt;") || s.contains("&apos;") || s.contains("&nbsp;")
    }

    /// Repairs previously persisted Google Drive catalogs where `.lrc`/`.yrc`/`.krc`/`.qrc`/`.srt` files were erroneously stored as separate items,
    /// cleans HTML entities (`&amp;` -> `&`) and disc/track prefixes, and upgrades legacy `drive.google.com/uc` URLs.
    static func repairLegacyCatalog(_ catalog: [CatalogItem], sourceID: String) -> [CatalogItem] {
        guard !catalog.isEmpty else { return catalog }

        // O(N) fast-path check: skip heavy regex + ICU folding passes completely for clean modern catalogs!
        let needsRepair = catalog.contains { item in
            let badgeLower = (item.badge ?? "").lowercased()
            if lyricSidecarExts.contains(badgeLower) || subtitleSidecarExts.contains(badgeLower) {
                return true
            }
            if Self.containsHTMLEntity(item.title) || Self.containsHTMLEntity(item.subtitle) {
                return true
            }
            if item.streamURL?.contains("drive.google.com/uc") == true
                || item.lyricsURL?.contains("drive.google.com/uc") == true
                || item.subtitleURL?.contains("drive.google.com/uc") == true
                || item.coverURL?.contains("drive.google.com/uc") == true
                || item.lyricOptions.contains(where: { $0.url?.contains("drive.google.com/uc") == true }) {
                return true
            }
            if item.kind == .music {
                if item.seriesID == nil
                    || item.subtitle.contains("Google Drive Public")
                    || (item.artist == nil && (item.title.contains(" - ") || item.title.contains(" – ") || item.title.contains(" — "))) {
                    return true
                }
            }
            return false
        }
        guard needsRepair else { return catalog }

        var lyricByKey: [String: (url: String, ext: String)] = [:]
        var subByKey: [String: (url: String, ext: String)] = [:]
        var primaries: [CatalogItem] = []
        primaries.reserveCapacity(catalog.count)

        for item in catalog {
            let badgeLower = (item.badge ?? "").lowercased()
            if lyricSidecarExts.contains(badgeLower), let url = item.streamURL {
                let decodedTitle = decodeHTMLEntities(item.title)
                let fakeFilename = decodedTitle + "." + (badgeLower.isEmpty ? "bin" : badgeLower)
                let keys = matchKeys(for: fakeFilename)
                let upgraded = upgradeDriveURL(url)
                for k in keys.strict + keys.fuzzy {
                    if let prev = lyricByKey[k], lyricFormatPriority(prev.ext) > lyricFormatPriority(badgeLower) { continue }
                    lyricByKey[k] = (upgraded, badgeLower)
                }
                continue
            }
            if subtitleSidecarExts.contains(badgeLower), let url = item.streamURL {
                let decodedTitle = decodeHTMLEntities(item.title)
                let fakeFilename = decodedTitle + "." + (badgeLower.isEmpty ? "bin" : badgeLower)
                let keys = matchKeys(for: fakeFilename)
                let upgraded = upgradeDriveURL(url)
                for k in keys.strict + keys.fuzzy {
                    subByKey[k] = (upgraded, badgeLower)
                }
                continue
            }
            primaries.append(item)
        }

        let musicCount = primaries.filter { $0.kind == .music }.count
        var mIdx = 0

        return primaries.map { raw in
            var item = raw
            item.title = decodeHTMLEntities(item.title)
            item.subtitle = decodeHTMLEntities(item.subtitle)
            if let art = item.artist { item.artist = decodeHTMLEntities(art) }
            if let alb = item.album { item.album = decodeHTMLEntities(alb) }

            if let u = item.streamURL {
                let upgraded = upgradeDriveURL(u)
                if upgraded != u {
                    item.streamURL = upgraded
                    if !item.mirrors.contains(u) { item.mirrors.append(u) }
                }
            }
            if let lu = item.lyricsURL {
                item.lyricsURL = upgradeDriveURL(lu)
            }
            item.lyricOptions = item.lyricOptions.map { opt in
                var copy = opt
                if let u = copy.url { copy.url = upgradeDriveURL(u) }
                return copy
            }
            if let su = item.subtitleURL {
                item.subtitleURL = upgradeDriveURL(su)
            }
            if let cu = item.coverURL {
                item.coverURL = upgradeDriveURL(cu)
            }
            let keys = matchKeys(for: item.title + ".m4a")
            if item.kind == .music {
                mIdx += 1
                if item.lyricsURL == nil {
                    let matched = (keys.strict + keys.fuzzy).compactMap { lyricByKey[$0] ?? subByKey[$0] }.first
                    if let matched {
                        item.lyricsURL = matched.url
                        let tag = (LyricParser.formatFromFilename("x.\(matched.ext)")?.badge ?? matched.ext.uppercased())
                        if !item.tags.contains(tag) { item.tags.append(tag) }
                        if !item.lyricOptions.contains(where: { $0.url == matched.url }) {
                            item.lyricOptions.insert(
                                LyricTrackOption(
                                    id: "repaired:\(StableHash.sha256Hex(of: matched.url).prefix(12))",
                                    label: "\(tag) · Google Drive",
                                    formatRaw: LyricParser.formatFromFilename("x.\(matched.ext)")?.rawValue ?? "lrc",
                                    url: matched.url,
                                    inlineText: nil,
                                    isEmbedded: false
                                ),
                                at: 0
                            )
                        }
                    }
                }
                if item.seriesID == nil {
                    item.seriesID = "\(sourceID)-music"
                    item.episode = mIdx
                    item.episodeTotal = musicCount
                }
                let split = splitArtistAndTitle(item.title)
                if item.artist == nil, let art = split.artist {
                    item.artist = art
                    item.title = split.title
                    item.subtitle = art
                } else if split.title != item.title && split.artist == nil {
                    item.title = split.title
                }
                if item.subtitle.contains("Google Drive Public") {
                    item.subtitle = item.artist ?? (item.badge ?? "AUDIO")
                }
            } else if item.kind == .cinema, item.subtitleURL == nil,
                      let matched = (keys.strict + keys.fuzzy).compactMap({ subByKey[$0] }).first {
                item.subtitleURL = matched.url
            }
            return item
        }
    }

    static func upgradeDriveURL(_ raw: String) -> String {
        guard raw.contains("drive.google.com/uc"),
              let comps = URLComponents(string: raw),
              let id = comps.queryItems?.first(where: { $0.name == "id" })?.value,
              !id.isEmpty,
              let fast = DrivePublicResolver.directDownload(fileID: id) else {
            return raw
        }
        return fast.absoluteString
    }
}

enum DrivePublicResolver {
    struct DriveSubfolder: Sendable, Hashable {
        let id: String
        let name: String
        let resourceKey: String?

        init(id: String, name: String, resourceKey: String? = nil) {
            self.id = id
            self.name = name
            self.resourceKey = resourceKey
        }
    }

    private actor DriveDirectURLCache {
        static let shared = DriveDirectURLCache()
        private struct Entry {
            let url: URL
            let contentType: String?
            let useSignedInSession: Bool
            let expiresAt: Date
        }
        private var cache: [String: Entry] = [:]
        private var inFlight: [String: Task<(url: URL, contentType: String?, errorMessage: String?), Never>] = [:]

        func get(for keys: [String]) -> (url: URL, contentType: String?, useSignedInSession: Bool)? {
            let now = Date()
            for key in keys {
                guard let hit = cache[key] else { continue }
                if now >= hit.expiresAt {
                    cache.removeValue(forKey: key)
                    continue
                }
                return (hit.url, hit.contentType, hit.useSignedInSession)
            }
            return nil
        }

        func set(_ url: URL, contentType: String? = nil, useSignedInSession: Bool = false, for keys: [String], ttl: TimeInterval = 600) {
            let entry = Entry(
                url: url,
                contentType: contentType,
                useSignedInSession: useSignedInSession,
                expiresAt: Date().addingTimeInterval(ttl)
            )
            for key in keys where !key.isEmpty {
                cache[key] = entry
            }
            if cache.count > 384 {
                let now = Date()
                cache = cache.filter { $0.value.expiresAt > now }
            }
        }

        func invalidate(for key: String) {
            cache.removeValue(forKey: key)
            if let t = inFlight.removeValue(forKey: key) {
                t.cancel()
            }
        }

        func invalidateAll() {
            cache.removeAll()
            for (_, task) in inFlight { task.cancel() }
            inFlight.removeAll()
        }

        func coalesce(
            key: String,
            operation: @escaping @Sendable () async -> (url: URL, contentType: String?, errorMessage: String?)
        ) async -> (url: URL, contentType: String?, errorMessage: String?) {
            if let existing = inFlight[key] {
                return await existing.value
            }
            let task = Task(priority: .userInitiated) {
                await operation()
            }
            inFlight[key] = task
            let result = await task.value
            if inFlight[key] == task {
                inFlight.removeValue(forKey: key)
            }
            return result
        }
    }

    static func invalidateCachedDirectURL(for key: String) async {
        await DriveDirectURLCache.shared.invalidate(for: key)
    }

    static func invalidateAllCachedDirectURLs() async {
        await DriveDirectURLCache.shared.invalidateAll()
    }

    static func shouldUseSignedInSession(for url: URL) async -> Bool {
        guard isGoogleDriveDownloadURL(url),
              (url.host ?? "").lowercased() != "www.googleapis.com",
              GoogleDriveAuthSession.shared.hasSignedInSession else {
            return false
        }
        let fileID = extractFileID(from: url)
        let lookupKeys = [url.absoluteString, fileID.map { "gdrive:\($0)" }].compactMap { $0 }
        if let hit = await DriveDirectURLCache.shared.get(for: lookupKeys), hit.useSignedInSession {
            return true
        }
        if let fid = fileID, GoogleDriveAuthSession.shared.didAnonymousHitQuota(fileID: fid) {
            return true
        }
        return false
    }

    /// Intentionally a no-op for Google Drive: speculative `/download` probes while scrolling catalogs
    /// burn Google's anonymous 24-hour download quota before the user ever taps Play.
    static func prewarmFirstItems(_ items: [CatalogItem], limit: Int = 2) async {
        _ = items
        _ = limit
    }

    static func folderID(from link: String) -> String? {
        guard let url = URL(string: link) else { return nil }
        let parts = url.path.split(separator: "/").map(String.init)
        if let index = parts.firstIndex(of: "folders"), parts.count > index + 1 {
            let id = parts[index + 1]
            return id.split(separator: "?").first.map(String.init)
        }
        if let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
           let id = items.first(where: { $0.name == "id" })?.value, !id.isEmpty {
            return id
        }
        return nil
    }

    static func resourceKey(from link: String) -> String? {
        guard let url = URL(string: link),
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let rk = items.first(where: { $0.name.lowercased() == "resourcekey" })?.value,
              !rk.isEmpty else { return nil }
        return rk
    }

    /// Uses `drive.usercontent.google.com` with `confirm=t` (preserving optional `resourcekey`) to minimize redirect hops.
    static func directDownload(fileID: String, resourceKey: String? = nil) -> URL? {
        var str = "https://drive.usercontent.google.com/download?id=\(fileID)&export=download&confirm=t"
        if let rk = resourceKey, !rk.isEmpty,
           let enc = rk.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            str += "&resourcekey=\(enc)"
        }
        return URL(string: str)
    }

    static func legacyFallbackDownload(fileID: String, resourceKey: String? = nil) -> URL? {
        var str = "https://drive.google.com/uc?export=download&id=\(fileID)&confirm=t"
        if let rk = resourceKey, !rk.isEmpty,
           let enc = rk.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            str += "&resourcekey=\(enc)"
        }
        return URL(string: str)
    }

    static func thumbnailURL(fileID: String) -> String {
        "https://drive.google.com/thumbnail?id=\(fileID)&sz=w480"
    }

    static func isGoogleDriveDownloadURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host == "drive.usercontent.google.com" && path.contains("/download") { return true }
        if (host == "drive.google.com" || host == "docs.google.com") && (path.hasPrefix("/uc") || path.contains("/file/d/")) { return true }
        if host == "www.googleapis.com" && path.contains("/drive/v3/files/") { return true }
        return false
    }

    /// Pure parser for Google Drive's >100MB virus-scan warning HTML (`<form id="download-form">` with any attribute ordering + `<a href="...confirm=...">` fallback).
    static func parseConfirmDownloadURL(fromHTML html: String, fallbackFileID: String?, resourceKey: String? = nil) -> URL? {
        let ns = html as NSString
        let fullRange = NSRange(location: 0, length: ns.length)

        // 1) Attribute-order-independent `<form>` matcher supporting both quoted and unquoted HTML attributes
        if let formRegex = try? NSRegularExpression(
            pattern: #"<form([^>]*)>([\s\S]*?)</form>"#,
            options: [.caseInsensitive]
        ),
           let idCheckRegex = try? NSRegularExpression(pattern: #"\bid\s*=\s*(?:["']download-form["']|download-form\b)"#, options: [.caseInsensitive]),
           let actionRegex = try? NSRegularExpression(pattern: #"\baction\s*=\s*(?:["']([^"']+)["']|([^\s"'>]+))"#, options: [.caseInsensitive]) {
            for formMatch in formRegex.matches(in: html, range: fullRange) where formMatch.numberOfRanges >= 3 {
                let attrs = ns.substring(with: formMatch.range(at: 1))
                let aNS = attrs as NSString
                let aRange = NSRange(location: 0, length: aNS.length)
                guard idCheckRegex.firstMatch(in: attrs, range: aRange) != nil,
                      let actionMatch = actionRegex.firstMatch(in: attrs, range: aRange) else {
                    continue
                }
                let rawActionGroup: String?
                if actionMatch.range(at: 1).location != NSNotFound {
                    rawActionGroup = aNS.substring(with: actionMatch.range(at: 1))
                } else if actionMatch.numberOfRanges > 2 && actionMatch.range(at: 2).location != NSNotFound {
                    rawActionGroup = aNS.substring(with: actionMatch.range(at: 2))
                } else {
                    rawActionGroup = nil
                }
                guard let extractedAction = rawActionGroup, !extractedAction.isEmpty else { continue }
                var actionRaw = MediaFolderGrouper.decodeHTMLEntities(extractedAction)
                if actionRaw.hasPrefix("/") && !actionRaw.hasPrefix("//") {
                    actionRaw = "https://drive.usercontent.google.com" + actionRaw
                }
                let formBody = ns.substring(with: formMatch.range(at: 2))
                if var comps = URLComponents(string: actionRaw) {
                    var queryItems: [URLQueryItem] = comps.queryItems ?? []
                    if let inputTagRegex = try? NSRegularExpression(pattern: #"<input\b([^>]+)>"#, options: [.caseInsensitive]),
                       let nameAttrRegex = try? NSRegularExpression(pattern: #"\bname\s*=\s*(?:["']([^"']+)["']|([^\s"'>]+))"#, options: [.caseInsensitive]),
                       let valAttrRegex = try? NSRegularExpression(pattern: #"\bvalue\s*=\s*(?:["']([^"']*)["']|([^\s"'>]+))"#, options: [.caseInsensitive]) {
                        let bNS = formBody as NSString
                        for m in inputTagRegex.matches(in: formBody, range: NSRange(location: 0, length: bNS.length)) where m.numberOfRanges >= 2 {
                            let tagAttrs = bNS.substring(with: m.range(at: 1))
                            let tNS = tagAttrs as NSString
                            let tRange = NSRange(location: 0, length: tNS.length)
                            guard let nm = nameAttrRegex.firstMatch(in: tagAttrs, range: tRange),
                                  let vm = valAttrRegex.firstMatch(in: tagAttrs, range: tRange) else {
                                continue
                            }
                            let name = nm.range(at: 1).location != NSNotFound
                                ? tNS.substring(with: nm.range(at: 1))
                                : (nm.numberOfRanges > 2 && nm.range(at: 2).location != NSNotFound ? tNS.substring(with: nm.range(at: 2)) : "")
                            let rawVal = vm.range(at: 1).location != NSNotFound
                                ? tNS.substring(with: vm.range(at: 1))
                                : (vm.numberOfRanges > 2 && vm.range(at: 2).location != NSNotFound ? tNS.substring(with: vm.range(at: 2)) : "")
                            let val = MediaFolderGrouper.decodeHTMLEntities(rawVal)
                            if !name.isEmpty {
                                queryItems.removeAll { $0.name == name }
                                queryItems.append(URLQueryItem(name: name, value: val))
                            }
                        }
                    }
                    if let rk = resourceKey, !rk.isEmpty, !queryItems.contains(where: { $0.name.lowercased() == "resourcekey" }) {
                        queryItems.append(URLQueryItem(name: "resourcekey", value: rk))
                    }
                    comps.queryItems = queryItems
                    if let finalURL = comps.url {
                        return finalURL
                    }
                }
            }
        }

        // 2) Fallback: direct `<a href="...confirm=...">` link in legacy/mobile warning templates
        if let anchorRegex = try? NSRegularExpression(
            pattern: #"<a[^>]+href\s*=\s*["']([^"']+)["']"#,
            options: [.caseInsensitive]
        ) {
            for anchorMatch in anchorRegex.matches(in: html, range: fullRange) where anchorMatch.numberOfRanges >= 2 {
                var hrefRaw = MediaFolderGrouper.decodeHTMLEntities(ns.substring(with: anchorMatch.range(at: 1)))
                guard hrefRaw.range(of: #"[?&]confirm="#, options: [.regularExpression, .caseInsensitive]) != nil else {
                    continue
                }
                if hrefRaw.hasPrefix("/") && !hrefRaw.hasPrefix("//") {
                    hrefRaw = "https://drive.google.com" + hrefRaw
                }
                if let anchorURL = URL(string: hrefRaw), anchorURL.scheme != nil {
                    if let rk = resourceKey, !rk.isEmpty,
                       var comps = URLComponents(url: anchorURL, resolvingAgainstBaseURL: false),
                       !(comps.queryItems ?? []).contains(where: { $0.name.lowercased() == "resourcekey" }) {
                        var items = comps.queryItems ?? []
                        items.append(URLQueryItem(name: "resourcekey", value: rk))
                        comps.queryItems = items
                        if let updated = comps.url { return updated }
                    }
                    return anchorURL
                }
            }
        }

        // 3) Fallback: extract `uuid=...` token directly from HTML inputs or links (quoted or unquoted)
        if let fid = fallbackFileID, !fid.isEmpty,
           let uuidRegex = try? NSRegularExpression(pattern: #"name\s*=\s*["']?uuid["']?[^>]+value\s*=\s*["']?([A-Za-z0-9_-]{8,})["']?|[?&]uuid=([A-Za-z0-9_-]{8,})"#, options: [.caseInsensitive]),
           let m = uuidRegex.firstMatch(in: html, range: fullRange) {
            let uuid = m.range(at: 1).location != NSNotFound ? ns.substring(with: m.range(at: 1)) : ns.substring(with: m.range(at: 2))
            var str = "https://drive.usercontent.google.com/download?id=\(fid)&export=download&confirm=t&uuid=\(uuid)"
            if let rk = resourceKey, !rk.isEmpty { str += "&resourcekey=\(rk)" }
            return URL(string: str)
        }
        return nil
    }

    private static func mediaMimeType(forExtension ext: String) -> String? {
        switch ext.lowercased() {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "avi": return "video/x-msvideo"
        case "ts", "mts", "m2ts": return "video/mp2t"
        case "flv": return "video/x-flv"
        case "wmv": return "video/x-ms-wmv"
        case "3gp": return "video/3gpp"
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "mp3": return "audio/mpeg"
        case "m4a", "aac": return "audio/mp4"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "ogg", "opus": return "audio/ogg"
        default: return nil
        }
    }

    static func inferredMediaContentType(filenameHint: String?, badgeHint: String?) -> String? {
        if let filenameHint, !filenameHint.isEmpty {
            let ext = (filenameHint as NSString).pathExtension.lowercased()
            if !ext.isEmpty, let mime = mediaMimeType(forExtension: ext) {
                return mime
            }
        }
        if let badgeHint, !badgeHint.isEmpty {
            let clean = badgeHint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let mime = mediaMimeType(forExtension: clean) {
                return mime
            }
            let badgeExt = (clean as NSString).pathExtension.lowercased()
            if !badgeExt.isEmpty, let mime = mediaMimeType(forExtension: badgeExt) {
                return mime
            }
        }
        return nil
    }

    static func inferredMediaContentType(from http: HTTPURLResponse) -> String? {
        let rawCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerCT = rawCT.lowercased()
        let isGeneric = lowerCT.isEmpty
            || lowerCT.hasPrefix("application/octet-stream")
            || lowerCT.hasPrefix("binary/octet-stream")
            || lowerCT.hasPrefix("application/force-download")
        if !isGeneric && !lowerCT.contains("text/html") {
            return rawCT
        }
        let disp = http.value(forHTTPHeaderField: "Content-Disposition") ?? ""
        if let m = disp.range(of: #"filename\*?=(?:UTF-8'')?["']?([^"';\r\n]+)"#, options: [.regularExpression, .caseInsensitive]) {
            var fname = String(disp[m])
            if let eqIdx = fname.lastIndex(of: "=") {
                fname = String(fname[fname.index(after: eqIdx)...])
            }
            fname = fname
                .replacingOccurrences(of: "UTF-8''", with: "", options: .caseInsensitive)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\r\n"))
            if let decoded = fname.removingPercentEncoding { fname = decoded }
            let ext = (fname as NSString).pathExtension.lowercased()
            if let mime = mediaMimeType(forExtension: ext) {
                return mime
            }
        }
        return rawCT.isEmpty ? nil : rawCT
    }

    static func alternateDownloadURL(for url: URL, fileID: String?, resourceKey: String?) -> URL? {
        guard let fid = (fileID?.isEmpty == false ? fileID : extractFileID(from: url)), !fid.isEmpty else {
            return nil
        }
        let rkSuffix = resourceKey.map { "&resourcekey=\($0)" } ?? ""
        let hostLow = (url.host ?? "").lowercased()
        if hostLow.contains("usercontent") {
            return URL(string: "https://drive.google.com/uc?export=download&confirm=t&id=\(fid)\(rkSuffix)")
        }
        return URL(string: "https://drive.usercontent.google.com/download?id=\(fid)&export=download&confirm=t\(rkSuffix)")
    }

    static func classifyError(statusCode: Int, html: String, finalHost: String, isOAuth: Bool, usedSignedInSession: Bool = false) -> String? {
        let lowerHTML = html.lowercased()
        let hostLow = finalHost.lowercased()
        if statusCode == 401 && isOAuth {
            return "OAuth Access Token Google Drive đã hết hạn (60 phút). Hãy cập nhật token trong nguồn để nghe/xem tiếp."
        }
        if lowerHTML.contains("quota exceeded")
            || lowerHTML.contains("too many users have viewed or downloaded")
            || lowerHTML.contains("too many users have viewed")
            || lowerHTML.contains("quá nhiều người dùng") {
            if usedSignedInSession {
                return "Tệp Google Drive này đang bị Google giới hạn lượt tải 24 giờ. Hãy bấm Mở trình phát Drive để xem ngay."
            }
            return "Tệp Google Drive đã vượt giới hạn lượt tải ẩn danh 24 giờ của Google. Hãy Đăng nhập Google hoặc Mở trình phát Drive để xem ngay."
        }
        if statusCode == 429 {
            return "Google Drive đang tạm giới hạn tốc độ kết nối (HTTP 429). Hãy đợi vài giây rồi bấm Thử lại hoặc Đăng nhập Google."
        }
        if statusCode == 404 {
            return "Tệp Google Drive không tồn tại hoặc đã bị xoá (HTTP 404)."
        }
        if hostLow.contains("accounts.google.com") || lowerHTML.contains("servicelogin") || statusCode == 401 {
            if usedSignedInSession {
                return "Phiên đăng nhập Google Drive đã hết hạn hoặc tài khoản chưa được cấp quyền tệp này. Hãy đăng nhập lại Google."
            }
            return "Tệp Google Drive yêu cầu quyền truy cập. Hãy Đăng nhập Google hoặc bật 'Bất kỳ ai có đường liên kết đều có thể xem'."
        }
        if statusCode == 403 && !lowerHTML.contains("download-form") && !lowerHTML.contains("confirm=") {
            return "Không có quyền truy cập tệp Google Drive (HTTP 403). Hãy Đăng nhập Google hoặc Mở trình phát Drive."
        }
        return nil
    }

    private struct ConfirmProbeOutcome {
        let contentType: String?
        let statusCode: Int
        let html: String
        let finalHost: String
        let ok: Bool
    }

    /// Probes the confirmed Drive download URL via OOM-proof HTTP/3 BoundedPrefixFetcher (or Direct Stride Promotion when `playIntent == true`),
    /// capturing `hotCDNURL`, total `Content-Length`, magic-byte `DetectedType`, and MP4/MKV container headers!
    private static func probeConfirmedAndSeedBuffer(
        originalURL: URL,
        confirmedURL: URL,
        filenameHint: String?,
        badgeHint: String?,
        playIntent: Bool,
        profile: CloudMediaChunkBuffer.StreamProfile,
        sendRange: Bool = true,
        useSignedInSession: Bool = false
    ) async -> ConfirmProbeOutcome {
        let probed: BoundedPrefixFetcher.Result?
        if playIntent && sendRange {
            probed = await CloudMediaChunkBuffer.shared.primePlayStream(
                originalURL: originalURL,
                targetURL: confirmedURL,
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                profile: profile,
                useSignedInSession: useSignedInSession
            )
        } else {
            probed = await CloudMediaChunkBuffer.shared.probePrefix(
                url: confirmedURL,
                maxBinaryBytes: 16_384,
                maxHTMLBytes: 131_072,
                timeout: 10,
                sendRange: sendRange,
                useSignedInSession: useSignedInSession
            )
        }
        guard let probed else {
            return ConfirmProbeOutcome(contentType: nil, statusCode: 0, html: "", finalHost: "", ok: false)
        }
        let http = probed.response
        let data = probed.data
        let finalHost = (http.url?.host ?? confirmedURL.host ?? "").lowercased()
        let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard (200..<300).contains(http.statusCode), !ctype.contains("text/html") else {
            let htmlSnippet = String(data: data.prefix(131_072), encoding: .utf8) ?? ""
            return ConfirmProbeOutcome(contentType: nil, statusCode: http.statusCode, html: htmlSnippet, finalHost: finalHost, ok: false)
        }
        let totalLen = CloudStreamResourceLoader.parseTotalContentLength(from: http)
        let sniffed = CloudMediaTypeSniffer.infer(
            dataPrefix: data,
            serverContentType: http.value(forHTTPHeaderField: "Content-Type"),
            contentDisposition: http.value(forHTTPHeaderField: "Content-Disposition"),
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: originalURL
        )
        let hotCDN = (http.url.flatMap { CloudMediaTypeSniffer.isEphemeralRedirectURL($0) ? $0 : nil })
        CloudMediaChunkBuffer.shared.seedPrefetchedData(
            for: originalURL,
            resolvedURL: confirmedURL,
            hotCDNURL: hotCDN,
            contentLength: totalLen,
            detectedType: sniffed,
            headData: data.count <= 16_384 ? data : Data(data.prefix(16_384)),
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: profile,
            useSignedInSession: useSignedInSession
        )
        let mime = sniffed?.mimeType ?? inferredMediaContentType(from: http)
        return ConfirmProbeOutcome(contentType: mime, statusCode: http.statusCode, html: "", finalHost: finalHost, ok: true)
    }

    /// Resolves Google Drive virus-scan HTML confirm pages (`>100MB` files) into a persistent streamable URL (10-min actor cache),
    /// keyed by BOTH URL and canonical `gdrive:<fileID>`, coalescing concurrent play calls with optional Direct Stride Promotion
    /// and automatic anonymous -> signed-in GoogleDriveAuthSession fallback when anonymous 24h quota or auth walls are hit!
    static func resolveDirectPlayableURL(
        for url: URL,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        playIntent: Bool = false,
        profile: CloudMediaChunkBuffer.StreamProfile = .video,
        alternateFromURL: URL? = nil
    ) async -> (url: URL, contentType: String?, errorMessage: String?) {
        guard isGoogleDriveDownloadURL(url) else { return (url, nil, nil) }
        let fileID = extractFileID(from: url)
        let cacheKey = url.absoluteString
        let fileIDKey = fileID.map { "gdrive:\($0)" }
        let lookupKeys = [cacheKey, fileIDKey].compactMap { $0 }

        if alternateFromURL == nil, let cached = await DriveDirectURLCache.shared.get(for: lookupKeys) {
            return (cached.url, cached.contentType ?? inferredMediaContentType(filenameHint: filenameHint, badgeHint: badgeHint), nil)
        }

        if alternateFromURL != nil {
            return await resolveDirectPlayableURLUncached(
                for: url,
                fileID: fileID,
                cacheKey: cacheKey,
                fileIDKey: fileIDKey,
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                playIntent: playIntent,
                profile: profile,
                alternateFromURL: alternateFromURL
            )
        }

        let coalesceKey = fileIDKey ?? cacheKey
        return await DriveDirectURLCache.shared.coalesce(key: coalesceKey) {
            if let cached = await DriveDirectURLCache.shared.get(for: lookupKeys) {
                return (cached.url, cached.contentType ?? inferredMediaContentType(filenameHint: filenameHint, badgeHint: badgeHint), nil)
            }
            return await resolveDirectPlayableURLUncached(
                for: url,
                fileID: fileID,
                cacheKey: cacheKey,
                fileIDKey: fileIDKey,
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                playIntent: playIntent,
                profile: profile,
                alternateFromURL: nil
            )
        }
    }

    private static func resolveDirectPlayableURLUncached(
        for url: URL,
        fileID: String?,
        cacheKey: String,
        fileIDKey: String?,
        filenameHint: String?,
        badgeHint: String?,
        playIntent: Bool,
        profile: CloudMediaChunkBuffer.StreamProfile,
        alternateFromURL: URL?
    ) async -> (url: URL, contentType: String?, errorMessage: String?) {
        let rk = resourceKey(from: url.absoluteString)
        let baseProbeURL = (url.path.contains("/file/d/"), fileID)
            .0 ? (fileID.flatMap { directDownload(fileID: $0, resourceKey: rk) } ?? url) : url
        let probeURL = alternateFromURL.flatMap { alternateDownloadURL(for: $0, fileID: fileID, resourceKey: rk) } ?? baseProbeURL
        let hintedCType = inferredMediaContentType(filenameHint: filenameHint, badgeHint: badgeHint)
        let isOAuthGoogleAPI = (probeURL.host ?? "").lowercased() == "www.googleapis.com"
        let hasSignedIn = !isOAuthGoogleAPI && GoogleDriveAuthSession.shared.hasSignedInSession
        let preferSignedInFirst = hasSignedIn && (fileID.map { GoogleDriveAuthSession.shared.didAnonymousHitQuota(fileID: $0) } ?? false)

        @Sendable
        func isQuotaHTML(_ text: String) -> Bool {
            let lower = text.lowercased()
            return lower.contains("quota exceeded")
                || lower.contains("too many users have viewed")
                || lower.contains("quá nhiều người dùng")
        }

        @Sendable
        func seedAndCache(target: URL, probed: BoundedPrefixFetcher.Result, signedIn: Bool) async -> (URL, String?) {
            let rawData = probed.data
            let http = probed.response
            let finalURL = http.url ?? target
            let totalLen = CloudStreamResourceLoader.parseTotalContentLength(from: http)
            let sniffed = CloudMediaTypeSniffer.infer(
                dataPrefix: rawData,
                serverContentType: http.value(forHTTPHeaderField: "Content-Type"),
                contentDisposition: http.value(forHTTPHeaderField: "Content-Disposition"),
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                upstreamURL: url
            )
            let detectedCType = sniffed?.mimeType ?? inferredMediaContentType(from: http) ?? hintedCType
            let hotCDN = CloudMediaTypeSniffer.isEphemeralRedirectURL(finalURL) ? finalURL : nil
            CloudMediaChunkBuffer.shared.seedPrefetchedData(
                for: url,
                resolvedURL: target,
                hotCDNURL: hotCDN,
                contentLength: totalLen,
                detectedType: sniffed,
                headData: rawData.count <= 16_384 ? rawData : Data(rawData.prefix(16_384)),
                filenameHint: filenameHint,
                badgeHint: badgeHint,
                profile: profile,
                useSignedInSession: signedIn
            )
            let storeKeys = [cacheKey, target.absoluteString, fileIDKey].compactMap { $0 }
            await DriveDirectURLCache.shared.set(target, contentType: detectedCType, useSignedInSession: signedIn, for: storeKeys)
            return (target, detectedCType)
        }

        @Sendable
        func tryCandidate(_ target: URL, allowNoRangeRetry: Bool, signedIn: Bool) async -> (url: URL, contentType: String?, errorMessage: String?, terminal: Bool, hitQuotaOrAuth: Bool) {
            let probed: BoundedPrefixFetcher.Result?
            if playIntent {
                probed = await CloudMediaChunkBuffer.shared.primePlayStream(
                    originalURL: url,
                    targetURL: target,
                    filenameHint: filenameHint,
                    badgeHint: badgeHint,
                    profile: profile,
                    useSignedInSession: signedIn
                )
            } else {
                probed = await CloudMediaChunkBuffer.shared.probePrefix(
                    url: target,
                    maxBinaryBytes: 16_384,
                    maxHTMLBytes: 131_072,
                    timeout: 12,
                    sendRange: true,
                    useSignedInSession: signedIn
                )
            }
            guard let probed else {
                return (target, hintedCType, nil, true, false)
            }

            let http = probed.response
            let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            if (200..<300).contains(http.statusCode), !ctype.contains("text/html") {
                let (savedURL, mime) = await seedAndCache(target: target, probed: probed, signedIn: signedIn)
                return (savedURL, mime, nil, true, false)
            }

            let rawData = probed.data
            let data = rawData.count > 131_072 ? Data(rawData.prefix(131_072)) : rawData
            let html = String(data: data, encoding: .utf8) ?? ""
            let lowerHTML = html.lowercased()
            let finalURL = http.url ?? target
            let finalHost = (finalURL.host ?? "").lowercased()

            if http.statusCode == 401 && isOAuthGoogleAPI {
                return (target, nil, classifyError(statusCode: 401, html: html, finalHost: finalHost, isOAuth: true, usedSignedInSession: false), true, false)
            }

            // CRITICAL: Parse virus-scan confirm form FIRST before checking `servicelogin`.
            if !isOAuthGoogleAPI, let confirmed = parseConfirmDownloadURL(fromHTML: html, fallbackFileID: fileID, resourceKey: rk) {
                let cRes = await probeConfirmedAndSeedBuffer(
                    originalURL: url,
                    confirmedURL: confirmed,
                    filenameHint: filenameHint,
                    badgeHint: badgeHint,
                    playIntent: playIntent,
                    profile: profile,
                    sendRange: true,
                    useSignedInSession: signedIn
                )
                if cRes.ok {
                    let confirmedCType = cRes.contentType ?? hintedCType
                    let storeKeys = [cacheKey, confirmed.absoluteString, target.absoluteString, fileIDKey].compactMap { $0 }
                    await DriveDirectURLCache.shared.set(confirmed, contentType: confirmedCType, useSignedInSession: signedIn, for: storeKeys)
                    return (confirmed, confirmedCType, nil, true, false)
                }
                if [429, 401, 403].contains(cRes.statusCode) {
                    let isQuotaPage = isQuotaHTML(cRes.html)
                    if isQuotaPage, !signedIn, let fid = fileID {
                        GoogleDriveAuthSession.shared.markAnonymousQuotaHit(fileID: fid)
                    }
                    if !isQuotaPage {
                        if !signedIn { CloudMediaChunkBuffer.shared.resetPublicDriveCookies() }
                        let cRes2 = await probeConfirmedAndSeedBuffer(
                            originalURL: url,
                            confirmedURL: confirmed,
                            filenameHint: filenameHint,
                            badgeHint: badgeHint,
                            playIntent: false,
                            profile: profile,
                            sendRange: false,
                            useSignedInSession: signedIn
                        )
                        if cRes2.ok {
                            let confirmedCType = cRes2.contentType ?? hintedCType
                            let storeKeys = [cacheKey, confirmed.absoluteString, target.absoluteString, fileIDKey].compactMap { $0 }
                            await DriveDirectURLCache.shared.set(confirmed, contentType: confirmedCType, useSignedInSession: signedIn, for: storeKeys)
                            return (confirmed, confirmedCType, nil, true, false)
                        }
                        let st = cRes2.statusCode > 0 ? cRes2.statusCode : cRes.statusCode
                        let mergedHTML = cRes2.html.isEmpty ? cRes.html : cRes2.html
                        let mergedHost = cRes2.finalHost.isEmpty ? cRes.finalHost : cRes2.finalHost
                        if isQuotaHTML(mergedHTML), !signedIn, let fid = fileID {
                            GoogleDriveAuthSession.shared.markAnonymousQuotaHit(fileID: fid)
                        }
                        let errMsg = classifyError(
                            statusCode: st,
                            html: mergedHTML,
                            finalHost: mergedHost,
                            isOAuth: false,
                            usedSignedInSession: signedIn
                        )
                        return (confirmed, nil, errMsg, false, true)
                    }
                    let errMsg = classifyError(statusCode: cRes.statusCode, html: cRes.html, finalHost: cRes.finalHost, isOAuth: false, usedSignedInSession: signedIn)
                    return (confirmed, nil, errMsg, true, true)
                }
            }

            let isExplicitQuota = isQuotaHTML(html)
            if isExplicitQuota {
                if !signedIn, let fid = fileID {
                    GoogleDriveAuthSession.shared.markAnonymousQuotaHit(fileID: fid)
                }
                return (target, nil, classifyError(statusCode: http.statusCode, html: html, finalHost: finalHost, isOAuth: false, usedSignedInSession: signedIn), true, true)
            }

            let isAuthOrQuotaStatus = [401, 403, 429].contains(http.statusCode)
                || finalHost.contains("accounts.google.com")
                || lowerHTML.contains("servicelogin")

            if allowNoRangeRetry && !isOAuthGoogleAPI && [401, 403, 429].contains(http.statusCode) {
                if !signedIn { CloudMediaChunkBuffer.shared.resetPublicDriveCookies() }
                if let noRangeProbed = await CloudMediaChunkBuffer.shared.probePrefix(
                    url: target,
                    maxBinaryBytes: 16_384,
                    maxHTMLBytes: 131_072,
                    timeout: 12,
                    sendRange: false,
                    useSignedInSession: signedIn
                ) {
                    let nrHTTP = noRangeProbed.response
                    let nrCT = (nrHTTP.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                    if (200..<300).contains(nrHTTP.statusCode), !nrCT.contains("text/html") {
                        let (savedURL, mime) = await seedAndCache(target: target, probed: noRangeProbed, signedIn: signedIn)
                        return (savedURL, mime, nil, true, false)
                    }
                    let nrHTML = String(data: noRangeProbed.data.prefix(131_072), encoding: .utf8) ?? ""
                    let nrHost = (nrHTTP.url?.host ?? finalHost).lowercased()
                    if isQuotaHTML(nrHTML), !signedIn, let fid = fileID {
                        GoogleDriveAuthSession.shared.markAnonymousQuotaHit(fileID: fid)
                    }
                    if let confirmed2 = parseConfirmDownloadURL(fromHTML: nrHTML, fallbackFileID: fileID, resourceKey: rk) {
                        let cRes = await probeConfirmedAndSeedBuffer(
                            originalURL: url,
                            confirmedURL: confirmed2,
                            filenameHint: filenameHint,
                            badgeHint: badgeHint,
                            playIntent: false,
                            profile: profile,
                            sendRange: false,
                            useSignedInSession: signedIn
                        )
                        if cRes.ok {
                            let confirmedCType = cRes.contentType ?? hintedCType
                            let storeKeys = [cacheKey, confirmed2.absoluteString, target.absoluteString, fileIDKey].compactMap { $0 }
                            await DriveDirectURLCache.shared.set(confirmed2, contentType: confirmedCType, useSignedInSession: signedIn, for: storeKeys)
                            return (confirmed2, confirmedCType, nil, true, false)
                        }
                    }
                    let nrErr = classifyError(statusCode: nrHTTP.statusCode, html: nrHTML, finalHost: nrHost, isOAuth: false, usedSignedInSession: signedIn)
                    return (target, nil, nrErr, false, true)
                }
            }

            let err = classifyError(statusCode: http.statusCode, html: html, finalHost: finalHost, isOAuth: isOAuthGoogleAPI, usedSignedInSession: signedIn)
            return (target, hintedCType, err, http.statusCode == 404, isAuthOrQuotaStatus)
        }

        let first = await tryCandidate(probeURL, allowNoRangeRetry: true, signedIn: preferSignedInFirst)
        if first.errorMessage == nil {
            return (first.url, first.contentType ?? hintedCType, nil)
        }

        // Seamless anonymous -> signed-in fallback whenever anonymous quota/401/403 hits and the user signed in!
        if !preferSignedInFirst && hasSignedIn && first.hitQuotaOrAuth {
            let signedInFirst = await tryCandidate(probeURL, allowNoRangeRetry: true, signedIn: true)
            if signedInFirst.errorMessage == nil {
                return (signedInFirst.url, signedInFirst.contentType ?? hintedCType, nil)
            }
            if !signedInFirst.terminal,
               let altURL = alternateDownloadURL(for: probeURL, fileID: fileID, resourceKey: rk),
               altURL != probeURL {
                let signedInAlt = await tryCandidate(altURL, allowNoRangeRetry: true, signedIn: true)
                if signedInAlt.errorMessage == nil {
                    return (signedInAlt.url, signedInAlt.contentType ?? hintedCType, nil)
                }
                return (signedInAlt.url, nil, signedInAlt.errorMessage ?? signedInFirst.errorMessage)
            }
            return (signedInFirst.url, nil, signedInFirst.errorMessage ?? first.errorMessage)
        }

        if !first.terminal,
           !isOAuthGoogleAPI,
           let altURL = alternateDownloadURL(for: probeURL, fileID: fileID, resourceKey: rk),
           altURL != probeURL {
            if !preferSignedInFirst { CloudMediaChunkBuffer.shared.resetPublicDriveCookies() }
            let second = await tryCandidate(altURL, allowNoRangeRetry: true, signedIn: preferSignedInFirst)
            if second.errorMessage == nil {
                return (second.url, second.contentType ?? hintedCType, nil)
            }
            if !preferSignedInFirst && hasSignedIn && second.hitQuotaOrAuth {
                let signedInAlt = await tryCandidate(altURL, allowNoRangeRetry: true, signedIn: true)
                if signedInAlt.errorMessage == nil {
                    return (signedInAlt.url, signedInAlt.contentType ?? hintedCType, nil)
                }
                return (signedInAlt.url, nil, signedInAlt.errorMessage ?? second.errorMessage)
            }
            return (second.url, nil, second.errorMessage ?? first.errorMessage)
        }
        return (first.url, nil, first.errorMessage)
    }

    private static func shouldAttachDriveThumbnail(filename: String) -> Bool {
        let ext = (filename as NSString).pathExtension.lowercased()
        return LocalFolderScanner.videoExts.contains(ext)
            || LocalFolderScanner.imageExts.contains(ext)
            || ext == "pdf"
    }

    /// Extracts file ID from `drive.usercontent.google.com/download?id=...`, `drive.google.com/uc?id=...`, `/file/d/<id>`, or `www.googleapis.com/drive/v3/files/<id>`.
    static func extractFileID(from url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        guard host.contains("google.com") || host.contains("googleusercontent.com") || host.contains("googleapis.com") else { return nil }
        if let id = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value,
           !id.isEmpty {
            return id
        }
        let parts = url.path.split(separator: "/").map(String.init)
        if let dIdx = parts.firstIndex(of: "d"), parts.count > dIdx + 1 {
            return parts[dIdx + 1]
        }
        if let fIdx = parts.firstIndex(of: "files"), parts.count > fIdx + 1 {
            let candidate = parts[fIdx + 1]
            if candidate.count >= 8 && !candidate.contains(".") {
                return candidate
            }
        }
        return nil
    }

    /// Parses Google Drive `embeddedfolderview` HTML into BOTH files and named nested subfolders.
    /// Carefully bounds each entry chunk so footer links (`drive.google.com/drive/folders/`) never misclassify the final file!
    static func parseEmbeddedFolderHTMLDetailed(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolders: [DriveSubfolder]) {
        let blockPattern = #"id="entry-([A-Za-z0-9_-]{10,})"([\s\S]*?)(?=id="entry-[A-Za-z0-9_-]{10,}"|class="flip-entries-footer"|</body>|$)"#
        guard let blockRegex = try? NSRegularExpression(pattern: blockPattern, options: [.caseInsensitive]),
              let titleRegex = try? NSRegularExpression(pattern: #"<div class="flip-entry-title"[^>]*>([^<]+)</div>"#, options: [.caseInsensitive]) else {
            return ([], [])
        }
        let ns = html as NSString
        var files: [MediaFolderGrouper.RemoteFileEntry] = []
        var subfolders: [DriveSubfolder] = []
        var seenFiles = Set<String>()
        var seenFolders = Set<String>()

        blockRegex.enumerateMatches(in: html, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 3 else { return }
            let entryID = ns.substring(with: match.range(at: 1))
            var chunk = ns.substring(with: match.range(at: 2))
            guard !entryID.isEmpty else { return }
            // Cap chunk cleanly at the first script/footer boundary so tail page markup never bleeds into the last entry
            if let cut = chunk.range(of: "<script", options: .caseInsensitive) {
                chunk = String(chunk[..<cut.lowerBound])
            }

            let cNS = chunk as NSString
            let extractedTitle: String = {
                guard let tMatch = titleRegex.firstMatch(in: chunk, range: NSRange(location: 0, length: cNS.length)),
                      tMatch.numberOfRanges >= 2 else { return "" }
                let rawTitle = cNS.substring(with: tMatch.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                return MediaFolderGrouper.decodeHTMLEntities(rawTitle)
            }()

            // Extract optional `resourcekey` from this entry's href if present
            let entryRK: String? = {
                guard let rkMatch = try? NSRegularExpression(pattern: #"resourcekey=([A-Za-z0-9_-]+)"#, options: .caseInsensitive)
                    .firstMatch(in: chunk, range: NSRange(location: 0, length: cNS.length)),
                      rkMatch.numberOfRanges >= 2 else { return nil }
                return cNS.substring(with: rkMatch.range(at: 1))
            }()

            // Check strictly entryID-specific folder markers (NEVER generic `drive.google.com/drive/folders/`!)
            let isSubfolder = chunk.contains("/drive/folders/\(entryID)")
                || chunk.contains("folderview?id=\(entryID)")
                || chunk.contains("icon_11_collection")
                || chunk.contains("folder_16")
                || chunk.contains("application/vnd.google-apps.folder")
            if isSubfolder {
                if seenFolders.insert(entryID).inserted {
                    subfolders.append(DriveSubfolder(id: entryID, name: extractedTitle, resourceKey: entryRK))
                }
                return
            }

            guard !extractedTitle.isEmpty, seenFiles.insert(entryID).inserted,
                  let stream = directDownload(fileID: entryID, resourceKey: entryRK) else { return }
            files.append(MediaFolderGrouper.RemoteFileEntry(
                id: "gdrive-\(entryID)",
                filename: extractedTitle,
                url: stream.absoluteString,
                mirrorURL: legacyFallbackDownload(fileID: entryID, resourceKey: entryRK)?.absoluteString,
                thumbnailURL: shouldAttachDriveThumbnail(filename: extractedTitle) ? thumbnailURL(fileID: entryID) : nil
            ))
        }
        return (files, subfolders)
    }

    /// Parses Google Drive `embeddedfolderview` HTML into BOTH files and nested subfolder IDs.
    static func parseEmbeddedFolderHTML(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String]) {
        let detailed = parseEmbeddedFolderHTMLDetailed(html)
        return (detailed.files, detailed.subfolders.map(\.id))
    }

    /// Supplemental extractor for Drive's standard folder page `_DRIVE_ivd` payload (recovers full filenames, subfolder names, & >50-item folders).
    static func parseDriveFolderPageHTMLDetailed(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolders: [DriveSubfolder]) {
        let workingSlice: String = {
            if let markerRange = html.range(of: "_DRIVE_ivd") {
                let tail = html[markerRange.lowerBound...]
                if let scriptEnd = tail.range(of: "</script>", options: .caseInsensitive) {
                    return String(tail[..<scriptEnd.lowerBound])
                }
                return String(tail.prefix(900_000))
            }
            return String(html.prefix(750_000))
        }()

        let rawDecoded = workingSlice
            .replacingOccurrences(of: #"\\x22"#, with: "\"")
            .replacingOccurrences(of: #"\x22"#, with: "\"")
            .replacingOccurrences(of: #"\x5b"#, with: "[")
            .replacingOccurrences(of: #"\x5d"#, with: "]")
            .replacingOccurrences(of: #"\x27"#, with: "'")
            .replacingOccurrences(of: #"\x26"#, with: "&")
            .replacingOccurrences(of: #"\x3d"#, with: "=")
            .replacingOccurrences(of: #"\x2f"#, with: "/")
            .replacingOccurrences(of: #"\u0026"#, with: "&")
            .replacingOccurrences(of: #"\u003d"#, with: "=")
            .replacingOccurrences(of: #"\/"#, with: "/")

        let mutable = NSMutableString(string: rawDecoded)
        if let uRegex = try? NSRegularExpression(pattern: #"\\u([0-9A-Fa-f]{4})"#) {
            let matches = uRegex.matches(in: rawDecoded, range: NSRange(location: 0, length: mutable.length)).reversed()
            for m in matches where m.numberOfRanges >= 2 {
                if let val = UInt32(mutable.substring(with: m.range(at: 1)), radix: 16),
                   let scalar = UnicodeScalar(val) {
                    mutable.replaceCharacters(in: m.range, with: String(Character(scalar)))
                }
            }
        }
        let decoded = mutable as String

        // Drive `_DRIVE_ivd` rows look like: `["<fileID>",["<parentID>"],"<filename>","<mimeType>",...`
        let rowPattern = #"\["([A-Za-z0-9_-]{18,})",\s*\["[A-Za-z0-9_-]{10,}"\],\s*"([^"\\]{1,260})",\s*"([^"\\]{3,120})""#
        guard let regex = try? NSRegularExpression(pattern: rowPattern) else { return ([], []) }
        let ns = decoded as NSString
        var files: [MediaFolderGrouper.RemoteFileEntry] = []
        var subfolders: [DriveSubfolder] = []
        var seenFiles = Set<String>()
        var seenFolders = Set<String>()

        regex.enumerateMatches(in: decoded, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match, match.numberOfRanges >= 4 else { return }
            let id = ns.substring(with: match.range(at: 1))
            let name = MediaFolderGrouper.decodeHTMLEntities(ns.substring(with: match.range(at: 2))).trimmingCharacters(in: .whitespacesAndNewlines)
            let mime = ns.substring(with: match.range(at: 3)).lowercased()
            guard !id.isEmpty, !name.isEmpty else { return }
            if mime == "application/vnd.google-apps.folder" {
                if seenFolders.insert(id).inserted {
                    subfolders.append(DriveSubfolder(id: id, name: name))
                }
                return
            }
            if seenFiles.insert(id).inserted, let stream = directDownload(fileID: id) {
                files.append(MediaFolderGrouper.RemoteFileEntry(
                    id: "gdrive-\(id)",
                    filename: name,
                    url: stream.absoluteString,
                    mirrorURL: legacyFallbackDownload(fileID: id)?.absoluteString,
                    thumbnailURL: shouldAttachDriveThumbnail(filename: name) ? thumbnailURL(fileID: id) : nil
                ))
            }
        }
        return (files, subfolders)
    }

    /// Supplemental extractor for Drive's standard folder page `_DRIVE_ivd` payload (recovers full filenames & >50-item folders).
    static func parseDriveFolderPageHTML(_ html: String) -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolderIDs: [String]) {
        let detailed = parseDriveFolderPageHTMLDetailed(html)
        return (detailed.files, detailed.subfolders.map(\.id))
    }

    /// Optional Google Drive API v3 single-file metadata lookup when user provides an API Key (`AIza...`) or OAuth Bearer token.
    static func fetchSingleFileNameViaAPI(fileID: String, resourceKey: String?, creds: CloudAuthCredentials?) async -> String? {
        guard let rawToken = creds?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !rawToken.isEmpty else { return nil }
        let isAPIKey = rawToken.hasPrefix("AIza")
        var urlStr = "https://www.googleapis.com/drive/v3/files/\(fileID)?fields=id,name,mimeType&supportsAllDrives=true"
        if isAPIKey, let ek = rawToken.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            urlStr += "&key=\(ek)"
        }
        guard let reqURL = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: reqURL)
        req.timeoutInterval = 8
        if !isAPIKey {
            req.setValue("Bearer \(rawToken)", forHTTPHeaderField: "Authorization")
        }
        if let rk = resourceKey, !rk.isEmpty {
            req.setValue("\(fileID)/\(rk)", forHTTPHeaderField: "X-Goog-Drive-Resource-Keys")
        }
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let name = json["name"]?.string, !name.isEmpty else { return nil }
        return name
    }

    /// Fast paginated Google Drive API v3 folder listing (`pageSize=1000`) when API Key or OAuth Bearer token is provided.
    private static func fetchSingleFolderViaAPIv3(
        folderID: String,
        resourceKey: String?,
        token: String
    ) async -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolders: [DriveSubfolder])? {
        let isAPIKey = token.hasPrefix("AIza")
        var files: [MediaFolderGrouper.RemoteFileEntry] = []
        var subfolders: [DriveSubfolder] = []
        var pageToken: String? = nil
        var pageGuard = 0
        var gotAnySuccess = false

        let rawQuery = "'\(folderID)' in parents and trashed = false"
        guard let encQuery = rawQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        let fields = "nextPageToken,files(id,name,mimeType,resourceKey,thumbnailLink)"

        while pageGuard < 10 {
            pageGuard += 1
            var urlStr = "https://www.googleapis.com/drive/v3/files?q=\(encQuery)&pageSize=1000&supportsAllDrives=true&includeItemsFromAllDrives=true&fields=\(fields)"
            if isAPIKey, let ek = token.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                urlStr += "&key=\(ek)"
            }
            if let pt = pageToken, !pt.isEmpty, let ept = pt.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                urlStr += "&pageToken=\(ept)"
            }
            guard let reqURL = URL(string: urlStr) else { break }
            var req = URLRequest(url: reqURL)
            req.timeoutInterval = 10
            if !isAPIKey {
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            }
            if let rk = resourceKey, !rk.isEmpty {
                req.setValue("\(folderID)/\(rk)", forHTTPHeaderField: "X-Goog-Drive-Resource-Keys")
            }
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let arr = json["files"]?.array else {
                return gotAnySuccess ? (files, subfolders) : nil
            }
            gotAnySuccess = true
            for row in arr {
                guard let id = row["id"]?.string, let name = row["name"]?.string, !id.isEmpty, !name.isEmpty else { continue }
                let mime = (row["mimeType"]?.string ?? "").lowercased()
                let rk = row["resourceKey"]?.string
                if mime == "application/vnd.google-apps.folder" {
                    subfolders.append(DriveSubfolder(id: id, name: name, resourceKey: rk))
                } else {
                    let inferredFilename: String = {
                        guard (name as NSString).pathExtension.isEmpty else { return name }
                        if mime.contains("matroska") { return "\(name).mkv" }
                        if mime == "video/mp4" { return "\(name).mp4" }
                        if mime == "video/webm" { return "\(name).webm" }
                        if mime == "video/quicktime" { return "\(name).mov" }
                        if mime == "video/x-msvideo" { return "\(name).avi" }
                        if mime == "video/mp2t" { return "\(name).ts" }
                        if mime == "audio/mpeg" { return "\(name).mp3" }
                        if mime == "audio/flac" { return "\(name).flac" }
                        if mime == "audio/mp4" { return "\(name).m4a" }
                        if mime == "application/epub+zip" { return "\(name).epub" }
                        if mime == "application/pdf" { return "\(name).pdf" }
                        return name
                    }()
                    // For OAuth private files, register Bearer auth on googleapis.com & provide API media stream as mirror
                    let primaryURL: String
                    let mirrorURL: String?
                    if !isAPIKey {
                        CloudHTTPAuthRegistry.shared.register(host: "www.googleapis.com", headers: ["Authorization": "Bearer \(token)"])
                        primaryURL = "https://www.googleapis.com/drive/v3/files/\(id)?alt=media&supportsAllDrives=true&acknowledgeAbuse=true"
                        mirrorURL = directDownload(fileID: id, resourceKey: rk)?.absoluteString
                    } else {
                        primaryURL = directDownload(fileID: id, resourceKey: rk)?.absoluteString ?? ""
                        mirrorURL = legacyFallbackDownload(fileID: id, resourceKey: rk)?.absoluteString
                    }
                    guard !primaryURL.isEmpty else { continue }
                    let thumb = row["thumbnailLink"]?.string
                        ?? (shouldAttachDriveThumbnail(filename: inferredFilename) ? thumbnailURL(fileID: id) : nil)
                    files.append(MediaFolderGrouper.RemoteFileEntry(
                        id: "gdrive-\(id)",
                        filename: inferredFilename,
                        url: primaryURL,
                        mirrorURL: mirrorURL,
                        thumbnailURL: thumb
                    ))
                }
            }
            if let nextPT = json["nextPageToken"]?.string, !nextPT.isEmpty {
                pageToken = nextPT
            } else {
                break
            }
        }
        return gotAnySuccess ? (files, subfolders) : nil
    }

    private static func fetchSingleFolderRaw(
        folderID: String,
        resourceKey: String? = nil,
        apiToken: String? = nil
    ) async -> (files: [MediaFolderGrouper.RemoteFileEntry], subfolders: [DriveSubfolder], rateLimited: Bool) {
        // Fast path: Google Drive API v3 (supports 1000+ items/folder, pagination, and private OAuth folders!)
        if let token = apiToken, !token.isEmpty,
           let apiRes = await fetchSingleFolderViaAPIv3(folderID: folderID, resourceKey: resourceKey, token: token) {
            return (apiRes.files, apiRes.subfolders, false)
        }

        var filesByID: [String: MediaFolderGrouper.RemoteFileEntry] = [:]
        var subfoldersByID: [String: DriveSubfolder] = [:]
        var subfolderOrder: [String] = []
        var sawRateLimit = false

        func merge(_ parsed: (files: [MediaFolderGrouper.RemoteFileEntry], subfolders: [DriveSubfolder])) {
            for f in parsed.files {
                if let existing = filesByID[f.id] {
                    if f.filename.count > existing.filename.count {
                        filesByID[f.id] = f
                    }
                } else {
                    filesByID[f.id] = f
                }
            }
            for sub in parsed.subfolders where sub.id != folderID {
                if let existing = subfoldersByID[sub.id] {
                    if sub.name.count > existing.name.count {
                        subfoldersByID[sub.id] = sub
                    }
                } else {
                    subfoldersByID[sub.id] = sub
                    subfolderOrder.append(sub.id)
                }
            }
        }

        func fetchHTMLWithAIMDRetry(url: URL, timeout: TimeInterval) async -> String? {
            for attempt in 0..<2 {
                var req = URLRequest(url: url)
                req.timeoutInterval = timeout
                req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                guard let (data, response) = try? await MeineNetwork.apiSession.data(for: req),
                      let http = response as? HTTPURLResponse else {
                    if attempt == 0 {
                        try? await Task.sleep(for: .milliseconds(250))
                        continue
                    }
                    return nil
                }
                if http.statusCode == 429 || http.statusCode == 503 {
                    sawRateLimit = true
                    if attempt == 0 {
                        let jitterMs = Int.random(in: 380...760)
                        try? await Task.sleep(for: .milliseconds(jitterMs))
                        continue
                    }
                    return nil
                }
                guard (200..<300).contains(http.statusCode) else { return nil }
                return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
            }
            return nil
        }

        let rkQuery: String = {
            guard let rk = resourceKey, !rk.isEmpty,
                  let enc = rk.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return "" }
            return "&resourcekey=\(enc)"
        }()

        // Pass 1: Fast lightweight `embeddedfolderview` (~20 KB).
        if let embedURL = URL(string: "https://drive.google.com/embeddedfolderview?id=\(folderID)\(rkQuery)#list"),
           let html1 = await fetchHTMLWithAIMDRetry(url: embedURL, timeout: 8) {
            merge(parseEmbeddedFolderHTMLDetailed(html1))
        }

        // Pass 2: `/drive/folders/` fallback ONLY when pass 1 is empty or near Google's 50-item embedded cap (`>= 45`).
        let totalFound = filesByID.count + subfoldersByID.count
        let pageRK = rkQuery.isEmpty ? "" : "?\(rkQuery.dropFirst())"
        if totalFound == 0 || totalFound >= 45,
           let pageURL = URL(string: "https://drive.google.com/drive/folders/\(folderID)\(pageRK)"),
           let html2 = await fetchHTMLWithAIMDRetry(url: pageURL, timeout: 10) {
            merge(parseDriveFolderPageHTMLDetailed(html2))
        }

        let orderedSubs = subfolderOrder.compactMap { subfoldersByID[$0] }
        return (Array(filesByID.values), orderedSubs, sawRateLimit)
    }

    /// Resolves public/authenticated Google Drive folder entries using AIMD concurrency (`8` for API v3, `4` for public HTML)
    /// and throttled O(bucket) incremental grouping for instant sub-second first content without Drive 429 throttling or MainActor stalls.
    static func fetchPublicFolderItems(
        folderID: String,
        resourceKey: String? = nil,
        creds: CloudAuthCredentials? = nil,
        onBatch: (@Sendable ([CatalogItem]) async -> Void)? = nil
    ) async -> [CatalogItem] {
        struct FrontierNode: Sendable {
            let id: String
            let resourceKey: String?
            let path: [String]
        }
        struct FolderFetchResult: Sendable {
            let path: [String]
            let files: [MediaFolderGrouper.RemoteFileEntry]
            let subfolders: [DriveSubfolder]
            let rateLimited: Bool
        }

        let apiToken = creds?.token?.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasAPIToken = !(apiToken ?? "").isEmpty
        let rootSeriesID = "gdrive-folder-\(folderID)"
        var incremental = MediaFolderGrouper.IncrementalSession(seriesID: rootSeriesID, sourceLabel: "Google Drive")
        var visitedFolders: Set<String> = [folderID]
        var frontier: [FrontierNode] = [FrontierNode(id: folderID, resourceKey: resourceKey, path: [])]
        let maxDepth = hasAPIToken ? 4 : 3
        let maxFoldersToScan = hasAPIToken ? 96 : 64
        let maxConcurrency = hasAPIToken ? 8 : 4
        var scannedCount = 0
        var emittedFirstBatch = false
        var completedSinceEmit = 0
        var dirtySinceEmit = false
        var lastBatchEmit = Date.distantPast
        var targetConcurrency = maxConcurrency

        for depth in 0...maxDepth {
            guard !frontier.isEmpty, scannedCount < maxFoldersToScan else { break }
            let budget = maxFoldersToScan - scannedCount
            let levelNodes = Array(frontier.prefix(budget))
            scannedCount += levelNodes.count

            var nextFrontier: [FrontierNode] = []

            await withTaskGroup(of: FolderFetchResult.self) { group in
                var nextPos = 0
                var inFlight = 0
                func pumpQueue() {
                    while inFlight < targetConcurrency && nextPos < levelNodes.count && !Task.isCancelled {
                        let node = levelNodes[nextPos]
                        nextPos += 1
                        inFlight += 1
                        group.addTask {
                            let raw = await fetchSingleFolderRaw(
                                folderID: node.id,
                                resourceKey: node.resourceKey,
                                apiToken: apiToken
                            )
                            return FolderFetchResult(
                                path: node.path,
                                files: raw.files,
                                subfolders: raw.subfolders,
                                rateLimited: raw.rateLimited
                            )
                        }
                    }
                }

                pumpQueue()

                var completedInLevel = 0
                for await res in group {
                    inFlight = max(0, inFlight - 1)
                    completedInLevel += 1
                    completedSinceEmit += 1

                    if res.rateLimited {
                        targetConcurrency = max(2, targetConcurrency / 2)
                    } else if targetConcurrency < maxConcurrency {
                        targetConcurrency += 1
                    }

                    let subPathString = res.path.isEmpty ? nil : res.path.joined(separator: "/")
                    if !res.files.isEmpty {
                        var tagged: [MediaFolderGrouper.RemoteFileEntry] = []
                        tagged.reserveCapacity(res.files.count)
                        for var file in res.files {
                            file.subfolder = subPathString
                            tagged.append(file)
                        }
                        if incremental.ingest(tagged) {
                            dirtySinceEmit = true
                        }
                    }

                    if depth < maxDepth {
                        for sub in res.subfolders where visitedFolders.insert(sub.id).inserted {
                            let cleanSubName = sub.name.trimmingCharacters(in: .whitespacesAndNewlines)
                            var childPath = res.path
                            if !cleanSubName.isEmpty {
                                childPath.append(cleanSubName)
                            }
                            nextFrontier.append(FrontierNode(id: sub.id, resourceKey: sub.resourceKey, path: childPath))
                        }
                    }

                    pumpQueue()

                    let hasMoreWork = (completedInLevel < levelNodes.count) || !nextFrontier.isEmpty
                    let elapsed = Date().timeIntervalSince(lastBatchEmit)
                    let shouldEmit = !emittedFirstBatch || elapsed >= 1.5 || completedSinceEmit >= 12
                    if dirtySinceEmit, hasMoreWork, shouldEmit, let onBatch {
                        emittedFirstBatch = true
                        completedSinceEmit = 0
                        dirtySinceEmit = false
                        lastBatchEmit = Date()
                        let partial = incremental.flushGroupedItems()
                        if !partial.isEmpty {
                            await onBatch(partial)
                        }
                    }
                }
            }
            frontier = nextFrontier
        }

        return incremental.flushGroupedItems()
    }
}

// MARK: - Universal Cloud Drive & Network Storage Engine (13 Providers + Auto-Detect)

struct CloudDriveDetection: Sendable, Equatable {
    var kind: UpstreamKind
    var canonicalURL: String
    var suggestedName: String
}

enum CloudDriveDetector {
    /// Normalizes `webdav://` -> `http://`, `webdavs://` -> `https://`, and validates HTTP(S) URLs.
    static func normalizedHTTPURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var normalized = trimmed
        if normalized.lowercased().hasPrefix("webdavs://") {
            normalized = "https://" + normalized.dropFirst("webdavs://".count)
        } else if normalized.lowercased().hasPrefix("webdav://") {
            normalized = "http://" + normalized.dropFirst("webdav://".count)
        } else if !normalized.contains("://"), normalized.contains(".") {
            normalized = "https://" + normalized
        }
        return URL(string: normalized)
    }

    /// Returns a clear Vietnamese diagnostic when the user pastes a cloud host that uses E2E JS encryption or anti-bot gates
    /// and cannot be scraped directly without an Alist/OpenList or WebDAV bridge.
    static func unsupportedHostReason(for raw: String) -> String? {
        guard let url = normalizedHTTPURL(from: raw), let host = url.host?.lowercased() else { return nil }
        if host == "mega.nz" || host.hasSuffix(".mega.nz") || host == "mega.co.nz" || host.hasSuffix(".mega.co.nz") {
            return "MEGA dùng mã hóa đầu cuối (E2E) trên trình duyệt nên không thể liệt kê thư mục trực tiếp. Hãy mount MEGA qua Alist/OpenList (WebDAV) hoặc nén thư mục thành ZIP để nhập vào Meine."
        }
        if host == "icloud.com" || host.hasSuffix(".icloud.com") {
            return "Link web iCloud Drive là ứng dụng JS kín không có API công khai. Hãy mở ứng dụng Tệp › iCloud Drive để chọn trực tiếp thư mục hoặc nén ZIP rồi nhập vào Meine."
        }
        if host.contains("terabox") || host.contains("nephobox") || host.contains("4funbox") || host.contains("mirrobox") || host.contains("1024tera") {
            return "TeraBox chặn truy cập không có phiên đăng nhập trình duyệt. Hãy kết nối TeraBox qua Alist/OpenList rồi dán link Alist vào Meine."
        }
        if host.contains("pan.baidu.com") || host.contains("pan.quark.cn") || host.contains("alipan.com") || host.contains("aliyundrive.com") || host.contains("115.com") {
            return "Kho lưu trữ này yêu cầu cookie/API riêng. Hãy thêm qua Alist/OpenList hoặc WebDAV trung gian để Meine tải danh sách phim/nhạc tức thì."
        }
        if host == "box.com" || host.hasSuffix(".box.com") {
            return "Box.com không mở danh sách tệp công khai qua API không xác thực. Hãy dùng WebDAV (dav.box.com/dav) kèm tài khoản hoặc Alist."
        }
        if host == "fshare.vn" || host.hasSuffix(".fshare.vn") {
            return "Fshare yêu cầu phiên đăng nhập VIP/API key riêng nên không thể đọc thư mục công khai trực tiếp."
        }
        return nil
    }

    /// Deterministically identifies well-known Cloud Drive & Storage URLs without any network round-trip.
    static func detect(_ raw: String) -> CloudDriveDetection? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        if lower.hasPrefix("webdav://") || lower.hasPrefix("webdavs://") {
            guard let u = normalizedHTTPURL(from: trimmed) else { return nil }
            let name = u.lastPathComponent.isEmpty || u.lastPathComponent == "/" ? (u.host ?? "WebDAV") : u.lastPathComponent
            return CloudDriveDetection(kind: .webdav, canonicalURL: u.absoluteString, suggestedName: name)
        }

        if let folderID = DrivePublicResolver.folderID(from: trimmed) {
            return CloudDriveDetection(kind: .googleDrivePublic, canonicalURL: trimmed, suggestedName: "Google Drive \(folderID.prefix(6))")
        }
        if let url = normalizedHTTPURL(from: trimmed), DrivePublicResolver.extractFileID(from: url) != nil {
            return CloudDriveDetection(kind: .googleDrivePublic, canonicalURL: url.absoluteString, suggestedName: "Google Drive")
        }

        guard let url = normalizedHTTPURL(from: trimmed), let host = url.host?.lowercased() else { return nil }
        let pathLower = url.path.lowercased()
        let queryLower = (url.query ?? "").lowercased()

        // Explicit WebDAV hosts (including dav.box.com before unsupportedHostReason!)
        if pathLower.contains("/dav") || pathLower.contains("/webdav") || pathLower.contains("/remote.php/dav")
            || host.contains("infini-cloud.net") || host.contains("teracloud.jp") || host.contains("koofr.net")
            || host == "dav.box.com" {
            let name = url.lastPathComponent.isEmpty || url.lastPathComponent == "/" ? host : url.lastPathComponent
            return CloudDriveDetection(kind: .webdav, canonicalURL: url.absoluteString, suggestedName: name)
        }

        // Reject known E2E / anti-bot hosts BEFORE generic `/s/` or autoindex heuristics!
        if unsupportedHostReason(for: trimmed) != nil {
            return nil
        }

        // OneDrive & SharePoint
        if host == "1drv.ms" || host.hasSuffix(".1drv.ms")
            || host == "1drv.com" || host.hasSuffix(".1drv.com")
            || host.contains("onedrive.live.com")
            || host.contains("skydrive.live.com")
            || host.contains("microsoftpersonalcontent.com")
            || host == "onedrive.com" || host.hasSuffix(".onedrive.com")
            || host.hasSuffix(".sharepoint.com") {
            return CloudDriveDetection(kind: .oneDrive, canonicalURL: url.absoluteString, suggestedName: "OneDrive")
        }

        // Dropbox (including `db.tt` shortlinks)
        if host.contains("dropbox.com") || host.contains("dropboxusercontent.com") || host == "db.tt" {
            return CloudDriveDetection(kind: .dropbox, canonicalURL: url.absoluteString, suggestedName: "Dropbox")
        }

        // pCloud public links (including `pc.cd` shortlinks)
        if host.hasSuffix("pcloud.link") || host == "pc.cd" || (host.contains("pcloud.com") && pathLower.contains("publink")) {
            return CloudDriveDetection(kind: .pcloudPublic, canonicalURL: url.absoluteString, suggestedName: "pCloud")
        }

        // Pixeldrain (both `.com` and `.net` mirrors)
        if host.contains("pixeldrain.com") || host.contains("pixeldrain.net") {
            return CloudDriveDetection(kind: .pixeldrain, canonicalURL: url.absoluteString, suggestedName: "Pixeldrain")
        }

        // Gofile
        if host == "gofile.io" || host.hasSuffix(".gofile.io") {
            return CloudDriveDetection(kind: .gofile, canonicalURL: url.absoluteString, suggestedName: "Gofile")
        }

        // Yandex Disk (`disk.yandex.ru`, `disk.yandex.com`, `yadi.sk`)
        if host.contains("disk.yandex.") || host == "yadi.sk" || host.hasSuffix(".yadi.sk") {
            return CloudDriveDetection(kind: .yandexDisk, canonicalURL: url.absoluteString, suggestedName: "Yandex Disk")
        }

        // MediaFire
        if host == "mediafire.com" || host.hasSuffix(".mediafire.com") {
            return CloudDriveDetection(kind: .mediaFire, canonicalURL: url.absoluteString, suggestedName: "MediaFire")
        }

        // S3 / Cloudflare R2 / Backblaze B2 / DigitalOcean Spaces / GCS / MinIO
        if host.contains(".s3.") || host.hasPrefix("s3.") || host.hasSuffix(".r2.dev")
            || host.contains(".r2.cloudflarestorage.com") || host == "storage.googleapis.com"
            || host.contains(".digitaloceanspaces.com") || host.contains(".backblazeb2.com")
            || queryLower.contains("list-type=2") {
            return CloudDriveDetection(kind: .s3Public, canonicalURL: url.absoluteString, suggestedName: host)
        }

        // Nextcloud / OwnCloud public share links: `/s/<token>`, `/index.php/s/<token>`, or `<subpath>/s/<token>`
        let segs = url.path.split(separator: "/").map(String.init)
        if let sIdx = segs.firstIndex(where: { $0.lowercased() == "s" }), sIdx + 1 < segs.count {
            let token = segs[sIdx + 1]
            let prevIsIndexOrRoot = (sIdx == 0) || (segs[sIdx - 1].lowercased() == "index.php") || (sIdx == 1)
            let tokenLower = token.lowercased()
            let looksLikeWebPage = tokenLower.hasSuffix(".html") || tokenLower.hasSuffix(".htm") || tokenLower.hasSuffix(".php")
            if prevIsIndexOrRoot && token.count >= 5 && !looksLikeWebPage && !host.contains("github.com") {
                return CloudDriveDetection(kind: .nextcloudPublic, canonicalURL: url.absoluteString, suggestedName: host)
            }
        }

        return nil
    }

    /// Live probe for self-hosted / custom-domain URLs (runs Alist/OpenList, WebDAV, S3, and HTTP Index concurrently with 4.5s timeouts!).
    static func probeUnknownURL(_ raw: String, credentials: CloudAuthCredentials = CloudAuthCredentials()) async -> CloudDriveDetection? {
        if unsupportedHostReason(for: raw) != nil { return nil }
        if let known = detect(raw) { return known }
        guard let url = normalizedHTTPURL(from: raw), let scheme = url.scheme, let host = url.host else { return nil }
        let origin = url.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        let canonical = url.absoluteString

        return await withTaskGroup(of: (priority: Int, hit: CloudDriveDetection?).self) { group in
            // 1. Alist / OpenList (`/api/fs/list`)
            group.addTask {
                guard let alistEndpoint = URL(string: "\(origin)/api/fs/list") else { return (1, nil) }
                var req = URLRequest(url: alistEndpoint)
                req.httpMethod = "POST"
                req.timeoutInterval = 4.5
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                for (k, v) in credentials.resolvedHTTPHeaders(preferBearer: false) { req.setValue(v, forHTTPHeaderField: k) }
                let fragPath = url.fragment.flatMap { f -> String? in
                    let trimmed = f.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.hasPrefix("/") ? trimmed : nil
                }
                let subPath = fragPath ?? (url.path.isEmpty ? "/" : url.path)
                req.httpBody = try? JSONSerialization.data(withJSONObject: [
                    "path": subPath,
                    "password": credentials.password ?? "",
                    "page": 1,
                    "per_page": 5,
                    "refresh": false
                ])
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                   let json = JSONValue.decodeFast(from: data),
                   let code = json["code"]?.int,
                   (code == 200 || code == 401 || code == 403),
                   json["message"]?.string != nil || json["data"] != nil {
                    return (1, CloudDriveDetection(kind: .alist, canonicalURL: canonical, suggestedName: host))
                }
                return (1, nil)
            }

            // 2. WebDAV (`PROPFIND Depth: 0`)
            group.addTask {
                var req = URLRequest(url: url)
                req.httpMethod = "PROPFIND"
                req.timeoutInterval = 4.5
                req.setValue("0", forHTTPHeaderField: "Depth")
                for (k, v) in credentials.resolvedHTTPHeaders() { req.setValue(v, forHTTPHeaderField: k) }
                if let (_, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   let code = (resp as? HTTPURLResponse)?.statusCode,
                   code == 207 || code == 401 {
                    return (2, CloudDriveDetection(kind: .webdav, canonicalURL: canonical, suggestedName: host))
                }
                return (2, nil)
            }

            // 3. S3/R2/MinIO (`?list-type=2&max-keys=5`)
            group.addTask {
                guard let rootURL = URL(string: "\(origin)/"),
                      var comps = URLComponents(url: rootURL, resolvingAgainstBaseURL: false) else { return (3, nil) }
                comps.queryItems = [URLQueryItem(name: "list-type", value: "2"), URLQueryItem(name: "max-keys", value: "5")]
                guard let probeURL = comps.url else { return (3, nil) }
                var req = URLRequest(url: probeURL)
                req.timeoutInterval = 4.5
                for (k, v) in credentials.resolvedHTTPHeaders() { req.setValue(v, forHTTPHeaderField: k) }
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                   let xml = String(data: data.prefix(2048), encoding: .utf8),
                   xml.contains("ListBucketResult") {
                    return (3, CloudDriveDetection(kind: .s3Public, canonicalURL: canonical, suggestedName: host))
                }
                return (3, nil)
            }

            // 4. HTTP Directory Index
            group.addTask {
                var req = URLRequest(url: url)
                req.timeoutInterval = 5.0
                for (k, v) in credentials.resolvedHTTPHeaders() { req.setValue(v, forHTTPHeaderField: k) }
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   let http = resp as? HTTPURLResponse,
                   (200..<300).contains(http.statusCode),
                   let html = String(data: data.prefix(65_536), encoding: .utf8) {
                    let lowerHTML = html.lowercased()
                    let isDirectoryListing = lowerHTML.contains("index of")
                        || lowerHTML.contains("directory listing")
                        || lowerHTML.contains("parent directory")
                        || (lowerHTML.contains("<pre>") && lowerHTML.contains("../"))
                        || CloudDriveResolver.htmlContainsDirectMediaLinks(html)
                    if isDirectoryListing {
                        return (4, CloudDriveDetection(kind: .httpIndex, canonicalURL: canonical, suggestedName: host))
                    }
                }
                return (4, nil)
            }

            var best: (priority: Int, hit: CloudDriveDetection)? = nil
            for await (prio, hit) in group {
                if let hit {
                    if prio == 1 {
                        group.cancelAll()
                        return hit
                    }
                    if best == nil || prio < best!.priority {
                        best = (prio, hit)
                    }
                }
            }
            return best?.hit
        }
    }

    /// Builds a ready-to-import `SourceManifest` for any of the 13 supported cloud storage providers,
    /// persisting optional auth credentials in Keychain (`cloud.auth.<sourceID>`) rather than plain JSON.
    static func makeManifest(
        detection: CloudDriveDetection,
        customName: String?,
        credentials: CloudAuthCredentials = CloudAuthCredentials(),
        subpath: String? = nil,
        preloadedCatalog: [CatalogItem] = []
    ) -> SourceManifest {
        let trimmedName = customName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let title = trimmedName.isEmpty ? detection.suggestedName : trimmedName
        let cleanSubpath = subpath?.trimmingCharacters(in: .whitespacesAndNewlines)

        let sourceID: SourceID
        var configObj: [String: JSONValue] = [:]

        if detection.kind == .googleDrivePublic, let folderID = DrivePublicResolver.folderID(from: detection.canonicalURL) {
            sourceID = SourceID(rawValue: "gdrive.\(folderID.prefix(12))")
            configObj["folderID"] = .string(folderID)
            configObj["url"] = .string(detection.canonicalURL)
        } else {
            let hashKey = "\(detection.kind.rawValue)|\(detection.canonicalURL)|\(cleanSubpath ?? "")"
            sourceID = SourceID(rawValue: "cloud.\(detection.kind.rawValue).\(StableHash.sha256Hex(of: hashKey).prefix(12))")
            configObj["url"] = .string(detection.canonicalURL)
        }

        if let cleanSubpath, !cleanSubpath.isEmpty {
            configObj["path"] = .string(cleanSubpath)
            if detection.kind == .s3Public {
                configObj["prefix"] = .string(cleanSubpath)
            }
        }

        if !credentials.isEmpty {
            CloudHTTPAuthRegistry.saveCredentials(credentials, forKey: sourceID.rawValue)
            configObj["authKeychainID"] = .string(sourceID.rawValue)
        }

        let manifest = SourceManifest(
            id: sourceID,
            name: title,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: nil,
                tagline: detection.kind.displayName,
                iconSymbol: detection.kind.symbol,
                accentHex: "#5A67D8",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: detection.kind == .googleDrivePublic ? "drive" : "cloud-\(detection.kind.rawValue)",
                    kind: detection.kind,
                    config: .object(configObj)
                )
            ],
            mirrors: [],
            home: nil,
            catalog: preloadedCatalog
        )
        CloudHTTPAuthRegistry.shared.registerFromManifest(manifest)
        return manifest
    }
}

/// Thread-safe cache for Gofile dynamic `wt` website token fetched from `https://gofile.io/dist/js/config.js`.
private actor GofileWebsiteTokenCache {
    static let shared = GofileWebsiteTokenCache()
    private var cachedToken: String?
    private var fetchedAt: Date?

    func currentToken() async -> String {
        if let tok = cachedToken, let ts = fetchedAt, Date().timeIntervalSince(ts) < 1800 {
            return tok
        }
        if let url = URL(string: "https://gofile.io/dist/js/config.js") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let js = String(data: data, encoding: .utf8),
               let regex = try? NSRegularExpression(pattern: #"(?:wt|websiteToken)\s*[:=]\s*["']([A-Za-z0-9_-]{8,40})["']"#),
               let m = regex.firstMatch(in: js, range: NSRange(location: 0, length: (js as NSString).length)),
               m.numberOfRanges >= 2 {
                let tok = (js as NSString).substring(with: m.range(at: 1))
                if !tok.isEmpty {
                    cachedToken = tok
                    fetchedAt = Date()
                    return tok
                }
            }
        }
        return cachedToken ?? "4fd6sg89d7s6"
    }
}

/// Pure-Foundation universal cloud folder & storage resolver for all 13 cloud providers.
enum CloudDriveResolver {
    static let supportedDeferredHosts: Set<String> = [
        "onedrive", "dropbox", "pcloud", "mediafire", "gofile", "yandex", "alist"
    ]

    private static let defaultUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private static let hrefRegex = try? NSRegularExpression(pattern: #"(?is)<a\b[^>]*\bhref\s*=\s*(?:["']([^"']+)["']|([^\s>]+))[^>]*>(.*?)</a>"#)
    private static let dropboxFileURLRegex = try? NSRegularExpression(pattern: #"https://www\.dropbox\.com/(?:scl/fi|s|sh)/[^"'\s<>\\]+"#)
    private static let mediaFireDirectRegex = try? NSRegularExpression(pattern: #"https?://download\d*\.mediafire\.com/[^"'\s<>\\]+"#, options: [.caseInsensitive])
    private static let strictQueryAllowed: CharacterSet = {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return cs
    }()

    static func htmlContainsDirectMediaLinks(_ html: String) -> Bool {
        guard let regex = hrefRegex else { return false }
        let ns = html as NSString
        var mediaHits = 0
        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
            let href: String
            if match.range(at: 1).location != NSNotFound {
                href = ns.substring(with: match.range(at: 1))
            } else if match.range(at: 2).location != NSNotFound {
                href = ns.substring(with: match.range(at: 2))
            } else {
                continue
            }
            let clean = href.split(separator: "?").first.map(String.init) ?? href
            let ext = (clean as NSString).pathExtension.lowercased()
            if LocalFolderScanner.videoExts.contains(ext)
                || LocalFolderScanner.audioExts.contains(ext)
                || LocalFolderScanner.comicArchiveExts.contains(ext)
                || LocalFolderScanner.novelExts.contains(ext) {
                mediaHits += 1
                if mediaHits >= 2 { return true }
            }
        }
        return false
    }

    static func seriesPrefix(kind: UpstreamKind, canonicalKey: String) -> String {
        if kind == .googleDrivePublic {
            return "gdrive-folder-\(canonicalKey)"
        }
        return "cloud-\(kind.rawValue)-\(StableHash.sha256Hex(of: canonicalKey).prefix(10))"
    }

    static func fetchItems(
        kind: UpstreamKind,
        config: JSONValue,
        sourceIDKey: String? = nil,
        onBatch: (@Sendable ([CatalogItem]) async -> Void)? = nil
    ) async -> (seriesPrefix: String?, items: [CatalogItem]) {
        let diag = await fetchItemsWithDiagnostics(kind: kind, config: config, sourceIDKey: sourceIDKey, onBatch: onBatch)
        return (diag.seriesPrefix, diag.items)
    }

    private actor DeferredCloudURLCache {
        static let shared = DeferredCloudURLCache()
        private struct Entry {
            let url: URL
            let expiresAt: Date
        }
        private var cache: [String: Entry] = [:]
        private var invalidatedKeys: Set<String> = []
        private var dropboxTokens: [String: String] = [:]
        private var inFlight: [String: Task<(url: URL, errorMessage: String?), Never>] = [:]

        func setDropboxToken(_ token: String, forKey key: String) {
            dropboxTokens[key] = token
        }

        func dropboxToken(forKey key: String) -> String? {
            dropboxTokens[key]
        }

        func invalidate(for key: String) {
            cache.removeValue(forKey: key)
            invalidatedKeys.insert(key)
        }

        func consumeInvalidation(for key: String) -> Bool {
            invalidatedKeys.remove(key) != nil
        }

        func get(for key: String) -> URL? {
            guard let hit = cache[key] else { return nil }
            if Date() >= hit.expiresAt {
                cache.removeValue(forKey: key)
                return nil
            }
            return hit.url
        }

        func set(_ url: URL, for key: String, ttl: TimeInterval = 300) {
            invalidatedKeys.remove(key)
            cache[key] = Entry(url: url, expiresAt: Date().addingTimeInterval(ttl))
            if cache.count > 256 {
                let now = Date()
                cache = cache.filter { $0.value.expiresAt > now }
            }
        }

        func coalesce(
            key: String,
            forceNew: Bool = false,
            operation: @escaping @Sendable () async -> (url: URL, errorMessage: String?)
        ) async -> (url: URL, errorMessage: String?) {
            if !forceNew, let existing = inFlight[key] {
                return await existing.value
            }
            let task = Task(priority: .userInitiated) {
                await operation()
            }
            inFlight[key] = task
            let result = await task.value
            if inFlight[key] == task {
                inFlight.removeValue(forKey: key)
            }
            return result
        }
    }

    private actor OneDriveShareProbeCache {
        static let shared = OneDriveShareProbeCache()
        struct ProbeResult: Sendable {
            let finalURL: URL
            let html: String?
            let cookieHeader: String?
            let expiresAt: Date
        }
        private var cache: [String: ProbeResult] = [:]

        func get(for key: String) -> ProbeResult? {
            guard let hit = cache[key] else { return nil }
            if Date() >= hit.expiresAt {
                cache.removeValue(forKey: key)
                return nil
            }
            return hit
        }

        func set(_ result: ProbeResult, for key: String) {
            cache[key] = result
            if cache.count > 64 {
                let now = Date()
                cache = cache.filter { $0.value.expiresAt > now }
            }
        }

        func invalidate(for key: String) {
            cache.removeValue(forKey: key)
        }
    }

    private actor GofileGuestTokenCache {
        static let shared = GofileGuestTokenCache()
        private var token: String?
        private var expiresAt: Date = .distantPast

        func validToken(forceRefresh: Bool = false) async -> String? {
            if !forceRefresh, let token, !token.isEmpty, Date() < expiresAt {
                return token
            }
            guard let accURL = URL(string: "https://api.gofile.io/accounts") else { return nil }
            var req = URLRequest(url: accURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 12
            req.setValue(CloudDriveResolver.defaultUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let tok = json["data"]?["token"]?.string, !tok.isEmpty else {
                return nil
            }
            self.token = tok
            self.expiresAt = Date().addingTimeInterval(20 * 60)
            return tok
        }

        func invalidate() {
            token = nil
            expiresAt = .distantPast
        }
    }

    private actor AlistJWTCache {
        static let shared = AlistJWTCache()
        private struct Entry {
            let token: String
            let expiresAt: Date
        }
        private var cache: [String: Entry] = [:]

        func validToken(origin: String, username: String, password: String, forceRefresh: Bool = false) async -> String? {
            let key = "\(origin.lowercased())|\(username)"
            if !forceRefresh, let hit = cache[key], Date() < hit.expiresAt {
                return hit.token
            }
            guard let fresh = await CloudDriveResolver.fetchAlistJWT(origin: origin, username: username, password: password),
                  !fresh.isEmpty else {
                return nil
            }
            cache[key] = Entry(token: fresh, expiresAt: Date().addingTimeInterval(45 * 60))
            return fresh
        }

        func invalidate(origin: String, username: String) {
            cache.removeValue(forKey: "\(origin.lowercased())|\(username)")
        }
    }

    static func cacheDropboxToken(_ token: String, sourceIDKey: String?) async {
        guard !token.isEmpty else { return }
        await DeferredCloudURLCache.shared.setDropboxToken(token, forKey: sourceIDKey ?? "default")
    }

    static func invalidateDeferredURL(_ url: URL) async {
        await DeferredCloudURLCache.shared.invalidate(for: url.absoluteString)
        if url.scheme?.lowercased() == "meine-cloud",
           url.host?.lowercased() == "onedrive",
           let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let shareEnc = comps.queryItems?.first(where: { $0.name == "share" })?.value,
           let shareURL = decodeBase64URLString(shareEnc) {
            await OneDriveShareProbeCache.shared.invalidate(for: shareURL)
        }
    }

    static func isDeferredCloudURLString(_ raw: String) -> Bool {
        raw.lowercased().hasPrefix("meine-cloud://")
    }

    static func isDeferredCloudURL(_ url: URL) -> Bool {
        url.scheme?.lowercased() == "meine-cloud"
    }

    /// Parses Microsoft OneDrive/SharePoint `tempauth=` JWT expiry (`exp` as Int, Double, or numeric String),
    /// handling both standard 3-part JWTs and Microsoft's 4-part `v1e.<header>.<payload>.<sig>` format.
    static func parseOneDriveTempAuthExpiry(from url: URL) -> Date? {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawToken = comps.queryItems?.first(where: { $0.name.lowercased() == "tempauth" })?.value,
              !rawToken.isEmpty else {
            return nil
        }
        let parts = rawToken.split(separator: ".", omittingEmptySubsequences: false).map(String.init)
        let payloadPart: String
        if parts.count == 4 && parts[0].lowercased().hasPrefix("v") {
            payloadPart = parts[2]
        } else if parts.count >= 2 {
            payloadPart = parts[1]
        } else {
            return nil
        }
        var b64 = payloadPart.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let expVal = obj["exp"] else {
            return nil
        }
        let expSeconds: Double?
        if let n = expVal as? Double {
            expSeconds = n
        } else if let i = expVal as? Int {
            expSeconds = Double(i)
        } else if let s = expVal as? String {
            expSeconds = Double(s.trimmingCharacters(in: .whitespacesAndNewlines))
        } else {
            expSeconds = nil
        }
        guard let expSeconds, expSeconds > 1_000_000_000 else { return nil }
        return Date(timeIntervalSince1970: expSeconds)
    }

    /// Validates whether a cached OneDrive/SharePoint direct download URL can still be safely streamed without HTTP 401.
    private static func isFreshReusableOneDriveDownloadURL(_ url: URL, mintedAtTimestamp tsSec: Double?) -> (valid: Bool, ttl: TimeInterval) {
        let lowerPath = url.path.lowercased()
        // Never reuse raw `/_api/v2.0/.../content` or `/content` endpoints from persisted catalogs:
        // they require an ephemeral Badger token or session cookie that is gone after restart!
        if lowerPath.contains("/_api/v2.0/") || lowerPath.hasSuffix("/content") {
            return (false, 0)
        }
        let now = Date()
        let lowerQuery = (url.query ?? "").lowercased()
        if lowerQuery.contains("tempauth=") {
            if let exp = parseOneDriveTempAuthExpiry(from: url) {
                let remaining = exp.timeIntervalSince(now)
                if remaining > 120 {
                    return (true, min(max(60, remaining - 120), 2700))
                }
                return (false, 0)
            }
            if let tsSec {
                let age = now.timeIntervalSince1970 - tsSec
                if age >= 0 && age < 1800 {
                    return (true, max(60, 1800 - age))
                }
            }
            return (false, 0)
        }
        // SharePoint download URLs without `tempauth=` rely on session `FedAuth`/`rtFa` cookies,
        // which iOS wipes on app kill. Re-probe cleanly if those cookies are absent!
        if (url.host ?? "").lowercased().hasSuffix(".sharepoint.com") {
            let cookies = HTTPCookieStorage.shared.cookies(for: url) ?? []
            let hasLiveSPCookie = cookies.contains { c in
                let n = c.name.lowercased()
                guard n == "fedauth" || n == "rtfa" else { return false }
                if let exp = c.expiresDate, exp <= now { return false }
                return !c.value.isEmpty
            }
            guard hasLiveSPCookie else { return (false, 0) }
        }
        if let tsSec {
            let age = now.timeIntervalSince1970 - tsSec
            if age >= 0 && age < 1800 {
                return (true, max(60, 1800 - age))
            }
        }
        return (false, 0)
    }

    private static func alistSignExpiry(from sign: String) -> Date? {
        guard let colon = sign.lastIndex(of: ":") else { return nil }
        let suffix = String(sign[sign.index(after: colon)...])
        guard let epoch = Double(suffix), epoch > 0 else { return nil }
        return Date(timeIntervalSince1970: epoch)
    }

    /// Resolves deferred cloud links (`meine-cloud://onedrive|dropbox|pcloud|mediafire|gofile|yandex|alist`) lazily at play or download time.
    static func resolveDeferredPlayableURLIfNeeded(
        _ url: URL,
        sourceIDKey: String? = nil,
        forceRefresh: Bool = false
    ) async -> (url: URL, errorMessage: String?) {
        guard isDeferredCloudURL(url),
              let host = url.host?.lowercased(),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return (url, nil)
        }
        let cacheKey = url.absoluteString
        if forceRefresh {
            await invalidateDeferredURL(url)
        } else if let cached = await DeferredCloudURLCache.shared.get(for: cacheKey) {
            return (cached, nil)
        }
        let queryItems = comps.queryItems ?? []
        return await DeferredCloudURLCache.shared.coalesce(key: cacheKey, forceNew: forceRefresh) {
            if !forceRefresh, let cached = await DeferredCloudURLCache.shared.get(for: cacheKey) {
                return (cached, nil)
            }
            return await resolveDeferredPlayableURLUncached(
                url: url,
                host: host,
                queryItems: queryItems,
                cacheKey: cacheKey,
                sourceIDKey: sourceIDKey,
                forceRefresh: forceRefresh
            )
        }
    }

    private static func resolveDeferredPlayableURLUncached(
        url: URL,
        host: String,
        queryItems: [URLQueryItem],
        cacheKey: String,
        sourceIDKey: String?,
        forceRefresh: Bool
    ) async -> (url: URL, errorMessage: String?) {
        func q(_ name: String) -> String? { queryItems.first(where: { $0.name == name })?.value }
        func dec64(_ raw: String) -> String? { decodeBase64URLString(raw) }
        func resolveScopedCreds() -> CloudAuthCredentials {
            if let ak = q("ak").flatMap(dec64), !ak.isEmpty,
               let scoped = CloudHTTPAuthRegistry.loadCredentials(forKey: ak), !scoped.isEmpty {
                return scoped
            }
            if let src = sourceIDKey, !src.isEmpty,
               let fallback = CloudHTTPAuthRegistry.loadCredentials(forKey: src), !fallback.isEmpty {
                return fallback
            }
            return CloudAuthCredentials()
        }

        switch host {
        case "onedrive":
            let invalidatedFromCache = await DeferredCloudURLCache.shared.consumeInvalidation(for: cacheKey)
            let wasInvalidated = forceRefresh || invalidatedFromCache
            if !wasInvalidated,
               let dlEnc = q("dl"),
               let dlRaw = dec64(dlEnc),
               let dlURL = URL(string: dlRaw) {
                let tsSec = q("ts").flatMap(Double.init)
                let check = isFreshReusableOneDriveDownloadURL(dlURL, mintedAtTimestamp: tsSec)
                if check.valid {
                    await DeferredCloudURLCache.shared.set(dlURL, for: cacheKey, ttl: check.ttl)
                    return (dlURL, nil)
                }
            }
            guard let shareEnc = q("share"),
                  let shareURL = dec64(shareEnc) else {
                return (url, "Liên kết OneDrive không hợp lệ.")
            }
            let itemID = q("item64").flatMap(dec64) ?? q("item") ?? ""
            let filenameHint = q("fn").flatMap(dec64)
            guard !itemID.isEmpty || (filenameHint?.isEmpty == false) else {
                return (url, "Liên kết OneDrive không hợp lệ.")
            }
            let driveID = q("drive64").flatMap(dec64) ?? q("drive")
            let creds = resolveScopedCreds()
            if wasInvalidated {
                await OneDriveShareProbeCache.shared.invalidate(for: shareURL)
            }
            if let fresh = await fetchOneDriveFreshDownloadURL(
                shareURLString: shareURL,
                itemID: itemID,
                driveID: driveID,
                filenameHint: filenameHint,
                creds: creds,
                sourceIDKey: sourceIDKey,
                bypassProbeCache: wasInvalidated
            ) {
                let smartTTL: TimeInterval
                if let exp = parseOneDriveTempAuthExpiry(from: fresh) {
                    smartTTL = min(max(120, exp.timeIntervalSinceNow - 120), 2700)
                } else {
                    smartTTL = 1800
                }
                await DeferredCloudURLCache.shared.set(fresh, for: cacheKey, ttl: smartTTL)
                return (fresh, nil)
            }
            return (url, "Liên kết OneDrive/SharePoint đã hết hạn (401/403). Hãy kiểm tra quyền chia sẻ hoặc bấm Quét lại nguồn.")

        case "pcloud":
            guard let apiHost = q("host"),
                  let codeRaw = q("code"),
                  let fid = q("fid"),
                  let codeEnc = codeRaw.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed),
                  let dlURL = URL(string: "https://\(apiHost)/getpublinkdownload?code=\(codeEnc)&fileid=\(fid)\(q("pass").flatMap { $0.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) }.map { "&linkpassword=\($0)" } ?? "")") else {
                return (url, "Liên kết pCloud không hợp lệ.")
            }
            guard let (d, r) = try? await MeineNetwork.apiSession.data(from: dlURL),
                  (200..<300).contains((r as? HTTPURLResponse)?.statusCode ?? 0),
                  let j = JSONValue.decodeFast(from: d),
                  let hosts = j["hosts"]?.array?.compactMap(\.string), !hosts.isEmpty,
                  let path = j["path"]?.string,
                  let resolved = URL(string: "https://\(hosts[0])\(path)") else {
                return (url, "Không lấy được link tải trực tiếp từ pCloud.")
            }
            await DeferredCloudURLCache.shared.set(resolved, for: cacheKey)
            return (resolved, nil)

        case "mediafire":
            guard let pageEnc = q("page"),
                  let pageURL = dec64(pageEnc),
                  let direct = await resolveMediaFireDirectURL(pageURL: pageURL),
                  let resolved = URL(string: direct) else {
                return (url, "Không giải mã được link tải trực tiếp MediaFire.")
            }
            await DeferredCloudURLCache.shared.set(resolved, for: cacheKey)
            return (resolved, nil)

        case "dropbox":
            guard let pathEnc = q("path"),
                  let pathLower = dec64(pathEnc),
                  let linkAPI = URL(string: "https://api.dropboxapi.com/2/files/get_temporary_link") else {
                return (url, "Liên kết Dropbox không hợp lệ.")
            }
            let srcKey = q("src").flatMap(dec64) ?? sourceIDKey ?? "default"
            let akKey = q("ak").flatMap(dec64)
            let token = await DeferredCloudURLCache.shared.dropboxToken(forKey: srcKey)
                ?? akKey.flatMap { CloudHTTPAuthRegistry.loadCredentials(forKey: $0)?.token }
                ?? CloudHTTPAuthRegistry.loadCredentials(forKey: srcKey)?.token
                ?? CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDKey ?? "")?.token
            guard let token, !token.isEmpty else {
                return (url, "Thiếu Access Token Dropbox để lấy link phát.")
            }
            var lreq = URLRequest(url: linkAPI)
            lreq.httpMethod = "POST"
            lreq.timeoutInterval = 10
            lreq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            lreq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            lreq.httpBody = try? JSONSerialization.data(withJSONObject: ["path": pathLower])
            guard let (ldata, lresp) = try? await MeineNetwork.apiSession.data(for: lreq),
                  (200..<300).contains((lresp as? HTTPURLResponse)?.statusCode ?? 0),
                  let lj = JSONValue.decodeFast(from: ldata),
                  let tempLink = lj["link"]?.string,
                  let resolved = URL(string: tempLink) else {
                return (url, "Không lấy được liên kết tạm thời từ Dropbox.")
            }
            await DeferredCloudURLCache.shared.set(resolved, for: cacheKey, ttl: 3600)
            return (resolved, nil)

        case "gofile":
            let invalidatedFromCache = await DeferredCloudURLCache.shared.consumeInvalidation(for: cacheKey)
            let wasInvalidated = forceRefresh || invalidatedFromCache
            guard let folderID = q("folder"), !folderID.isEmpty,
                  let itemID = q("item"), !itemID.isEmpty else {
                return (url, "Liên kết Gofile không hợp lệ.")
            }
            let creds = resolveScopedCreds()
            var authTok = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if authTok.isEmpty {
                authTok = await GofileGuestTokenCache.shared.validToken(forceRefresh: wasInvalidated) ?? ""
            }
            guard !authTok.isEmpty else {
                return (url, "Không lấy được phiên truy cập Gofile.")
            }
            if !wasInvalidated,
               let dlRaw = q("dl").flatMap(dec64),
               let dlURL = URL(string: dlRaw),
               let tsSec = q("ts").flatMap(Double.init) {
                let age = Date().timeIntervalSince1970 - tsSec
                if age >= 0 && age < 900 {
                    if let h = dlURL.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: ["Cookie": "accountToken=\(authTok)"], sourceID: sourceIDKey)
                    }
                    CloudHTTPAuthRegistry.shared.register(host: "gofile.io", headers: ["Cookie": "accountToken=\(authTok)"], sourceID: sourceIDKey)
                    await DeferredCloudURLCache.shared.set(dlURL, for: cacheKey, ttl: max(60, 900 - age))
                    return (dlURL, nil)
                }
            }
            let wt = await GofileWebsiteTokenCache.shared.currentToken()
            var endpoint = "https://api.gofile.io/contents/\(folderID)?wt=\(wt)"
            if let p = creds.password, !p.isEmpty {
                endpoint += "&password=\(StableHash.sha256Hex(of: p))"
            }
            guard let reqURL = URL(string: endpoint) else {
                return (url, "Liên kết Gofile không hợp lệ.")
            }
            var req = URLRequest(url: reqURL)
            req.timeoutInterval = 12
            req.setValue("Bearer \(authTok)", forHTTPHeaderField: "Authorization")
            req.setValue(wt, forHTTPHeaderField: "X-Website-Token")
            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data) else {
                if creds.token?.isEmpty != false {
                    await GofileGuestTokenCache.shared.invalidate()
                }
                return (url, "Không làm mới được liên kết Gofile (link có thể đã hết hạn).")
            }
            var foundLink: String?
            if let obj = json["data"]?["children"]?.object, let node = obj[itemID] {
                foundLink = node["link"]?.string
            } else if let arr = json["data"]?["children"]?.array,
                      let node = arr.first(where: { $0["id"]?.string == itemID }) {
                foundLink = node["link"]?.string
            }
            guard let foundLink, !foundLink.isEmpty, let resolved = URL(string: foundLink) else {
                return (url, "Tệp Gofile không còn tồn tại trong thư mục.")
            }
            if let h = resolved.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: ["Cookie": "accountToken=\(authTok)"], sourceID: sourceIDKey)
            }
            CloudHTTPAuthRegistry.shared.register(host: "gofile.io", headers: ["Cookie": "accountToken=\(authTok)"], sourceID: sourceIDKey)
            await DeferredCloudURLCache.shared.set(resolved, for: cacheKey, ttl: 900)
            return (resolved, nil)

        case "yandex":
            let invalidatedFromCache = await DeferredCloudURLCache.shared.consumeInvalidation(for: cacheKey)
            let wasInvalidated = forceRefresh || invalidatedFromCache
            if !wasInvalidated,
               let dlRaw = q("dl").flatMap(dec64),
               let dlURL = URL(string: dlRaw),
               let tsSec = q("ts").flatMap(Double.init) {
                let age = Date().timeIntervalSince1970 - tsSec
                if age >= 0 && age < 1200 {
                    await DeferredCloudURLCache.shared.set(dlURL, for: cacheKey, ttl: max(60, 1200 - age))
                    return (dlURL, nil)
                }
            }
            guard let publicKey = q("key").flatMap(dec64), !publicKey.isEmpty,
                  var apiComps = URLComponents(string: "https://cloud-api.yandex.net/v1/disk/public/resources/download") else {
                return (url, "Liên kết Yandex Disk không hợp lệ.")
            }
            var qItems = [URLQueryItem(name: "public_key", value: publicKey)]
            if let path = q("path").flatMap(dec64), !path.isEmpty {
                qItems.append(URLQueryItem(name: "path", value: path))
            }
            apiComps.queryItems = qItems
            guard let reqURL = apiComps.url else {
                return (url, "Liên kết Yandex Disk không hợp lệ.")
            }
            var req = URLRequest(url: reqURL)
            req.timeoutInterval = 12
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let href = json["href"]?.string,
                  let resolved = URL(string: href) else {
                return (url, "Không làm mới được liên kết tải Yandex Disk.")
            }
            await DeferredCloudURLCache.shared.set(resolved, for: cacheKey, ttl: 1200)
            return (resolved, nil)

        case "alist":
            let invalidatedFromCache = await DeferredCloudURLCache.shared.consumeInvalidation(for: cacheKey)
            let wasInvalidated = forceRefresh || invalidatedFromCache
            if !wasInvalidated,
               let rawStr = q("raw").flatMap(dec64),
               let rawURL = URL(string: rawStr),
               let tsSec = q("ts").flatMap(Double.init) {
                let age = Date().timeIntervalSince1970 - tsSec
                if age >= 0 && age < 900 {
                    let signExpired: Bool = {
                        guard let sc = URLComponents(url: rawURL, resolvingAgainstBaseURL: false),
                              let s = sc.queryItems?.first(where: { $0.name == "sign" })?.value,
                              let exp = alistSignExpiry(from: s) else {
                            return false
                        }
                        return exp.timeIntervalSinceNow <= 90
                    }()
                    if !signExpired {
                        await DeferredCloudURLCache.shared.set(rawURL, for: cacheKey, ttl: max(60, 900 - age))
                        return (rawURL, nil)
                    }
                }
            }
            guard let origin = q("origin").flatMap(dec64), !origin.isEmpty,
                  let path = q("path").flatMap(dec64), !path.isEmpty,
                  let getAPI = URL(string: "\(origin)/api/fs/get") else {
                return (url, "Liên kết Alist không hợp lệ.")
            }
            let creds = resolveScopedCreds()
            var authHeaders: [String: String] = creds.customHeaders ?? [:]
            if let tok = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines), !tok.isEmpty {
                authHeaders["Authorization"] = tok
            } else if let u = creds.username?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty,
                      let p = creds.password, !p.isEmpty {
                if let jwt = await AlistJWTCache.shared.validToken(origin: origin, username: u, password: p, forceRefresh: wasInvalidated) {
                    authHeaders["Authorization"] = jwt
                }
            }
            var req = URLRequest(url: getAPI)
            req.httpMethod = "POST"
            req.timeoutInterval = 12
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
            for (k, v) in authHeaders { req.setValue(v, forHTTPHeaderField: k) }
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "path": path,
                "password": creds.password ?? ""
            ])
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  json["code"]?.int == 200,
                  let dataObj = json["data"] else {
                if let u = creds.username, !u.isEmpty {
                    await AlistJWTCache.shared.invalidate(origin: origin, username: u)
                }
                return (url, "Không làm mới được liên kết từ máy chủ Alist/OpenList.")
            }
            if let rawURLStr = dataObj["raw_url"]?.string, !rawURLStr.isEmpty,
               let resolved = URL(string: rawURLStr) {
                await DeferredCloudURLCache.shared.set(resolved, for: cacheKey, ttl: 900)
                return (resolved, nil)
            }
            let encodedPath = path.split(separator: "/")
                .compactMap { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
                .joined(separator: "/")
            var directStr = "\(origin)/d/\(encodedPath)"
            if let sign = dataObj["sign"]?.string, !sign.isEmpty,
               let encSign = sign.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) {
                directStr += "?sign=\(encSign)"
            }
            if let resolved = URL(string: directStr) {
                if !authHeaders.isEmpty {
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: origin, headers: authHeaders, sourceID: sourceIDKey)
                }
                await DeferredCloudURLCache.shared.set(resolved, for: cacheKey, ttl: 900)
                return (resolved, nil)
            }
            return (url, "Không tạo được liên kết phát từ Alist/OpenList.")

        default:
            return (url, nil)
        }
    }

    static func encodeDeferredBase64(_ raw: String) -> String {
        Data(raw.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    static func fetchItemsWithDiagnostics(
        kind: UpstreamKind,
        config: JSONValue,
        sourceIDKey: String? = nil,
        upstreamIDKey: String? = nil,
        onBatch: (@Sendable ([CatalogItem]) async -> Void)? = nil
    ) async -> (seriesPrefix: String?, items: [CatalogItem], errorMessage: String?) {
        let rawURL = (config["url"]?.string ?? config["baseURL"]?.string ?? config["folderID"]?.string ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawURL.isEmpty else { return (nil, [], "Thiếu URL nguồn lưu trữ.") }

        if let unsupported = CloudDriveDetector.unsupportedHostReason(for: rawURL) {
            return (nil, [], unsupported)
        }

        let explicitKeychainID = config["authKeychainID"]?.string
        let scopedFallback = (explicitKeychainID?.isEmpty == false)
            ? explicitKeychainID
            : ((sourceIDKey?.isEmpty == false && upstreamIDKey?.isEmpty == false)
                ? "\(sourceIDKey!)::\(upstreamIDKey!)"
                : sourceIDKey)
        let creds = CloudHTTPAuthRegistry.resolveCredentials(
            from: config,
            fallbackKey: scopedFallback,
            secondaryFallbackKey: sourceIDKey
        )
        let maxDepth = min(max(config["maxDepth"]?.int ?? 3, 0), 4)
        let explicitSubpath = config["path"]?.string ?? config["prefix"]?.string
        let publicBaseURL = config["publicBaseURL"]?.string ?? config["cdnBaseURL"]?.string

        switch kind {
        case .googleDrivePublic:
            let resourceKey = DrivePublicResolver.resourceKey(from: rawURL)
            if let folderID = DrivePublicResolver.folderID(from: rawURL) ?? (!rawURL.contains("://") && rawURL.count > 10 ? rawURL : nil) {
                let items = await DrivePublicResolver.fetchPublicFolderItems(
                    folderID: folderID,
                    resourceKey: resourceKey,
                    creds: creds,
                    onBatch: onBatch
                )
                let err = items.isEmpty ? "Không đọc được tệp từ Google Drive. Hãy chắc chắn thư mục đã bật 'Bất kỳ ai có đường liên kết đều có thể xem'." : nil
                return (seriesPrefix(kind: .googleDrivePublic, canonicalKey: folderID), items, err)
            }
            if let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL),
               let fileID = DrivePublicResolver.extractFileID(from: url) {
                let items = await fetchGoogleDriveSingleFile(fileID: fileID, resourceKey: resourceKey, creds: creds)
                return (seriesPrefix(kind: .googleDrivePublic, canonicalKey: fileID), items, items.isEmpty ? "Không đọc được tệp Google Drive." : nil)
            }
            return (nil, [], "Link Google Drive không hợp lệ.")

        case .oneDrive:
            let prefix = seriesPrefix(kind: .oneDrive, canonicalKey: rawURL)
            let entries = await fetchOneDriveEntries(
                shareURLString: rawURL,
                creds: creds,
                sourceIDKey: sourceIDKey,
                authKeychainKey: scopedFallback,
                maxDepth: maxDepth
            ) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "OneDrive")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "OneDrive")
            let err = items.isEmpty ? "Không đọc được thư mục OneDrive/SharePoint. Hãy kiểm tra quyền chia sẻ công khai ('Anyone with the link can view') hoặc nhập Access Token." : nil
            return (prefix, items, err)

        case .dropbox:
            let prefix = seriesPrefix(kind: .dropbox, canonicalKey: rawURL)
            let entries = await fetchDropboxEntries(urlString: rawURL, creds: creds, sourceIDKey: scopedFallback ?? sourceIDKey, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "Dropbox")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "Dropbox")
            let err = items.isEmpty ? "Không đọc được liên kết Dropbox. Hãy đảm bảo link chia sẻ công khai (/scl/fo/ hoặc /scl/fi/) hoặc thêm Access Token." : nil
            return (prefix, items, err)

        case .webdav:
            guard let baseURL = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL WebDAV không hợp lệ.") }
            let targetURL = appendSubpath(explicitSubpath, to: baseURL)
            let hdrs = creds.resolvedHTTPHeaders()
            if !hdrs.isEmpty { registerOriginAuth(for: targetURL, headers: hdrs) }
            let prefix = seriesPrefix(kind: .webdav, canonicalKey: targetURL.absoluteString)
            let label = targetURL.host ?? "WebDAV"
            let result = await fetchWebDAVEntries(rootURL: targetURL, headers: hdrs, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: label)
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: result.entries, seriesID: prefix, sourceLabel: label)
            let err: String? = items.isEmpty ? (result.lastStatus == 401 || result.lastStatus == 403
                ? "Máy chủ WebDAV yêu cầu tài khoản/mật khẩu (HTTP \(result.lastStatus))."
                : "Không tìm thấy tệp media tại WebDAV (\(result.lastStatus > 0 ? "HTTP \(result.lastStatus)" : "lỗi kết nối")).") : nil
            return (prefix, items, err)

        case .nextcloudPublic:
            guard let shareURL = CloudDriveDetector.normalizedHTTPURL(from: rawURL),
                  let dav = buildNextcloudPublicDAV(from: shareURL, password: creds.password, explicitSubpath: explicitSubpath) else {
                return (nil, [], "Link chia sẻ Nextcloud/OwnCloud không hợp lệ.")
            }
            let prefix = seriesPrefix(kind: .nextcloudPublic, canonicalKey: shareURL.absoluteString)
            let label = shareURL.host ?? "Nextcloud"
            if !dav.headers.isEmpty { registerOriginAuth(for: dav.url, headers: dav.headers) }
            var result = await fetchWebDAVEntries(rootURL: dav.url, headers: dav.headers, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: label)
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            // Fallback to legacy `/public.php/webdav/` if `/public.php/dav/files/<token>/` fails or returns 0
            if result.entries.isEmpty, let legacyDAV = buildNextcloudLegacyWebDAV(from: shareURL, password: creds.password, explicitSubpath: explicitSubpath) {
                registerOriginAuth(for: legacyDAV.url, headers: legacyDAV.headers)
                result = await fetchWebDAVEntries(rootURL: legacyDAV.url, headers: legacyDAV.headers, maxDepth: maxDepth, onEntriesBatch: nil)
            }
            let items = MediaFolderGrouper.group(entries: result.entries, seriesID: prefix, sourceLabel: label)
            let err: String? = items.isEmpty ? (result.lastStatus == 401
                ? "Liên kết Nextcloud/OwnCloud có mật khẩu. Hãy nhập mật khẩu chia sẻ."
                : "Không đọc được tệp từ Nextcloud/OwnCloud (HTTP \(result.lastStatus)).") : nil
            return (prefix, items, err)

        case .alist:
            guard let baseURL = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL Alist/OpenList không hợp lệ.") }
            let prefix = seriesPrefix(kind: .alist, canonicalKey: baseURL.absoluteString)
            let label = baseURL.host ?? "Alist"
            let entries = await fetchAlistEntries(
                url: baseURL,
                explicitPath: explicitSubpath,
                creds: creds,
                sourceIDKey: sourceIDKey,
                authKeychainKey: scopedFallback,
                maxDepth: maxDepth
            ) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: label)
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: label)
            let err = items.isEmpty ? "Không đọc được danh sách Alist/OpenList. Hãy kiểm tra đường dẫn thư mục hoặc nhập mật khẩu/token." : nil
            return (prefix, items, err)

        case .s3Public:
            guard let baseURL = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL S3/R2 không hợp lệ.") }
            let hdrs = creds.resolvedHTTPHeaders()
            if !hdrs.isEmpty { registerOriginAuth(for: baseURL, headers: hdrs) }
            let entries = await fetchS3PublicEntries(bucketURL: baseURL, prefixFilter: explicitSubpath, publicBaseURL: publicBaseURL, headers: hdrs)
            let prefix = seriesPrefix(kind: .s3Public, canonicalKey: baseURL.absoluteString)
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: baseURL.host ?? "S3")
            let err = items.isEmpty ? "Không đọc được danh sách bucket S3/R2 (cần bật ListBucket công khai hoặc cung cấp URL gốc có danh sách XML)." : nil
            return (prefix, items, err)

        case .httpIndex:
            guard let baseURL = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL thư mục HTTP không hợp lệ.") }
            let targetURL = appendSubpath(explicitSubpath, to: baseURL)
            let hdrs = creds.resolvedHTTPHeaders()
            if !hdrs.isEmpty { registerOriginAuth(for: targetURL, headers: hdrs) }
            let prefix = seriesPrefix(kind: .httpIndex, canonicalKey: targetURL.absoluteString)
            let label = targetURL.host ?? "HTTP Index"
            let entries = await fetchHTTPAutoindexEntries(rootURL: targetURL, headers: hdrs, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: label)
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: label)
            let err = items.isEmpty ? "Trang web không trả về danh sách tệp media (HTTP Autoindex)." : nil
            return (prefix, items, err)

        case .pcloudPublic:
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL pCloud không hợp lệ.") }
            let prefix = seriesPrefix(kind: .pcloudPublic, canonicalKey: url.absoluteString)
            let entries = await fetchPCloudEntries(shareURL: url, creds: creds) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "pCloud")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "pCloud")
            let err = items.isEmpty ? "Không đọc được liên kết pCloud. Hãy kiểm tra link chia sẻ công khai hoặc mật khẩu." : nil
            return (prefix, items, err)

        case .pixeldrain:
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL Pixeldrain không hợp lệ.") }
            let entries = await fetchPixeldrainEntries(url: url, creds: creds)
            let prefix = seriesPrefix(kind: .pixeldrain, canonicalKey: url.absoluteString)
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "Pixeldrain")
            let err = items.isEmpty ? "Không đọc được tệp/danh sách Pixeldrain (nếu mạng chặn pixeldrain.com, hãy thử đổi sang pixeldrain.net)." : nil
            return (prefix, items, err)

        case .gofile:
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL Gofile không hợp lệ.") }
            let prefix = seriesPrefix(kind: .gofile, canonicalKey: url.absoluteString)
            let entries = await fetchGofileEntries(
                url: url,
                creds: creds,
                sourceIDKey: sourceIDKey,
                authKeychainKey: scopedFallback,
                maxDepth: maxDepth
            ) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "Gofile")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "Gofile")
            let err = items.isEmpty ? "Không đọc được thư mục Gofile (kiểm tra link còn hạn hoặc mật khẩu thư mục)." : nil
            return (prefix, items, err)

        case .yandexDisk:
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL Yandex Disk không hợp lệ.") }
            let prefix = seriesPrefix(kind: .yandexDisk, canonicalKey: url.absoluteString)
            let entries = await fetchYandexDiskEntries(shareURL: url, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "Yandex Disk")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "Yandex Disk")
            let err = items.isEmpty ? "Không đọc được thư mục Yandex Disk công khai." : nil
            return (prefix, items, err)

        case .mediaFire:
            guard let url = CloudDriveDetector.normalizedHTTPURL(from: rawURL) else { return (nil, [], "URL MediaFire không hợp lệ.") }
            let prefix = seriesPrefix(kind: .mediaFire, canonicalKey: url.absoluteString)
            let entries = await fetchMediaFireEntries(shareURL: url, maxDepth: maxDepth) { partialEntries in
                guard let onBatch, !partialEntries.isEmpty else { return }
                let grouped = MediaFolderGrouper.group(entries: partialEntries, seriesID: prefix, sourceLabel: "MediaFire")
                if !grouped.isEmpty { await onBatch(grouped) }
            }
            let items = MediaFolderGrouper.group(entries: entries, seriesID: prefix, sourceLabel: "MediaFire")
            let err = items.isEmpty ? "Không đọc được tệp/thư mục MediaFire." : nil
            return (prefix, items, err)

        default:
            return (nil, [], nil)
        }
    }

    // MARK: 1) Google Drive Single File

    private static func fetchGoogleDriveSingleFile(fileID: String, resourceKey: String? = nil, creds: CloudAuthCredentials? = nil) async -> [CatalogItem] {
        guard let direct = DrivePublicResolver.directDownload(fileID: fileID, resourceKey: resourceKey) else { return [] }
        var filename = "Drive-\(fileID.prefix(8)).mp4"

        // Try Drive API v3 metadata first when API key or OAuth token is provided
        if let metaName = await DrivePublicResolver.fetchSingleFileNameViaAPI(fileID: fileID, resourceKey: resourceKey, creds: creds) {
            filename = metaName
        } else {
            var headReq = URLRequest(url: direct)
            headReq.httpMethod = "HEAD"
            headReq.timeoutInterval = 8
            headReq.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
            if let (_, resp) = try? await MeineNetwork.apiSession.data(for: headReq),
               let http = resp as? HTTPURLResponse {
                let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                if let disp = http.value(forHTTPHeaderField: "Content-Disposition"),
                   let extracted = extractFilenameFromContentDisposition(disp),
                   !extracted.lowercased().hasSuffix(".html") {
                    filename = extracted
                } else if !ctype.contains("text/html"),
                          let suggested = http.suggestedFilename,
                          !suggested.isEmpty {
                    let lowerS = suggested.lowercased()
                    if lowerS != "uc" && lowerS != "download" && !lowerS.hasSuffix(".html") && !lowerS.hasSuffix(".htm") {
                        filename = suggested
                    }
                }
            }
            // If Drive returned an HTML confirm page or generic filename, scrape `<meta property="og:title">` from `/file/d/<id>/view`
            if filename == "Drive-\(fileID.prefix(8)).mp4",
               let viewURL = URL(string: "https://drive.google.com/file/d/\(fileID)/view") {
                var vreq = URLRequest(url: viewURL)
                vreq.timeoutInterval = 8
                vreq.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
                if let (vdata, vresp) = try? await MeineNetwork.apiSession.data(for: vreq),
                   (200..<300).contains((vresp as? HTTPURLResponse)?.statusCode ?? 0),
                   let html = String(data: vdata.prefix(120_000), encoding: .utf8),
                   let m = try? NSRegularExpression(pattern: #"<meta\s+property="og:title"\s+content="([^"]+)""#, options: .caseInsensitive)
                    .firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)),
                   m.numberOfRanges >= 2 {
                    let ogTitle = MediaFolderGrouper.decodeHTMLEntities((html as NSString).substring(with: m.range(at: 1)))
                        .replacingOccurrences(of: " - Google Drive", with: "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !ogTitle.isEmpty {
                        filename = (ogTitle as NSString).pathExtension.isEmpty ? "\(ogTitle).mp4" : ogTitle
                    }
                }
            }
        }
        let rawToken = (creds?.token ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let useOAuthMedia = !rawToken.isEmpty && !rawToken.hasPrefix("AIza")
        let primaryURLStr: String
        let mirrorURLStr: String?
        if useOAuthMedia {
            primaryURLStr = "https://www.googleapis.com/drive/v3/files/\(fileID)?alt=media&supportsAllDrives=true&acknowledgeAbuse=true"
            mirrorURLStr = direct.absoluteString
            let authVal = rawToken.lowercased().hasPrefix("bearer ") ? rawToken : "Bearer \(rawToken)"
            CloudHTTPAuthRegistry.shared.register(urlPrefix: "https://www.googleapis.com", headers: ["Authorization": authVal])
        } else {
            primaryURLStr = direct.absoluteString
            mirrorURLStr = DrivePublicResolver.legacyFallbackDownload(fileID: fileID, resourceKey: resourceKey)?.absoluteString
        }
        let entry = MediaFolderGrouper.RemoteFileEntry(
            id: "gdrive-\(fileID)",
            filename: filename,
            url: primaryURLStr,
            mirrorURL: mirrorURLStr,
            thumbnailURL: DrivePublicResolver.thumbnailURL(fileID: fileID)
        )
        return MediaFolderGrouper.group(entries: [entry], seriesID: "gdrive-folder-\(fileID)", sourceLabel: "Google Drive")
    }

    private static func extractFilenameFromContentDisposition(_ header: String) -> String? {
        if let range = header.range(of: "filename*=UTF-8''", options: .caseInsensitive) {
            let tail = String(header[range.upperBound...]).split(separator: ";").first.map(String.init) ?? ""
            if let decoded = tail.removingPercentEncoding, !decoded.isEmpty { return decoded }
        }
        if let range = header.range(of: "filename=", options: .caseInsensitive) {
            let tail = String(header[range.upperBound...]).split(separator: ";").first.map(String.init) ?? ""
            let cleaned = tail.trimmingCharacters(in: CharacterSet(charactersIn: "\"' "))
            if !cleaned.isEmpty { return cleaned }
        }
        return nil
    }

    private static let desktopSafariUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15"

    /// Resolves HTTP redirects for short links (`1drv.ms`, `db.tt`, `pc.cd`) cleanly without `Range: bytes=0-0`.
    private static func expandShortRedirectURL(_ url: URL) async -> URL {
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headReq.timeoutInterval = 12
        headReq.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
        if let (_, resp) = try? await MeineNetwork.apiSession.data(for: headReq),
           let finalURL = resp.url,
           finalURL.absoluteString != url.absoluteString {
            return finalURL
        }
        var getReq = URLRequest(url: url)
        getReq.httpMethod = "GET"
        getReq.timeoutInterval = 12
        getReq.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
        if let (_, resp) = try? await MeineNetwork.apiSession.data(for: getReq),
           let finalURL = resp.url {
            return finalURL
        }
        return url
    }

    // MARK: 2) OneDrive / SharePoint Public Share (Badger v2.0 + SharePoint Tenant + Legacy v1.0 + HTML Fallback)

    static func encodeOneDriveShareToken(_ urlString: String) -> String {
        let b64 = Data(urlString.utf8).base64EncodedString()
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "+", with: "-")
            .trimmingCharacters(in: CharacterSet(charactersIn: "="))
        return "u!\(b64)"
    }

    private static func decodeBase64URLString(_ raw: String) -> String? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private actor OneDriveBadgerTokenCache {
        static let shared = OneDriveBadgerTokenCache()
        private var token: String?
        private var expiresAt: Date = .distantPast

        func validToken(forceRefresh: Bool = false) async -> String? {
            if !forceRefresh, let token, Date() < expiresAt { return token }
            guard let url = URL(string: "https://api-badgerp.svc.ms/v1.0/token") else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 8
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(CloudDriveResolver.desktopSafariUA, forHTTPHeaderField: "User-Agent")
            req.httpBody = Data(#"{"appId":"5cbed6ac-a083-4e14-b191-b4ba07653de2"}"#.utf8)
            guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let fresh = json["token"]?.string, !fresh.isEmpty else { return nil }
            self.token = fresh
            self.expiresAt = Date().addingTimeInterval(45 * 60)
            return fresh
        }

        func invalidate() {
            token = nil
            expiresAt = .distantPast
        }
    }

    private static func fetchOneDriveBadgerToken(forceRefresh: Bool = false) async -> String? {
        await OneDriveBadgerTokenCache.shared.validToken(forceRefresh: forceRefresh)
    }

    private static func probeOneDriveSharePage(_ url: URL, cacheKey: String? = nil, bypassCache: Bool = false) async -> (finalURL: URL, html: String?, cookieHeader: String?) {
        let key = cacheKey ?? url.absoluteString
        if !bypassCache, let cached = await OneDriveShareProbeCache.shared.get(for: key) {
            return (cached.finalURL, cached.html, cached.cookieHeader)
        }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.timeoutInterval = 12
        req.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else {
            return (url, nil, nil)
        }
        let finalURL = resp.url ?? url
        var cookieMap: [String: String] = [:]
        if let stored = HTTPCookieStorage.shared.cookies(for: finalURL) {
            for c in stored { cookieMap[c.name] = c.value }
        }
        if let http = resp as? HTTPURLResponse,
           let fields = http.allHeaderFields as? [String: String],
           let respURL = http.url {
            for c in HTTPCookie.cookies(withResponseHeaderFields: fields, for: respURL) {
                cookieMap[c.name] = c.value
            }
        }
        let cookieHeader: String? = cookieMap.isEmpty ? nil : cookieMap.map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
        let snippet = data.count <= 1_500_000 ? String(data: data, encoding: .utf8) : String(data: data.prefix(512_000), encoding: .utf8)
        await OneDriveShareProbeCache.shared.set(
            OneDriveShareProbeCache.ProbeResult(
                finalURL: finalURL,
                html: snippet,
                cookieHeader: cookieHeader,
                expiresAt: Date().addingTimeInterval(15 * 60)
            ),
            for: key
        )
        return (finalURL, snippet, cookieHeader)
    }

    private enum OneDriveAuthMode: Sendable {
        case graphV1
        case sharePoint
        case badgerV2
        case legacyV1
    }

    private static func fetchOneDriveFreshDownloadURL(
        shareURLString: String,
        itemID: String,
        driveID: String?,
        filenameHint: String? = nil,
        creds: CloudAuthCredentials,
        sourceIDKey: String? = nil,
        bypassProbeCache: Bool = false
    ) async -> URL? {
        let userHeaders = creds.resolvedHTTPHeaders()
        let hasUserBearer = userHeaders["Authorization"] != nil

        async let probeTask: (finalURL: URL, html: String?, cookieHeader: String?)? = {
            guard let initialURL = CloudDriveDetector.normalizedHTTPURL(from: shareURLString) else { return nil }
            return await probeOneDriveSharePage(initialURL, cacheKey: shareURLString, bypassCache: bypassProbeCache)
        }()
        async let badgerTask: String? = hasUserBearer ? nil : fetchOneDriveBadgerToken(forceRefresh: bypassProbeCache)

        let probe = await probeTask
        let canonicalURL = probe?.finalURL ?? CloudDriveDetector.normalizedHTTPURL(from: shareURLString)
        let canonicalHost = (canonicalURL?.host ?? "").lowercased()
        let probeCookie = probe?.cookieHeader
        let badgerToken: String? = (hasUserBearer || canonicalHost.hasSuffix(".sharepoint.com")) ? nil : await badgerTask

        var candidateTokens: [String] = []
        func appendTok(_ tok: String) {
            if !tok.isEmpty && !candidateTokens.contains(tok) { candidateTokens.append(tok) }
        }
        if let canonicalStr = canonicalURL?.absoluteString {
            appendTok(encodeOneDriveShareToken(canonicalStr))
        }
        appendTok(encodeOneDriveShareToken(shareURLString))
        if let canonicalURL,
           let comps = URLComponents(url: canonicalURL, resolvingAgainstBaseURL: false),
           let redeem = comps.queryItems?.first(where: { $0.name.lowercased() == "redeem" })?.value,
           !redeem.isEmpty {
            if let decodedURL = decodeBase64URLString(redeem), decodedURL.hasPrefix("http") {
                appendTok(encodeOneDriveShareToken(decodedURL))
            }
            appendTok("u!\(redeem.trimmingCharacters(in: CharacterSet(charactersIn: "=")))")
        }

        let encItem = itemID.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? itemID
        let encDrive = driveID?.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed)

        var candidates: [(url: URL, auth: String?, cookie: String?, prefer: Bool, mode: OneDriveAuthMode)] = []
        if !itemID.isEmpty {
            if hasUserBearer {
                if let encDrive, !encDrive.isEmpty,
                   let u = URL(string: "https://graph.microsoft.com/v1.0/drives/\(encDrive)/items/\(encItem)") {
                    candidates.append((u, userHeaders["Authorization"], nil, true, .graphV1))
                }
                for tok in candidateTokens.prefix(2) {
                    if let u = URL(string: "https://graph.microsoft.com/v1.0/shares/\(tok)/items/\(encItem)") {
                        candidates.append((u, userHeaders["Authorization"], nil, true, .graphV1))
                    }
                }
            }
            if canonicalHost.hasSuffix(".sharepoint.com") {
                let spBase = "https://\(canonicalHost)/_api/v2.0"
                if let encDrive, !encDrive.isEmpty,
                   let u = URL(string: "\(spBase)/drives/\(encDrive)/items/\(encItem)") {
                    candidates.append((u, nil, probeCookie, true, .sharePoint))
                }
                for tok in candidateTokens.prefix(2) {
                    if let u = URL(string: "\(spBase)/shares/\(tok)/items/\(encItem)") {
                        candidates.append((u, nil, probeCookie, true, .sharePoint))
                    }
                }
            }
            if let badgerToken, !badgerToken.isEmpty {
                if let encDrive, !encDrive.isEmpty,
                   let u = URL(string: "https://my.microsoftpersonalcontent.com/_api/v2.0/drives/\(encDrive)/items/\(encItem)") {
                    candidates.append((u, "Badger \(badgerToken)", nil, true, .badgerV2))
                }
                for tok in candidateTokens.prefix(2) {
                    if let u = URL(string: "https://my.microsoftpersonalcontent.com/_api/v2.0/shares/\(tok)/items/\(encItem)") {
                        candidates.append((u, "Badger \(badgerToken)", nil, true, .badgerV2))
                    }
                }
            }
            if let encDrive, !encDrive.isEmpty,
               let u = URL(string: "https://api.onedrive.com/v1.0/drives/\(encDrive)/items/\(encItem)") {
                candidates.append((u, hasUserBearer ? userHeaders["Authorization"] : nil, nil, false, .legacyV1))
            }
            for tok in candidateTokens.prefix(2) {
                if let u = URL(string: "https://api.onedrive.com/v1.0/shares/\(tok)/items/\(encItem)") {
                    candidates.append((u, hasUserBearer ? userHeaders["Authorization"] : nil, nil, false, .legacyV1))
                }
            }
        }

        for cand in candidates {
            var req = URLRequest(url: cand.url)
            req.timeoutInterval = 10
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
            for (k, v) in userHeaders { req.setValue(v, forHTTPHeaderField: k) }
            if let auth = cand.auth, req.value(forHTTPHeaderField: "Authorization") == nil {
                req.setValue(auth, forHTTPHeaderField: "Authorization")
            }
            if let cookie = cand.cookie, req.value(forHTTPHeaderField: "Cookie") == nil {
                req.setValue(cookie, forHTTPHeaderField: "Cookie")
            }
            if cand.prefer {
                req.setValue("autoredeem", forHTTPHeaderField: "Prefer")
            }
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  let http = resp as? HTTPURLResponse else { continue }
            if (http.statusCode == 401 || http.statusCode == 403), cand.mode == .badgerV2 {
                await OneDriveBadgerTokenCache.shared.invalidate()
                continue
            }
            guard (200..<300).contains(http.statusCode),
                  let json = JSONValue.decodeFast(from: data),
                  let freshDL = json["@content.downloadUrl"]?.string ?? json["@microsoft.graph.downloadUrl"]?.string,
                  let resolved = URL(string: freshDL) else { continue }
            return resolved
        }

        let entries = await fetchOneDriveEntries(
            shareURLString: shareURLString,
            creds: creds,
            sourceIDKey: sourceIDKey,
            authKeychainKey: nil,
            maxDepth: 4,
            bypassProbeCache: bypassProbeCache
        )
        let matchedEntry: MediaFolderGrouper.RemoteFileEntry? = {
            if !itemID.isEmpty, let byID = entries.first(where: { $0.id == "od-\(itemID)" }) {
                return byID
            }
            if let hint = filenameHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !hint.isEmpty {
                return entries.first(where: { $0.filename.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == hint })
            }
            return nil
        }()
        if let match = matchedEntry {
            if let comps = URLComponents(string: match.url),
               let dlEnc = comps.queryItems?.first(where: { $0.name == "dl" })?.value,
               let dlRaw = decodeBase64URLString(dlEnc),
               let resolved = URL(string: dlRaw) {
                return resolved
            }
            if let direct = URL(string: match.url), direct.scheme?.hasPrefix("http") == true {
                return direct
            }
        }
        return nil
    }

    private static func fetchOneDriveEntries(
        shareURLString: String,
        creds: CloudAuthCredentials,
        sourceIDKey: String? = nil,
        authKeychainKey: String? = nil,
        maxDepth: Int,
        bypassProbeCache: Bool = false,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        guard let initialURL = CloudDriveDetector.normalizedHTTPURL(from: shareURLString) else { return [] }
        let userHeaders = creds.resolvedHTTPHeaders()
        let hasUserBearer = userHeaders["Authorization"] != nil

        // Probe share page & warm cached Badger token concurrently!
        async let probeTask = probeOneDriveSharePage(initialURL, cacheKey: shareURLString, bypassCache: bypassProbeCache)
        async let badgerTask: String? = hasUserBearer ? nil : fetchOneDriveBadgerToken(forceRefresh: bypassProbeCache)
        let probe = await probeTask
        let canonicalURL = probe.finalURL
        let canonicalString = canonicalURL.absoluteString
        let canonicalHost = (canonicalURL.host ?? "").lowercased()
        let badgerToken: String? = (hasUserBearer || canonicalHost.hasSuffix(".sharepoint.com")) ? nil : await badgerTask

        // Collect all candidate share tokens (expanded URL, original URL, decoded `redeem` param if present).
        var candidateTokens: [String] = []
        func appendToken(_ tok: String) {
            if !tok.isEmpty && !candidateTokens.contains(tok) { candidateTokens.append(tok) }
        }
        appendToken(encodeOneDriveShareToken(canonicalString))
        appendToken(encodeOneDriveShareToken(shareURLString))

        var queryCID: String? = nil
        var queryResid: String? = nil
        var queryAuthKey: String? = nil
        if let comps = URLComponents(url: canonicalURL, resolvingAgainstBaseURL: false) {
            for item in comps.queryItems ?? [] {
                let lower = item.name.lowercased()
                guard let val = item.value, !val.isEmpty else { continue }
                if lower == "redeem" {
                    if let decodedURL = decodeBase64URLString(val), decodedURL.hasPrefix("http") {
                        appendToken(encodeOneDriveShareToken(decodedURL))
                    }
                    let trimmedRedeem = val.trimmingCharacters(in: CharacterSet(charactersIn: "="))
                    appendToken("u!\(trimmedRedeem)")
                } else if lower == "cid" {
                    queryCID = val
                } else if lower == "resid" || lower == "id" {
                    if queryResid == nil || lower == "resid" { queryResid = val }
                } else if lower == "authkey" {
                    queryAuthKey = val
                }
            }
        }

        let probeCookie = probe.cookieHeader
        @Sendable func buildHeaders(for mode: OneDriveAuthMode) -> [String: String] {
            var hdrs: [String: String] = [
                "Accept": "application/json",
                "User-Agent": desktopSafariUA
            ]
            for (k, v) in userHeaders { hdrs[k] = v }
            switch mode {
            case .graphV1:
                break
            case .sharePoint:
                hdrs["Prefer"] = "autoredeem"
                if let cookie = probeCookie, hdrs["Cookie"] == nil {
                    hdrs["Cookie"] = cookie
                }
            case .badgerV2:
                hdrs["Prefer"] = "autoredeem"
                if let badgerToken, hdrs["Authorization"] == nil {
                    hdrs["Authorization"] = "Badger \(badgerToken)"
                }
            case .legacyV1:
                // Legacy v1.0 rejects `Authorization: Badger ...` with HTTP 401 — send user headers only.
                break
            }
            return hdrs
        }

        @Sendable func getJSON(_ url: URL, mode: OneDriveAuthMode) async -> JSONValue? {
            var req = URLRequest(url: url)
            req.timeoutInterval = 11
            for (k, v) in buildHeaders(for: mode) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            return JSONValue.decodeFast(from: data)
        }

        // Build candidate API strategies and race them in parallel (first valid root JSON wins & cancels losers!)
        struct OneDriveStrategy: Sendable {
            let base: String
            let tok: String
            let mode: OneDriveAuthMode
        }
        struct RootWin: Sendable {
            let base: String
            let tok: String
            let mode: OneDriveAuthMode
            let rootJSON: JSONValue
            let explicitChildren: [JSONValue]?
            let explicitNextLink: String?
        }

        var strategies: [OneDriveStrategy] = []
        if hasUserBearer {
            for tok in candidateTokens.prefix(2) {
                strategies.append(OneDriveStrategy(base: "https://graph.microsoft.com/v1.0", tok: tok, mode: .graphV1))
            }
        }
        if canonicalHost.hasSuffix(".sharepoint.com") {
            for tok in candidateTokens.prefix(2) {
                strategies.append(OneDriveStrategy(base: "https://\(canonicalHost)/_api/v2.0", tok: tok, mode: .sharePoint))
            }
        }
        for tok in candidateTokens.prefix(2) {
            strategies.append(OneDriveStrategy(base: "https://my.microsoftpersonalcontent.com/_api/v2.0", tok: tok, mode: .badgerV2))
        }
        for tok in candidateTokens.prefix(2) {
            strategies.append(OneDriveStrategy(base: "https://api.onedrive.com/v1.0", tok: tok, mode: .legacyV1))
        }

        let winner: RootWin? = await withTaskGroup(of: RootWin?.self) { group in
            for strat in strategies {
                group.addTask {
                    // Try expanded children + thumbnails first; fall back to 2-step `/driveItem` + `/children`
                    if let u = URL(string: "\(strat.base)/shares/\(strat.tok)/driveItem?$expand=children($top=200;$expand=thumbnails)"),
                       let json = await getJSON(u, mode: strat.mode) {
                        return RootWin(base: strat.base, tok: strat.tok, mode: strat.mode, rootJSON: json, explicitChildren: nil, explicitNextLink: nil)
                    }
                    guard !Task.isCancelled else { return nil }
                    if let u = URL(string: "\(strat.base)/shares/\(strat.tok)/driveItem?$expand=children"),
                       let json = await getJSON(u, mode: strat.mode) {
                        return RootWin(base: strat.base, tok: strat.tok, mode: strat.mode, rootJSON: json, explicitChildren: nil, explicitNextLink: nil)
                    }
                    guard !Task.isCancelled else { return nil }
                    if let u = URL(string: "\(strat.base)/shares/\(strat.tok)/driveItem"),
                       let json = await getJSON(u, mode: strat.mode) {
                        var expChildren: [JSONValue]? = nil
                        var expNext: String? = nil
                        if json["folder"] != nil {
                            if let chURL = URL(string: "\(strat.base)/shares/\(strat.tok)/driveItem/children?$top=200"),
                               let chJSON = await getJSON(chURL, mode: strat.mode),
                               let vals = chJSON["value"]?.array {
                                expChildren = vals
                                expNext = chJSON["@odata.nextLink"]?.string
                            } else if let itemID = json["id"]?.string,
                                      let driveID = json["parentReference"]?["driveId"]?.string,
                                      let chURL = URL(string: "\(strat.base)/drives/\(driveID)/items/\(itemID)/children?$top=200"),
                                      let chJSON = await getJSON(chURL, mode: strat.mode),
                                      let vals = chJSON["value"]?.array {
                                expChildren = vals
                                expNext = chJSON["@odata.nextLink"]?.string
                            }
                        }
                        return RootWin(base: strat.base, tok: strat.tok, mode: strat.mode, rootJSON: json, explicitChildren: expChildren, explicitNextLink: expNext)
                    }
                    return nil
                }
            }
            for await res in group {
                if let res {
                    group.cancelAll()
                    return res
                }
            }
            return nil
        }

        var activeBase = winner?.base ?? ""
        var activeTok = winner?.tok ?? (candidateTokens.first ?? encodeOneDriveShareToken(canonicalString))
        var activeMode: OneDriveAuthMode = winner?.mode ?? .badgerV2
        var rootJSON: JSONValue? = winner?.rootJSON
        let explicitRootChildren: [JSONValue]? = winner?.explicitChildren
        let explicitRootNextLink: String? = winner?.explicitNextLink

        // Strategy D: Direct `cid` + `resid` + `authkey` query fallback against legacy `api.onedrive.com/v1.0`
        if rootJSON == nil, let cid = queryCID, let resid = queryResid {
            let authQuery = queryAuthKey.flatMap { ak in
                ak.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed).map { "&authkey=\($0)" }
            } ?? ""
            if let u = URL(string: "https://api.onedrive.com/v1.0/drives/\(cid)/items/\(resid)?$expand=children\(authQuery)"),
               let json = await getJSON(u, mode: .legacyV1) {
                activeBase = "https://api.onedrive.com/v1.0"
                activeMode = .legacyV1
                rootJSON = json
            }
        }

        // Strategy E: Parse OneDrive / SharePoint HTML embedded `g_listData` or direct download links if APIs were blocked
        guard let rootJSON else {
            if let html = probe.html, !html.isEmpty {
                let htmlEntries = parseOneDriveHTMLFallback(html: html, canonicalURL: canonicalURL)
                if !htmlEntries.isEmpty { return htmlEntries }
            }
            // Direct single-file OneDrive / SharePoint download fallback
            if var comps = URLComponents(url: canonicalURL, resolvingAgainstBaseURL: false) {
                var items = comps.queryItems ?? []
                if !items.contains(where: { $0.name.lowercased() == "download" }) {
                    items.append(URLQueryItem(name: "download", value: "1"))
                }
                comps.queryItems = items
                if let dl = comps.url {
                    var filename = canonicalURL.lastPathComponent.removingPercentEncoding ?? canonicalURL.lastPathComponent
                    var headReq = URLRequest(url: dl)
                    headReq.httpMethod = "HEAD"
                    headReq.timeoutInterval = 10
                    headReq.setValue(desktopSafariUA, forHTTPHeaderField: "User-Agent")
                    if let (_, resp) = try? await MeineNetwork.apiSession.data(for: headReq),
                       let http = resp as? HTTPURLResponse {
                        if let disp = http.value(forHTTPHeaderField: "Content-Disposition"),
                           let extracted = extractFilenameFromContentDisposition(disp) {
                            filename = extracted
                        } else if let suggested = http.suggestedFilename, !suggested.isEmpty {
                            filename = suggested
                        }
                    }
                    if !((filename as NSString).pathExtension.isEmpty) {
                        return [MediaFolderGrouper.RemoteFileEntry(
                            id: String(StableHash.sha256Hex(of: canonicalString).prefix(16)),
                            filename: filename,
                            url: dl.absoluteString,
                            mirrorURL: nil
                        )]
                    }
                }
            }
            return []
        }

        // Register required headers ONLY on `activeBase` (`/_api/v2.0`), NEVER root host, so signed `download.aspx?tempauth=` never gets `Authorization: Badger`!
        let contentHeaders = buildHeaders(for: activeMode)
        if !contentHeaders.isEmpty, !activeBase.isEmpty {
            var regHeaders: [String: String] = [:]
            if let auth = contentHeaders["Authorization"] { regHeaders["Authorization"] = auth }
            if let cookie = contentHeaders["Cookie"] { regHeaders["Cookie"] = cookie }
            if !regHeaders.isEmpty {
                CloudHTTPAuthRegistry.shared.register(urlPrefix: activeBase, headers: regHeaders, sourceID: sourceIDKey)
            }
        }

        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visitedIDs = Set<String>()
        var folderQueue: [(id: String, driveID: String?, path: String?, depth: Int)] = []
        let rootDriveID = rootJSON["parentReference"]?["driveId"]?.string

        func extractThumb(_ node: JSONValue) -> String? {
            if let arr = node["thumbnails"]?.array, let first = arr.first {
                return first["large"]?["url"]?.string ?? first["medium"]?["url"]?.string
            }
            return nil
        }

        func ingestNode(_ node: JSONValue, subfolderPath: String?, depth: Int) {
            let itemID = node["id"]?.string ?? UUID().uuidString
            let name = node["name"]?.string ?? ""
            let nodeDriveID = node["parentReference"]?["driveId"]?.string ?? rootDriveID
            if node["folder"] != nil {
                if depth < maxDepth, visitedIDs.insert(itemID).inserted {
                    let nextPath: String? = {
                        guard !name.isEmpty else { return subfolderPath }
                        if let existing = subfolderPath, !existing.isEmpty { return "\(existing)/\(name)" }
                        return name
                    }()
                    folderQueue.append((itemID, nodeDriveID, nextPath, depth + 1))
                }
                return
            }
            let directSignedDL = node["@content.downloadUrl"]?.string
                ?? node["@microsoft.graph.downloadUrl"]?.string
            guard !name.isEmpty, !itemID.isEmpty else { return }
            var qItems: [String] = [
                "share=\(encodeDeferredBase64(shareURLString))",
                "item64=\(encodeDeferredBase64(itemID))",
                "fn=\(encodeDeferredBase64(name))"
            ]
            if let dID = nodeDriveID, !dID.isEmpty {
                qItems.append("drive64=\(encodeDeferredBase64(dID))")
            }
            if let ak = authKeychainKey, !ak.isEmpty {
                qItems.append("ak=\(encodeDeferredBase64(ak))")
            }
            // Only embed true pre-signed download URLs (never `/_api/v2.0/.../content` which breaks after restart).
            if let directSignedDL, !directSignedDL.isEmpty,
               !directSignedDL.lowercased().contains("/_api/v2.0/"),
               !directSignedDL.lowercased().hasSuffix("/content") {
                qItems.append("dl=\(encodeDeferredBase64(directSignedDL))")
                qItems.append("ts=\(Int(Date().timeIntervalSince1970))")
            }
            let deferredOneDriveURL = "meine-cloud://onedrive?\(qItems.joined(separator: "&"))"
            entries.append(MediaFolderGrouper.RemoteFileEntry(
                id: "od-\(itemID)",
                filename: name,
                url: deferredOneDriveURL,
                mirrorURL: nil,
                subfolder: subfolderPath,
                thumbnailURL: extractThumb(node)
            ))
        }

        let initialChildren = explicitRootChildren ?? rootJSON["children"]?.array
        if let children = initialChildren, !children.isEmpty {
            for child in children { ingestNode(child, subfolderPath: nil, depth: 0) }
            var nextRootPage = (explicitRootNextLink ?? rootJSON["children@odata.nextLink"]?.string).flatMap(URL.init(string:))
            var rootPageGuard = 0
            while let pageURL = nextRootPage, rootPageGuard < 6 {
                rootPageGuard += 1
                guard let pageJSON = await getJSON(pageURL, mode: activeMode) else { break }
                for child in pageJSON["value"]?.array ?? [] {
                    ingestNode(child, subfolderPath: nil, depth: 0)
                }
                nextRootPage = pageJSON["@odata.nextLink"]?.string.flatMap(URL.init(string:))
            }
        } else {
            ingestNode(rootJSON, subfolderPath: nil, depth: 0)
        }

        if !entries.isEmpty, !folderQueue.isEmpty, let onEntriesBatch {
            await onEntriesBatch(entries)
        }

        // Parallel subfolder crawl in bounded waves of 4 (4x faster on nested OneDrive libraries!)
        let baseCopy = activeBase
        let tokCopy = activeTok
        let modeCopy = activeMode
        let legacyAuthSuffix: String = (modeCopy == .legacyV1)
            ? (queryAuthKey.flatMap { ak in
                ak.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed).map { "&authkey=\($0)" }
            } ?? "")
            : ""
        var scannedFolders = 0
        while !folderQueue.isEmpty && scannedFolders < 32 {
            let waveSize = min(4, min(folderQueue.count, 32 - scannedFolders))
            let wave = Array(folderQueue.prefix(waveSize))
            folderQueue.removeFirst(waveSize)
            scannedFolders += waveSize

            let wavePages = await withTaskGroup(of: (path: String?, depth: Int, nodes: [JSONValue]).self) { group in
                for next in wave {
                    group.addTask {
                        var candidateEndpoints: [URL] = []
                        if let u1 = URL(string: "\(baseCopy)/shares/\(tokCopy)/items/\(next.id)/children?$top=200&$expand=thumbnails") {
                            candidateEndpoints.append(u1)
                        }
                        if let u2 = URL(string: "\(baseCopy)/shares/\(tokCopy)/items/\(next.id)/children?$top=200") {
                            candidateEndpoints.append(u2)
                        }
                        if let dID = next.driveID, !dID.isEmpty,
                           let u3 = URL(string: "\(baseCopy)/drives/\(dID)/items/\(next.id)/children?$top=200\(legacyAuthSuffix)") {
                            candidateEndpoints.append(u3)
                        }
                        var firstPageJSON: JSONValue? = nil
                        for ep in candidateEndpoints {
                            if let json = await getJSON(ep, mode: modeCopy) {
                                firstPageJSON = json
                                break
                            }
                        }
                        var collected: [JSONValue] = []
                        var currentPageJSON = firstPageJSON
                        var pageGuard = 0
                        while let pageJSON = currentPageJSON, pageGuard < 5 {
                            pageGuard += 1
                            collected.append(contentsOf: pageJSON["value"]?.array ?? [])
                            if let nextLink = pageJSON["@odata.nextLink"]?.string.flatMap(URL.init(string:)) {
                                currentPageJSON = await getJSON(nextLink, mode: modeCopy)
                            } else {
                                currentPageJSON = nil
                            }
                        }
                        return (next.path, next.depth, collected)
                    }
                }
                var out: [(path: String?, depth: Int, nodes: [JSONValue])] = []
                for await r in group { out.append(r) }
                return out
            }

            for wp in wavePages {
                for child in wp.nodes {
                    ingestNode(child, subfolderPath: wp.path, depth: wp.depth)
                }
            }
            if !entries.isEmpty, !folderQueue.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return entries
    }

    private static func parseOneDriveHTMLFallback(html: String, canonicalURL: URL) -> [MediaFolderGrouper.RemoteFileEntry] {
        // Look for SharePoint/OneDrive inline JSON rows containing downloadUrl + name or FileLeafRef
        guard let pairRegex = try? NSRegularExpression(
            pattern: #""name"\s*:\s*"([^"]{2,180}\.[A-Za-z0-9]{2,5})"[^\}]{0,600}"(?:@content\.downloadUrl|@microsoft\.graph\.downloadUrl|downloadUrl)"\s*:\s*"(https?:\\?/\\?/[^"]+)""#
        ) else { return [] }
        let ns = html as NSString
        var out: [MediaFolderGrouper.RemoteFileEntry] = []
        var seen = Set<String>()
        for m in pairRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 3 {
            let name = ns.substring(with: m.range(at: 1))
            let rawURL = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "\\u0026", with: "&")
            guard !name.isEmpty, !rawURL.isEmpty, seen.insert(rawURL).inserted else { continue }
            let stableKey = "\(canonicalURL.absoluteString)|\(name)"
            out.append(MediaFolderGrouper.RemoteFileEntry(
                id: "od-html-\(StableHash.sha256Hex(of: stableKey).prefix(12))",
                filename: name,
                url: rawURL,
                mirrorURL: nil
            ))
        }
        return out
    }

    // MARK: 3) Dropbox Public Links (CSRF Folder Listing API + HTML Fallback + API v2)

    static func rewriteDropboxDirectURL(_ raw: String) -> String {
        guard var comps = URLComponents(string: raw) else { return raw }
        var q = (comps.queryItems ?? []).filter { $0.name != "dl" && $0.name != "raw" }
        q.append(URLQueryItem(name: "raw", value: "1"))
        comps.queryItems = q
        return comps.url?.absoluteString ?? raw
    }

    private static func formURLEncode(_ pairs: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        let str = pairs.map { k, v in
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let ev = v.addingPercentEncoding(withAllowedCharacters: allowed) ?? v
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
        return Data(str.utf8)
    }

    private static func fetchDropboxEntries(
        urlString: String,
        creds: CloudAuthCredentials,
        sourceIDKey: String? = nil,
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        // 1) Optional Dropbox API v2 when user supplies a Bearer access token (0 per-file temp-link RTTs; deferred at playback/download)
        if let token = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty,
           let apiURL = URL(string: "https://api.dropboxapi.com/2/files/list_folder") {
            var fileRows: [(id: String, name: String, pathLower: String, subfolder: String?)] = []
            var cursor: String? = nil
            var pageGuard = 0
            while pageGuard < 10 {
                pageGuard += 1
                let reqURL: URL
                let bodyObj: [String: Any]
                if let c = cursor, let contURL = URL(string: "https://api.dropboxapi.com/2/files/list_folder/continue") {
                    reqURL = contURL
                    bodyObj = ["cursor": c]
                } else {
                    reqURL = apiURL
                    bodyObj = [
                        "path": "",
                        "shared_link": ["url": urlString],
                        "recursive": true
                    ]
                }
                var req = URLRequest(url: reqURL)
                req.httpMethod = "POST"
                req.timeoutInterval = 14
                req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                      let json = JSONValue.decodeFast(from: data),
                      let list = json["entries"]?.array else { break }

                for row in list where row[".tag"]?.string == "file" {
                    guard let name = row["name"]?.string, let pathLower = row["path_lower"]?.string else { continue }
                    let displayPath = row["path_display"]?.string ?? pathLower
                    let parentSegs = displayPath.split(separator: "/").dropLast().map(String.init)
                    let subfolder = parentSegs.isEmpty ? nil : parentSegs.joined(separator: "/")
                    fileRows.append((row["id"]?.string ?? pathLower, name, pathLower, subfolder))
                }
                if json["has_more"]?.bool == true, let nextC = json["cursor"]?.string, !nextC.isEmpty {
                    cursor = nextC
                } else {
                    break
                }
            }

            if !fileRows.isEmpty {
                await CloudDriveResolver.cacheDropboxToken(token, sourceIDKey: sourceIDKey)
                let srcEncoded = encodeDeferredBase64(sourceIDKey ?? "default")
                var out: [MediaFolderGrouper.RemoteFileEntry] = []
                out.reserveCapacity(fileRows.count)
                for item in fileRows {
                    let pathEncoded = encodeDeferredBase64(item.pathLower)
                    out.append(MediaFolderGrouper.RemoteFileEntry(
                        id: item.id,
                        filename: item.name,
                        url: "meine-cloud://dropbox?path=\(pathEncoded)&src=\(srcEncoded)",
                        mirrorURL: nil,
                        subfolder: item.subfolder
                    ))
                }
                if !out.isEmpty {
                    _ = onEntriesBatch
                    return out
                }
            }
        }

        guard let initialURL = CloudDriveDetector.normalizedHTTPURL(from: urlString) else { return [] }
        let url: URL = (initialURL.host?.lowercased() == "db.tt")
            ? await expandShortRedirectURL(initialURL)
            : initialURL

        let pathLower = url.path.lowercased()
        let directRaw = rewriteDropboxDirectURL(url.absoluteString)

        // 2) Single Dropbox file link (`/scl/fi/` or `/s/`), including extensionless links resolved via HEAD Content-Disposition
        if pathLower.contains("/scl/fi/") || (pathLower.contains("/s/") && !pathLower.contains("/sh/")) {
            var name = url.lastPathComponent.removingPercentEncoding ?? url.lastPathComponent
            if (name as NSString).pathExtension.isEmpty, let headURL = URL(string: directRaw) {
                var headReq = URLRequest(url: headURL)
                headReq.httpMethod = "HEAD"
                headReq.timeoutInterval = 10
                headReq.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                if let (_, resp) = try? await MeineNetwork.apiSession.data(for: headReq),
                   let http = resp as? HTTPURLResponse {
                    if let disp = http.value(forHTTPHeaderField: "Content-Disposition"),
                       let extracted = extractFilenameFromContentDisposition(disp) {
                        name = extracted
                    } else if let suggested = http.suggestedFilename, !suggested.isEmpty {
                        name = suggested
                    }
                }
            }
            if !name.isEmpty, !(name as NSString).pathExtension.isEmpty {
                return [MediaFolderGrouper.RemoteFileEntry(
                    id: String(StableHash.sha256Hex(of: directRaw).prefix(16)),
                    filename: name,
                    url: directRaw,
                    mirrorURL: nil
                )]
            }
        }

        // 3) Public Dropbox folder: GET page to obtain `t` CSRF cookie & HTML
        var pageReq = URLRequest(url: url)
        pageReq.timeoutInterval = 14
        pageReq.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
        guard let (pageData, pageResp) = try? await MeineNetwork.apiSession.data(for: pageReq),
              let pageHTTP = pageResp as? HTTPURLResponse,
              (200..<300).contains(pageHTTP.statusCode) else { return [] }
        let finalPageURL = pageHTTP.url ?? url
        let html = String(data: pageData, encoding: .utf8) ?? ""

        // Extract `t` CSRF token from Set-Cookie header or shared cookie storage
        var csrfToken: String? = nil
        var cookieHeaderPairs: [String] = []
        if let fields = pageHTTP.allHeaderFields as? [String: String] {
            let respCookies = HTTPCookie.cookies(withResponseHeaderFields: fields, for: finalPageURL)
            for c in respCookies {
                cookieHeaderPairs.append("\(c.name)=\(c.value)")
                if c.name == "t" { csrfToken = c.value }
            }
        }
        if csrfToken == nil, let stored = HTTPCookieStorage.shared.cookies(for: finalPageURL) {
            for c in stored {
                cookieHeaderPairs.append("\(c.name)=\(c.value)")
                if c.name == "t" { csrfToken = c.value }
            }
        }

        // Extract link_key, secure_hash, rlkey from `/scl/fo/<link_key>/<secure_hash>?rlkey=...` or `/sh/<link_key>/<secure_hash>`
        let pathParts = finalPageURL.path.split(separator: "/").map(String.init)
        let queryItems = URLComponents(url: finalPageURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let rlkey = queryItems.first(where: { $0.name == "rlkey" })?.value ?? ""
        var linkKey = ""
        var secureHash = ""
        var linkType = "s"

        if let foIdx = pathParts.firstIndex(of: "fo"), foIdx + 1 < pathParts.count {
            linkKey = pathParts[foIdx + 1]
            if foIdx + 2 < pathParts.count { secureHash = pathParts[foIdx + 2] }
            linkType = "c"
        } else if let shIdx = pathParts.firstIndex(of: "sh"), shIdx + 1 < pathParts.count {
            linkKey = pathParts[shIdx + 1]
            if shIdx + 2 < pathParts.count { secureHash = pathParts[shIdx + 2] }
            linkType = "s"
        }

        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var seenURLs = Set<String>()

        // 3a) Official Dropbox web folder JSON endpoint (`POST /list_shared_link_folder_entries`) with concurrent waves of 4!
        if let csrfToken, !linkKey.isEmpty,
           let listAPI = URL(string: "https://www.dropbox.com/list_shared_link_folder_entries") {
            let cookieHeader = cookieHeaderPairs.isEmpty ? "t=\(csrfToken)" : cookieHeaderPairs.joined(separator: "; ")
            let lk = linkKey
            let sh = secureHash
            let lt = linkType
            let rk = rlkey
            let refURL = finalPageURL.absoluteString
            var frontier: [(subPath: String, depth: Int)] = [("", 0)]
            var scannedFolders = 0

            while !frontier.isEmpty && scannedFolders < 28 {
                let remaining = 28 - scannedFolders
                let wave = Array(frontier.prefix(min(4, remaining)))
                frontier.removeFirst(wave.count)
                scannedFolders += wave.count

                let waveResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subs: [(String, Int)]).self) { group in
                    for current in wave {
                        group.addTask {
                            var localFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                            var localSubs: [(String, Int)] = []
                            var voucher: String? = nil
                            var pageGuard = 0

                            while pageGuard < 5 {
                                pageGuard += 1
                                var formPairs: [(String, String)] = [
                                    ("is_xhr", "true"),
                                    ("t", csrfToken),
                                    ("link_key", lk),
                                    ("link_type", lt),
                                    ("sub_path", current.subPath)
                                ]
                                if !sh.isEmpty { formPairs.append(("secure_hash", sh)) }
                                if !rk.isEmpty { formPairs.append(("rlkey", rk)) }
                                if let voucher, !voucher.isEmpty { formPairs.append(("voucher", voucher)) }

                                var req = URLRequest(url: listAPI)
                                req.httpMethod = "POST"
                                req.timeoutInterval = 12
                                req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                                req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                                req.setValue(csrfToken, forHTTPHeaderField: "X-Csrf-Token")
                                req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
                                req.setValue(refURL, forHTTPHeaderField: "Referer")
                                req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                                req.httpBody = formURLEncode(formPairs)

                                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                      let json = JSONValue.decodeFast(from: data),
                                      let rows = json["entries"]?.array else { break }

                                let subfolderLabel = current.subPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                                for row in rows {
                                    let name = row["filename"]?.string ?? ""
                                    guard !name.isEmpty else { continue }
                                    if row["is_dir"]?.bool == true {
                                        if current.depth < maxDepth {
                                            let childSub = current.subPath.isEmpty ? "/\(name)" : "\(current.subPath)/\(name)"
                                            localSubs.append((childSub, current.depth + 1))
                                        }
                                        continue
                                    }
                                    if let href = row["href"]?.string, !href.isEmpty {
                                        let direct = rewriteDropboxDirectURL(href)
                                        let thumb = row["thumbnail_url_tmpl"]?.string?
                                            .replacingOccurrences(of: "{{size}}", with: "w640h480")
                                        localFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                            id: String(StableHash.sha256Hex(of: direct).prefix(16)),
                                            filename: name,
                                            url: direct,
                                            mirrorURL: nil,
                                            subfolder: subfolderLabel.isEmpty ? nil : subfolderLabel,
                                            thumbnailURL: thumb
                                        ))
                                    }
                                }

                                if json["has_more_entries"]?.bool == true,
                                   let nextVoucher = json["next_request_voucher"]?.string, !nextVoucher.isEmpty {
                                    voucher = nextVoucher
                                } else {
                                    break
                                }
                            }
                            return (localFiles, localSubs)
                        }
                    }
                    var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subs: [(String, Int)])] = []
                    for await r in group { out.append(r) }
                    return out
                }

                for res in waveResults {
                    for f in res.files where seenURLs.insert(f.url).inserted {
                        entries.append(f)
                    }
                    frontier.append(contentsOf: res.subs)
                }
                if scannedFolders <= 4, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                    await onEntriesBatch(entries)
                }
            }
            if !entries.isEmpty { return entries }
        }

        // 3b) Fallback: unescape Dropbox SPA JSON slashes (`\/` -> `/`, `\u0026` -> `&`) and scrape links
        let unescapedHTML = html
            .replacingOccurrences(of: #"\/"#, with: "/")
            .replacingOccurrences(of: #"\u0026"#, with: "&")
            .replacingOccurrences(of: #"\u003d"#, with: "=")
        if let regex = dropboxFileURLRegex {
            let ns = unescapedHTML as NSString
            for match in regex.matches(in: unescapedHTML, range: NSRange(location: 0, length: ns.length)) {
                let rawHref = MediaFolderGrouper.decodeHTMLEntities(ns.substring(with: match.range))
                let direct = rewriteDropboxDirectURL(rawHref)
                guard seenURLs.insert(direct).inserted, let fileURL = URL(string: direct) else { continue }
                let filename = fileURL.lastPathComponent.removingPercentEncoding ?? fileURL.lastPathComponent
                if !filename.isEmpty, !(filename as NSString).pathExtension.isEmpty {
                    entries.append(MediaFolderGrouper.RemoteFileEntry(
                        id: String(StableHash.sha256Hex(of: direct).prefix(16)),
                        filename: filename,
                        url: direct,
                        mirrorURL: nil
                    ))
                }
            }
        }
        return entries
    }

    // MARK: 4 & 5) WebDAV & Nextcloud/OwnCloud Public Share

    static func buildNextcloudPublicDAV(from shareURL: URL, password: String?, explicitSubpath: String?) -> (url: URL, headers: [String: String])? {
        let parts = shareURL.path.split(separator: "/").map(String.init)
        guard let sIdx = parts.firstIndex(where: { $0.lowercased() == "s" }), sIdx + 1 < parts.count else { return nil }
        let token = parts[sIdx + 1]
        guard !token.isEmpty, let scheme = shareURL.scheme, let host = shareURL.host else { return nil }
        let origin = shareURL.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"

        // Preserve any Nextcloud install subpath prefix before `/index.php/s/` or `/s/` (e.g., `/nextcloud/s/<tok>`)
        let prefixEnd = (sIdx > 0 && parts[sIdx - 1].lowercased() == "index.php") ? (sIdx - 1) : sIdx
        let installPrefix = prefixEnd > 0 ? "/" + parts[0..<prefixEnd].joined(separator: "/") : ""

        let queryPath = URLComponents(url: shareURL, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "path" })?.value
        let sub = (explicitSubpath?.isEmpty == false ? explicitSubpath : queryPath) ?? ""
        let cleanSub = sub.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSub = cleanSub.split(separator: "/")
            .compactMap { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
            .joined(separator: "/")

        let davString = encodedSub.isEmpty
            ? "\(origin)\(installPrefix)/public.php/dav/files/\(token)/"
            : "\(origin)\(installPrefix)/public.php/dav/files/\(token)/\(encodedSub)/"
        guard let davURL = URL(string: davString) else { return nil }

        let authPair = "\(token):\(password ?? "")"
        let b64 = Data(authPair.utf8).base64EncodedString()
        return (davURL, ["Authorization": "Basic \(b64)"])
    }

    private static func buildNextcloudLegacyWebDAV(from shareURL: URL, password: String?, explicitSubpath: String?) -> (url: URL, headers: [String: String])? {
        let parts = shareURL.path.split(separator: "/").map(String.init)
        guard let sIdx = parts.firstIndex(where: { $0.lowercased() == "s" }), sIdx + 1 < parts.count else { return nil }
        let token = parts[sIdx + 1]
        guard !token.isEmpty, let scheme = shareURL.scheme, let host = shareURL.host else { return nil }
        let origin = shareURL.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        let prefixEnd = (sIdx > 0 && parts[sIdx - 1].lowercased() == "index.php") ? (sIdx - 1) : sIdx
        let installPrefix = prefixEnd > 0 ? "/" + parts[0..<prefixEnd].joined(separator: "/") : ""
        let sub = (explicitSubpath ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encodedSub = sub.split(separator: "/")
            .compactMap { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
            .joined(separator: "/")
        let davString = encodedSub.isEmpty
            ? "\(origin)\(installPrefix)/public.php/webdav/"
            : "\(origin)\(installPrefix)/public.php/webdav/\(encodedSub)/"
        guard let davURL = URL(string: davString) else { return nil }
        let b64 = Data("\(token):\(password ?? "")".utf8).base64EncodedString()
        return (davURL, ["Authorization": "Basic \(b64)"])
    }

    struct WebDAVItem: Sendable, Equatable {
        var href: String = ""
        var isCollection: Bool = false
        var displayName: String? = nil
    }

    private final class WebDAVResponseParser: NSObject, XMLParserDelegate {
        var items: [WebDAVItem] = []
        private var current: WebDAVItem?
        private var stack: [String] = []
        private var buffer = ""

        private func localName(_ raw: String) -> String {
            if let colon = raw.lastIndex(of: ":") {
                return String(raw[raw.index(after: colon)...]).lowercased()
            }
            return raw.lowercased()
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let tag = localName(elementName)
            stack.append(tag)
            buffer = ""
            if tag == "response" {
                current = WebDAVItem()
            } else if tag == "collection" && stack.contains("resourcetype") {
                current?.isCollection = true
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if let top = stack.last, top == "href" || top == "displayname" {
                buffer += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let tag = localName(elementName)
            let parent = stack.count >= 2 ? stack[stack.count - 2] : ""
            if tag == "href", parent == "response", current != nil {
                // Only capture direct `<d:response><d:href>` — NEVER let nested `<d:owner><d:href>` clobber the item URL!
                let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty { current?.href = val }
            } else if tag == "displayname", current != nil {
                let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
                if !val.isEmpty { current?.displayName = val }
            } else if tag == "response", let item = current {
                if !item.href.isEmpty { items.append(item) }
                current = nil
            }
            if !stack.isEmpty { stack.removeLast() }
            buffer = ""
        }
    }

    static func parseWebDAVResponse(_ data: Data) -> [WebDAVItem] {
        let delegate = WebDAVResponseParser()
        let xmlParser = XMLParser(data: data)
        xmlParser.delegate = delegate
        xmlParser.parse()
        return delegate.items
    }

    static func resolveHrefURL(_ rawHref: String, relativeTo baseURL: URL) -> URL? {
        if let direct = URL(string: rawHref, relativeTo: baseURL)?.absoluteURL {
            return direct
        }
        // Encode unescaped spaces, brackets, or UTF-8 Vietnamese characters returned by Synology/Apache/Alist WebDAV servers.
        let decoded = rawHref.removingPercentEncoding ?? rawHref
        let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed.union(CharacterSet(charactersIn: ":/?&=+#%")))
            ?? rawHref
        return URL(string: encoded, relativeTo: baseURL)?.absoluteURL
    }

    private static func ensureTrailingSlash(_ url: URL) -> URL {
        guard !url.absoluteString.hasSuffix("/"), url.query == nil else { return url }
        return URL(string: url.absoluteString + "/") ?? url
    }

    private static func fetchWebDAVEntries(
        rootURL: URL,
        headers: [String: String],
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> (entries: [MediaFolderGrouper.RemoteFileEntry], lastStatus: Int) {
        let normalizedRoot = ensureTrailingSlash(rootURL)
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visited = Set<String>([normalizedRoot.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()])
        var frontier: [(url: URL, subfolder: String?)] = [(normalizedRoot, nil)]
        var scannedDirs = 0
        var lastHTTPStatus = 0
        let propfindBody = Data(#"<?xml version="1.0" encoding="utf-8"?><d:propfind xmlns:d="DAV:"><d:prop><d:resourcetype/><d:displayname/></d:prop></d:propfind>"#.utf8)

        for depth in 0...maxDepth {
            guard !frontier.isEmpty, scannedDirs < 80 else { break }
            let levelBatch = Array(frontier.prefix(80 - scannedDirs))
            scannedDirs += levelBatch.count

            var nextFrontier: [(URL, String?)] = []
            var waveStart = 0
            while waveStart < levelBatch.count {
                let batch = Array(levelBatch[waveStart..<min(waveStart + 6, levelBatch.count)])
                waveStart += 6

                let batchResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(URL, String?)], status: Int).self) { group in
                    for dir in batch {
                        group.addTask {
                            let reqURL = ensureTrailingSlash(dir.url)
                            var req = URLRequest(url: reqURL)
                            req.httpMethod = "PROPFIND"
                            req.timeoutInterval = 12
                            req.setValue("1", forHTTPHeaderField: "Depth")
                            req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
                            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                            req.httpBody = propfindBody
                            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
                            CloudHTTPAuthRegistry.shared.apply(to: &req)

                            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                  let code = (resp as? HTTPURLResponse)?.statusCode else {
                                return ([], [], 0)
                            }
                            guard (200..<300).contains(code) else {
                                return ([], [], code)
                            }

                            let effectiveBase = (resp as? HTTPURLResponse)?.url ?? reqURL
                            let parsedItems = parseWebDAVResponse(data)
                            let selfNorm = effectiveBase.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                            var dirFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                            var nextDirs: [(URL, String?)] = []

                            let effScheme = effectiveBase.scheme?.lowercased()
                            let effHost = effectiveBase.host?.lowercased()
                            let effPort = effectiveBase.port ?? (effScheme == "https" ? 443 : 80)
                            let rootScheme = normalizedRoot.scheme?.lowercased()
                            let rootHost = normalizedRoot.host?.lowercased()
                            let rootPort = normalizedRoot.port ?? (rootScheme == "https" ? 443 : 80)

                            for item in parsedItems {
                                guard let resolved = resolveHrefURL(item.href, relativeTo: effectiveBase) else { continue }
                                // Enforce same-origin boundary against post-redirect effectiveBase or normalizedRoot
                                let resScheme = resolved.scheme?.lowercased()
                                let resHost = resolved.host?.lowercased()
                                let resPort = resolved.port ?? (resScheme == "https" ? 443 : 80)
                                let matchesRoot = (resScheme == rootScheme && resHost == rootHost && resPort == rootPort)
                                let matchesEff = (resScheme == effScheme && resHost == effHost && resPort == effPort)
                                guard matchesRoot || matchesEff else { continue }

                                let itemPathNorm = resolved.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                                let isDir = item.isCollection || item.href.hasSuffix("/")
                                // Only skip self entry if it's a directory (allows single-file Nextcloud/WebDAV shares to work!)
                                if itemPathNorm == selfNorm && isDir { continue }

                                let fallbackName = resolved.lastPathComponent.removingPercentEncoding ?? resolved.lastPathComponent
                                let name: String = {
                                    if let disp = item.displayName, !disp.isEmpty, !disp.contains("/") {
                                        // Prefer displayName when URL path lacks an extension (e.g. Nextcloud single-file share)
                                        if (fallbackName as NSString).pathExtension.isEmpty && !(disp as NSString).pathExtension.isEmpty {
                                            return disp
                                        }
                                    }
                                    return fallbackName
                                }()
                                if name.isEmpty || name.hasPrefix(".") { continue }

                                if isDir {
                                    let childSub = dir.subfolder.map { "\($0)/\(name)" } ?? name
                                    nextDirs.append((ensureTrailingSlash(resolved), childSub))
                                } else {
                                    dirFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                        id: String(StableHash.sha256Hex(of: resolved.absoluteString).prefix(16)),
                                        filename: name,
                                        url: resolved.absoluteString,
                                        mirrorURL: nil,
                                        subfolder: dir.subfolder
                                    ))
                                }
                            }
                            return (dirFiles, nextDirs, code)
                        }
                    }
                    var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(URL, String?)], status: Int)] = []
                    for await r in group { out.append(r) }
                    return out
                }

                for res in batchResults {
                    if res.status != 0 { lastHTTPStatus = res.status }
                    entries.append(contentsOf: res.files)
                    if depth < maxDepth {
                        for sub in res.subdirs {
                            let key = sub.0.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                            if visited.insert(key).inserted { nextFrontier.append(sub) }
                        }
                    }
                }
            }
            frontier = nextFrontier
            if depth == 0, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return (entries, lastHTTPStatus)
    }

    // MARK: 6) Alist / OpenList API (`/api/auth/login` + paginated `/api/fs/list`)

    static func fetchAlistJWT(origin: String, username: String, password: String) async -> String? {
        guard let loginURL = URL(string: "\(origin)/api/auth/login") else { return nil }
        var req = URLRequest(url: loginURL)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["username": username, "password": password])
        guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              json["code"]?.int == 200 else { return nil }
        return json["data"]?["token"]?.string
    }

    private static func fetchAlistEntries(
        url: URL,
        explicitPath: String?,
        creds: CloudAuthCredentials,
        sourceIDKey: String? = nil,
        authKeychainKey: String? = nil,
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        guard let scheme = url.scheme, let host = url.host else { return [] }
        let origin = url.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        guard let listAPI = URL(string: "\(origin)/api/fs/list") else { return [] }

        // Alist uses raw JWT from `/api/auth/login` or explicit token — NEVER HTTP Basic auth!
        var authHeaders: [String: String] = creds.customHeaders ?? [:]
        if let tok = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines), !tok.isEmpty {
            authHeaders["Authorization"] = tok
        } else if let u = creds.username?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty,
                  let p = creds.password, !p.isEmpty,
                  let jwt = await AlistJWTCache.shared.validToken(origin: origin, username: u, password: p) {
            authHeaders["Authorization"] = jwt
        }
        if !authHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(urlPrefix: origin, headers: authHeaders, sourceID: sourceIDKey)
        }

        let rootPath: String = {
            if let explicitPath, !explicitPath.isEmpty { return explicitPath.hasPrefix("/") ? explicitPath : "/\(explicitPath)" }
            if let frag = url.fragment?.removingPercentEncoding, frag.hasPrefix("/") {
                return frag
            }
            let p = url.path.removingPercentEncoding ?? url.path
            return p.isEmpty ? "/" : p
        }()

        let resolvedHeaders = authHeaders
        let folderPassword = creds.password ?? ""
        let requiresDeferredRefresh = !folderPassword.isEmpty || !resolvedHeaders.isEmpty
        let akEncoded = authKeychainKey.flatMap { $0.isEmpty ? nil : encodeDeferredBase64($0) }
        let originEncoded = encodeDeferredBase64(origin)
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visited = Set<String>([rootPath])
        var frontier: [(path: String, subfolder: String?)] = [(rootPath, nil)]
        var scanned = 0

        for depth in 0...maxDepth {
            guard !frontier.isEmpty, scanned < 32 else { break }
            let batch = Array(frontier.prefix(32 - scanned))
            scanned += batch.count

            let batchResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)]).self) { group in
                for dir in batch {
                    group.addTask {
                        var dirFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                        var nextDirs: [(String, String?)] = []
                        let baseSlash = dir.path.hasSuffix("/") ? dir.path : "\(dir.path)/"
                        let perPage = 100

                        for page in 1...6 {
                            var req = URLRequest(url: listAPI)
                            req.httpMethod = "POST"
                            req.timeoutInterval = 15
                            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                            for (k, v) in resolvedHeaders { req.setValue(v, forHTTPHeaderField: k) }
                            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                                "path": dir.path,
                                "password": folderPassword,
                                "page": page,
                                "per_page": perPage,
                                "refresh": false
                            ])
                            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                  let json = JSONValue.decodeFast(from: data),
                                  json["code"]?.int == 200,
                                  let content = json["data"]?["content"]?.array else {
                                break
                            }

                            for row in content {
                                guard let name = row["name"]?.string, !name.isEmpty else { continue }
                                let fullPath = "\(baseSlash)\(name)"
                                if row["is_dir"]?.bool == true {
                                    let childSub = dir.subfolder.map { "\($0)/\(name)" } ?? name
                                    nextDirs.append((fullPath, childSub))
                                } else {
                                    let encodedPath = fullPath.split(separator: "/")
                                        .compactMap { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
                                        .joined(separator: "/")
                                    var fileURLString = "\(origin)/d/\(encodedPath)"
                                    var hasExpiringSign = false
                                    if let sign = row["sign"]?.string, !sign.isEmpty {
                                        if alistSignExpiry(from: sign) != nil {
                                            hasExpiringSign = true
                                        }
                                        if let encSign = sign.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) {
                                            fileURLString += "?sign=\(encSign)"
                                        }
                                    }
                                    let rawURL = row["raw_url"]?.string
                                    let hasRawURL = rawURL?.isEmpty == false
                                    let thumb = row["thumb"]?.string
                                    let primaryDirect = hasRawURL ? rawURL! : fileURLString
                                    let finalPlayURL: String
                                    if hasRawURL || hasExpiringSign || requiresDeferredRefresh {
                                        var qParts = [
                                            "origin=\(originEncoded)",
                                            "path=\(encodeDeferredBase64(fullPath))",
                                            "raw=\(encodeDeferredBase64(primaryDirect))",
                                            "ts=\(Int(Date().timeIntervalSince1970))"
                                        ]
                                        if let akEncoded { qParts.append("ak=\(akEncoded)") }
                                        finalPlayURL = "meine-cloud://alist?\(qParts.joined(separator: "&"))"
                                    } else {
                                        finalPlayURL = fileURLString
                                    }
                                    dirFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                        id: String(StableHash.sha256Hex(of: fullPath).prefix(16)),
                                        filename: name,
                                        url: finalPlayURL,
                                        mirrorURL: hasRawURL ? fileURLString : nil,
                                        subfolder: dir.subfolder,
                                        thumbnailURL: (thumb?.isEmpty == false) ? thumb : nil
                                    ))
                                }
                            }
                            let total = json["data"]?["total"]?.int ?? content.count
                            if content.count < perPage || page * perPage >= total { break }
                        }
                        return (dirFiles, nextDirs)
                    }
                }
                var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)])] = []
                for await r in group { out.append(r) }
                return out
            }

            var nextFrontier: [(String, String?)] = []
            for res in batchResults {
                entries.append(contentsOf: res.files)
                if depth < maxDepth {
                    for sub in res.subdirs where visited.insert(sub.0).inserted {
                        nextFrontier.append(sub)
                    }
                }
            }
            frontier = nextFrontier
            if depth == 0, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return entries
    }

    // MARK: 7) S3 / Cloudflare R2 / Backblaze B2 / MinIO Public Bucket

    private final class S3ListXMLParser: NSObject, XMLParserDelegate {
        var keys: [String] = []
        var nextContinuationToken: String?
        var nextMarker: String?
        var isTruncated: Bool = false
        private var buffer = ""
        private var inContents = false

        private func localName(_ raw: String) -> String {
            if let colon = raw.lastIndex(of: ":") {
                return String(raw[raw.index(after: colon)...])
            }
            return raw
        }

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let tag = localName(elementName)
            buffer = ""
            if tag == "Contents" { inContents = true }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            buffer += string
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let tag = localName(elementName)
            let val = buffer.trimmingCharacters(in: .whitespacesAndNewlines)
            if tag == "Contents" {
                inContents = false
            } else if inContents && tag == "Key" && !val.isEmpty && !val.hasSuffix("/") {
                keys.append(val)
            } else if tag == "NextContinuationToken" && !val.isEmpty {
                nextContinuationToken = val
            } else if tag == "NextMarker" && !val.isEmpty {
                nextMarker = val
            } else if tag == "IsTruncated" {
                isTruncated = val.lowercased() == "true"
            }
            buffer = ""
        }
    }

    static func parseS3ListXML(_ data: Data) -> (keys: [String], nextContinuationToken: String?, nextMarker: String?, isTruncated: Bool) {
        let delegate = S3ListXMLParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return (delegate.keys, delegate.nextContinuationToken, delegate.nextMarker, delegate.isTruncated)
    }

    /// Splits an S3/R2/GCS URL into `(bucketRootURL, derivedPrefix)` so subpath URLs like `https://pub-xxx.r2.dev/Movies/`
    /// query the bucket root with `?list-type=2&prefix=Movies/` instead of 404ing or doubling the prefix.
    static func splitS3BucketRootAndPrefix(from url: URL, explicitPrefix: String?) -> (bucketRoot: String, prefix: String?) {
        let comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryPrefix = comps?.queryItems?.first(where: { $0.name == "prefix" })?.value
        let scheme = url.scheme ?? "https"
        let host = url.host ?? ""
        let origin = url.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        let hostLower = host.lowercased()
        let segs = url.path.split(separator: "/").map(String.init)

        // Path-style S3/GCS/MinIO hosts (`s3.amazonaws.com/<bucket>/<prefix>`, `storage.googleapis.com/<bucket>/<prefix>`)
        let isPathStyleHost = hostLower == "storage.googleapis.com"
            || hostLower.hasPrefix("s3.")
            || hostLower == "s3.amazonaws.com"
        let bucketRoot: String
        let pathPrefix: String?
        if isPathStyleHost, let first = segs.first {
            bucketRoot = "\(origin)/\(first)"
            let rest = segs.dropFirst()
            pathPrefix = rest.isEmpty ? nil : rest.joined(separator: "/") + "/"
        } else {
            bucketRoot = origin
            pathPrefix = segs.isEmpty ? nil : segs.joined(separator: "/") + "/"
        }

        let chosen = (explicitPrefix?.isEmpty == false ? explicitPrefix : nil)
            ?? (queryPrefix?.isEmpty == false ? queryPrefix : nil)
            ?? pathPrefix
        return (bucketRoot, chosen)
    }

    private static func fetchS3PublicEntries(bucketURL: URL, prefixFilter: String?, publicBaseURL: String?, headers: [String: String]) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let split = splitS3BucketRootAndPrefix(from: bucketURL, explicitPrefix: prefixFilter)
        let cleanBase = split.bucketRoot.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let effectivePrefix = split.prefix
        let assetBase = (publicBaseURL?.isEmpty == false ? publicBaseURL! : cleanBase).trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        var allKeys: [String] = []
        var continuationToken: String? = nil
        var marker: String? = nil
        var useV2 = true

        for _ in 0..<6 {
            guard var comps = URLComponents(string: cleanBase) else { break }
            var q: [URLQueryItem] = []
            if useV2 { q.append(URLQueryItem(name: "list-type", value: "2")) }
            q.append(URLQueryItem(name: "max-keys", value: "1000"))
            if let effectivePrefix, !effectivePrefix.isEmpty {
                q.append(URLQueryItem(name: "prefix", value: effectivePrefix))
            }
            if useV2, let continuationToken, !continuationToken.isEmpty {
                q.append(URLQueryItem(name: "continuation-token", value: continuationToken))
            } else if !useV2, let marker, !marker.isEmpty {
                q.append(URLQueryItem(name: "marker", value: marker))
            }
            comps.queryItems = q
            guard let reqURL = comps.url else { break }

            var req = URLRequest(url: reqURL)
            req.timeoutInterval = 15
            for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  let code = (resp as? HTTPURLResponse)?.statusCode else { break }
            if (code == 400 || code == 501) && useV2 {
                useV2 = false
                continue
            }
            guard (200..<300).contains(code) else { break }

            let parsed = parseS3ListXML(data)
            allKeys.append(contentsOf: parsed.keys)
            if useV2 {
                continuationToken = parsed.nextContinuationToken
                if continuationToken == nil { break }
            } else {
                if parsed.isTruncated {
                    marker = parsed.nextMarker ?? parsed.keys.last
                    if marker == nil { break }
                } else {
                    break
                }
            }
        }

        let normPrefix = (effectivePrefix ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return allKeys.compactMap { key in
            let encodedKey = key.split(separator: "/")
                .compactMap { String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) }
                .joined(separator: "/")
            let relKey: String = {
                if !normPrefix.isEmpty, key.hasPrefix(normPrefix + "/") {
                    return String(key.dropFirst(normPrefix.count + 1))
                }
                return key
            }()
            let parts = relKey.split(separator: "/").map(String.init)
            guard let filename = parts.last, !filename.isEmpty else { return nil }
            let sub = parts.count >= 2 ? parts.dropLast().joined(separator: "/") : nil
            return MediaFolderGrouper.RemoteFileEntry(
                id: String(StableHash.sha256Hex(of: key).prefix(16)),
                filename: filename,
                url: "\(assetBase)/\(encodedKey)",
                mirrorURL: nil,
                subfolder: sub
            )
        }
    }

    // MARK: 8) HTTP Directory Index (Nginx / Apache / Caddy / rclone)

    private static func fetchHTTPAutoindexEntries(
        rootURL: URL,
        headers: [String: String],
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        guard let rootHost = rootURL.host?.lowercased() else { return [] }
        let startURL = ensureTrailingSlash(rootURL)
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visited = Set<String>([startURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()])
        var frontier: [(url: URL, subfolder: String?)] = [(startURL, nil)]
        var scanned = 0

        for depth in 0...maxDepth {
            guard !frontier.isEmpty, scanned < 28 else { break }
            let batch = Array(frontier.prefix(28 - scanned))
            scanned += batch.count

            let batchResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(URL, String?)]).self) { group in
                for dir in batch {
                    group.addTask {
                        var req = URLRequest(url: dir.url)
                        req.timeoutInterval = 15
                        req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
                        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                              let http = resp as? HTTPURLResponse,
                              (200..<300).contains(http.statusCode),
                              let html = String(data: data, encoding: .utf8),
                              let regex = hrefRegex else {
                            return ([], [])
                        }

                        // Always use post-redirect URL with trailing slash so relative links resolve inside the actual folder
                        let effectiveDirURL = ensureTrailingSlash(http.url ?? dir.url)
                        let effectiveHost = effectiveDirURL.host?.lowercased() ?? rootHost
                        var dirFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                        var nextDirs: [(URL, String?)] = []
                        let ns = html as NSString
                        let dirPathPrefix = effectiveDirURL.path.hasSuffix("/") ? effectiveDirURL.path : "\(effectiveDirURL.path)/"
                        for match in regex.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                            let rawHrefRaw: String
                            if match.range(at: 1).location != NSNotFound {
                                rawHrefRaw = ns.substring(with: match.range(at: 1))
                            } else if match.range(at: 2).location != NSNotFound {
                                rawHrefRaw = ns.substring(with: match.range(at: 2))
                            } else {
                                continue
                            }
                            let rawHref = MediaFolderGrouper.decodeHTMLEntities(rawHrefRaw).trimmingCharacters(in: .whitespacesAndNewlines)
                            if rawHref.isEmpty || rawHref.hasPrefix("?") || rawHref.hasPrefix("#")
                                || rawHref == "../" || rawHref == "./" || rawHref == "/" || rawHref.hasPrefix("javascript:") {
                                continue
                            }
                            guard let resolved = resolveHrefURL(rawHref, relativeTo: effectiveDirURL),
                                  resolved.host?.lowercased() == effectiveHost else { continue }
                            guard resolved.path.hasPrefix(dirPathPrefix) || resolved.path == effectiveDirURL.path else { continue }
                            let name = resolved.lastPathComponent.removingPercentEncoding ?? resolved.lastPathComponent
                            if name.isEmpty || name.hasPrefix(".") { continue }

                            if rawHref.hasSuffix("/") {
                                let childSub = dir.subfolder.map { "\($0)/\(name)" } ?? name
                                nextDirs.append((ensureTrailingSlash(resolved), childSub))
                            } else {
                                dirFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                    id: String(StableHash.sha256Hex(of: resolved.absoluteString).prefix(16)),
                                    filename: name,
                                    url: resolved.absoluteString,
                                    mirrorURL: nil,
                                    subfolder: dir.subfolder
                                ))
                            }
                        }
                        return (dirFiles, nextDirs)
                    }
                }
                var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(URL, String?)])] = []
                for await r in group { out.append(r) }
                return out
            }

            var nextFrontier: [(URL, String?)] = []
            for res in batchResults {
                entries.append(contentsOf: res.files)
                if depth < maxDepth {
                    for sub in res.subdirs {
                        let key = sub.0.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                        if visited.insert(key).inserted { nextFrontier.append(sub) }
                    }
                }
            }
            frontier = nextFrontier
            if depth == 0, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return entries
    }

    // MARK: 9) pCloud Public Links (pc.cd expansion + US/EU failover + password)

    private static func fetchPCloudEntries(
        shareURL: URL,
        creds: CloudAuthCredentials,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let expandedURL: URL = (shareURL.host?.lowercased() == "pc.cd")
            ? await expandShortRedirectURL(shareURL)
            : shareURL

        guard let code = URLComponents(url: expandedURL, resolvingAgainstBaseURL: false)?
            .queryItems?.first(where: { $0.name == "code" })?.value,
              !code.isEmpty else { return [] }

        let preferredHost = (expandedURL.host?.lowercased().hasPrefix("e.") == true) ? "eapi.pcloud.com" : "api.pcloud.com"
        let fallbackHost = preferredHost == "eapi.pcloud.com" ? "api.pcloud.com" : "eapi.pcloud.com"
        let encodedPass = (creds.password ?? "").addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
        let passQuery = encodedPass.isEmpty ? "" : "&linkpassword=\(encodedPass)"

        var activeHost = preferredHost
        var meta: JSONValue? = nil
        for host in [preferredHost, fallbackHost] {
            guard let showURL = URL(string: "https://\(host)/showpublink?code=\(code)\(passQuery)"),
                  let (data, resp) = try? await MeineNetwork.apiSession.data(from: showURL),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  (json["result"]?.int ?? -1) == 0,
                  let m = json["metadata"] else { continue }
            activeHost = host
            meta = m
            break
        }
        guard let meta else { return [] }

        var filesToResolve: [(id: Int, name: String, subfolder: String?)] = []
        func walk(_ node: JSONValue, subfolder: String?, depth: Int) {
            if node["isfolder"]?.bool == true {
                // Keep depth 0 root folder as `nil` subfolder so real nested subfolders cleanly define each work!
                let nextSub: String? = {
                    if depth == 0 { return nil }
                    let folderName = node["name"]?.string ?? ""
                    guard !folderName.isEmpty else { return subfolder }
                    return subfolder.map { "\($0)/\(folderName)" } ?? folderName
                }()
                for child in node["contents"]?.array ?? [] {
                    walk(child, subfolder: nextSub, depth: depth + 1)
                }
            } else if let fid = node["fileid"]?.int, let name = node["name"]?.string, !name.isEmpty {
                filesToResolve.append((fid, name, subfolder))
            }
        }
        walk(meta, subfolder: nil, depth: 0)

        _ = onEntriesBatch
        let encodedCode = code.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? code
        let encodedHost = activeHost.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? activeHost
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        entries.reserveCapacity(filesToResolve.count)
        for f in filesToResolve {
            let passParam = encodedPass.isEmpty ? "" : "&pass=\(encodedPass)"
            let deferred = "meine-cloud://pcloud?host=\(encodedHost)&code=\(encodedCode)&fid=\(f.id)\(passParam)"
            entries.append(MediaFolderGrouper.RemoteFileEntry(
                id: "pcloud-\(f.id)",
                filename: f.name,
                url: deferred,
                mirrorURL: nil,
                subfolder: f.subfolder
            ))
        }
        return entries
    }

    // MARK: 10) Pixeldrain Lists & Files (`.com` & `.net` failover + `/u/`, `/l/`, `/d/`, `/api/file/`)

    private static func fetchPixeldrainEntries(url: URL, creds: CloudAuthCredentials) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let parts = url.path.split(separator: "/").map(String.init)
        guard parts.count >= 2 else { return [] }

        let kindSeg: String
        let targetID: String
        if parts[0].lowercased() == "api" && parts.count >= 3 {
            kindSeg = parts[1].lowercased() == "list" ? "l" : "u"
            targetID = parts[2]
        } else {
            kindSeg = parts[0].lowercased()
            targetID = parts[1]
        }

        let inputHost = (url.host?.lowercased().contains("pixeldrain.net") == true) ? "pixeldrain.net" : "pixeldrain.com"
        let altHost = inputHost == "pixeldrain.net" ? "pixeldrain.com" : "pixeldrain.net"

        var authHeaders: [String: String] = [:]
        if let key = creds.token ?? creds.password, !key.isEmpty {
            let b64 = Data(":\(key)".utf8).base64EncodedString()
            authHeaders["Authorization"] = "Basic \(b64)"
            CloudHTTPAuthRegistry.shared.register(host: "pixeldrain.com", headers: authHeaders)
            CloudHTTPAuthRegistry.shared.register(host: "pixeldrain.net", headers: authHeaders)
        }

        for host in [inputHost, altHost] {
            if kindSeg == "l", let listURL = URL(string: "https://\(host)/api/list/\(targetID)") {
                var req = URLRequest(url: listURL)
                req.timeoutInterval = 12
                req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                for (k, v) in authHeaders { req.setValue(v, forHTTPHeaderField: k) }
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                      let json = JSONValue.decodeFast(from: data),
                      let files = json["files"]?.array else { continue }
                let mapped: [MediaFolderGrouper.RemoteFileEntry] = files.compactMap { row in
                    guard let fid = row["id"]?.string, let name = row["name"]?.string, !fid.isEmpty, !name.isEmpty else { return nil }
                    return MediaFolderGrouper.RemoteFileEntry(
                        id: "pd-\(fid)",
                        filename: name,
                        url: "https://\(host)/api/file/\(fid)",
                        mirrorURL: "https://\(altHost)/api/file/\(fid)",
                        thumbnailURL: "https://\(host)/api/file/\(fid)/thumbnail"
                    )
                }
                if !mapped.isEmpty { return mapped }
            } else if (kindSeg == "u" || kindSeg == "d"), let infoURL = URL(string: "https://\(host)/api/file/\(targetID)/info") {
                var req = URLRequest(url: infoURL)
                req.timeoutInterval = 12
                req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                for (k, v) in authHeaders { req.setValue(v, forHTTPHeaderField: k) }
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                      let json = JSONValue.decodeFast(from: data),
                      let name = json["name"]?.string, !name.isEmpty else { continue }
                return [MediaFolderGrouper.RemoteFileEntry(
                    id: "pd-\(targetID)",
                    filename: name,
                    url: "https://\(host)/api/file/\(targetID)",
                    mirrorURL: "https://\(altHost)/api/file/\(targetID)",
                    thumbnailURL: "https://\(host)/api/file/\(targetID)/thumbnail"
                )]
            }
        }
        return []
    }

    // MARK: 11) Gofile Public Folders (Dynamic live `wt` token + parallel subfolder waves)

    private static func fetchGofileEntries(
        url: URL,
        creds: CloudAuthCredentials,
        sourceIDKey: String? = nil,
        authKeychainKey: String? = nil,
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let parts = url.path.split(separator: "/").map(String.init)
        guard let dIdx = parts.firstIndex(of: "d"), dIdx + 1 < parts.count else { return [] }
        let contentID = parts[dIdx + 1]

        async let liveWT = GofileWebsiteTokenCache.shared.currentToken()

        var token = creds.token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if token.isEmpty {
            token = await GofileGuestTokenCache.shared.validToken() ?? ""
        }
        let wt = await liveWT
        guard !token.isEmpty else { return [] }
        CloudHTTPAuthRegistry.shared.register(host: "gofile.io", headers: ["Cookie": "accountToken=\(token)"], sourceID: sourceIDKey)

        let passwordHash: String? = {
            guard let p = creds.password, !p.isEmpty else { return nil }
            return StableHash.sha256Hex(of: p)
        }()
        let authTok = token
        let akEncoded = authKeychainKey.flatMap { $0.isEmpty ? nil : encodeDeferredBase64($0) }

        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visited = Set<String>([contentID])
        var frontier: [(id: String, subfolder: String?)] = [(contentID, nil)]

        for depth in 0...maxDepth {
            guard !frontier.isEmpty else { break }
            let levelFolders = Array(frontier.prefix(24))
            var nextFrontier: [(String, String?)] = []

            var waveStart = 0
            while waveStart < levelFolders.count {
                let wave = Array(levelFolders[waveStart..<min(waveStart + 4, levelFolders.count)])
                waveStart += 4
                let waveResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)]).self) { group in
                    for folder in wave {
                        group.addTask {
                            var endpoint = "https://api.gofile.io/contents/\(folder.id)?wt=\(wt)"
                            if let passwordHash { endpoint += "&password=\(passwordHash)" }
                            guard let reqURL = URL(string: endpoint) else { return ([], []) }
                            var req = URLRequest(url: reqURL)
                            req.timeoutInterval = 12
                            req.setValue("Bearer \(authTok)", forHTTPHeaderField: "Authorization")
                            req.setValue(wt, forHTTPHeaderField: "X-Website-Token")
                            req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
                            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                  let json = JSONValue.decodeFast(from: data) else { return ([], []) }

                            var childNodes: [(id: String, node: JSONValue)] = []
                            if let obj = json["data"]?["children"]?.object {
                                childNodes = obj.map { ($0.key, $0.value) }
                            } else if let arr = json["data"]?["children"]?.array {
                                childNodes = arr.compactMap { node in
                                    guard let cid = node["id"]?.string else { return nil }
                                    return (cid, node)
                                }
                            }

                            var localFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                            var localSubs: [(String, String?)] = []
                            let mintedAt = Int(Date().timeIntervalSince1970)
                            for (childID, node) in childNodes {
                                let type = node["type"]?.string ?? ""
                                let name = node["name"]?.string ?? ""
                                if type == "folder" {
                                    let nextSub = folder.subfolder.map { "\($0)/\(name)" } ?? (name.isEmpty ? folder.subfolder : name)
                                    localSubs.append((childID, nextSub))
                                } else if type == "file", let link = node["link"]?.string, !link.isEmpty, !name.isEmpty {
                                    if let linkHost = URL(string: link)?.host {
                                        CloudHTTPAuthRegistry.shared.register(host: linkHost, headers: ["Cookie": "accountToken=\(authTok)"], sourceID: sourceIDKey)
                                    }
                                    var qParts = [
                                        "folder=\(folder.id.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? folder.id)",
                                        "item=\(childID.addingPercentEncoding(withAllowedCharacters: strictQueryAllowed) ?? childID)",
                                        "dl=\(encodeDeferredBase64(link))",
                                        "ts=\(mintedAt)"
                                    ]
                                    if let akEncoded { qParts.append("ak=\(akEncoded)") }
                                    let deferredGofileURL = "meine-cloud://gofile?\(qParts.joined(separator: "&"))"
                                    let thumb = node["thumbnail"]?.string
                                    localFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                        id: "gofile-\(childID)",
                                        filename: name,
                                        url: deferredGofileURL,
                                        mirrorURL: nil,
                                        subfolder: folder.subfolder,
                                        thumbnailURL: (thumb?.isEmpty == false) ? thumb : nil
                                    ))
                                }
                            }
                            return (localFiles, localSubs)
                        }
                    }
                    var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)])] = []
                    for await r in group { out.append(r) }
                    return out
                }
                for res in waveResults {
                    entries.append(contentsOf: res.files)
                    if depth < maxDepth {
                        for sub in res.subdirs where visited.insert(sub.0).inserted {
                            nextFrontier.append(sub)
                        }
                    }
                }
            }
            frontier = nextFrontier
            if depth == 0, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return entries
    }

    // MARK: 12) Yandex Disk Public REST API (Keyless + Offset Pagination + Parallel Subfolders)

    private static func fetchYandexDiskEntries(
        shareURL: URL,
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let publicKeyRaw = shareURL.absoluteString
        let encodedPublicKey64 = encodeDeferredBase64(publicKeyRaw)
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        var visited = Set<String>([""])
        var frontier: [(path: String, subfolder: String?)] = [("", nil)]
        var scanned = 0

        for depth in 0...maxDepth {
            guard !frontier.isEmpty, scanned < 28 else { break }
            let levelBatch = Array(frontier.prefix(28 - scanned))
            scanned += levelBatch.count

            var nextFrontier: [(String, String?)] = []
            var waveStart = 0
            while waveStart < levelBatch.count {
                let wave = Array(levelBatch[waveStart..<min(waveStart + 4, levelBatch.count)])
                waveStart += 4
                let waveResults = await withTaskGroup(of: (files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)]).self) { group in
                    for dir in wave {
                        group.addTask {
                            var dirFiles: [MediaFolderGrouper.RemoteFileEntry] = []
                            var dirSubs: [(String, String?)] = []
                            var offset = 0
                            let pageSize = 100
                            var pageGuard = 0
                            while pageGuard < 5 {
                                pageGuard += 1
                                guard var comps = URLComponents(string: "https://cloud-api.yandex.net/v1/disk/public/resources") else { break }
                                var qItems: [URLQueryItem] = [
                                    URLQueryItem(name: "public_key", value: publicKeyRaw),
                                    URLQueryItem(name: "limit", value: String(pageSize)),
                                    URLQueryItem(name: "offset", value: String(offset))
                                ]
                                if !dir.path.isEmpty {
                                    qItems.append(URLQueryItem(name: "path", value: dir.path))
                                }
                                comps.queryItems = qItems
                                guard let reqURL = comps.url else { break }
                                var req = URLRequest(url: reqURL)
                                req.timeoutInterval = 12
                                req.setValue("application/json", forHTTPHeaderField: "Accept")
                                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                      let json = JSONValue.decodeFast(from: data) else { break }

                                let mintedAt = Int(Date().timeIntervalSince1970)
                                if json["type"]?.string == "file", let fileURL = json["file"]?.string, let name = json["name"]?.string {
                                    // Single-file public Yandex share: omit `path` query item when calling `/resources/download`
                                    let deferredYandexURL = "meine-cloud://yandex?key=\(encodedPublicKey64)&dl=\(encodeDeferredBase64(fileURL))&ts=\(mintedAt)"
                                    let stableID = String(StableHash.sha256Hex(of: "\(publicKeyRaw)|\(name)").prefix(16))
                                    dirFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                        id: stableID,
                                        filename: name,
                                        url: deferredYandexURL,
                                        mirrorURL: nil,
                                        subfolder: dir.subfolder,
                                        thumbnailURL: json["preview"]?.string
                                    ))
                                    break
                                }

                                let items = json["_embedded"]?["items"]?.array ?? []
                                for item in items {
                                    let type = item["type"]?.string ?? ""
                                    let name = item["name"]?.string ?? ""
                                    guard !name.isEmpty else { continue }
                                    if type == "dir", let childPath = item["path"]?.string {
                                        let nextSub = dir.subfolder.map { "\($0)/\(name)" } ?? name
                                        dirSubs.append((childPath, nextSub))
                                    } else if type == "file", let fileURL = item["file"]?.string, !fileURL.isEmpty {
                                        let itemPath = item["path"]?.string ?? (dir.path.isEmpty ? "/\(name)" : "\(dir.path)/\(name)")
                                        let deferredYandexURL = "meine-cloud://yandex?key=\(encodedPublicKey64)&path=\(encodeDeferredBase64(itemPath))&dl=\(encodeDeferredBase64(fileURL))&ts=\(mintedAt)"
                                        dirFiles.append(MediaFolderGrouper.RemoteFileEntry(
                                            id: String(StableHash.sha256Hex(of: "\(dir.path)/\(name)").prefix(16)),
                                            filename: name,
                                            url: deferredYandexURL,
                                            mirrorURL: nil,
                                            subfolder: dir.subfolder,
                                            thumbnailURL: item["preview"]?.string
                                        ))
                                    }
                                }
                                let total = json["_embedded"]?["total"]?.int ?? items.count
                                offset += items.count
                                if items.count < pageSize || offset >= total { break }
                            }
                            return (dirFiles, dirSubs)
                        }
                    }
                    var out: [(files: [MediaFolderGrouper.RemoteFileEntry], subdirs: [(String, String?)])] = []
                    for await r in group { out.append(r) }
                    return out
                }
                for res in waveResults {
                    entries.append(contentsOf: res.files)
                    if depth < maxDepth {
                        for sub in res.subdirs where visited.insert(sub.0).inserted {
                            nextFrontier.append(sub)
                        }
                    }
                }
            }
            frontier = nextFrontier
            if depth == 0, !entries.isEmpty, !frontier.isEmpty, let onEntriesBatch {
                await onEntriesBatch(entries)
            }
        }
        return entries
    }

    // MARK: 13) MediaFire Public Folders & Files (Parallel Subfolder Discovery + Streaming Batches)

    private static func resolveMediaFireDirectURL(pageURL: String) async -> String? {
        guard let url = URL(string: pageURL) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(defaultUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let html = String(data: data, encoding: .utf8),
              let regex = mediaFireDirectRegex,
              let m = regex.firstMatch(in: html, range: NSRange(location: 0, length: (html as NSString).length)) else {
            return nil
        }
        return (html as NSString).substring(with: m.range)
    }

    private static func fetchMediaFireEntries(
        shareURL: URL,
        maxDepth: Int,
        onEntriesBatch: (@Sendable ([MediaFolderGrouper.RemoteFileEntry]) async -> Void)? = nil
    ) async -> [MediaFolderGrouper.RemoteFileEntry] {
        let parts = shareURL.path.split(separator: "/").map(String.init)
        // Single file `/file/<key>/<name>`
        if let fIdx = parts.firstIndex(where: { $0.lowercased() == "file" || $0.lowercased() == "file_premium" }),
           fIdx + 1 < parts.count {
            if let direct = await resolveMediaFireDirectURL(pageURL: shareURL.absoluteString) {
                let rawName = (fIdx + 2 < parts.count ? parts[fIdx + 2] : URL(string: direct)?.lastPathComponent) ?? "MediaFire.mp4"
                let name = rawName.removingPercentEncoding ?? rawName
                return [MediaFolderGrouper.RemoteFileEntry(
                    id: "mf-\(parts[fIdx + 1])",
                    filename: name,
                    url: direct,
                    mirrorURL: nil
                )]
            }
            return []
        }

        guard let folderIdx = parts.firstIndex(where: { $0.lowercased() == "folder" }),
              folderIdx + 1 < parts.count else { return [] }
        let rootKey = parts[folderIdx + 1]

        var filesToResolve: [(key: String, name: String, pageURL: String, subfolder: String?)] = []
        var visited = Set<String>([rootKey])
        var frontier: [(key: String, subfolder: String?)] = [(rootKey, nil)]

        for depth in 0...maxDepth {
            guard !frontier.isEmpty else { break }
            let levelFolders = Array(frontier.prefix(16))
            var nextFrontier: [(String, String?)] = []

            var waveStart = 0
            while waveStart < levelFolders.count {
                let wave = Array(levelFolders[waveStart..<min(waveStart + 4, levelFolders.count)])
                waveStart += 4
                let shouldRecurse = depth < maxDepth
                let waveResults = await withTaskGroup(of: (files: [(String, String, String, String?)], subs: [(String, String?)]).self) { group in
                    for folder in wave {
                        group.addTask {
                            async let filesFetch: [(String, String, String, String?)] = {
                                guard let filesAPI = URL(string: "https://www.mediafire.com/api/1.5/folder/get_content.php?folder_key=\(folder.key)&content_type=files&response_format=json&chunk_size=100"),
                                      let (data, resp) = try? await MeineNetwork.apiSession.data(from: filesAPI),
                                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                      let json = JSONValue.decodeFast(from: data),
                                      let files = json["response"]?["folder_content"]?["files"]?.array else { return [] }
                                return files.compactMap { f in
                                    guard let qk = f["quickkey"]?.string,
                                          let name = f["filename"]?.string,
                                          let pageLink = f["links"]?["normal_download"]?.string else { return nil }
                                    return (qk, name, pageLink, folder.subfolder)
                                }
                            }()
                            async let subsFetch: [(String, String?)] = {
                                guard shouldRecurse,
                                      let foldersAPI = URL(string: "https://www.mediafire.com/api/1.5/folder/get_content.php?folder_key=\(folder.key)&content_type=folders&response_format=json"),
                                      let (data, resp) = try? await MeineNetwork.apiSession.data(from: foldersAPI),
                                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                      let json = JSONValue.decodeFast(from: data),
                                      let subFolders = json["response"]?["folder_content"]?["folders"]?.array else { return [] }
                                return subFolders.compactMap { sf in
                                    guard let fk = sf["folderkey"]?.string, let name = sf["name"]?.string else { return nil }
                                    let nextSub = folder.subfolder.map { "\($0)/\(name)" } ?? name
                                    return (fk, nextSub)
                                }
                            }()
                            return await (filesFetch, subsFetch)
                        }
                    }
                    var out: [(files: [(String, String, String, String?)], subs: [(String, String?)])] = []
                    for await r in group { out.append(r) }
                    return out
                }
                for res in waveResults {
                    filesToResolve.append(contentsOf: res.files)
                    for sub in res.subs where visited.insert(sub.0).inserted {
                        nextFrontier.append(sub)
                    }
                }
            }
            frontier = nextFrontier
        }

        // Emit lazy `meine-cloud://mediafire?page=...` descriptors immediately (0 additional HTTP round trips).
        _ = onEntriesBatch
        var entries: [MediaFolderGrouper.RemoteFileEntry] = []
        entries.reserveCapacity(filesToResolve.count)
        for item in filesToResolve {
            let encodedPage = encodeDeferredBase64(item.pageURL)
            entries.append(MediaFolderGrouper.RemoteFileEntry(
                id: "mf-\(item.key)",
                filename: item.name,
                url: "meine-cloud://mediafire?page=\(encodedPage)",
                mirrorURL: nil,
                subfolder: item.subfolder
            ))
        }
        return entries
    }

    // MARK: Helpers

    private static func appendSubpath(_ subpath: String?, to base: URL) -> URL {
        guard let subpath else { return base }
        let clean = subpath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !clean.isEmpty else { return base }
        return base.appendingPathComponent(clean)
    }

    private static func registerOriginAuth(for url: URL, headers: [String: String]) {
        guard let scheme = url.scheme, let host = url.host else { return }
        let origin = url.port.map { "\(scheme)://\(host):\($0)" } ?? "\(scheme)://\(host)"
        CloudHTTPAuthRegistry.shared.register(urlPrefix: origin, headers: headers)
        CloudHTTPAuthRegistry.shared.register(urlPrefix: url.absoluteString, headers: headers)
    }
}

enum StreamResolver {
    static func firstHealthy(preferred: URL, mirrors: [URL], status: (URL) -> Int) -> URL? {
        let chain = [preferred] + mirrors
        for url in chain {
            let code = status(url)
            if code == 200 || code == 206 { return url }
            if code == 403 || code == 404 || code == 0 { continue }
            if (200..<400).contains(code) { return url }
        }
        return nil
    }

    /// Async live failover probe: resolves Google Drive large-file confirm pages, checks preferred URL first,
    /// rejects `text/html` error/confirm pages, and falls back to mirrors on HTTP 403/404/network error.
    static func resolvePlayable(preferred: URL, mirrors: [URL]) async -> URL {
        if preferred.isFileURL { return preferred }
        // Fast path: resolve Google Drive >100MB virus-scan confirm form even when there are no mirrors
        if DrivePublicResolver.isGoogleDriveDownloadURL(preferred) {
            let resolved = await DrivePublicResolver.resolveDirectPlayableURL(for: preferred)
            if resolved.errorMessage == nil {
                return resolved.url
            }
            for mirror in mirrors {
                if DrivePublicResolver.isGoogleDriveDownloadURL(mirror) {
                    let mRes = await DrivePublicResolver.resolveDirectPlayableURL(for: mirror)
                    if mRes.errorMessage == nil { return mRes.url }
                } else {
                    return mirror
                }
            }
            return resolved.url
        }
        if mirrors.isEmpty { return preferred }
        let chain = await MirrorFailoverCache.shared.preferredOrder(primary: preferred, mirrors: mirrors)
        for candidate in chain {
            if candidate.isFileURL { return candidate }
            if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) {
                let resolved = await DrivePublicResolver.resolveDirectPlayableURL(for: candidate)
                if resolved.errorMessage == nil {
                    await MirrorFailoverCache.shared.recordHealthy(candidate, forPrimary: preferred)
                    return resolved.url
                }
                continue
            }
            var req = URLRequest(url: candidate)
            req.httpMethod = "HEAD"
            req.timeoutInterval = 5
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (_, response) = try? await MeineNetwork.apiSession.data(for: req),
               let http = response as? HTTPURLResponse {
                let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                let isHTML = ctype.contains("text/html")
                if !isHTML && (http.statusCode == 200 || http.statusCode == 206 || (200..<400).contains(http.statusCode)) {
                    let finalURL = http.url ?? candidate
                    await MirrorFailoverCache.shared.recordHealthy(candidate, forPrimary: preferred)
                    return finalURL
                }
                if http.statusCode == 400 || http.statusCode == 403 || http.statusCode == 405 || isHTML {
                    var getReq = URLRequest(url: candidate)
                    getReq.setValue("bytes=0-1", forHTTPHeaderField: "Range")
                    getReq.timeoutInterval = 5
                    getReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    CloudHTTPAuthRegistry.shared.apply(to: &getReq)
                    if let (_, getResp) = try? await MeineNetwork.apiSession.data(for: getReq),
                       let getHTTP = getResp as? HTTPURLResponse,
                       (200..<400).contains(getHTTP.statusCode),
                       !(getHTTP.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
                        let finalURL = getHTTP.url ?? candidate
                        await MirrorFailoverCache.shared.recordHealthy(candidate, forPrimary: preferred)
                        return finalURL
                    }
                }
            }
            await MirrorFailoverCache.shared.invalidate(forPrimary: preferred)
        }
        return preferred
    }
}

enum ETagDecision {
    static func shouldReplace(status: Int) -> Bool { status == 200 }
    static func isUnchanged(status: Int) -> Bool { status == 304 }
}

/// Single-RTT background source updater using conditional HTTP GET + If-None-Match (ETag) & zero-copy Data decode.
enum SourceAutoUpdater {
    static func checkForUpdate(source: SourceManifest) async -> SourceManifest? {
        guard let updateURL = source.updateURL else { return nil }
        var getReq = URLRequest(url: updateURL)
        getReq.timeoutInterval = 18
        if let etag = source.etag, !etag.isEmpty {
            getReq.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: getReq),
              let http = resp as? HTTPURLResponse else {
            return nil
        }
        if ETagDecision.isUnchanged(status: http.statusCode) { return nil }
        let serverETag = http.value(forHTTPHeaderField: "ETag")
        if let serverETag, !serverETag.isEmpty, serverETag == source.etag { return nil }
        guard ETagDecision.shouldReplace(status: http.statusCode),
              var fresh = try? SourceImporter.decode(data: data) else {
            return nil
        }
        fresh.etag = serverETag ?? source.etag
        fresh.passwordProtected = source.passwordProtected
        return fresh
    }
}

// MARK: - Dynamic REST API Mapping & Live API Search Engine

/// Extracts nested values from arbitrary JSON responses using dot paths (`data.items`),
/// array indices (`episodes.0.link_m3u8`), wildcards (`genres.*.name`, `items[].url`),
/// and `|` fallback chains (`poster_url|thumb_url|cover`).
enum JSONPathResolver {
    struct CompiledPath: Sendable {
        let branches: [[String]]

        init(_ path: String) {
            let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else {
                self.branches = []
                return
            }
            self.branches = trimmed.split(separator: "|").compactMap { rawAlt in
                let alt = String(rawAlt).trimmingCharacters(in: .whitespacesAndNewlines)
                guard !alt.isEmpty else { return nil }
                return JSONPathResolver.splitPath(alt)
            }
        }
    }

    static func extract(from root: JSONValue, compiled: CompiledPath) -> JSONValue? {
        guard !compiled.branches.isEmpty else { return root }
        for segments in compiled.branches {
            if let hit = walk(root, segments: segments, index: 0), hit != .null {
                if let str = hit.string, str.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    continue
                }
                if case .array(let arr) = hit, arr.isEmpty {
                    continue
                }
                if case .object(let dict) = hit, dict.isEmpty {
                    continue
                }
                return hit
            }
        }
        return nil
    }

    static func extractString(from root: JSONValue, compiled: CompiledPath) -> String? {
        guard let val = extract(from: root, compiled: compiled) else { return nil }
        if let s = val.stringified { return s }
        if case .array(let arr) = val {
            for elem in arr {
                if let s = elem.stringified, !s.isEmpty { return s }
            }
        }
        if case .object(let dict) = val {
            for prefKey in ["vi", "en", "ja-ro", "ja", "title", "name", "text", "value"] {
                if let s = dict[prefKey]?.stringified?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return s
                }
            }
            for k in dict.keys.sorted() {
                if let s = dict[k]?.stringified?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return s
                }
            }
        }
        return nil
    }

    static func extractDouble(from root: JSONValue, compiled: CompiledPath) -> Double? {
        extract(from: root, compiled: compiled)?.double
    }

    static func extractInt(from root: JSONValue, compiled: CompiledPath) -> Int? {
        extract(from: root, compiled: compiled)?.int
    }

    static func extractStringArray(from root: JSONValue, compiled: CompiledPath) -> [String] {
        guard let val = extract(from: root, compiled: compiled) else { return [] }
        if let arr = val.array {
            var out: [String] = []
            func appendElem(_ elem: JSONValue) {
                if let s = elem.stringified?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    out.append(s)
                } else if let nested = elem.array {
                    for sub in nested { appendElem(sub) }
                } else {
                    for candidateKey in ["name", "title", "label", "genre", "url", "src", "text", "value", "slug"] {
                        if let raw = elem[candidateKey]?.stringified {
                            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                            if !clean.isEmpty {
                                out.append(clean)
                                break
                            }
                        }
                    }
                }
            }
            for elem in arr { appendElem(elem) }
            return out
        }
        if let s = val.stringified {
            let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
                return [trimmed]
            }
            return trimmed
                .replacingOccurrences(of: "|", with: ",")
                .replacingOccurrences(of: ";", with: ",")
                .split(separator: ",")
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
        }
        return []
    }

    static func extract(from root: JSONValue, path: String) -> JSONValue? {
        extract(from: root, compiled: CompiledPath(path))
    }

    static func extractString(from root: JSONValue, path: String) -> String? {
        extractString(from: root, compiled: CompiledPath(path))
    }

    static func extractDouble(from root: JSONValue, path: String) -> Double? {
        extract(from: root, path: path)?.double
    }

    static func extractInt(from root: JSONValue, path: String) -> Int? {
        extract(from: root, path: path)?.int
    }

    static func extractStringArray(from root: JSONValue, path: String) -> [String] {
        extractStringArray(from: root, compiled: CompiledPath(path))
    }

    fileprivate static func splitPath(_ path: String) -> [String] {
        // Support quoted/bracket keys with dots like `formats['text/plain; charset=utf-8']` and `items[].url` -> `items.*.url`
        var segments: [String] = []
        var current = ""
        var inSingleQuote = false
        var inDoubleQuote = false
        var inBracket = false
        let chars = Array(path)
        var i = 0
        while i < chars.count {
            let ch = chars[i]
            if inSingleQuote {
                if ch == "'" { inSingleQuote = false } else { current.append(ch) }
            } else if inDoubleQuote {
                if ch == "\"" { inDoubleQuote = false } else { current.append(ch) }
            } else if ch == "'" && inBracket {
                inSingleQuote = true
            } else if ch == "\"" && inBracket {
                inDoubleQuote = true
            } else if ch == "[" {
                if !current.isEmpty {
                    if current != "$" { segments.append(current) }
                    current = ""
                }
                if i + 1 < chars.count, chars[i + 1] == "]" {
                    segments.append("*")
                    i += 2
                    continue
                }
                inBracket = true
            } else if ch == "]" {
                inBracket = false
                if !current.isEmpty {
                    segments.append(current)
                    current = ""
                }
            } else if ch == "." && !inBracket {
                if !current.isEmpty {
                    if current != "$" { segments.append(current) }
                    current = ""
                }
            } else {
                current.append(ch)
            }
            i += 1
        }
        if !current.isEmpty && current != "$" {
            segments.append(current)
        }
        return segments
    }

    private static func walk(_ current: JSONValue, segments: [String], index: Int) -> JSONValue? {
        guard index < segments.count else { return current }
        let seg = segments[index]
        if seg == "*" {
            let elements: [JSONValue]
            switch current {
            case .array(let arr):
                elements = arr
            case .object(let dict):
                elements = dict.keys.sorted().compactMap { dict[$0] }
            default:
                return nil
            }
            if index + 1 == segments.count {
                return elements.isEmpty ? nil : .array(elements)
            }
            var projected: [JSONValue] = []
            for elem in elements {
                if let hit = walk(elem, segments: segments, index: index + 1), hit != .null {
                    if case .array(let subArr) = hit {
                        projected.append(contentsOf: subArr)
                    } else {
                        projected.append(hit)
                    }
                }
            }
            return projected.isEmpty ? nil : .array(projected)
        }

        switch current {
        case .object(let dict):
            guard let next = dict[seg] else { return nil }
            return walk(next, segments: segments, index: index + 1)
        case .array(let arr):
            guard let idx = Int(seg), arr.indices.contains(idx) else { return nil }
            return walk(arr[idx], segments: segments, index: index + 1)
        default:
            return nil
        }
    }
}

/// Declarative configuration for mapping ANY REST/JSON API (catalog listing + live search + browse tabs + genres + detail resolver) into Meine CatalogItems.
struct DynamicAPIConfig: Sendable, Equatable {
    var listURL: String?
    var searchURL: String?
    var detailURL: String?
    var method: String
    var detailMethod: String? = nil
    var headers: [String: String]
    var bodyTemplate: String?
    var detailBodyTemplate: String? = nil
    var itemsPath: String
    var searchItemsPath: String?
    var defaultKind: MediaKind
    var coverBaseURL: String?
    var streamBaseURL: String?
    var mapping: [String: String]
    var popularURL: String? = nil
    var latestURL: String? = nil
    var genreURL: String? = nil
    var genresURL: String? = nil
    var webURL: String? = nil
    var lyricsURL: String? = nil
    var lyricsPath: String? = nil

    static func parse(from config: JSONValue) -> DynamicAPIConfig {
        func firstString(_ keys: String...) -> String? {
            for key in keys {
                if let value = config[key]?.string {
                    return value
                }
            }
            return nil
        }

        let listURL: String? = firstString("listURL", "listUrl", "list_url", "catalogURL", "url", "baseURL", "baseUrl")
        let searchURL: String? = firstString("searchURL", "searchUrl", "search_url")
        let detailURL: String? = firstString("detailURL", "detailUrl", "detail_url")
        let popularURL: String? = firstString("popularURL", "popularUrl", "popular_url")
        let latestURL: String? = firstString("latestURL", "latestUrl", "latest_url")
        var genreURL: String? = firstString("genreURL", "genreUrl", "genre_url", "categoryURL")
        var genresURL: String? = firstString("genresURL", "genresUrl", "genres_url", "categoriesURL")

        let seedCandidates: [String?] = [listURL, popularURL, latestURL, detailURL, searchURL]
        if let seedStr = seedCandidates.compactMap({ $0 }).first,
           let seedURL = URL(string: seedStr.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")),
           let scheme = seedURL.scheme, let host = seedURL.host?.lowercased() {
            let origin = "\(scheme)://\(host)"
            if host.contains("phimapi.com") {
                if genresURL?.isEmpty != false { genresURL = "\(origin)/the-loai" }
                if genreURL?.isEmpty != false { genreURL = "\(origin)/v1/api/the-loai/{genreSlug}?page={page}" }
            } else if host.contains("ophim") {
                if genresURL?.isEmpty != false { genresURL = "\(origin)/v1/api/the-loai" }
                if genreURL?.isEmpty != false { genreURL = "\(origin)/v1/api/the-loai/{genreSlug}?page={page}" }
            } else if host.contains("nguonc") {
                if genresURL?.isEmpty != false { genresURL = "\(origin)/api/films/the-loai" }
                if genreURL?.isEmpty != false { genreURL = "\(origin)/api/films/the-loai/{genreSlug}?page={page}" }
            }
        }
        let webURL: String? = firstString("webURL", "webUrl", "web_url", "siteURL")
        let lyricsURL: String? = firstString("lyricsURL", "lyricsUrl", "lyrics_url", "lyricsEndpoint")
        let lyricsPath: String? = firstString("lyricsPath", "lyrics_path", "lyricsField")
        let method = (firstString("method") ?? "GET").uppercased()
        let detailMethod = firstString("detailMethod", "detail_method")?.uppercased()

        var headers: [String: String] = [:]
        if let hdrObj = config["headers"]?.object {
            for (k, v) in hdrObj {
                if let s = v.stringified { headers[k] = s }
            }
        }

        let bodyTemplate: String? = firstString("bodyTemplate", "body")
        let detailBodyTemplate: String? = firstString("detailBodyTemplate", "detail_body_template")
        let itemsPath: String = firstString("itemsPath", "items_path", "dataPath", "listPath") ?? ""
        let searchItemsPath: String? = firstString("searchItemsPath", "search_items_path")

        let kindRaw: String = firstString("defaultKind", "kind", "mediaKind") ?? ""
        let defaultKind = MediaKind.parseFlexible(kindRaw) ?? .cinema

        let coverBaseURL: String? = firstString("coverBaseURL", "cover_base_url", "imageBaseURL", "cdnImage")
        let streamBaseURL: String? = firstString("streamBaseURL", "stream_base_url")

        var mapping: [String: String] = [:]
        let mapValue = config["mapping"] ?? config["fieldMap"] ?? config["fields"]
        if let mapObj = mapValue?.object {
            for (k, v) in mapObj {
                if let s = v.stringified { mapping[k] = s }
            }
        }

        return DynamicAPIConfig(
            listURL: listURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            searchURL: searchURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            detailURL: detailURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            method: method,
            detailMethod: detailMethod,
            headers: headers,
            bodyTemplate: bodyTemplate,
            detailBodyTemplate: detailBodyTemplate,
            itemsPath: itemsPath.trimmingCharacters(in: .whitespacesAndNewlines),
            searchItemsPath: searchItemsPath?.trimmingCharacters(in: .whitespacesAndNewlines),
            defaultKind: defaultKind,
            coverBaseURL: coverBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            streamBaseURL: streamBaseURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            mapping: mapping,
            popularURL: popularURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            latestURL: latestURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            genreURL: genreURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            genresURL: genresURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            webURL: webURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            lyricsURL: lyricsURL?.trimmingCharacters(in: .whitespacesAndNewlines),
            lyricsPath: lyricsPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        )
    }

    func toJSONValue() -> JSONValue {
        var dict: [String: JSONValue] = [
            "method": .string(method),
            "defaultKind": .string(defaultKind.rawValue)
        ]
        if let detailMethod, !detailMethod.isEmpty { dict["detailMethod"] = .string(detailMethod) }
        if let listURL, !listURL.isEmpty { dict["listURL"] = .string(listURL) }
        if let searchURL, !searchURL.isEmpty { dict["searchURL"] = .string(searchURL) }
        if let detailURL, !detailURL.isEmpty { dict["detailURL"] = .string(detailURL) }
        if let popularURL, !popularURL.isEmpty { dict["popularURL"] = .string(popularURL) }
        if let latestURL, !latestURL.isEmpty { dict["latestURL"] = .string(latestURL) }
        if let genreURL, !genreURL.isEmpty { dict["genreURL"] = .string(genreURL) }
        if let genresURL, !genresURL.isEmpty { dict["genresURL"] = .string(genresURL) }
        if let webURL, !webURL.isEmpty { dict["webURL"] = .string(webURL) }
        if let lyricsURL, !lyricsURL.isEmpty { dict["lyricsURL"] = .string(lyricsURL) }
        if let lyricsPath, !lyricsPath.isEmpty { dict["lyricsPath"] = .string(lyricsPath) }
        if !itemsPath.isEmpty { dict["itemsPath"] = .string(itemsPath) }
        if let searchItemsPath, !searchItemsPath.isEmpty { dict["searchItemsPath"] = .string(searchItemsPath) }
        if let coverBaseURL, !coverBaseURL.isEmpty { dict["coverBaseURL"] = .string(coverBaseURL) }
        if let streamBaseURL, !streamBaseURL.isEmpty { dict["streamBaseURL"] = .string(streamBaseURL) }
        if let bodyTemplate, !bodyTemplate.isEmpty { dict["bodyTemplate"] = .string(bodyTemplate) }
        if let detailBodyTemplate, !detailBodyTemplate.isEmpty { dict["detailBodyTemplate"] = .string(detailBodyTemplate) }
        if !headers.isEmpty {
            dict["headers"] = .object(headers.mapValues { .string($0) })
        }
        if !mapping.isEmpty {
            dict["mapping"] = .object(mapping.mapValues { .string($0) })
        }
        return .object(dict)
    }
}

struct DynamicAPITestResult: Sendable {
    var statusCode: Int
    var items: [CatalogItem]
    var detectedTopKeys: [String]
    var detectedItemKeys: [String]
    var errorMessage: String?
}

enum DynamicAPIMapper {
    private static let queryValueAllowed: CharacterSet = {
        var set = CharacterSet.urlQueryAllowed
        set.remove(charactersIn: "&=?+#;/")
        return set
    }()

    private static let pathSegmentAllowed: CharacterSet = {
        var set = CharacterSet.urlPathAllowed
        set.remove(charactersIn: "/?#%&+")
        return set
    }()

    private static let htmlTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<[^>]+>"#)

    static func cleanHTMLText(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        var text = trimmed
        if text.contains("<"), let htmlTagRegex {
            let range = NSRange(location: 0, length: (text as NSString).length)
            text = htmlTagRegex.stringByReplacingMatches(in: text, range: range, withTemplate: " ")
        }
        text = MediaFolderGrouper.decodeHTMLEntities(text)
        let compact = text.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
        return compact.isEmpty ? nil : compact
    }

    private static let explicitSeasonRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:mùa|mua|season|phần|phan|ss|s)\s*0*(\d{1,2})\b"#,
        options: [.caseInsensitive]
    )

    /// Classifies an episode server block label (e.g. `#Hà Nội (Vietsub)`, `#Hà Nội (Lồng Tiếng)`, `Thuyết Minh #1`,
    /// or `Mùa 2 / Season 2`) into a normalized `(edition, season)` pair.
    /// Crucially: multiple KKPhim/OPhim/NguonC server blocks are audio/subtitle **editions** (`Vietsub`, `Lồng Tiếng`, `Thuyết Minh`),
    /// NOT `Mùa 1 / Mùa 2`, unless the label explicitly specifies a numbered season.
    static func classifyServerBlockLabel(_ raw: String?, serverIndex: Int, totalServers: Int) -> (edition: String?, season: Int?) {
        let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lower = trimmed.lowercased()
        let folded = lower.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)

        var parsedSeason: Int? = nil
        if !trimmed.isEmpty, let regex = explicitSeasonRegex {
            let ns = trimmed as NSString
            if let match = regex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                let rawNum = ns.substring(with: match.range(at: 1))
                if let n = Int(rawNum), n > 0 && n <= 40 {
                    // Guard against matching "S1" inside words or server tags like "Server 1" / "SV1"
                    let whole = ns.substring(with: match.range(at: 0)).lowercased()
                    if !whole.hasPrefix("sv") && !whole.hasPrefix("server") {
                        parsedSeason = n
                    }
                }
            }
        }

        // Normalize well-known audio/subtitle editions first
        let normalizedEdition: String? = {
            if folded.contains("long tieng") || folded.contains("longtieng") || folded.contains("vietsub + long") || lower.contains("lồng tiếng") || folded.contains("dubbed") || folded.contains("vietdub") || folded.range(of: #"\bdub\b"#, options: .regularExpression) != nil {
                return "Lồng Tiếng"
            }
            if folded.contains("thuyet minh") || folded.contains("thuyetminh") || lower.contains("thuyết minh") {
                return "Thuyết Minh"
            }
            if folded.contains("vietsub") || folded.contains("viet sub") || folded.contains("phu de viet") || folded.contains("sub viet") {
                return "Vietsub"
            }
            if folded.contains("engsub") || folded.contains("eng sub") || folded.contains("english sub") {
                return "Engsub"
            }
            if folded.contains("raw") || folded.contains("no sub") || folded.contains("khong sub") {
                return "Bản gốc (Raw)"
            }
            if !trimmed.isEmpty {
                // Prefer content inside parentheses e.g. "#Hà Nội (Phụ đề)" -> "Phụ đề"
                if let lp = trimmed.firstIndex(of: "("), let rp = trimmed.lastIndex(of: ")"), lp < rp {
                    let inside = String(trimmed[trimmed.index(after: lp)..<rp]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !inside.isEmpty {
                        return inside
                    }
                }
                // Strip leading region/server prefixes like "#Hà Nội - " or "Server 1 - "
                var cleaned = trimmed
                if cleaned.hasPrefix("#") {
                    cleaned = cleaned.replacingOccurrences(of: #"^#\s*[^(\-:|]+[\-:|]?\s*"#, with: "", options: .regularExpression)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                }
                if !cleaned.isEmpty && parsedSeason == nil {
                    return cleaned
                }
            }
            if totalServers > 1 && parsedSeason == nil {
                return "Bản \(serverIndex + 1)"
            }
            return nil
        }()

        return (normalizedEdition, parsedSeason)
    }

    /// Parses numeric seconds, millisecond integers (`> 36_000`), `HH:MM:SS` / `MM:SS`, or `"45 phút"` / `"1h 30m"` into seconds.
    static func parseDurationSeconds(_ value: JSONValue?) -> Double? {
        guard let value else { return nil }
        if let d = value.double, d > 0 {
            return d > 36_000 ? d / 1000.0 : d
        }
        guard let raw = value.string?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else { return nil }
        if let direct = Double(raw), direct > 0 {
            return direct > 36_000 ? direct / 1000.0 : direct
        }
        if raw.contains(":") {
            let parts = raw.split(separator: ":").compactMap { Double($0.trimmingCharacters(in: .whitespaces)) }
            if parts.count == 3 { return parts[0] * 3600 + parts[1] * 60 + parts[2] }
            if parts.count == 2 { return parts[0] * 60 + parts[1] }
        }
        let lower = raw.lowercased()
        var total: Double = 0
        let tokens = lower.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
        var i = 0
        while i < tokens.count {
            if let num = Double(tokens[i]) {
                let unit = (i + 1 < tokens.count) ? tokens[i + 1] : ""
                if unit.hasPrefix("h") || unit.hasPrefix("gi") { total += num * 3600; i += 2; continue }
                if unit.hasPrefix("m") || unit.hasPrefix("ph") { total += num * 60; i += 2; continue }
                if unit.hasPrefix("s") || unit.hasPrefix("giay") { total += num; i += 2; continue }
                if lower.contains("phút") || lower.contains("phut") || lower.contains("min") {
                    total += num * 60
                } else {
                    total += num
                }
            }
            i += 1
        }
        return total > 0 ? total : nil
    }

    /// Expands `{query}`, `{q}`, `{keyword}`, `{page}`, `{offset}`, `{limit}`, `{id}`, `{slug}`, `{genre}`, `{genreSlug}`, `{sort}`, `{title}`, `{artist}`, `{album}`, `{duration}` cleanly into an HTTP URL.
    static func expandURLTemplate(
        _ template: String,
        query: String? = nil,
        page: Int = 1,
        id: String? = nil,
        slug: String? = nil,
        genre: String? = nil,
        genreSlug: String? = nil,
        sort: String? = nil,
        limit: Int = 24,
        title: String? = nil,
        artist: String? = nil,
        album: String? = nil,
        duration: Int? = nil
    ) -> URL? {
        var expanded = template.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !expanded.isEmpty else { return nil }
        let safePage = max(1, page)
        let safeLimit = max(1, limit)
        let offset = (safePage - 1) * safeLimit
        let encodedQuery = (query ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (query ?? "")
        let rawIDValue = id ?? slug ?? ""
        let rawSlugValue = slug ?? id ?? ""
        let encodedID = rawIDValue.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? rawIDValue
        let encodedSlug = rawSlugValue.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? rawSlugValue
        let encodedGenre = (genre ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (genre ?? "")
        let rawGenreSlug = (genreSlug?.isEmpty == false) ? genreSlug! : GenreSlugHelper.slugify(genre ?? "")
        let effectiveGenreSlug = rawGenreSlug.addingPercentEncoding(withAllowedCharacters: pathSegmentAllowed) ?? rawGenreSlug
        let encodedSort = (sort ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (sort ?? "")
        let encodedTitle = (title ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (title ?? "")
        let encodedArtist = (artist ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (artist ?? "")
        let encodedAlbum = (album ?? "").addingPercentEncoding(withAllowedCharacters: queryValueAllowed) ?? (album ?? "")
        let durationStr = duration.map(String.init) ?? ""

        expanded = expanded
            .replacingOccurrences(of: "{query}", with: encodedQuery)
            .replacingOccurrences(of: "{q}", with: encodedQuery)
            .replacingOccurrences(of: "{keyword}", with: encodedQuery)
            .replacingOccurrences(of: "{page}", with: String(safePage))
            .replacingOccurrences(of: "{offset}", with: String(offset))
            .replacingOccurrences(of: "{limit}", with: String(safeLimit))
            .replacingOccurrences(of: "{id}", with: encodedID)
            .replacingOccurrences(of: "{slug}", with: encodedSlug)
            .replacingOccurrences(of: "{genre}", with: encodedGenre)
            .replacingOccurrences(of: "{genreSlug}", with: effectiveGenreSlug)
            .replacingOccurrences(of: "{sort}", with: encodedSort)
            .replacingOccurrences(of: "{title}", with: encodedTitle)
            .replacingOccurrences(of: "{artist}", with: encodedArtist)
            .replacingOccurrences(of: "{album}", with: encodedAlbum)
            .replacingOccurrences(of: "{duration}", with: durationStr)

        if let url = URL(string: expanded),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }
        // Encode only unescaped spaces / non-ASCII without double-encoding existing `%XX`
        let safe = expanded.replacingOccurrences(of: " ", with: "%20")
        if let url = URL(string: safe),
           let scheme = url.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return url
        }
        return nil
    }

    /// Resolves remote asset URLs strictly to HTTP/HTTPS (blocks `file://`, `javascript:`, `data:` from untrusted remote payloads).
    static func resolveAssetURL(_ raw: String?, baseURL: String?, fallbackOrigin: URL?) -> String? {
        guard let raw else { return nil }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }

        func finalizeHTTP(_ candidate: String) -> String? {
            let lower = candidate.lowercased()
            guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return nil }
            let spaceSafe = candidate.replacingOccurrences(of: " ", with: "%20")
            if let parsed = URL(string: spaceSafe) { return parsed.absoluteString }
            return spaceSafe.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed)
        }

        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return finalizeHTTP(trimmed)
        }
        if lower.hasPrefix("//") {
            return finalizeHTTP("https:\(trimmed)")
        }
        // Reject explicit non-HTTP schemes (`file://`, `javascript:`, `data:`, etc.)
        if let colon = trimmed.firstIndex(of: ":") {
            let prefix = String(trimmed[..<colon])
            if !prefix.isEmpty && !prefix.contains("/") {
                return nil
            }
        }
        if let baseURL, !baseURL.isEmpty {
            if trimmed.hasPrefix("/"),
               let baseParsed = URL(string: baseURL),
               let scheme = baseParsed.scheme,
               let host = baseParsed.host {
                let portStr = baseParsed.port.map { ":\($0)" } ?? ""
                let baseHasPath = !baseParsed.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).isEmpty
                if baseHasPath {
                    let cleanBase = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
                    return finalizeHTTP(cleanBase + String(trimmed.dropFirst()))
                }
                return finalizeHTTP("\(scheme)://\(host)\(portStr)\(trimmed)")
            }
            let cleanBase = baseURL.hasSuffix("/") ? baseURL : "\(baseURL)/"
            let cleanRel = trimmed.hasPrefix("/") ? String(trimmed.dropFirst()) : trimmed
            return finalizeHTTP(cleanBase + cleanRel)
        }
        if let fallbackOrigin,
           let resolved = URL(string: trimmed, relativeTo: fallbackOrigin)?.absoluteURL ?? URL(string: trimmed.replacingOccurrences(of: " ", with: "%20"), relativeTo: fallbackOrigin)?.absoluteURL,
           let scheme = resolved.scheme?.lowercased(),
           scheme == "http" || scheme == "https" {
            return resolved.absoluteString
        }
        return nil
    }

    /// Locates the array of raw JSON item objects using explicit `itemsPath` or intelligent auto-detection.
    static func extractItemArray(from root: JSONValue, itemsPath: String) -> [JSONValue] {
        if !itemsPath.isEmpty {
            let compiled = JSONPathResolver.CompiledPath(itemsPath)
            guard let hit = JSONPathResolver.extract(from: root, compiled: compiled) else { return [] }
            if let arr = hit.array { return arr }
            if case .object(let dict) = hit {
                let objectValues = dict.keys.sorted().compactMap { key -> JSONValue? in
                    guard case .object = dict[key] else { return nil }
                    return dict[key]
                }
                if objectValues.count >= 2 && objectValues.count == dict.count {
                    return objectValues
                }
                return [hit]
            }
            return []
        }

        if let arr = root.array { return arr }
        // Auto-detect common REST response wrappers (KKPhim/OPhim/Audius/Gutendex/TMDB/iTunes/Jikan/Subsonic/generic)
        let candidatePaths = [
            "data.items", "items", "results", "data.list", "data.data", "data.results",
            "data.movies", "data.comics", "data.tracks", "data",
            "list", "songs", "tracks", "movies", "films", "books", "comics",
            "podcasts", "entries", "catalog", "episodes", "chapters", "publications"
        ]
        for path in candidatePaths {
            if let arr = JSONPathResolver.extract(from: root, path: path)?.array, !arr.isEmpty {
                return arr
            }
        }
        return []
    }

    /// Maps a JSON API response payload into `[CatalogItem]` using pre-compiled `JSONPathResolver.CompiledPath` expressions.
    static func mapResponse(
        _ root: JSONValue,
        config: DynamicAPIConfig,
        isSearch: Bool = false,
        sourceIDPrefix: String = "api",
        originURL: URL? = nil
    ) -> [CatalogItem] {
        let activePath = (isSearch ? (config.searchItemsPath ?? config.itemsPath) : config.itemsPath)
        let rawItems = extractItemArray(from: root, itemsPath: activePath)
        guard !rawItems.isEmpty else { return [] }

        let dynamicCoverBase = config.coverBaseURL
            ?? JSONPathResolver.extractString(from: root, path: "data.APP_DOMAIN_CDN_IMAGE|APP_DOMAIN_CDN_IMAGE|pathImage")

        let m = config.mapping
        let idPath = JSONPathResolver.CompiledPath(m["id"] ?? "id|_id|slug|trackId|collectionId|mal_id")
        let slugPath = JSONPathResolver.CompiledPath(m["slug"] ?? "slug|handle|permalink|code|id|_id")
        let titlePath = JSONPathResolver.CompiledPath(m["title"] ?? "title|name|trackName|origin_name")
        let subtitlePath = JSONPathResolver.CompiledPath(m["subtitle"] ?? "subtitle|origin_name|user.name|authors.0.name|collectionName|artistName|genre|year")
        let kindPath = JSONPathResolver.CompiledPath(m["kind"] ?? "kind|mediaKind|type")
        let streamPath = JSONPathResolver.CompiledPath(m["streamURL"] ?? "streamURL|stream_url|link_m3u8|m3u8|video_url|previewUrl|play_url|formats['text/plain; charset=utf-8']|formats['application/epub+zip']|formats['text/html']|url")
        let coverPath = JSONPathResolver.CompiledPath(m["coverURL"] ?? "coverURL|cover_url|poster_url|thumb_url|artwork.480x480|artwork.1000x1000|artwork.150x150|formats['image/jpeg']|artworkUrl100|poster|cover|thumb|image|images.jpg.image_url")
        let artistPath = JSONPathResolver.CompiledPath(m["artist"] ?? "artist|artistName|user.name|authors.0.name|author")
        let albumPath = JSONPathResolver.CompiledPath(m["album"] ?? "album|collectionName")
        let badgePath = JSONPathResolver.CompiledPath(m["badge"] ?? "badge|quality|episode_current|lang|format|genre")
        let ratingPath = JSONPathResolver.CompiledPath(m["rating"] ?? "rating|score|vote_average|tmdb.vote_average")
        let durationPath = JSONPathResolver.CompiledPath(m["duration"] ?? "duration|trackTimeMillis|runtime|time")
        let tagsPath = JSONPathResolver.CompiledPath(m["tags"] ?? "tags|category|genres|bookshelves|subjects")
        let lyricsPath = JSONPathResolver.CompiledPath(m["lyricsURL"] ?? "lyricsURL|lyrics_url|lrc")
        let subtitleURLPath = JSONPathResolver.CompiledPath(m["subtitleURL"] ?? "subtitleURL|subtitle_url|sub")
        let seriesPath = JSONPathResolver.CompiledPath(m["seriesID"] ?? "seriesID|series_id|collectionId|slug|id")
        let seriesTitlePath = JSONPathResolver.CompiledPath(m["seriesTitle"] ?? "seriesTitle|series_title|series_name")
        let seasonPath = JSONPathResolver.CompiledPath(m["season"] ?? "season|seasonNumber")
        let episodePath = JSONPathResolver.CompiledPath(m["episode"] ?? "episode|trackNumber")
        let episodeTotalPath = JSONPathResolver.CompiledPath(m["episodeTotal"] ?? "episodeTotal|episode_total|trackCount")
        let pageURLsPath = JSONPathResolver.CompiledPath(m["pageURLs"] ?? "pageURLs|pages|images")
        let backdropPath = JSONPathResolver.CompiledPath(m["backdropURL"] ?? "backdropURL|backdrop_url|thumb_url|artwork.1000x1000|backdrop|fanart")
        let synopsisPath = JSONPathResolver.CompiledPath(m["synopsis"] ?? "synopsis|content|overview|summaries.0|summary|description")
        let yearPath = JSONPathResolver.CompiledPath(m["year"] ?? "year|releaseYear|release_date")
        let statusPath = JSONPathResolver.CompiledPath(m["status"] ?? "status|episode_current")
        let directorPath = JSONPathResolver.CompiledPath(m["director"] ?? "director")
        let authorPath = JSONPathResolver.CompiledPath(m["author"] ?? "author|authors.0.name|writer|user.name")
        let castPath = JSONPathResolver.CompiledPath(m["cast"] ?? "cast|actor|actors|stars")
        let genresPath = JSONPathResolver.CompiledPath(m["genres"] ?? "genres|genre_names|category|categories|bookshelves|subjects|genre")
        let countryPath = JSONPathResolver.CompiledPath(m["country"] ?? "country|countries|nation|region|area|origin_country")
        let typeFacetPath = JSONPathResolver.CompiledPath(m["format"] ?? "type|format|kind_name|vod_class")
        let detailURLPath = JSONPathResolver.CompiledPath(m["detailURL"] ?? "detailURL|detail_url")
        let bodyPath = JSONPathResolver.CompiledPath(m["body"] ?? "body|text")

        var results: [CatalogItem] = []
        results.reserveCapacity(rawItems.count)
        var seen = Set<String>()

        for (idx, row) in rawItems.enumerated() {
            guard let rawTitle = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: titlePath)), !rawTitle.isEmpty else {
                continue
            }
            let rawID = JSONPathResolver.extractString(from: row, compiled: idPath) ?? "\(idx)"
            let rawSlug = JSONPathResolver.extractString(from: row, compiled: slugPath) ?? rawID
            let itemID = "\(sourceIDPrefix)-\(rawID)"
            guard seen.insert(itemID).inserted else { continue }

            let kindStr = JSONPathResolver.extractString(from: row, compiled: kindPath)
            let kind = kindStr.flatMap(MediaKind.parseFlexible) ?? config.defaultKind

            let subtitle = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: subtitlePath)) ?? ""
            var streamURL: String? = {
                if let tpl = config.streamBaseURL, tpl.contains("{id}") || tpl.contains("{slug}") {
                    return expandURLTemplate(tpl, id: rawID, slug: rawSlug)?.absoluteString
                }
                let rawStream = JSONPathResolver.extractString(from: row, compiled: streamPath)
                return resolveAssetURL(rawStream, baseURL: config.streamBaseURL, fallbackOrigin: originURL)
            }()
            // If streamURL came out identical to a web HTML page while detailURL is configured, leave streamURL nil unless novel
            if let s = streamURL, kind != .novel, s.lowercased().hasSuffix(".html"), config.detailURL != nil {
                streamURL = nil
            }

            var rawCover = JSONPathResolver.extractString(from: row, compiled: coverPath)
            if let c = rawCover, c.contains("100x100bb") {
                rawCover = c.replacingOccurrences(of: "100x100bb", with: "600x600bb")
            }
            let coverURL = resolveAssetURL(rawCover, baseURL: dynamicCoverBase, fallbackOrigin: originURL)
            let backdropURL = resolveAssetURL(JSONPathResolver.extractString(from: row, compiled: backdropPath), baseURL: dynamicCoverBase, fallbackOrigin: originURL)

            let artist = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: artistPath))
            let album = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: albumPath))
            let badge = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: badgePath))
            let rating = JSONPathResolver.extractDouble(from: row, compiled: ratingPath)
            let duration = parseDurationSeconds(JSONPathResolver.extract(from: row, compiled: durationPath))

            let rawTags = JSONPathResolver.extractStringArray(from: row, compiled: tagsPath)
            let tags = Array(rawTags.prefix(10))
            let rawGenres = JSONPathResolver.extractStringArray(from: row, compiled: genresPath)
            let genres: [String]
            if kind == .cinema || kind == .shortFilm {
                let countryStr = JSONPathResolver.extractStringArray(from: row, compiled: countryPath).first
                let rawType = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: typeFacetPath))
                let typeFacet: String? = {
                    guard let rt = rawType?.lowercased(), !rt.isEmpty else { return nil }
                    if rt == "series" || rt.contains("bo") { return "Phim bộ" }
                    if rt == "single" || rt.contains("le") { return "Phim lẻ" }
                    if rt.contains("hoathinh") || rt.contains("anime") { return "Hoạt hình" }
                    if rt.contains("tvshow") || rt.contains("show") { return "TV Shows" }
                    return MovieGenreNormalizer.isNoiseTag(rawType ?? "") ? nil : rawType
                }()
                genres = MovieGenreNormalizer.enrichCinemaGenres(
                    baseGenres: rawGenres,
                    rawTags: rawTags,
                    country: countryStr,
                    typeFacet: typeFacet,
                    badge: badge,
                    kind: kind
                )
            } else {
                genres = Array(rawGenres.flatMap { MovieGenreNormalizer.splitTokens($0) }.prefix(8))
            }
            let cast = Array(JSONPathResolver.extractStringArray(from: row, compiled: castPath).prefix(12))
            let synopsis = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: synopsisPath))
            let year = JSONPathResolver.extractString(from: row, compiled: yearPath)
            let status = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: statusPath))
            let director = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: directorPath))
            let author = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: authorPath))
            let lyricsURL: String? = {
                if let rawLyrics = JSONPathResolver.extractString(from: row, compiled: lyricsPath)?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !rawLyrics.isEmpty {
                    let lower = rawLyrics.lowercased()
                    if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("/") {
                        return resolveAssetURL(rawLyrics, baseURL: nil, fallbackOrigin: originURL)
                    }
                    return "inline-lyrics:\(rawLyrics)"
                }
                if let customLyricsPath = config.lyricsPath, !customLyricsPath.isEmpty,
                   let customVal = JSONPathResolver.extractString(from: row, compiled: JSONPathResolver.CompiledPath(customLyricsPath))?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !customVal.isEmpty {
                    let lower = customVal.lowercased()
                    if lower.hasPrefix("http://") || lower.hasPrefix("https://") || lower.hasPrefix("/") {
                        return resolveAssetURL(customVal, baseURL: nil, fallbackOrigin: originURL)
                    }
                    return "inline-lyrics:\(customVal)"
                }
                if let tpl = config.lyricsURL, !tpl.isEmpty {
                    return expandURLTemplate(
                        tpl,
                        id: rawID,
                        slug: rawSlug,
                        title: rawTitle,
                        artist: artist ?? author,
                        album: album,
                        duration: duration.map { Int($0.rounded()) }
                    )?.absoluteString
                }
                return nil
            }()
            let subtitleURL = resolveAssetURL(JSONPathResolver.extractString(from: row, compiled: subtitleURLPath), baseURL: config.streamBaseURL, fallbackOrigin: originURL)
            let seriesID = JSONPathResolver.extractString(from: row, compiled: seriesPath)
            let seriesTitle = cleanHTMLText(JSONPathResolver.extractString(from: row, compiled: seriesTitlePath))
            let season = JSONPathResolver.extractInt(from: row, compiled: seasonPath)
            let episode = JSONPathResolver.extractInt(from: row, compiled: episodePath)
            let episodeTotal = JSONPathResolver.extractInt(from: row, compiled: episodeTotalPath)
            let bodyText = JSONPathResolver.extractString(from: row, compiled: bodyPath)
            let explicitDetail = JSONPathResolver.extractString(from: row, compiled: detailURLPath)
            let resolvedDetail: String? = {
                if let explicitDetail, !explicitDetail.isEmpty {
                    return resolveAssetURL(explicitDetail, baseURL: nil, fallbackOrigin: originURL)
                }
                if let tpl = config.detailURL, !tpl.isEmpty,
                   let expanded = expandURLTemplate(tpl, id: rawID, slug: rawSlug)?.absoluteString {
                    return expanded
                }
                return nil
            }()
            let pages = JSONPathResolver.extractStringArray(from: row, compiled: pageURLsPath)
                .compactMap { resolveAssetURL($0, baseURL: dynamicCoverBase, fallbackOrigin: originURL) }

            results.append(CatalogItem(
                id: itemID,
                title: rawTitle,
                subtitle: subtitle.isEmpty ? (artist ?? originURL?.host ?? "API") : subtitle,
                kind: kind,
                symbol: kind.symbol,
                streamURL: streamURL,
                coverURL: coverURL,
                backdropURL: backdropURL,
                synopsis: synopsis,
                year: year,
                status: status,
                director: director,
                author: author,
                cast: cast,
                genres: genres,
                rating: rating,
                badge: badge,
                tags: tags,
                chapters: bodyText.map { [TextChapter(id: "\(itemID)-c1", title: rawTitle, body: $0)] } ?? [],
                pageURLs: pages,
                lyricsURL: lyricsURL,
                subtitleURL: subtitleURL,
                duration: duration,
                artist: artist,
                album: album,
                seriesID: seriesID,
                seriesTitle: seriesTitle,
                season: season,
                episode: episode,
                episodeTotal: episodeTotal,
                detailURL: resolvedDetail
            ))
        }
        return results
    }

    static func buildRequest(
        url: URL,
        config: DynamicAPIConfig,
        query: String? = nil,
        page: Int = 1,
        id: String? = nil,
        slug: String? = nil,
        genre: String? = nil,
        genreSlug: String? = nil,
        sort: String? = nil,
        limit: Int = 24,
        methodOverride: String? = nil,
        bodyTemplateOverride: String? = nil
    ) -> URLRequest {
        var req = URLRequest(url: url)
        let effectiveMethod = (methodOverride ?? config.method).uppercased()
        req.httpMethod = effectiveMethod
        req.timeoutInterval = 15
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(LiveMangaSourceEngine.userAgent(for: url), forHTTPHeaderField: "User-Agent")
        for (k, v) in config.headers {
            req.setValue(v, forHTTPHeaderField: k)
        }
        // Apply Keychain credentials & synced WebView cookies automatically!
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        let bodyTpl = bodyTemplateOverride ?? (methodOverride == nil ? config.bodyTemplate : nil)
        if ["POST", "PUT", "PATCH"].contains(effectiveMethod), let tpl = bodyTpl, !tpl.isEmpty {
            func jsonEsc(_ s: String) -> String {
                s.replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                    .replacingOccurrences(of: "\n", with: "\\n")
                    .replacingOccurrences(of: "\r", with: "\\r")
            }
            let safePage = max(1, page)
            let safeLimit = max(1, limit)
            let offset = (safePage - 1) * safeLimit
            let escapedQ = jsonEsc(query ?? "")
            let effectiveGenreSlug = (genreSlug?.isEmpty == false) ? genreSlug! : GenreSlugHelper.slugify(genre ?? "")
            let body = tpl
                .replacingOccurrences(of: "{query}", with: escapedQ)
                .replacingOccurrences(of: "{q}", with: escapedQ)
                .replacingOccurrences(of: "{keyword}", with: escapedQ)
                .replacingOccurrences(of: "{page}", with: String(safePage))
                .replacingOccurrences(of: "{offset}", with: String(offset))
                .replacingOccurrences(of: "{limit}", with: String(safeLimit))
                .replacingOccurrences(of: "{id}", with: jsonEsc(id ?? slug ?? ""))
                .replacingOccurrences(of: "{slug}", with: jsonEsc(slug ?? id ?? ""))
                .replacingOccurrences(of: "{genre}", with: jsonEsc(genre ?? ""))
                .replacingOccurrences(of: "{genreSlug}", with: jsonEsc(effectiveGenreSlug))
                .replacingOccurrences(of: "{sort}", with: jsonEsc(sort ?? ""))
            req.httpBody = body.data(using: .utf8)
            if req.value(forHTTPHeaderField: "Content-Type") == nil {
                req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            }
        }
        return req
    }
}

struct DynamicAPIProbeResult: Sendable, Equatable {
    var detectedTopKeys: [String]
    var detectedItemKeys: [String]
    var suggestedItemsPath: String?
    var sampleCount: Int
    var httpStatus: Int
    var errorMessage: String?
}

extension DynamicAPIMapper {
    static func probeEndpoint(
        urlString: String,
        headers: [String: String] = [:],
        preferredItemsPath: String? = nil
    ) async -> DynamicAPIProbeResult {
        guard let url = expandURLTemplate(urlString, query: "test", page: 1)
            ?? URL(string: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return DynamicAPIProbeResult(detectedTopKeys: [], detectedItemKeys: [], suggestedItemsPath: nil, sampleCount: 0, httpStatus: 0, errorMessage: "URL API không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        req.setValue(LiveMangaSourceEngine.userAgent(for: url), forHTTPHeaderField: "User-Agent")
        for (k, v) in headers { req.setValue(v, forHTTPHeaderField: k) }
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else {
            return DynamicAPIProbeResult(detectedTopKeys: [], detectedItemKeys: [], suggestedItemsPath: nil, sampleCount: 0, httpStatus: 0, errorMessage: "Không kết nối được tới máy chủ API.")
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 200
        guard (200..<300).contains(status) else {
            return DynamicAPIProbeResult(detectedTopKeys: [], detectedItemKeys: [], suggestedItemsPath: nil, sampleCount: 0, httpStatus: status, errorMessage: "Máy chủ trả về HTTP \(status).")
        }
        guard let json = JSONValue.decodeFast(from: data) else {
            return DynamicAPIProbeResult(detectedTopKeys: [], detectedItemKeys: [], suggestedItemsPath: nil, sampleCount: 0, httpStatus: status, errorMessage: "Phản hồi không phải JSON hợp lệ.")
        }

        var arrayPaths: [(path: String, array: [JSONValue])] = []
        func collectArrayPaths(_ node: JSONValue, prefix: String, depth: Int) {
            if depth > 2 { return }
            if let arr = node.array {
                let path = prefix.isEmpty ? "" : prefix
                arrayPaths.append((path, arr))
                return
            }
            if let obj = node.object {
                for key in obj.keys.sorted() {
                    let subPath = prefix.isEmpty ? key : "\(prefix).\(key)"
                    if let child = obj[key] {
                        if let arr = child.array {
                            arrayPaths.append((subPath, arr))
                        } else if child.object != nil {
                            collectArrayPaths(child, prefix: subPath, depth: depth + 1)
                        }
                    }
                }
            }
        }
        collectArrayPaths(json, prefix: "", depth: 0)

        let topKeys = arrayPaths.map(\.path).filter { !$0.isEmpty }
        let preferred = preferredItemsPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        let chosenPair: (path: String, array: [JSONValue])? = {
            if let preferred, !preferred.isEmpty,
               let arr = JSONPathResolver.extract(from: json, path: preferred)?.array, !arr.isEmpty {
                return (preferred, arr)
            }
            if let best = arrayPaths.max(by: { $0.array.count < $1.array.count }) {
                return best
            }
            return nil
        }()

        let sampleArray = chosenPair?.array ?? []
        var itemKeys: [String] = []
        if let firstObj = sampleArray.first?.object {
            var orderedKeys: [String] = []
            for key in firstObj.keys.sorted() {
                orderedKeys.append(key)
                if let subObj = firstObj[key]?.object {
                    for subK in subObj.keys.sorted().prefix(4) {
                        orderedKeys.append("\(key).\(subK)")
                    }
                }
            }
            itemKeys = orderedKeys
        }

        return DynamicAPIProbeResult(
            detectedTopKeys: topKeys,
            detectedItemKeys: itemKeys,
            suggestedItemsPath: chosenPair?.path.isEmpty == false ? chosenPair?.path : nil,
            sampleCount: sampleArray.count,
            httpStatus: status,
            errorMessage: sampleArray.isEmpty ? "JSON hợp lệ nhưng chưa tìm thấy mảng danh sách." : nil
        )
    }
}

struct ScrapeRule: Equatable {
    var itemPattern: String
    var titleGroup: Int
    var hrefGroup: Int
    var coverGroup: Int? = nil
    var synopsisGroup: Int? = nil
}

enum ScraperUpstream {
    struct ScrapedRow: Sendable {
        var title: String
        var href: String
        var cover: String?
        var synopsis: String?
    }

    static func extract(html: String, rule: ScrapeRule) -> [(title: String, href: String)] {
        extractDetailed(html: html, rule: rule).map { ($0.title, $0.href) }
    }

    static func extractDetailed(html: String, rule: ScrapeRule) -> [ScrapedRow] {
        guard let regex = try? NSRegularExpression(pattern: rule.itemPattern, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return []
        }
        let ns = html as NSString
        var rows: [ScrapedRow] = []
        regex.enumerateMatches(in: html, range: NSRange(location: 0, length: ns.length)) { match, _, _ in
            guard let match else { return }
            func group(_ index: Int?) -> String {
                guard let index, index > 0, index < match.numberOfRanges, match.range(at: index).location != NSNotFound else { return "" }
                return ns.substring(with: match.range(at: index))
            }
            let title = DynamicAPIMapper.cleanHTMLText(group(rule.titleGroup)) ?? ""
            let href = MediaFolderGrouper.decodeHTMLEntities(group(rule.hrefGroup)).trimmingCharacters(in: .whitespacesAndNewlines)
            let cover = MediaFolderGrouper.decodeHTMLEntities(group(rule.coverGroup)).trimmingCharacters(in: .whitespacesAndNewlines)
            let syn = DynamicAPIMapper.cleanHTMLText(group(rule.synopsisGroup))
            if !title.isEmpty, !href.isEmpty {
                rows.append(ScrapedRow(title: title, href: href, cover: cover.isEmpty ? nil : cover, synopsis: syn))
            }
        }
        return rows
    }
}

/// Executes meta-source upstream pipelines (Dynamic REST API, Live API Search, Web Scraper, 13 Cloud Drives, Keiyoushi/Manga APIs, and Stremio Addons) concurrently with progressive emission.
enum UpstreamRunner {
    static func mergeCloudResult(
        into manifest: inout SourceManifest,
        seriesPrefix: String?,
        items: [CatalogItem],
        upstreamID: String? = nil
    ) {
        guard !items.isEmpty else { return }
        if let prefix = seriesPrefix {
            let musicSeries = "\(prefix)-music"
            let subPrefix = "\(prefix)::sub::"
            let itemPrefix = "\(prefix):"
            manifest.catalog.removeAll { item in
                item.seriesID == prefix
                    || item.seriesID == musicSeries
                    || item.seriesID?.hasPrefix(subPrefix) == true
                    || item.id.hasPrefix(itemPrefix)
                    || (prefix.hasPrefix("gdrive-folder-") && item.id.hasPrefix("gdrive-"))
            }
        } else if let upstreamID, !upstreamID.isEmpty {
            let upPrefix = "\(upstreamID)-"
            let upTag = "up:\(upstreamID)"
            manifest.catalog.removeAll { $0.id.hasPrefix(upPrefix) || $0.tags.contains(upTag) }
        }
        let upTagToAdd = (upstreamID?.isEmpty == false) ? "up:\(upstreamID!)" : nil
        var existingIDs = Set(manifest.catalog.map(\.id))
        for var item in items where existingIDs.insert(item.id).inserted {
            if let upTagToAdd, !item.tags.contains(upTagToAdd) {
                item.tags.append(upTagToAdd)
            }
            manifest.catalog.append(item)
        }
    }

    static func hydrate(
        _ source: SourceManifest,
        includeNSFW: Bool = false,
        onPartialUpdate: (@Sendable (SourceManifest) async -> Void)? = nil
    ) async -> SourceManifest {
        await hydrateWithDiagnostics(source, includeNSFW: includeNSFW, onPartialUpdate: onPartialUpdate).manifest
    }

    static func hydrateWithDiagnostics(
        _ source: SourceManifest,
        includeNSFW: Bool = false,
        upstreamIDs: Set<String> = [],
        onPartialUpdate: (@Sendable (SourceManifest) async -> Void)? = nil
    ) async -> (manifest: SourceManifest, errorMessage: String?) {
        CloudHTTPAuthRegistry.shared.registerFromManifest(source)

        struct UpstreamResult: Sendable {
            let index: Int
            let upstreamID: String
            let seriesPrefix: String?
            let items: [CatalogItem]
            let errorMessage: String?
        }

        actor ProgressiveMerger {
            var manifest: SourceManifest
            private var partialsByUpstream: [String: (seriesPrefix: String?, items: [CatalogItem])] = [:]
            init(_ base: SourceManifest) { self.manifest = base }
            func merge(prefix: String?, upstreamID: String?, items: [CatalogItem]) -> SourceManifest {
                if let upstreamID, !upstreamID.isEmpty, !items.isEmpty {
                    var existing = partialsByUpstream[upstreamID] ?? (prefix, [])
                    if existing.seriesPrefix == nil { existing.seriesPrefix = prefix }
                    var seen = Set(existing.items.map(\.id))
                    for item in items where seen.insert(item.id).inserted {
                        existing.items.append(item)
                    }
                    partialsByUpstream[upstreamID] = existing
                }
                UpstreamRunner.mergeCloudResult(into: &manifest, seriesPrefix: prefix, items: items, upstreamID: upstreamID)
                return manifest
            }
            func partialResult(for upstreamID: String) -> (seriesPrefix: String?, items: [CatalogItem]) {
                partialsByUpstream[upstreamID] ?? (nil, [])
            }
        }

        var updated = source
        let sourceIDKey = source.id.rawValue
        let merger = ProgressiveMerger(source)
        let allActive = source.activeUpstreams(includeNSFW: includeNSFW)
        let activeList = upstreamIDs.isEmpty ? allActive : allActive.filter { upstreamIDs.contains($0.id) }
        if activeList.isEmpty {
            return (updated, source.upstreams.isEmpty ? nil : "Tất cả trang/API trong nguồn đang tắt hoặc đang ẩn nội dung 18+.")
        }

        @Sendable
        func runUpstream(idx: Int, upstream: UpstreamDescriptor) async -> UpstreamResult {
            if upstream.kind.isCloudStorage {
                let rawKey = (upstream.config["url"]?.string ?? upstream.config["baseURL"]?.string ?? upstream.config["folderID"]?.string ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let anticipatedPrefix: String? = {
                    if upstream.kind == .googleDrivePublic,
                       let fid = DrivePublicResolver.folderID(from: rawKey) ?? (!rawKey.contains("://") && rawKey.count > 10 ? rawKey : nil) {
                        return CloudDriveResolver.seriesPrefix(kind: .googleDrivePublic, canonicalKey: fid)
                    }
                    return rawKey.isEmpty ? nil : CloudDriveResolver.seriesPrefix(kind: upstream.kind, canonicalKey: rawKey)
                }()
                let resolved = await CloudDriveResolver.fetchItemsWithDiagnostics(
                    kind: upstream.kind,
                    config: upstream.config,
                    sourceIDKey: sourceIDKey,
                    upstreamIDKey: upstream.id,
                    onBatch: { batchItems in
                        guard !batchItems.isEmpty else { return }
                        let snap = await merger.merge(prefix: anticipatedPrefix, upstreamID: upstream.id, items: batchItems)
                        if let onPartialUpdate {
                            await onPartialUpdate(snap)
                        }
                    }
                )
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: resolved.seriesPrefix, items: resolved.items, errorMessage: resolved.errorMessage)
            }

            switch upstream.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga:
                let res = await LiveMangaSourceEngine.fetchCatalog(kind: upstream.kind, upstreamID: upstream.id, config: upstream.config, includeNSFW: includeNSFW)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .vbookJS:
                let res = await VBookUpstreamEngine.fetchCatalogPage(upstreamID: upstream.id, config: upstream.config, sort: .popular, page: 1, genre: nil)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .hentaiPark:
                let res = await HentaiParkUpstreamEngine.fetchCatalogPage(upstreamID: upstream.id, config: upstream.config, sort: .popular, page: 1, genre: nil)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .vaxJS:
                let res = await VaxUpstreamEngine.fetchCatalogPage(upstreamID: upstream.id, config: upstream.config, sort: .popular, page: 1, genre: nil)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .stremioAddon:
                let res = await StremioAddonEngine.fetchCatalog(upstreamID: upstream.id, config: upstream.config)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .opds:
                let res = await OPDSEngine.fetchCatalog(upstreamID: upstream.id, config: upstream.config)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .iptvM3U:
                let res = await IPTVM3UEngine.fetchPlaylist(upstreamID: upstream.id, config: upstream.config)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .xtreamCodes:
                let res = await XtreamCodesEngine.fetchCatalog(upstreamID: upstream.id, config: upstream.config, sourceIDKey: sourceIDKey)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .torrServer:
                let res = await TorrServerEngine.hydrateCatalog(upstreamID: upstream.id, configJSON: upstream.config, sourceIDKey: sourceIDKey)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .directMedia:
                let linksText: String = {
                    if let s = upstream.config["links"]?.string, !s.isEmpty { return s }
                    if let arr = upstream.config["links"]?.array {
                        let lines = arr.compactMap { entry -> String? in
                            if let s = entry.string { return s }
                            if let obj = entry.object, let u = obj["url"]?.string {
                                let t = obj["title"]?.string ?? ""
                                return t.isEmpty ? u : "\(t) | \(u)"
                            }
                            return nil
                        }
                        if !lines.isEmpty { return lines.joined(separator: "\n") }
                    }
                    if let raw = upstream.config["rawLinks"]?.string, !raw.isEmpty { return raw }
                    return upstream.config["url"]?.string ?? ""
                }()
                let kind = (upstream.config["defaultKind"]?.string ?? upstream.config["kind"]?.string)
                    .flatMap(MediaKind.parseFlexible) ?? .cinema
                var hdrs: [String: String] = [:]
                if let obj = upstream.config["headers"]?.object {
                    for (k, v) in obj { if let s = v.stringified { hdrs[k] = s } }
                }
                let items = IPTVExtendedParser.parseDirectPlayerLinks(linksText, upstreamID: upstream.id, defaultKind: kind, headers: hdrs)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: items, errorMessage: items.isEmpty ? "Chưa có link phát hợp lệ." : nil)

            case .podcastRSS:
                let res = await PodcastRSSEngine.fetchFeed(upstreamID: upstream.id, config: upstream.config)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .suwayomi:
                let res = await SuwayomiEngine.fetchCatalogPage(upstreamID: upstream.id, config: upstream.config, sort: .popular, page: 1)
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: res.items, errorMessage: res.error)

            case .scraper:
                guard let urlString = upstream.config["url"]?.string ?? upstream.config["listURL"]?.string,
                      let url = DynamicAPIMapper.expandURLTemplate(urlString, page: 1) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Thiếu URL cho nguồn Trang Web.")
                }
                var req = URLRequest(url: url)
                req.timeoutInterval = 8
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
                if let hdrObj = upstream.config["headers"]?.object {
                    for (k, v) in hdrObj {
                        if let s = v.stringified { req.setValue(s, forHTTPHeaderField: k) }
                    }
                }
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Không thể tải trang web nguồn.")
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                guard (200..<300).contains(code) else {
                    let hint = (code == 403 || code == 503) ? " (Cloudflare/chặn bot — hãy mở WebView xác thực)." : "."
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Trang web phản hồi HTTP \(code)\(hint)")
                }
                guard let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Không giải mã được HTML trang nguồn.")
                }
                let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                    .flatMap(MediaKind.parseFlexible) ?? .cinema

                let explicitRegex = (upstream.config["itemPattern"]?.string ?? upstream.config["pattern"]?.string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let hasCSSSelector = !(upstream.config["itemSelector"]?.string ?? upstream.config["cssItem"]?.string ?? "")
                    .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty

                var scraped: [CatalogItem] = []
                if !hasCSSSelector, let pattern = explicitRegex, !pattern.isEmpty {
                    let hrefGroup = upstream.config["hrefGroup"]?.int ?? 1
                    let titleGroup = upstream.config["titleGroup"]?.int ?? 2
                    let coverGroup = upstream.config["coverGroup"]?.int
                    let synopsisGroup = upstream.config["synopsisGroup"]?.int
                    let rule = ScrapeRule(itemPattern: pattern, titleGroup: titleGroup, hrefGroup: hrefGroup, coverGroup: coverGroup, synopsisGroup: synopsisGroup)
                    let detailMode = upstream.config["detailURLMode"]?.bool ?? false
                    scraped = ScraperUpstream.extractDetailed(html: html, rule: rule).enumerated().map { rIdx, row in
                        let resolvedHref = DynamicAPIMapper.resolveAssetURL(row.href, baseURL: nil, fallbackOrigin: url) ?? row.href
                        let resolvedCover = DynamicAPIMapper.resolveAssetURL(row.cover, baseURL: nil, fallbackOrigin: url)
                        let hash = String(StableHash.sha256Hex(of: resolvedHref).prefix(10))
                        return CatalogItem(
                            id: "\(upstream.id)-\(hash)-\(rIdx)",
                            title: row.title,
                            subtitle: url.host ?? "Web Upstream",
                            kind: kind,
                            symbol: kind.symbol,
                            streamURL: detailMode ? nil : resolvedHref,
                            coverURL: resolvedCover,
                            synopsis: row.synopsis,
                            detailURL: detailMode ? resolvedHref : nil
                        )
                    }
                } else {
                    scraped = CSSWebScraperEngine.extractItems(html: html, originURL: url, upstreamID: upstream.id, config: upstream.config, defaultKind: kind)
                }
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: scraped, errorMessage: scraped.isEmpty ? "Không trích xuất được mục nào từ trang web." : nil)

            case .rest, .graphql:
                let cfg = DynamicAPIConfig.parse(from: upstream.config)
                guard let listTpl = cfg.listURL ?? cfg.popularURL ?? cfg.latestURL, !listTpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(listTpl, page: 1) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: nil)
                }
                var req = DynamicAPIMapper.buildRequest(url: url, config: cfg, page: 1)
                req.timeoutInterval = min(req.timeoutInterval, 8)
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Lỗi kết nối máy chủ API.")
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                guard (200..<300).contains(code) else {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "API phản hồi HTTP \(code).")
                }
                if cfg.mapping.isEmpty && cfg.itemsPath.isEmpty,
                   let direct = try? JSONDecoder().decode([CatalogItem].self, from: data),
                   !direct.isEmpty {
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: direct, errorMessage: nil)
                } else if let json = JSONValue.decodeFast(from: data) {
                    let mapped = DynamicAPIMapper.mapResponse(
                        json,
                        config: cfg,
                        isSearch: false,
                        sourceIDPrefix: upstream.id,
                        originURL: url
                    )
                    return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: mapped, errorMessage: mapped.isEmpty ? "API trả về 0 mục khớp cấu trúc." : nil)
                }
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: "Phản hồi API không phải JSON hợp lệ.")

            default:
                return UpstreamResult(index: idx, upstreamID: upstream.id, seriesPrefix: nil, items: [], errorMessage: nil)
            }
        }

        // Bounded concurrency (max 6 upstreams at once) + hard per-upstream deadline so one slow/dead mirror never stalls the bundle!
        let maxConcurrent = 6
        let results: [UpstreamResult] = await withTaskGroup(of: UpstreamResult.self) { group in
            var nextIdx = 0
            func enqueueNext() {
                guard nextIdx < activeList.count else { return }
                let idx = nextIdx
                let upstream = activeList[idx]
                nextIdx += 1
                let deadlineSeconds: Double = upstream.kind.isCloudStorage ? 25.0 : 18.0
                group.addTask {
                    let raced = await UpstreamRunner.withHardTimeout(
                        seconds: deadlineSeconds,
                        fallback: UpstreamResult(
                            index: idx,
                            upstreamID: upstream.id,
                            seriesPrefix: nil,
                            items: [],
                            errorMessage: "Hết thời gian phản hồi (\(Int(deadlineSeconds))s)."
                        )
                    ) {
                        await runUpstream(idx: idx, upstream: upstream)
                    }
                    if raced.items.isEmpty {
                        let partial = await merger.partialResult(for: upstream.id)
                        if !partial.items.isEmpty {
                            return UpstreamResult(
                                index: idx,
                                upstreamID: upstream.id,
                                seriesPrefix: partial.seriesPrefix,
                                items: partial.items,
                                errorMessage: nil
                            )
                        }
                    }
                    return raced
                }
            }

            let initialCount = min(maxConcurrent, activeList.count)
            for _ in 0..<initialCount {
                enqueueNext()
            }

            var collected: [UpstreamResult] = []
            collected.reserveCapacity(activeList.count)
            var partialEmitCount = 0
            var partialPendingCount = 0
            var lastPartialEmit = Date.distantPast
            for await res in group {
                collected.append(res)
                if activeList.count > 1, !res.items.isEmpty, let onPartialUpdate {
                    let snap = await merger.merge(prefix: res.seriesPrefix, upstreamID: res.upstreamID, items: res.items)
                    partialPendingCount += 1
                    let elapsed = Date().timeIntervalSince(lastPartialEmit)
                    let isLast = collected.count >= activeList.count
                    if !isLast && (partialEmitCount < 2 || elapsed >= 0.65 || partialPendingCount >= 6) {
                        partialEmitCount += 1
                        partialPendingCount = 0
                        lastPartialEmit = Date()
                        await onPartialUpdate(snap)
                    }
                }
                enqueueNext()
            }
            return collected.sorted { $0.index < $1.index }
        }

        var firstError: String? = nil
        var anyRequestedSucceeded = false
        for res in results {
            if !res.items.isEmpty {
                anyRequestedSucceeded = true
                Self.mergeCloudResult(
                    into: &updated,
                    seriesPrefix: res.seriesPrefix,
                    items: res.items,
                    upstreamID: res.upstreamID
                )
            } else if firstError == nil, let err = res.errorMessage, !err.isEmpty {
                firstError = err
            }
        }
        return (updated, anyRequestedSucceeded ? nil : firstError)
    }

    /// Executes live API / web / vBook search with bounded concurrency across enabled active upstreams (or selected site upstreams).
    static func search(
        source: SourceManifest,
        query: String,
        page: Int = 1,
        includeNSFW: Bool = false,
        upstreamID: String? = nil,
        upstreamIDs: Set<String> = []
    ) async -> (items: [CatalogItem], error: String?) {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }
        CloudHTTPAuthRegistry.shared.registerFromManifest(source)

        struct SearchBatch: Sendable {
            let index: Int
            let items: [CatalogItem]
            let error: String?
        }

        let activeList = source.activeUpstreams(includeNSFW: includeNSFW).filter { up in
            if !upstreamIDs.isEmpty { return upstreamIDs.contains(up.id) }
            if let upstreamID, !upstreamID.isEmpty { return up.id == upstreamID }
            return true
        }
        guard !activeList.isEmpty else { return ([], nil) }

        @Sendable
        func runSearchUpstream(idx: Int, upstream: UpstreamDescriptor) async -> SearchBatch {
            switch upstream.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga:
                let res = await LiveMangaSourceEngine.search(kind: upstream.kind, upstreamID: upstream.id, config: upstream.config, query: trimmed, includeNSFW: includeNSFW)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .vbookJS:
                let res = await VBookUpstreamEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed, page: page)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .hentaiPark:
                let res = await HentaiParkUpstreamEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed, page: page)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .vaxJS:
                let res = await VaxUpstreamEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed, page: page)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .stremioAddon:
                let res = await StremioAddonEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .opds:
                let res = await OPDSEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .suwayomi:
                let res = await SuwayomiEngine.search(upstreamID: upstream.id, config: upstream.config, query: trimmed, page: page)
                return SearchBatch(index: idx, items: res.items, error: res.error)

            case .rest, .graphql:
                let cfg = DynamicAPIConfig.parse(from: upstream.config)
                guard let searchTpl = cfg.searchURL, !searchTpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(searchTpl, query: trimmed, page: page) else {
                    return SearchBatch(index: idx, items: [], error: nil)
                }
                let req = DynamicAPIMapper.buildRequest(url: url, config: cfg, query: trimmed, page: page)
                do {
                    let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                    let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                    guard (200..<300).contains(code) else {
                        return SearchBatch(index: idx, items: [], error: "\(source.name): HTTP \(code)")
                    }
                    if let json = JSONValue.decodeFast(from: data) {
                        let mapped = DynamicAPIMapper.mapResponse(
                            json,
                            config: cfg,
                            isSearch: true,
                            sourceIDPrefix: "\(upstream.id)-s",
                            originURL: url
                        )
                        return SearchBatch(index: idx, items: mapped, error: nil)
                    } else if let direct = try? JSONDecoder().decode([CatalogItem].self, from: data) {
                        return SearchBatch(index: idx, items: direct, error: nil)
                    } else {
                        return SearchBatch(index: idx, items: [], error: "\(source.name): API tìm kiếm trả về không phải JSON hợp lệ.")
                    }
                } catch is CancellationError {
                    return SearchBatch(index: idx, items: [], error: nil)
                } catch {
                    return SearchBatch(index: idx, items: [], error: "\(source.name): \(error.localizedDescription)")
                }

            case .scraper:
                guard let searchTpl = upstream.config["searchURL"]?.string
                        ?? upstream.config["searchUrl"]?.string
                        ?? upstream.config["search_url"]?.string,
                      !searchTpl.isEmpty,
                      let url = DynamicAPIMapper.expandURLTemplate(searchTpl, query: trimmed, page: page) else {
                    return SearchBatch(index: idx, items: [], error: nil)
                }
                var req = URLRequest(url: url)
                req.timeoutInterval = 8
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                if let hdrObj = upstream.config["headers"]?.object {
                    for (k, v) in hdrObj {
                        if let s = v.stringified { req.setValue(s, forHTTPHeaderField: k) }
                    }
                }
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
                   let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                    let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                        .flatMap(MediaKind.parseFlexible) ?? .cinema
                    let pattern = (upstream.config["searchItemPattern"]?.string
                        ?? upstream.config["itemPattern"]?.string
                        ?? upstream.config["pattern"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    let hasCSS = !(upstream.config["itemSelector"]?.string ?? upstream.config["cssItem"]?.string ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                    if !hasCSS, let pattern, !pattern.isEmpty {
                        let hrefGroup = upstream.config["hrefGroup"]?.int ?? 1
                        let titleGroup = upstream.config["titleGroup"]?.int ?? 2
                        let coverGroup = upstream.config["coverGroup"]?.int
                        let rule = ScrapeRule(itemPattern: pattern, titleGroup: titleGroup, hrefGroup: hrefGroup, coverGroup: coverGroup)
                        let items = ScraperUpstream.extractDetailed(html: html, rule: rule).enumerated().map { rIdx, row in
                            let resolvedHref = DynamicAPIMapper.resolveAssetURL(row.href, baseURL: nil, fallbackOrigin: url) ?? row.href
                            let resolvedCover = DynamicAPIMapper.resolveAssetURL(row.cover, baseURL: nil, fallbackOrigin: url)
                            return CatalogItem(
                                id: "\(upstream.id)-s-\(rIdx)",
                                title: row.title,
                                subtitle: url.host ?? source.name,
                                kind: kind,
                                symbol: kind.symbol,
                                streamURL: resolvedHref,
                                coverURL: resolvedCover
                            )
                        }
                        return SearchBatch(index: idx, items: items, error: nil)
                    } else {
                        let items = CSSWebScraperEngine.extractItems(html: html, originURL: url, upstreamID: "\(upstream.id)-s", config: upstream.config, defaultKind: kind)
                        return SearchBatch(index: idx, items: items, error: nil)
                    }
                }
                return SearchBatch(index: idx, items: [], error: nil)

            default:
                return SearchBatch(index: idx, items: [], error: nil)
            }
        }

        let maxConcurrent = 8
        let batches: [SearchBatch] = await withTaskGroup(of: SearchBatch.self) { group in
            var nextIdx = 0
            func enqueueNext() {
                guard nextIdx < activeList.count else { return }
                let idx = nextIdx
                let upstream = activeList[idx]
                nextIdx += 1
                group.addTask {
                    await UpstreamRunner.withHardTimeout(
                        seconds: 12.0,
                        fallback: SearchBatch(index: idx, items: [], error: nil)
                    ) {
                        await runSearchUpstream(idx: idx, upstream: upstream)
                    }
                }
            }
            for _ in 0..<min(maxConcurrent, activeList.count) {
                enqueueNext()
            }
            var out: [SearchBatch] = []
            out.reserveCapacity(activeList.count)
            for await b in group {
                out.append(b)
                enqueueNext()
            }
            return out.sorted { $0.index < $1.index }
        }

        var hits: [CatalogItem] = []
        var seen = Set<String>()
        var lastError: String?
        for b in batches {
            if let err = b.error { lastError = err }
            for item in b.items where seen.insert(item.id).inserted {
                hits.append(item)
            }
        }
        return (hits, hits.isEmpty ? lastError : nil)
    }

    /// Runs a live diagnostic test of a `DynamicAPIConfig` for the interactive API Builder UI.
    static func testDynamicAPI(config: DynamicAPIConfig, testQuery: String? = nil) async -> DynamicAPITestResult {
        let isSearch = (testQuery?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            && (config.searchURL?.isEmpty == false)
        let template = isSearch ? (config.searchURL ?? "") : (config.listURL ?? config.searchURL ?? "")
        guard let url = DynamicAPIMapper.expandURLTemplate(template, query: testQuery ?? "music", page: 1) else {
            return DynamicAPITestResult(statusCode: 0, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "URL endpoint không hợp lệ.")
        }

        let req = DynamicAPIMapper.buildRequest(url: url, config: config, query: testQuery ?? "music", page: 1)
        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            guard (200..<300).contains(code) else {
                return DynamicAPITestResult(statusCode: code, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Máy chủ phản hồi mã HTTP \(code).")
            }
            guard let json = JSONValue.decodeFast(from: data) else {
                return DynamicAPITestResult(statusCode: code, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Phản hồi không phải JSON hợp lệ.")
            }
            let topKeys = json.object.map { Array($0.keys).sorted() } ?? []
            let rawItems = DynamicAPIMapper.extractItemArray(from: json, itemsPath: isSearch ? (config.searchItemsPath ?? config.itemsPath) : config.itemsPath)
            let itemKeys = rawItems.first?.object.map { Array($0.keys).sorted() } ?? []
            let mapped = DynamicAPIMapper.mapResponse(json, config: config, isSearch: isSearch, sourceIDPrefix: "preview", originURL: url)
            let err: String? = mapped.isEmpty
                ? (rawItems.isEmpty
                    ? "Tìm thấy JSON nhưng không có mảng mục ở itemsPath='\(config.itemsPath.isEmpty ? "tự động" : config.itemsPath)'. Các khóa gốc: \(topKeys.prefix(8).joined(separator: ", "))"
                    : "Tìm thấy \(rawItems.count) mục nhưng không khớp trường 'title'. Các khóa của mục: \(itemKeys.prefix(10).joined(separator: ", "))")
                : nil
            return DynamicAPITestResult(
                statusCode: code,
                items: mapped,
                detectedTopKeys: topKeys,
                detectedItemKeys: itemKeys,
                errorMessage: err
            )
        } catch {
            return DynamicAPITestResult(statusCode: 0, items: [], detectedTopKeys: [], detectedItemKeys: [], errorMessage: "Lỗi kết nối API: \(error.localizedDescription)")
        }
    }

    /// Resolves rich work metadata (synopsis, cast, director, episodes/chapters) from Manga engines, vBook JS, Xtream Codes, Stremio, Suwayomi, Web CSS Scrapers, or dynamic REST `detailURL`.
    static func fetchWorkDetail(source: SourceManifest, work: CatalogWork, forceRefresh: Bool = false) async -> CatalogWork? {
        let cacheKey = "\(source.id.rawValue)|\(work.detailURL ?? work.id)"
        return await WorkDetailCache.shared.resolveOrJoin(cacheKey, forceRefresh: forceRefresh) {
            await fetchWorkDetailUncached(source: source, work: work, forceRefresh: forceRefresh)
        }
    }

    private static func fetchWorkDetailUncached(source: SourceManifest, work: CatalogWork, forceRefresh: Bool = false) async -> CatalogWork? {
        CloudHTTPAuthRegistry.shared.registerFromManifest(source)

        func nonNull(_ v: JSONValue?) -> JSONValue? {
            guard let v, v != .null else { return nil }
            return v
        }

        // 0) vBook JS Extension detail (`vbook://detail|<zipURL>|<bookURL>`)
        if let detail = work.detailURL, detail.hasPrefix("vbook://detail|") {
            return await VBookUpstreamEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, source: source)
        }
        // 0a) Hentai-Park Plugin detail (`hentaipark://detail|<key>|<workID>|<scriptURL>`)
        if let detail = work.detailURL, detail.hasPrefix("hentaipark://detail|") {
            return await HentaiParkUpstreamEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, source: source)
        }
        // 0a2) Vax Plugin detail (`vax://detail|<category>|<key>|<itemID>|<scriptURL>|<datasend>`)
        if let detail = work.detailURL, detail.hasPrefix("vax://detail|") {
            return await VaxUpstreamEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, source: source)
        }
        // 0b) Xtream Codes Series detail (`xtream://series|...`)
        if let detail = work.detailURL, detail.hasPrefix("xtream://series|") {
            return await XtreamCodesEngine.fetchSeriesDetail(work: work, detailSchemeURL: detail)
        }
        // 1) Native Manga Engines (`mangadex://`, `otruyen://`, `cuutruyen://`, `comick://`, `wpmanga://`)
        if let detail = work.detailURL,
           (detail.hasPrefix("mangadex://") || detail.hasPrefix("otruyen://") || detail.hasPrefix("cuutruyen://") || detail.hasPrefix("comick://") || detail.hasPrefix("wpmanga://")) {
            return await LiveMangaSourceEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, source: source)
        }
        // 2) Stremio Addon detail (`stremio://meta/...` or `stremio://stream|...`)
        if let detail = work.detailURL, detail.hasPrefix("stremio://") {
            return await StremioAddonEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, source: source)
        }
        // 3) Suwayomi Server detail (`suwayomi://manga|...`)
        if let detail = work.detailURL, detail.hasPrefix("suwayomi://") {
            return await SuwayomiEngine.fetchWorkDetail(work: work, detailSchemeURL: detail, forceOnline: forceRefresh)
        }

        // Resolve the owning upstream before routing HTTP detail requests between `.scraper`, `.rest`, and `.graphql`.
        let owningUpstream: UpstreamDescriptor? = {
            if let upTag = work.primaryItem.tags.first(where: { $0.hasPrefix("up:") }) {
                let uid = String(upTag.dropFirst(3))
                if let match = source.upstreams.first(where: { $0.id == uid }) { return match }
            }
            if let prefixMatch = source.upstreams.first(where: {
                work.primaryItem.id.hasPrefix("\($0.id)-") || work.primaryItem.id.hasPrefix("\($0.id):")
            }) {
                return prefixMatch
            }
            if let detail = work.detailURL, let detailHost = URL(string: detail)?.host?.lowercased() {
                return source.upstreams.first { up in
                    for key in ["baseURL", "url", "listURL", "detailURL"] {
                        if let raw = up.config[key]?.string,
                           let h = URL(string: raw)?.host?.lowercased(),
                           h == detailHost || detailHost.hasSuffix(".\(h)") || h.hasSuffix(".\(detailHost)") {
                            return true
                        }
                    }
                    return false
                }
            }
            return nil
        }()

        // 4) CSS Web Scraper HTML detail page (when item belongs to a `.scraper` upstream or matches a scraper host cleanly)
        if let direct = work.detailURL, let parsed = URL(string: direct),
           let scheme = parsed.scheme?.lowercased(), (scheme == "http" || scheme == "https") {
            let scraperUp: UpstreamDescriptor? = {
                if let owner = owningUpstream {
                    return owner.kind == .scraper ? owner : nil
                }
                if let host = parsed.host?.lowercased(),
                   let hostScraper = source.upstreams.first(where: { up in
                       guard up.kind == .scraper else { return false }
                       return ["baseURL", "url", "listURL"].contains { k in
                           up.config[k]?.string.flatMap(URL.init(string:))?.host?.lowercased() == host
                       }
                   }) {
                    return hostScraper
                }
                if !source.upstreams.contains(where: { $0.kind == .rest || $0.kind == .graphql }) {
                    return source.upstreams.first(where: { $0.kind == .scraper })
                }
                return nil
            }()
            if let scraperUp {
                return await CSSWebScraperEngine.fetchWebWorkDetail(
                    work: work,
                    detailURL: parsed,
                    config: scraperUp.config,
                    sourceName: source.name
                )
            }
        }

        func stripUpstreamPrefix(_ raw: String, upstreamID: String?) -> String {
            guard let upstreamID, !upstreamID.isEmpty else { return raw }
            if raw.hasPrefix("\(upstreamID)-") { return String(raw.dropFirst(upstreamID.count + 1)) }
            if raw.hasPrefix("\(upstreamID):") { return String(raw.dropFirst(upstreamID.count + 1)) }
            return raw
        }

        var targetURL: URL?
        var activeConfig: DynamicAPIConfig?
        var templateID = stripUpstreamPrefix(work.primaryItem.id, upstreamID: owningUpstream?.id)
        var templateSlug = stripUpstreamPrefix(work.primaryItem.seriesID ?? work.id, upstreamID: owningUpstream?.id)

        if let direct = work.detailURL, let parsed = URL(string: direct),
           let scheme = parsed.scheme?.lowercased(), scheme == "http" || scheme == "https" {
            targetURL = parsed
            if let owner = owningUpstream, owner.kind == .rest || owner.kind == .graphql {
                activeConfig = DynamicAPIConfig.parse(from: owner.config)
            } else {
                activeConfig = source.upstreams
                    .filter { $0.kind == .rest || $0.kind == .graphql }
                    .map { DynamicAPIConfig.parse(from: $0.config) }
                    .first
            }
        } else {
            var candidates = source.upstreams.filter { $0.kind == .rest || $0.kind == .graphql }
            if let owner = owningUpstream, owner.kind == .rest || owner.kind == .graphql {
                candidates.removeAll { $0.id == owner.id }
                candidates.insert(owner, at: 0)
            }
            for up in candidates {
                let cfg = DynamicAPIConfig.parse(from: up.config)
                if let tpl = cfg.detailURL, !tpl.isEmpty {
                    let cID = stripUpstreamPrefix(work.primaryItem.id, upstreamID: up.id)
                    let cSlug = stripUpstreamPrefix(work.primaryItem.seriesID ?? work.id, upstreamID: up.id)
                    if let expanded = DynamicAPIMapper.expandURLTemplate(tpl, id: cID, slug: cSlug) {
                        targetURL = expanded
                        activeConfig = cfg
                        templateID = cID
                        templateSlug = cSlug
                        break
                    }
                }
            }
        }

        guard let url = targetURL else { return nil }
        let cfg = activeConfig ?? DynamicAPIConfig(
            listURL: nil, searchURL: nil, detailURL: url.absoluteString,
            method: "GET", headers: [:], bodyTemplate: nil,
            itemsPath: "", searchItemsPath: nil, defaultKind: work.kind,
            coverBaseURL: nil, streamBaseURL: nil, mapping: [:]
        )

        let req = DynamicAPIMapper.buildRequest(
            url: url,
            config: cfg,
            page: 1,
            id: templateID,
            slug: templateSlug,
            methodOverride: cfg.detailMethod ?? "GET",
            bodyTemplateOverride: cfg.detailBodyTemplate
        )
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
              let root = JSONValue.decodeFast(from: data) else {
            return nil
        }

        let m = cfg.mapping
        let metaNode = nonNull(root["movie"])
            ?? nonNull(root["data"]?["item"])
            ?? nonNull(root["data"])
            ?? root
        let cdnBase = cfg.coverBaseURL
            ?? JSONPathResolver.extractString(from: root, path: "data.APP_DOMAIN_CDN_IMAGE|APP_DOMAIN_CDN_IMAGE|pathImage")

        var updated = work
        if let syn = DynamicAPIMapper.cleanHTMLText(
            JSONPathResolver.extractString(from: metaNode, path: m["synopsis"] ?? "synopsis|content|overview|summaries.0|summary|description")
        ) {
            updated.synopsis = syn
        }
        if let yr = JSONPathResolver.extractString(from: metaNode, path: m["year"] ?? "year|releaseYear|release_date"), !yr.isEmpty {
            updated.year = yr
        }
        if let st = DynamicAPIMapper.cleanHTMLText(
            JSONPathResolver.extractString(from: metaNode, path: m["status"] ?? "status|episode_current")
        ) {
            updated.status = st
        }
        if let dir = DynamicAPIMapper.cleanHTMLText(
            JSONPathResolver.extractString(from: metaNode, path: m["director"] ?? "director")
        ) {
            updated.director = dir
        }
        if let auth = DynamicAPIMapper.cleanHTMLText(
            JSONPathResolver.extractString(from: metaNode, path: m["author"] ?? "author|authors.0.name|writer")
        ) {
            updated.author = auth
        }
        if let backdrop = DynamicAPIMapper.resolveAssetURL(
            JSONPathResolver.extractString(from: metaNode, path: m["backdropURL"] ?? "backdropURL|backdrop_url|thumb_url|poster_url"),
            baseURL: cdnBase,
            fallbackOrigin: url
        ) {
            updated.backdropURL = backdrop
        }
        let castList = JSONPathResolver.extractStringArray(from: metaNode, path: m["cast"] ?? "cast|actor|actors|stars")
        if !castList.isEmpty { updated.cast = castList }
        let genreList = JSONPathResolver.extractStringArray(from: metaNode, path: m["genres"] ?? "genres|category|bookshelves|subjects")
        if !genreList.isEmpty { updated.genres = genreList }

        // Resolve direct single-item streamURL/body if detail returned it (e.g., movie detail or novel chapter)
        let detailStreamPath = m["streamURL"] ?? "streamURL|stream_url|link_m3u8|m3u8|video_url|formats['text/plain; charset=utf-8']|formats['application/epub+zip']|formats['text/html']|url"
        let directStream = DynamicAPIMapper.resolveAssetURL(
            JSONPathResolver.extractString(from: metaNode, path: detailStreamPath),
            baseURL: cfg.streamBaseURL,
            fallbackOrigin: url
        )
        let directBody = JSONPathResolver.extractString(from: metaNode, path: m["body"] ?? "body|text")

        // Resolve multi-episode / multi-server / multi-chapter lists honoring custom mapping `episodes` / `chapters` + NguonC (`items` + `embed`)
        var resolvedEpisodes: [CatalogItem] = []
        let episodesRootVal: JSONValue? = {
            if let customEpPath = m["episodes"] ?? m["chapters"], !customEpPath.isEmpty {
                return nonNull(JSONPathResolver.extract(from: root, path: customEpPath))
                    ?? nonNull(JSONPathResolver.extract(from: metaNode, path: customEpPath))
            }
            return nonNull(root["episodes"])
                ?? nonNull(root["data"]?["item"]?["episodes"])
                ?? nonNull(metaNode["episodes"])
                ?? nonNull(metaNode["chapters"])
                ?? nonNull(root["chapters"])
        }()

        if let serverBlocks = episodesRootVal?.array {
            // Hoist path strings once above the episode loop
            let epStreamPath = m["episodeStreamURL"] ?? "link_m3u8|streamURL|stream_url|m3u8|video_url|url"
            let epEmbedPath = "link_embed|embed_url|embed"
            let epDetailPath = m["episodeDetailURL"] ?? "chapter_api_data|detailURL|detail_url"
            let epPagesPath = m["pageURLs"] ?? "pageURLs|pages|images"
            let epBodyPath = m["body"] ?? "body|text"
            let epTitlePath = m["episodeTitle"] ?? "name|title|chapter_name|filename"

            var globalIdx = 0
            var usedEditionNames: [String: Int] = [:]
            for (sIdx, block) in serverBlocks.enumerated() {
                let serverLabel = DynamicAPIMapper.cleanHTMLText(block["server_name"]?.string ?? block["serverName"]?.string)
                let (parsedEdition, parsedSeason) = DynamicAPIMapper.classifyServerBlockLabel(serverLabel, serverIndex: sIdx, totalServers: serverBlocks.count)
                let editionLabel: String? = {
                    guard let base = parsedEdition else { return nil }
                    let count = (usedEditionNames[base] ?? 0) + 1
                    usedEditionNames[base] = count
                    return count > 1 ? "\(base) #\(count)" : base
                }()
                let serverRows = block["server_data"]?.array
                    ?? block["episodes"]?.array
                    ?? block["chapters"]?.array
                    ?? block["items"]?.array
                    ?? [block]
                var serverPlayable: [CatalogItem] = []
                for (idx, row) in serverRows.enumerated() {
                    let directM3U8 = JSONPathResolver.extractString(from: row, path: epStreamPath)
                    let embedLink = JSONPathResolver.extractString(from: row, path: epEmbedPath)
                    let chapterDetail = JSONPathResolver.extractString(from: row, path: epDetailPath)
                    let pages = JSONPathResolver.extractStringArray(from: row, path: epPagesPath)
                        .compactMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: cdnBase, fallbackOrigin: url) }
                    let rowBody = JSONPathResolver.extractString(from: row, path: epBodyPath)

                    let resolvedStream = DynamicAPIMapper.resolveAssetURL(directM3U8, baseURL: cfg.streamBaseURL, fallbackOrigin: url)
                    let resolvedEmbed = DynamicAPIMapper.resolveAssetURL(embedLink, baseURL: nil, fallbackOrigin: url)
                    let resolvedChapDetail = DynamicAPIMapper.resolveAssetURL(chapterDetail, baseURL: nil, fallbackOrigin: url)

                    guard resolvedStream != nil || !pages.isEmpty || resolvedChapDetail != nil || rowBody != nil || resolvedEmbed != nil else { continue }

                    let epTitle = DynamicAPIMapper.cleanHTMLText(
                        JSONPathResolver.extractString(from: row, path: epTitlePath)
                    ) ?? "Tập \(idx + 1)"
                    let parsedEp = LocalFolderScanner.parseFilename(epTitle).episode
                    let epNum = JSONPathResolver.extractInt(from: row, path: "episode|number") ?? parsedEp ?? (idx + 1)

                    let displayTag = editionLabel ?? serverLabel
                    let subtitleLabel: String = {
                        if let displayTag, !displayTag.isEmpty {
                            return "\(epTitle) · \(displayTag)"
                        }
                        return epTitle
                    }()

                    serverPlayable.append(CatalogItem(
                        id: "\(work.id)-s\(sIdx)-ep-\(epNum)-\(idx)-\(globalIdx)",
                        title: serverBlocks.count > 1 && displayTag != nil
                            ? "\(updated.title) · \(epTitle) (\(displayTag!))"
                            : "\(updated.title) · \(epTitle)",
                        subtitle: subtitleLabel,
                        kind: work.kind,
                        symbol: work.kind.symbol,
                        streamURL: resolvedStream ?? (work.kind == .novel ? resolvedChapDetail : nil),
                        coverURL: updated.coverURL,
                        backdropURL: updated.backdropURL,
                        synopsis: updated.synopsis,
                        year: updated.year,
                        status: updated.status,
                        director: updated.director,
                        author: updated.author,
                        cast: updated.cast,
                        genres: updated.genres,
                        rating: updated.rating,
                        badge: displayTag.map { String($0.prefix(18)) } ?? (resolvedStream != nil ? "HLS" : nil),
                        tags: updated.tags,
                        chapters: rowBody.map { [TextChapter(id: "\(work.id)-s\(sIdx)-ep-\(epNum)-c1", title: epTitle, body: $0)] } ?? [],
                        pageURLs: pages,
                        seriesID: work.id,
                        seriesTitle: updated.title,
                        edition: editionLabel,
                        season: parsedSeason,
                        episode: epNum,
                        episodeTotal: serverRows.count,
                        detailURL: resolvedChapDetail ?? (resolvedStream == nil ? resolvedEmbed : nil)
                    ))
                    globalIdx += 1
                }
                resolvedEpisodes.append(contentsOf: serverPlayable)
                if resolvedEpisodes.count >= 2500 { break }
            }
        }

        if !resolvedEpisodes.isEmpty {
            updated.episodes = resolvedEpisodes
            return updated
        } else if directStream != nil || directBody != nil {
            var primary = updated.primaryItem
            if let directStream, primary.streamURL == nil { primary.streamURL = directStream }
            if let directBody, primary.chapters.isEmpty {
                primary.chapters = [TextChapter(id: "\(primary.id)-c1", title: primary.title, body: directBody)]
            }
            primary.synopsis = updated.synopsis ?? primary.synopsis
            primary.genres = updated.genres.isEmpty ? primary.genres : updated.genres
            updated.episodes = [primary]
            return updated
        }
        return nil
    }

    // MARK: - Tachimanga / Komikku / vBook Per-Source Paginated Browse, Genres & In-App WebView URLs

    /// Returns true if the source (or selected site upstream) has a network upstream that supports Popular/Latest/Genre pagination.
    static func supportsBrowseTabs(for source: SourceManifest, includeNSFW: Bool = false, upstreamID: String? = nil) -> Bool {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        return supportsBrowseTabs(for: source, includeNSFW: includeNSFW, upstreamIDs: ids)
    }

    /// Multi-site overload returning true if any selected site upstream supports paginated browsing.
    static func supportsBrowseTabs(for source: SourceManifest, includeNSFW: Bool = false, upstreamIDs: Set<String>) -> Bool {
        source.activeUpstreams(includeNSFW: includeNSFW).contains { up in
            if !upstreamIDs.isEmpty && !upstreamIDs.contains(up.id) { return false }
            switch up.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga, .stremioAddon, .rest, .graphql, .suwayomi, .opds, .hentaiPark, .vaxJS:
                return true
            case .vbookJS:
                return up.config["nuvioScript"]?.bool != true
            case .scraper:
                let urlStr = up.config["url"]?.string ?? up.config["listURL"]?.string ?? ""
                return urlStr.contains("{page}")
                    || up.config["latestURL"]?.string != nil
                    || up.config["genreURL"]?.string != nil
                    || up.config["genresURL"]?.string != nil
            default:
                return false
            }
        }
    }

    /// Races an async operation against a hard wall-clock deadline and cancels the slower task cleanly so one hung upstream never stalls the source.
    static func withHardTimeout<T: Sendable>(
        seconds: Double,
        fallback: T,
        operation: @escaping @Sendable () async -> T
    ) async -> T {
        let clampedNs = UInt64(max(0.25, seconds) * 1_000_000_000)
        return await withTaskGroup(of: T.self) { group in
            group.addTask {
                await operation()
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: clampedNs)
                return fallback
            }
            let first = await group.next() ?? fallback
            group.cancelAll()
            return first
        }
    }

    /// Fetches a single paginated slice for Popular / Latest (or an optional Genre) across ALL active browseable upstreams (or a single selected site upstream) concurrently.
    /// Emits fast upstream results immediately via `onPartialBatch` so slow mirrors never block fast APIs!
    static func fetchCatalogPage(
        source: SourceManifest,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre? = nil,
        includeNSFW: Bool = false,
        upstreamID: String? = nil,
        onPartialBatch: (@Sendable ([CatalogItem], Bool) async -> Void)? = nil
    ) async -> CatalogPageResult {
        let genres = genre.map { [$0] } ?? []
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        return await fetchCatalogPage(
            source: source,
            sort: sort,
            page: page,
            genres: genres,
            genreMatchAll: true,
            includeNSFW: includeNSFW,
            upstreamIDs: ids,
            onPartialBatch: onPartialBatch
        )
    }

    private static func upstreamSupportsNativeMultiGenre(_ up: UpstreamDescriptor) -> Bool {
        if up.kind == .mangadex { return true }
        if up.kind == .wpManga {
            var bases: [String] = []
            if let primary = up.config["baseURL"]?.string { bases.append(primary) }
            bases.append(contentsOf: up.config["mirrors"]?.array?.compactMap(\.string) ?? [])
            return bases.contains(where: { LiveMangaSourceEngine.isComickHost($0) })
        }
        return false
    }

    /// Returns `true` when this upstream scans a single list endpoint locally (no dedicated `genreURL`),
    /// so we can evaluate multi-genre AND/OR in ONE pass instead of fetching the same `listURL` N times!
    private static func upstreamUsesLocalGenreScan(_ up: UpstreamDescriptor) -> Bool {
        switch up.kind {
        case .opds:
            return true
        case .scraper:
            let gTpl = up.config["genreURL"]?.string ?? ""
            let lTpl = up.config["latestURL"]?.string ?? up.config["url"]?.string ?? up.config["listURL"]?.string ?? ""
            return gTpl.isEmpty && !lTpl.contains("{genre}") && !lTpl.contains("{genreSlug}")
        case .rest, .graphql:
            let cfg = DynamicAPIConfig.parse(from: up.config)
            let hasGenreTpl = !(cfg.genreURL ?? "").isEmpty
            let baseList = cfg.popularURL ?? cfg.latestURL ?? cfg.listURL ?? ""
            return !hasGenreTpl && !baseList.contains("{genre}") && !baseList.contains("{genreSlug}")
        default:
            return false
        }
    }

    private static func canonicalWorkMatchKey(for item: CatalogItem) -> String {
        if let d = item.detailURL, !d.isEmpty {
            return d.lowercased()
        }
        if let s = item.seriesID, !s.isEmpty {
            return s.lowercased()
        }
        return GenreSlugHelper.fold(item.title)
    }

    static func itemMatchesGenreFilter(_ item: CatalogItem, genres: [SourceGenre], matchAll: Bool) -> Bool {
        guard !genres.isEmpty else { return true }
        let candidates = item.genres + item.tags
        if matchAll {
            return genres.allSatisfy { g in
                candidates.contains { GenreSlugHelper.matches($0, query: g.name) || GenreSlugHelper.matches($0, query: g.slug) }
            }
        } else {
            return genres.contains { g in
                candidates.contains { GenreSlugHelper.matches($0, query: g.name) || GenreSlugHelper.matches($0, query: g.slug) }
            }
        }
    }

    /// Multi-site and multi-genre overload of `fetchCatalogPage` with bounded concurrency (`maxConcurrent = 6`), native multi-genre pass-through, strict AND intersection, auto-advance on sparse filtered pages, and mixed-upstream catalog merging.
    static func fetchCatalogPage(
        source: SourceManifest,
        sort: SourceBrowseSort,
        page: Int,
        genres: [SourceGenre],
        genreMatchAll: Bool = true,
        includeNSFW: Bool = false,
        upstreamIDs: Set<String>,
        onPartialBatch: (@Sendable ([CatalogItem], Bool) async -> Void)? = nil
    ) async -> CatalogPageResult {
        let safePage = max(1, page)
        CloudHTTPAuthRegistry.shared.registerFromManifest(source)

        var uniqueGenres: [SourceGenre] = []
        var seenGenreSlugs = Set<String>()
        for g in genres {
            let key = GenreSlugHelper.canonicalKey(g.name)
            if !key.isEmpty, seenGenreSlugs.insert(key).inserted {
                uniqueGenres.append(g)
            }
        }

        let allSelectedUpstreams = source.activeUpstreams(includeNSFW: includeNSFW).filter { up in
            upstreamIDs.isEmpty || upstreamIDs.contains(up.id)
        }
        let browseable = allSelectedUpstreams.filter { up in
            switch up.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga, .vbookJS, .hentaiPark, .vaxJS, .stremioAddon, .rest, .graphql, .suwayomi, .opds, .scraper:
                return true
            default:
                return false
            }
        }
        let browseableIDSet = Set(browseable.map(\.id))
        let nonBrowseableIDs = Set(allSelectedUpstreams.map(\.id)).subtracting(browseableIDSet)

        if !browseable.isEmpty {
            struct BrowseJob: Sendable {
                let index: Int
                let upstream: UpstreamDescriptor
                let multiGenres: [SourceGenre]
            }

            let isSingleWPManga = browseable.count == 1 && uniqueGenres.count <= 1 && browseable.first?.kind == .wpManga
            let perJobDeadline: Double = (browseable.count > 1 || uniqueGenres.count > 1) ? 10.0 : (isSingleWPManga ? 18.0 : 15.0)

            @Sendable
            func runUpstreamWithGenre(
                upstream: UpstreamDescriptor,
                genresSubset: [SourceGenre],
                matchAll: Bool,
                pageNum: Int
            ) async -> CatalogPageResult {
                if matchAll && genresSubset.count > 1 && !upstreamSupportsNativeMultiGenre(upstream) && !upstreamUsesLocalGenreScan(upstream) {
                    // Single-genre-only remote upstream with strict AND intersection across ALL pooled genre results!
                    let andGenres = Array(genresSubset.prefix(12))
                    let perGenreResults: [(Int, CatalogPageResult)] = await withTaskGroup(of: (Int, CatalogPageResult).self) { group in
                        for (gIdx, qg) in andGenres.enumerated() {
                            group.addTask {
                                let r = await withHardTimeout(
                                    seconds: perJobDeadline,
                                    fallback: CatalogPageResult(items: [], hasNextPage: false, nextPage: pageNum, error: nil)
                                ) {
                                    await fetchSingleUpstreamPage(
                                        sourceName: source.name,
                                        upstream: upstream,
                                        sort: sort,
                                        page: pageNum,
                                        genres: [qg],
                                        genreMatchAll: false,
                                        includeNSFW: includeNSFW
                                    )
                                }
                                return (gIdx, r)
                            }
                        }
                        var buf: [(Int, CatalogPageResult)] = []
                        for await pair in group { buf.append(pair) }
                        return buf.sorted { $0.0 < $1.0 }
                    }

                    let allSets: [Set<String>] = perGenreResults.map { pair in
                        Set(pair.1.items.map(canonicalWorkMatchKey(for:)))
                    }
                    // Pool unique candidates across ALL per-genre responses (not just genre[0]!)
                    var pooled: [CatalogItem] = []
                    var pooledKeys = Set<String>()
                    for (_, res) in perGenreResults {
                        for item in res.items {
                            let k = canonicalWorkMatchKey(for: item)
                            if pooledKeys.insert(k).inserted {
                                pooled.append(item)
                            }
                        }
                    }
                    guard !pooled.isEmpty else {
                        return CatalogPageResult(
                            items: [],
                            hasNextPage: perGenreResults.contains(where: { $0.1.hasNextPage }),
                            nextPage: pageNum + 1,
                            error: perGenreResults.compactMap(\.1.error).first
                        )
                    }

                    // Guard against broken remote sites ignoring genre param and returning identical lists for every genre
                    let allListsIdentical = allSets.count >= 2 && allSets.dropFirst().allSatisfy { $0 == allSets[0] }
                    let intersected = pooled.filter { item in
                        if !item.genres.isEmpty {
                            // Authoritative metadata check: item MUST carry EVERY selected genre!
                            return itemMatchesGenreFilter(item, genres: andGenres, matchAll: true)
                        }
                        if allListsIdentical {
                            return itemMatchesGenreFilter(item, genres: andGenres, matchAll: true)
                        }
                        let k = canonicalWorkMatchKey(for: item)
                        return allSets.allSatisfy { $0.contains(k) }
                    }
                    let anyNext = perGenreResults.contains { $0.1.hasNextPage }
                    return CatalogPageResult(
                        items: intersected,
                        hasNextPage: anyNext,
                        nextPage: pageNum + 1,
                        error: nil
                    )
                }

                return await withHardTimeout(
                    seconds: perJobDeadline,
                    fallback: CatalogPageResult(
                        items: [],
                        hasNextPage: false,
                        nextPage: pageNum,
                        error: "Hết thời gian phản hồi (\(Int(perJobDeadline))s)."
                    )
                ) {
                    await fetchSingleUpstreamPage(
                        sourceName: source.name,
                        upstream: upstream,
                        sort: sort,
                        page: pageNum,
                        genres: genresSubset,
                        genreMatchAll: matchAll,
                        includeNSFW: includeNSFW
                    )
                }
            }

            var jobs: [BrowseJob] = []
            if !genreMatchAll && uniqueGenres.count > 1 {
                let orGenres = Array(uniqueGenres.prefix(8))
                for upstream in browseable {
                    if upstreamSupportsNativeMultiGenre(upstream) || upstreamUsesLocalGenreScan(upstream) {
                        jobs.append(BrowseJob(index: jobs.count, upstream: upstream, multiGenres: orGenres))
                    } else {
                        for qg in orGenres {
                            jobs.append(BrowseJob(index: jobs.count, upstream: upstream, multiGenres: [qg]))
                        }
                    }
                }
            } else {
                jobs = browseable.enumerated().map { idx, upstream in
                    BrowseJob(index: idx, upstream: upstream, multiGenres: uniqueGenres)
                }
            }

            let maxConcurrent = 6
            let pages: [(Int, CatalogPageResult)] = await withTaskGroup(of: (Int, CatalogPageResult).self) { group in
                var nextJobIdx = 0
                func enqueueNext() {
                    guard nextJobIdx < jobs.count else { return }
                    let job = jobs[nextJobIdx]
                    nextJobIdx += 1
                    group.addTask {
                        let res = await runUpstreamWithGenre(
                            upstream: job.upstream,
                            genresSubset: job.multiGenres,
                            matchAll: genreMatchAll,
                            pageNum: safePage
                        )
                        return (job.index, res)
                    }
                }

                for _ in 0..<min(maxConcurrent, jobs.count) {
                    enqueueNext()
                }

                var out: [(Int, CatalogPageResult)] = []
                out.reserveCapacity(jobs.count)
                var streamedItems: [CatalogItem] = []
                var streamedSeen = Set<String>()
                var streamedNext = false
                var partialEmitCount = 0
                var partialSinceEmit = 0
                var lastPartialEmit = Date.distantPast

                for await pair in group {
                    out.append(pair)
                    if jobs.count > 1, !pair.1.items.isEmpty, let onPartialBatch {
                        if pair.1.hasNextPage { streamedNext = true }
                        for item in pair.1.items where streamedSeen.insert(item.id).inserted {
                            streamedItems.append(item)
                        }
                        partialSinceEmit += 1
                        let elapsed = Date().timeIntervalSince(lastPartialEmit)
                        if out.count < jobs.count && (partialEmitCount < 2 || elapsed >= 0.50 || partialSinceEmit >= 4) {
                            partialEmitCount += 1
                            partialSinceEmit = 0
                            lastPartialEmit = Date()
                            await onPartialBatch(streamedItems, streamedNext)
                        }
                    }
                    enqueueNext()
                }
                return out.sorted { $0.0 < $1.0 }
            }

            var merged: [CatalogItem] = []
            var seen = Set<String>()
            var anyNext = false
            var firstError: String?
            if pages.count == 1 {
                for item in pages[0].1.items where seen.insert(item.id).inserted {
                    merged.append(item)
                }
                anyNext = pages[0].1.hasNextPage
                firstError = pages[0].1.error
            } else {
                let maxCount = pages.map { $0.1.items.count }.max() ?? 0
                for (_, p) in pages {
                    if p.hasNextPage { anyNext = true }
                    if firstError == nil, let err = p.error, !err.isEmpty { firstError = err }
                }
                for rowIdx in 0..<maxCount {
                    for (_, p) in pages where rowIdx < p.items.count {
                        let item = p.items[rowIdx]
                        if seen.insert(item.id).inserted {
                            merged.append(item)
                        }
                    }
                }
            }

            // Auto-advance up to 3 extra pages when sparse (< 12 items) under multi-genre AND intersection
            var consumedMaxPage = safePage
            if genreMatchAll && uniqueGenres.count > 1 && merged.count < 12 && anyNext && browseable.count <= 4 {
                for extraPage in (safePage + 1)...(safePage + 3) {
                    if merged.count >= 12 || !anyNext { break }
                    var stepAnyNext = false
                    for upstream in browseable {
                        let extra = await runUpstreamWithGenre(
                            upstream: upstream,
                            genresSubset: uniqueGenres,
                            matchAll: true,
                            pageNum: extraPage
                        )
                        for item in extra.items where seen.insert(item.id).inserted {
                            merged.append(item)
                        }
                        if extra.hasNextPage { stepAnyNext = true }
                    }
                    consumedMaxPage = extraPage
                    anyNext = stepAnyNext
                }
            }

            // Merge matching items from selected non-browseable upstreams (Drive/IPTV/Local) on page 1 in mixed sources
            if safePage == 1 && !nonBrowseableIDs.isEmpty {
                let nonBrowseItems = source.catalog.filter { item in
                    let inScope = nonBrowseableIDs.contains { uid in
                        item.tags.contains("up:\(uid)") || item.id.hasPrefix("\(uid)-") || item.id.hasPrefix("\(uid):")
                    }
                    guard inScope else { return false }
                    return uniqueGenres.isEmpty ? true : itemMatchesGenreFilter(item, genres: uniqueGenres, matchAll: genreMatchAll)
                }
                for item in nonBrowseItems where seen.insert(item.id).inserted {
                    merged.append(item)
                }
            }

            return CatalogPageResult(
                items: merged,
                hasNextPage: anyNext,
                nextPage: consumedMaxPage + 1,
                error: merged.isEmpty ? firstError : nil
            )
        }

        // Local/static catalog fallback (filter by multi-site & multi-genre if provided)
        let scopedBase = source.catalog.filter { item in
            guard !upstreamIDs.isEmpty else { return true }
            return upstreamIDs.contains { uid in
                item.tags.contains("up:\(uid)") || item.id.hasPrefix("\(uid)-") || item.id.hasPrefix("\(uid):")
            }
        }
        if !uniqueGenres.isEmpty {
            let matching = scopedBase.filter { itemMatchesGenreFilter($0, genres: uniqueGenres, matchAll: genreMatchAll) }
            return CatalogPageResult(items: matching, hasNextPage: false, nextPage: safePage, error: nil)
        }
        return CatalogPageResult(items: safePage == 1 ? scopedBase : [], hasNextPage: false, nextPage: safePage, error: nil)
    }

    private static func fetchSingleUpstreamPage(
        sourceName: String,
        upstream: UpstreamDescriptor,
        sort: SourceBrowseSort,
        page: Int,
        genres: [SourceGenre],
        genreMatchAll: Bool,
        includeNSFW: Bool = false
    ) async -> CatalogPageResult {
        let genre = genres.first
        switch upstream.kind {
        case .mangadex, .otruyen, .cuutruyen, .wpManga:
            return await LiveMangaSourceEngine.fetchCatalogPage(
                kind: upstream.kind,
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre,
                genres: genres,
                genreMatchAll: genreMatchAll,
                includeNSFW: includeNSFW
            )

        case .vbookJS:
            return await VBookUpstreamEngine.fetchCatalogPage(
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre
            )

        case .hentaiPark:
            return await HentaiParkUpstreamEngine.fetchCatalogPage(
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre
            )

        case .vaxJS:
            return await VaxUpstreamEngine.fetchCatalogPage(
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre
            )

        case .stremioAddon:
            return await StremioAddonEngine.fetchCatalogPage(
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre
            )

        case .suwayomi:
            return await SuwayomiEngine.fetchCatalogPage(
                upstreamID: upstream.id,
                config: upstream.config,
                sort: sort,
                page: page,
                genre: genre
            )

        case .opds:
            if page > 1 {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            let res = await OPDSEngine.fetchCatalog(upstreamID: upstream.id, config: upstream.config)
            let filtered = genres.isEmpty
                ? res.items
                : res.items.filter { itemMatchesGenreFilter($0, genres: genres, matchAll: genreMatchAll) }
            return CatalogPageResult(items: filtered, hasNextPage: false, nextPage: page + 1, error: res.error)

        case .scraper:
            let genreTpl = upstream.config["genreURL"]?.string
            let listTpl = (sort == .latest ? upstream.config["latestURL"]?.string : nil)
                ?? upstream.config["url"]?.string
                ?? upstream.config["listURL"]?.string
            let chosenTpl: String?
            let needsLocalGenreFilter: Bool
            if let genre, !genre.name.isEmpty {
                if let gTpl = genreTpl, !gTpl.isEmpty {
                    chosenTpl = gTpl
                    needsLocalGenreFilter = genres.count > 1
                } else if let lTpl = listTpl, (lTpl.contains("{genre}") || lTpl.contains("{genreSlug}")) {
                    chosenTpl = lTpl
                    needsLocalGenreFilter = genres.count > 1
                } else {
                    chosenTpl = listTpl
                    needsLocalGenreFilter = true
                }
            } else {
                chosenTpl = listTpl
                needsLocalGenreFilter = false
            }

            guard let tplStr = chosenTpl, !tplStr.isEmpty else {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                .flatMap(MediaKind.parseFlexible) ?? .cinema

            func fetchScraperPage(_ targetPage: Int) async -> (items: [CatalogItem], hasNext: Bool, err: String?) {
                guard let url = DynamicAPIMapper.expandURLTemplate(tplStr, page: targetPage, genre: genre?.name, genreSlug: genre?.slug) else {
                    return ([], false, nil)
                }
                let supportsPaging = tplStr.contains("{page}")
                if targetPage > 1 && !supportsPaging { return ([], false, nil) }
                var req = URLRequest(url: url)
                req.timeoutInterval = 12
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                if let hdrObj = upstream.config["headers"]?.object {
                    for (k, v) in hdrObj { if let s = v.stringified { req.setValue(s, forHTTPHeaderField: k) } }
                }
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
                      let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                    return ([], false, "Không tải được trang \(targetPage) từ \(sourceName).")
                }
                if !needsLocalGenreFilter, genre != nil, let finalURL = (resp as? HTTPURLResponse)?.url {
                    let fp = finalURL.path
                    if (fp.isEmpty || fp == "/") && url.path.count > 2 {
                        return ([], false, nil)
                    }
                }
                let raw = CSSWebScraperEngine.extractItems(html: html, originURL: resp.url ?? url, upstreamID: upstream.id, config: upstream.config, defaultKind: kind)
                let out = needsLocalGenreFilter && !genres.isEmpty
                    ? raw.filter { itemMatchesGenreFilter($0, genres: genres, matchAll: genreMatchAll) }
                    : raw
                return (out, supportsPaging && raw.count >= 6, nil)
            }

            var accumulated: [CatalogItem] = []
            var seen = Set<String>()
            var curPage = page
            var hasNext = false
            var lastErr: String?
            let maxScan = needsLocalGenreFilter ? 3 : 1
            for _ in 0..<maxScan {
                let res = await fetchScraperPage(curPage)
                if lastErr == nil { lastErr = res.err }
                for item in res.items where seen.insert(item.id).inserted {
                    accumulated.append(item)
                }
                hasNext = res.hasNext
                if !needsLocalGenreFilter || accumulated.count >= 16 || !hasNext { break }
                curPage += 1
            }
            return CatalogPageResult(items: accumulated, hasNextPage: hasNext, nextPage: curPage + 1, error: accumulated.isEmpty ? lastErr : nil)

        case .rest, .graphql:
            let cfg = DynamicAPIConfig.parse(from: upstream.config)
            let baseListTemplate: String? = {
                switch sort {
                case .popular: return cfg.popularURL ?? cfg.listURL
                case .latest: return cfg.latestURL ?? cfg.listURL
                }
            }()
            let hasExplicitGenreURL: Bool = {
                if let gTpl = cfg.genreURL, !gTpl.isEmpty { return true }
                if let lTpl = baseListTemplate, (lTpl.contains("{genre}") || lTpl.contains("{genreSlug}")) { return true }
                return false
            }()

            if !genres.isEmpty, !hasExplicitGenreURL {
                // Do not inject Vietnamese/display genre names into title `searchURL`: paginate listURL & filter by ALL selected genres.
                guard let tpl = baseListTemplate, !tpl.isEmpty else {
                    return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
                }
                let supportsPaging = tpl.contains("{page}") || tpl.contains("{offset}")
                var matched: [CatalogItem] = []
                var seen = Set<String>()
                var curPage = page
                var hasNext = false
                for _ in 0..<4 {
                    if curPage > 1 && !supportsPaging { hasNext = false; break }
                    guard let url = DynamicAPIMapper.expandURLTemplate(tpl, page: curPage, sort: sort.rawValue) else { break }
                    let req = DynamicAPIMapper.buildRequest(url: url, config: cfg, page: curPage, sort: sort.rawValue)
                    guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                          (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
                          let json = JSONValue.decodeFast(from: data) else { break }
                    let rawItems = DynamicAPIMapper.mapResponse(json, config: cfg, isSearch: false, sourceIDPrefix: upstream.id, originURL: url)
                    for item in rawItems where itemMatchesGenreFilter(item, genres: genres, matchAll: genreMatchAll) {
                        if seen.insert(item.id).inserted { matched.append(item) }
                    }
                    hasNext = supportsPaging && rawItems.count >= 8
                    if matched.count >= 24 || !hasNext { break }
                    curPage += 1
                }
                return CatalogPageResult(items: matched, hasNextPage: hasNext, nextPage: curPage + 1, error: nil)
            }

            let tpl: String? = (genre != nil && cfg.genreURL?.isEmpty == false) ? cfg.genreURL : baseListTemplate
            guard let tpl, !tpl.isEmpty,
                  let url = DynamicAPIMapper.expandURLTemplate(
                    tpl,
                    query: genre?.name,
                    page: page,
                    genre: genre?.name,
                    genreSlug: genre?.slug,
                    sort: sort.rawValue
                  ) else {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            let supportsPaging = tpl.contains("{page}") || tpl.contains("{offset}")
            if page > 1 && !supportsPaging {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            let req = DynamicAPIMapper.buildRequest(
                url: url,
                config: cfg,
                query: genre?.name,
                page: page,
                genre: genre?.name,
                genreSlug: genre?.slug,
                sort: sort.rawValue
            )
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 200),
                  let json = JSONValue.decodeFast(from: data) else {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không thể tải trang \(page) từ nguồn \(sourceName).")
            }
            let items = DynamicAPIMapper.mapResponse(
                json,
                config: cfg,
                isSearch: false,
                sourceIDPrefix: upstream.id,
                originURL: url
            )
            return CatalogPageResult(
                items: items,
                hasNextPage: supportsPaging && items.count >= 8,
                nextPage: page + 1,
                error: nil
            )

        default:
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
        }
    }

    /// Fetches available genres for a source concurrently with 12h cache (combining live upstream genre lists with locally cached catalog genres).
    static func fetchGenres(for source: SourceManifest, includeNSFW: Bool = false, upstreamID: String? = nil, forceRefresh: Bool = false) async -> [SourceGenre] {
        let ids: Set<String> = upstreamID.flatMap { $0.isEmpty ? nil : Set([$0]) } ?? []
        return await fetchGenres(for: source, includeNSFW: includeNSFW, upstreamIDs: ids, forceRefresh: forceRefresh)
    }

    /// Multi-site overload of `fetchGenres` supporting zero, one, or multiple selected websites/APIs with bounded concurrency.
    static func fetchGenres(for source: SourceManifest, includeNSFW: Bool = false, upstreamIDs: Set<String>, forceRefresh: Bool = false) async -> [SourceGenre] {
        let upKey = upstreamIDs.sorted().joined(separator: ",")
        let srcKey = "\(source.id.rawValue)|up=\(upKey)|nsfw=\(includeNSFW ? 1 : 0)"
        if !forceRefresh, let cached = await SourceGenreCache.shared.get(srcKey) {
            return cached
        }

        let matchingUpstreams = source.activeUpstreams(includeNSFW: includeNSFW).filter { up in
            upstreamIDs.isEmpty || upstreamIDs.contains(up.id)
        }
        let liveTargets: [UpstreamDescriptor] = (upstreamIDs.isEmpty && matchingUpstreams.count > 16)
            ? Array(matchingUpstreams.prefix(16))
            : matchingUpstreams

        let maxConcurrent = 6
        let liveBatches: [[SourceGenre]] = await withTaskGroup(of: [SourceGenre].self) { group in
            var nextIdx = 0
            func enqueueNext() {
                guard nextIdx < liveTargets.count else { return }
                let upstream = liveTargets[nextIdx]
                nextIdx += 1
                group.addTask {
                    await UpstreamRunner.withHardTimeout(seconds: 8.0, fallback: []) {
                        switch upstream.kind {
                        case .mangadex, .otruyen, .cuutruyen, .wpManga:
                            return await LiveMangaSourceEngine.fetchGenres(kind: upstream.kind, config: upstream.config)
                        case .vbookJS:
                            return await VBookUpstreamEngine.fetchGenres(config: upstream.config)
                        case .hentaiPark:
                            return []
                        case .vaxJS:
                            return await VaxUpstreamEngine.fetchGenres(config: upstream.config)
                        case .stremioAddon:
                            return StremioAddonEngine.genres(from: upstream.config)
                        case .suwayomi:
                            return await SuwayomiEngine.fetchGenres(config: upstream.config)
                        case .scraper:
                            if let genresRaw = upstream.config["genresURL"]?.string ?? upstream.config["url"]?.string ?? upstream.config["listURL"]?.string,
                               let gURL = URL(string: genresRaw) {
                                var req = URLRequest(url: gURL)
                                req.timeoutInterval = 8
                                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                                if let hdrObj = upstream.config["headers"]?.object {
                                    for (k, v) in hdrObj { if let s = v.stringified { req.setValue(s, forHTTPHeaderField: k) } }
                                }
                                CloudHTTPAuthRegistry.shared.apply(to: &req)
                                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                   let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                                    let doc = HTMLParser.parse(html, baseURL: resp.url ?? gURL)
                                    let kind = (upstream.config["kind"]?.string ?? upstream.config["defaultKind"]?.string)
                                        .flatMap(MediaKind.parseFlexible) ?? .cinema
                                    let anchors = doc.select("a[href*='/the-loai/'], a[href*='/genre'], a[href*='/genres/'], .genre a, .genres a")
                                    var parsed: [SourceGenre] = []
                                    var seen = Set<String>()
                                    for a in anchors {
                                        let raw = a.text().trimmingCharacters(in: .whitespacesAndNewlines)
                                        guard raw.count >= 2 && raw.count <= 36, !MovieGenreNormalizer.isNoiseTag(raw) else { continue }
                                        let display = (kind == .cinema || kind == .shortFilm)
                                            ? (MovieGenreNormalizer.normalize(raw, kind: kind) ?? raw)
                                            : raw
                                        let hrefSlug = URL(string: a.attr("href"), relativeTo: gURL)?.lastPathComponent
                                            .replacingOccurrences(of: ".html", with: "")
                                        let slug = (hrefSlug?.isEmpty == false && hrefSlug != "the-loai" && hrefSlug != "genre")
                                            ? hrefSlug!
                                            : GenreSlugHelper.slugify(display)
                                        let k = GenreSlugHelper.canonicalKey(display)
                                        if !k.isEmpty && seen.insert(k).inserted {
                                            parsed.append(SourceGenre(id: slug, name: display, slug: slug))
                                        }
                                    }
                                    if !parsed.isEmpty { return parsed }
                                }
                            }
                            return []
                        case .rest, .graphql:
                            let cfg = DynamicAPIConfig.parse(from: upstream.config)
                            guard let genresTpl = cfg.genresURL, !genresTpl.isEmpty,
                                  let url = DynamicAPIMapper.expandURLTemplate(genresTpl) else { return [] }
                            let req = DynamicAPIMapper.buildRequest(url: url, config: cfg)
                            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                                  let json = JSONValue.decodeFast(from: data) else { return [] }
                            let arr = json["data"]?["items"]?.array ?? json["data"]?.array ?? json["genres"]?.array ?? json.array ?? []
                            return arr.compactMap { row -> SourceGenre? in
                                let rawName = row["name"]?.string ?? row["title"]?.string ?? row.string ?? ""
                                guard !rawName.isEmpty, !MovieGenreNormalizer.isNoiseTag(rawName) else { return nil }
                                let display = (cfg.defaultKind == .cinema || cfg.defaultKind == .shortFilm)
                                    ? (MovieGenreNormalizer.normalize(rawName, kind: cfg.defaultKind) ?? rawName)
                                    : rawName
                                let slug = row["slug"]?.string ?? row["id"]?.stringified ?? GenreSlugHelper.slugify(display)
                                return SourceGenre(id: slug, name: display, slug: slug)
                            }
                        default:
                            return []
                        }
                    }
                }
            }
            let initialCount = min(maxConcurrent, liveTargets.count)
            for _ in 0..<initialCount {
                enqueueNext()
            }
            var out: [[SourceGenre]] = []
            for await batch in group {
                out.append(batch)
                enqueueNext()
            }
            return out
        }

        var collected: [SourceGenre] = []
        var seenKeys = Set<String>()
        func add(_ genre: SourceGenre) {
            guard !MovieGenreNormalizer.isNoiseTag(genre.name) else { return }
            let key = GenreSlugHelper.canonicalKey(genre.name)
            guard !key.isEmpty, seenKeys.insert(key).inserted else { return }
            collected.append(genre)
        }

        for batch in liveBatches {
            for g in batch { add(g) }
        }
        let scopedCatalog = source.catalog.filter { item in
            guard !upstreamIDs.isEmpty else { return true }
            return upstreamIDs.contains { uid in
                item.tags.contains("up:\(uid)") || item.id.hasPrefix("\(uid)-") || item.id.hasPrefix("\(uid):")
            }
        }
        for item in scopedCatalog {
            for raw in item.genres {
                for tok in MovieGenreNormalizer.splitTokens(raw) {
                    let display = MovieGenreNormalizer.normalize(tok, kind: item.kind) ?? tok.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !display.isEmpty, !MovieGenreNormalizer.isNoiseTag(display) else { continue }
                    let slug = GenreSlugHelper.slugify(display)
                    add(SourceGenre(id: slug, name: display, slug: slug))
                }
            }
            for tag in item.tags where !MovieGenreNormalizer.isNoiseTag(tag) {
                if let normalized = MovieGenreNormalizer.normalize(tag, kind: item.kind) {
                    let slug = GenreSlugHelper.slugify(normalized)
                    add(SourceGenre(id: slug, name: normalized, slug: slug))
                }
            }
        }

        let sorted = collected.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        if !sorted.isEmpty {
            await SourceGenreCache.shared.set(srcKey, genres: sorted)
        }
        return sorted
    }

    static func browseByGenre(source: SourceManifest, genreName: String, page: Int = 1, includeNSFW: Bool = false, upstreamID: String? = nil) async -> CatalogPageResult {
        let trimmed = genreName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
        }
        let genres = await fetchGenres(for: source, includeNSFW: includeNSFW, upstreamID: upstreamID)
        let matched = genres.first { GenreSlugHelper.matches($0.name, query: trimmed) || GenreSlugHelper.matches($0.slug, query: trimmed) }
            ?? SourceGenre(id: GenreSlugHelper.slugify(trimmed), name: trimmed, slug: GenreSlugHelper.slugify(trimmed))
        return await fetchCatalogPage(source: source, sort: .popular, page: page, genre: matched, includeNSFW: includeNSFW, upstreamID: upstreamID)
    }

    /// Resolves a real `https://` web URL for opening a source (or specific site upstream) inside the in-app `WKWebView`.
    static func webURL(forSource source: SourceManifest, upstreamID: String? = nil) -> URL? {
        let list = source.activeUpstreams(includeNSFW: true).filter {
            upstreamID == nil || $0.id == upstreamID
        }
        let prioritized = list.filter { $0.kind != .otruyen } + list.filter { $0.kind == .otruyen }
        for up in prioritized {
            switch up.kind {
            case .mangadex:
                return URL(string: "https://mangadex.org")
            case .otruyen:
                if let explicit = up.config["webURL"]?.string, let u = URL(string: explicit) { return u }
                continue
            case .cuutruyen:
                let explicitMirror = up.config["mirrors"]?.array?.compactMap(\.string).first(where: {
                    !$0.isEmpty && !$0.contains("cuutruyen.moe") && !$0.contains("cuutruyen5c844.site")
                })
                let raw = explicitMirror ?? up.config["baseURL"]?.string ?? "https://hetcuutruyen.net"
                let clean = raw.replacingOccurrences(of: "/api/v2", with: "")
                return URL(string: clean) ?? URL(string: "https://hetcuutruyen.net")
            case .vbookJS:
                if let raw = up.config["sourceURL"]?.string ?? up.config["baseURL"]?.string, let u = URL(string: raw) { return u }
            case .hentaiPark:
                if let u = HentaiParkUpstreamEngine.webURL(forUpstream: up) { return u }
            case .vaxJS:
                if let u = VaxUpstreamEngine.webURL(forUpstream: up) { return u }
            case .wpManga, .stremioAddon, .suwayomi, .opds, .iptvM3U, .xtreamCodes, .podcastRSS, .directMedia, .torrServer:
                if let raw = up.config["torrServerURL"]?.string ?? up.config["serverURL"]?.string ?? up.config["baseURL"]?.string ?? up.config["url"]?.string, let u = URL(string: raw) { return u }
            case .rest, .graphql:
                let cfg = DynamicAPIConfig.parse(from: up.config)
                if let explicit = cfg.webURL, let u = URL(string: explicit) { return u }
                if let listStr = cfg.listURL ?? cfg.popularURL, let u = URL(string: listStr),
                   let scheme = u.scheme, let host = u.host {
                    return URL(string: "\(scheme)://\(host)")
                }
            case .scraper:
                if let raw = up.config["url"]?.string ?? up.config["listURL"]?.string, let u = URL(string: raw) { return u }
            default:
                if let raw = up.config["url"]?.string ?? up.config["baseURL"]?.string,
                   let u = CloudDriveDetector.normalizedHTTPURL(from: raw),
                   let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" {
                    return u
                }
            }
        }
        return source.updateURL
    }

    /// Collects all HTTP hostnames belonging to a source (used for WebView cookie status & per-source cookie clearing).
    static func hosts(forSource source: SourceManifest) -> [String] {
        var found = Set<String>()
        if let u = webURL(forSource: source), let h = u.host?.lowercased() { found.insert(h) }
        if let u = source.updateURL, let h = u.host?.lowercased() { found.insert(h) }
        for m in source.mirrors {
            if let h = m.host?.lowercased() { found.insert(h) }
        }
        let keys = ["url", "baseURL", "listURL", "searchURL", "detailURL", "popularURL", "latestURL", "coverBaseURL", "streamBaseURL", "webURL", "serverURL", "sourceURL"]
        for up in source.upstreams {
            for k in keys {
                if let raw = up.config[k]?.string,
                   let u = URL(string: raw.replacingOccurrences(of: "{", with: "").replacingOccurrences(of: "}", with: "")),
                   let h = u.host?.lowercased() {
                    found.insert(h)
                }
            }
            for m in up.config["mirrors"]?.array?.compactMap(\.string) ?? [] {
                if let h = URL(string: m)?.host?.lowercased() { found.insert(h) }
            }
        }
        return found.sorted()
    }

    /// Resolves a real `https://` web URL for opening a specific work (manga, movie, or novel) in the in-app `WKWebView`.
    static func webURL(forWork work: CatalogWork, in source: SourceManifest?) -> URL? {
        if let detail = work.detailURL {
            if detail.hasPrefix("http://") || detail.hasPrefix("https://") {
                return URL(string: detail)
            }
            if detail.hasPrefix("mangadex://manga/") {
                let id = String(detail.dropFirst("mangadex://manga/".count)).split(separator: "?").first.map(String.init) ?? ""
                if !id.isEmpty { return URL(string: "https://mangadex.org/title/\(id)") }
            }
            if detail.hasPrefix("otruyen://manga/") {
                let slug = String(detail.dropFirst("otruyen://manga/".count))
                if !slug.isEmpty { return URL(string: "https://otruyen.cc/truyen-tranh/\(slug)") }
            }
            if detail.hasPrefix("cuutruyen://manga/") {
                let rest = String(detail.dropFirst("cuutruyen://manga/".count))
                let parts = rest.split(separator: "|", maxSplits: 1).map(String.init)
                let id = parts.last ?? ""
                let base = (parts.count == 2 ? parts[0] : "https://cuutruyen.net").replacingOccurrences(of: "/api/v2", with: "")
                if !id.isEmpty { return URL(string: "\(base)/mangas/\(id)") }
            }
            if detail.hasPrefix("comick://manga|") {
                let rest = String(detail.dropFirst("comick://manga|".count))
                let parts = rest.split(separator: "|", maxSplits: 2).map(String.init)
                let slugOrHID = (parts.first?.isEmpty == false) ? parts[0] : (parts.count > 1 ? parts[1] : "")
                if !slugOrHID.isEmpty { return URL(string: "https://comick.io/comic/\(slugOrHID)") }
            }
            if detail.hasPrefix("wpmanga://manga|") {
                let page = String(detail.dropFirst("wpmanga://manga|".count))
                return URL(string: page)
            }
            if detail.hasPrefix("wpmanga://anime|") {
                let page = String(detail.dropFirst("wpmanga://anime|".count))
                return URL(string: page)
            }
        }
        if let stream = work.primaryItem.streamURL,
           (stream.hasPrefix("http://") || stream.hasPrefix("https://")),
           let u = URL(string: stream) {
            return u
        }
        return source.flatMap { webURL(forSource: $0) }
    }

    /// Resolves a real `https://` web URL for opening a specific chapter/episode in the in-app `WKWebView`.
    static func webURL(forChapter item: CatalogItem, in source: SourceManifest?) -> URL? {
        if let detail = item.detailURL {
            if detail.hasPrefix("http://") || detail.hasPrefix("https://") {
                return URL(string: detail)
            }
            if detail.hasPrefix("mangadex://chapter/") {
                let cid = String(detail.dropFirst("mangadex://chapter/".count))
                if !cid.isEmpty { return URL(string: "https://mangadex.org/chapter/\(cid)") }
            }
            if detail.hasPrefix("wpmanga://chapter|") {
                let page = String(detail.dropFirst("wpmanga://chapter|".count))
                return URL(string: page)
            }
            if detail.hasPrefix("wpmanga://anime-ep|") {
                let page = String(detail.dropFirst("wpmanga://anime-ep|".count))
                return URL(string: page)
            }
            if detail.hasPrefix("comick://chapter|") {
                let hid = String(detail.dropFirst("comick://chapter|".count))
                if !hid.isEmpty { return URL(string: "https://comick.io/chapter/\(hid)") }
            }
            if detail.hasPrefix("cuutruyen://chapter|") {
                let rest = String(detail.dropFirst("cuutruyen://chapter|".count))
                let parts = rest.split(separator: "|", maxSplits: 1).map(String.init)
                if parts.count == 2 {
                    let base = parts[0].replacingOccurrences(of: "/api/v2", with: "")
                    return URL(string: "\(base)/chapters/\(parts[1])")
                }
            }
        }
        if let stream = item.streamURL,
           (stream.hasPrefix("http://") || stream.hasPrefix("https://")),
           let u = URL(string: stream) {
            return u
        }
        return source.flatMap { webURL(forSource: $0) }
    }
}

// MARK: - 5-Stage Live Source Diagnostic Runner (Per-Source Manager)

struct SourceDiagnosticStage: Identifiable, Sendable {
    let id: Int
    let title: String
    let passed: Bool
    let latencyMs: Int
    let detail: String
}

struct SourceDiagnosticReport: Sendable {
    let stages: [SourceDiagnosticStage]
    let overallHealthy: Bool
    let checkedAt: Date
    let recommendedHint: String?
}

enum SourceDiagnosticRunner {
    static func diagnose(source: SourceManifest) async -> SourceDiagnosticReport {
        var stages: [SourceDiagnosticStage] = []
        CloudHTTPAuthRegistry.shared.registerFromManifest(source)

        // Stage 1: Connectivity / Endpoint check
        let s1Start = Date()
        let firstActive = source.activeUpstreams(includeNSFW: true).first
        let diagProbeURL: URL? = {
            if let firstActive, firstActive.kind == .mangadex {
                let apiBase = LiveMangaSourceEngine.normalizedMangaDexAPIBase(firstActive.config["baseURL"]?.string)
                return URL(string: "\(apiBase)/ping")
            }
            return UpstreamRunner.webURL(forSource: source)
        }()
        if let probeURL = diagProbeURL {
            var req = URLRequest(url: probeURL)
            req.httpMethod = "GET"
            req.timeoutInterval = 8
            let probeUA = (firstActive?.kind == .mangadex) ? LiveMangaSourceEngine.mangaDexUA : LiveMangaSourceEngine.browserUA
            req.setValue(probeUA, forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (_, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                let ok = (200..<400).contains(http.statusCode)
                stages.append(SourceDiagnosticStage(
                    id: 1,
                    title: "Kết nối máy chủ nguồn",
                    passed: ok,
                    latencyMs: Int(Date().timeIntervalSince(s1Start) * 1000),
                    detail: "HTTP \(http.statusCode) · \(probeURL.host ?? probeURL.absoluteString)"
                ))
            } else {
                stages.append(SourceDiagnosticStage(
                    id: 1,
                    title: "Kết nối máy chủ nguồn",
                    passed: false,
                    latencyMs: Int(Date().timeIntervalSince(s1Start) * 1000),
                    detail: "Không phản hồi từ \(probeURL.host ?? probeURL.absoluteString)"
                ))
            }
        } else {
            stages.append(SourceDiagnosticStage(
                id: 1,
                title: "Kết nối nguồn cục bộ / tĩnh",
                passed: true,
                latencyMs: 0,
                detail: "Nguồn nội bộ (\(source.catalog.count) mục sẵn có)"
            ))
        }

        // Stage 2: Catalog Fetch / Hydrate
        let s2Start = Date()
        let hydrated: SourceManifest
        let hydrateErr: String?
        if source.upstreams.isEmpty || source.upstreams.allSatisfy({ $0.kind == .local }) {
            hydrated = source
            hydrateErr = source.catalog.isEmpty ? "Danh mục nguồn đang trống." : nil
        } else {
            let res = await UpstreamRunner.hydrateWithDiagnostics(source)
            hydrated = res.manifest
            hydrateErr = res.errorMessage
        }
        let fetchedCount = hydrated.catalog.count
        stages.append(SourceDiagnosticStage(
            id: 2,
            title: "Tải & ánh xạ danh mục",
            passed: fetchedCount > 0,
            latencyMs: Int(Date().timeIntervalSince(s2Start) * 1000),
            detail: fetchedCount > 0 ? "Nhận được \(fetchedCount) mục hợp lệ" : (hydrateErr ?? "0 mục trả về")
        ))

        // Stage 3: Detail & Chapters/Episodes resolution (probe up to 3 sample works before failing)
        let works = CatalogWorkGrouper.group(items: hydrated.catalog, sourceID: hydrated.id)
        let sampleWork = works.first
        var resolvedWork: CatalogWork? = sampleWork
        let s3Start = Date()
        if let sampleWork {
            if sampleWork.detailURL != nil {
                var matchedWork: CatalogWork?
                for candidate in works.prefix(3) {
                    if let fetched = await UpstreamRunner.fetchWorkDetail(source: hydrated, work: candidate),
                       !fetched.episodes.isEmpty {
                        matchedWork = fetched
                        break
                    }
                }
                resolvedWork = matchedWork ?? sampleWork
                let epCount = matchedWork?.episodes.count ?? 0
                let displayTitle = (matchedWork ?? sampleWork).title
                stages.append(SourceDiagnosticStage(
                    id: 3,
                    title: "Tải chi tiết & danh sách tập/chương",
                    passed: epCount > 0,
                    latencyMs: Int(Date().timeIntervalSince(s3Start) * 1000),
                    detail: epCount > 0 ? "«\(displayTitle)» · \(epCount) tập/chương" : "Không tải được chi tiết từ \(sampleWork.detailURL ?? "")"
                ))
            } else {
                stages.append(SourceDiagnosticStage(
                    id: 3,
                    title: "Tải chi tiết & danh sách tập/chương",
                    passed: true,
                    latencyMs: 0,
                    detail: "Dữ liệu trực tiếp · «\(sampleWork.title)» (\(sampleWork.episodes.count) mục)"
                ))
            }
        } else {
            stages.append(SourceDiagnosticStage(
                id: 3,
                title: "Tải chi tiết & danh sách tập/chương",
                passed: false,
                latencyMs: 0,
                detail: "Bỏ qua do danh mục chưa có tác phẩm nào"
            ))
        }

        // Stage 4: Stream / Page resolution check
        let s4Start = Date()
        if let firstEp = resolvedWork?.episodes.first {
            if firstEp.kind == .manga && firstEp.pageURLs.isEmpty && firstEp.detailURL != nil {
                let pages = await MangaChapterPageResolver.resolvePages(for: firstEp, source: hydrated)
                stages.append(SourceDiagnosticStage(
                    id: 4,
                    title: "Kiểm tra trang ảnh / luồng phát",
                    passed: !pages.isEmpty,
                    latencyMs: Int(Date().timeIntervalSince(s4Start) * 1000),
                    detail: !pages.isEmpty ? "Giải mã được \(pages.count) trang truyện" : "Không tìm thấy ảnh trang trong chương đầu tiên"
                ))
            } else if let stream = firstEp.streamURL, !stream.isEmpty {
                let okURL = URL(string: stream) != nil
                stages.append(SourceDiagnosticStage(
                    id: 4,
                    title: "Kiểm tra trang ảnh / luồng phát",
                    passed: okURL,
                    latencyMs: Int(Date().timeIntervalSince(s4Start) * 1000),
                    detail: okURL ? "URL phát hợp lệ (\(URL(string: stream)?.host ?? "local"))" : "URL phát không hợp lệ"
                ))
            } else if !firstEp.pageURLs.isEmpty || !firstEp.chapters.isEmpty || firstEp.localArchivePath != nil {
                stages.append(SourceDiagnosticStage(
                    id: 4,
                    title: "Kiểm tra trang ảnh / luồng phát",
                    passed: true,
                    latencyMs: 0,
                    detail: "Sẵn sàng phát trực tiếp"
                ))
            } else {
                stages.append(SourceDiagnosticStage(
                    id: 4,
                    title: "Kiểm tra trang ảnh / luồng phát",
                    passed: false,
                    latencyMs: Int(Date().timeIntervalSince(s4Start) * 1000),
                    detail: "Tập/chương chưa có streamURL hay pageURLs"
                ))
            }
        } else {
            stages.append(SourceDiagnosticStage(
                id: 4,
                title: "Kiểm tra trang ảnh / luồng phát",
                passed: false,
                latencyMs: 0,
                detail: "Không có tập/chương để kiểm tra"
            ))
        }

        // Stage 5: Live Search capability check
        let s5Start = Date()
        let searchRes = await UpstreamRunner.search(source: hydrated, query: "a")
        let hasSearchConfig = source.upstreams.contains { up in
            switch up.kind {
            case .mangadex, .otruyen, .cuutruyen, .wpManga, .stremioAddon, .suwayomi, .opds, .vbookJS, .hentaiPark, .vaxJS:
                return true
            case .rest, .graphql:
                return DynamicAPIConfig.parse(from: up.config).searchURL?.isEmpty == false
            case .scraper:
                return up.config["searchURL"]?.string?.isEmpty == false
            default:
                return false
            }
        }
        if hasSearchConfig {
            stages.append(SourceDiagnosticStage(
                id: 5,
                title: "Tìm kiếm trực tiếp (Live Search)",
                passed: !searchRes.items.isEmpty || searchRes.error == nil,
                latencyMs: Int(Date().timeIntervalSince(s5Start) * 1000),
                detail: !searchRes.items.isEmpty
                    ? "Trả về \(searchRes.items.count) kết quả thử nghiệm"
                    : (searchRes.error ?? "Phản hồi OK (0 kết quả với từ khóa thử)")
            ))
        } else {
            stages.append(SourceDiagnosticStage(
                id: 5,
                title: "Tìm kiếm cục bộ trên danh mục",
                passed: true,
                latencyMs: 0,
                detail: "Tìm kiếm nhanh trực tiếp trên \(fetchedCount) mục đã tải"
            ))
        }

        let allHealthy = stages.prefix(4).allSatisfy(\.passed)
        let hint: String? = {
            if allHealthy { return nil }
            if let fail = stages.first(where: { !$0.passed }) {
                if fail.detail.contains("403") || fail.detail.contains("503") || fail.detail.contains("Cloudflare") {
                    return "Nguồn đang bật bảo vệ Cloudflare. Hãy bấm \"Mở WebView xác thực\" để lưu cookie rồi thử lại."
                }
                if fail.detail.contains("404") {
                    return "Endpoint hiện tại trả về 404. Hãy cập nhật URL hoặc thêm tên miền dự phòng (Mirror) trong phần Cấu hình."
                }
                if fail.detail.contains("itemsPath") || fail.detail.contains("0 mục") {
                    return "Kiểm tra lại itemsPath và mapping trường title/streamURL trong phần Chỉnh sửa ánh xạ API."
                }
                return fail.detail
            }
            return nil
        }()

        return SourceDiagnosticReport(
            stages: stages,
            overallHealthy: allHealthy,
            checkedAt: Date(),
            recommendedHint: hint
        )
    }
}

// MARK: - Keiyoushi / Mihon / Tachiyomi Extension Repo Parser (`index.pb` Gzipped Protobuf + `index.min.json`)

struct MihonSourceEntry: Sendable, Identifiable, Hashable {
    let id: String
    let name: String
    let lang: String
    let baseURL: String
    let mirrorURLs: [String]
    let isAnime: Bool

    init(
        id: String,
        name: String,
        lang: String,
        baseURL: String,
        mirrorURLs: [String],
        isAnime: Bool = false
    ) {
        self.id = id
        self.name = name
        self.lang = lang
        self.baseURL = baseURL
        self.mirrorURLs = mirrorURLs
        self.isAnime = isAnime
    }
}

struct MihonExtensionEntry: Sendable, Identifiable, Hashable {
    var id: String { pkg }
    let name: String
    let pkg: String
    let iconURL: String?
    let versionName: String
    let nsfwLevel: Int // 1 = safe, 2 = suggestive, 3 = 18+
    let sources: [MihonSourceEntry]

    var primaryLang: String { sources.first?.lang ?? "all" }
    var isNSFW: Bool { nsfwLevel >= 3 }
}

struct MihonRepoIndex: Sendable {
    let repoURL: String
    let name: String
    let shortName: String
    let iconURL: String?
    let extensions: [MihonExtensionEntry]

    var allLanguages: [String] {
        var counts: [String: Int] = [:]
        for ext in extensions {
            for src in ext.sources {
                counts[src.lang, default: 0] += 1
            }
        }
        return counts.sorted {
            if $0.key == "vi" { return true }
            if $1.key == "vi" { return false }
            if $0.key == "en" { return true }
            if $1.key == "en" { return false }
            return $0.value > $1.value
        }.map(\.key)
    }
}

/// Pure-Swift Protobuf wire reader (RFC-compliant varint + length-delimited) for decoding Keiyoushi/Mihon `index.pb`.
private struct ProtobufWireReader {
    let data: Data
    var offset: Int = 0

    var hasMore: Bool { offset < data.count }

    mutating func readVarint() -> UInt64? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        while offset < data.count && shift < 64 {
            let byte = data[data.startIndex + offset]
            offset += 1
            result |= UInt64(byte & 0x7F) << shift
            if (byte & 0x80) == 0 { return result }
            shift += 7
        }
        return nil
    }

    mutating func readTag() -> (field: Int, wireType: Int)? {
        guard let raw = readVarint() else { return nil }
        return (Int(raw >> 3), Int(raw & 0x07))
    }

    mutating func readLengthDelimited() -> Data? {
        guard let lenU64 = readVarint() else { return nil }
        let len = Int(lenU64)
        guard len >= 0, offset + len <= data.count else { return nil }
        let slice = data.subdata(in: offset..<(offset + len))
        offset += len
        return slice
    }

    mutating func readString() -> String? {
        guard let slice = readLengthDelimited() else { return nil }
        return String(data: slice, encoding: .utf8)
    }

    mutating func skipField(wireType: Int) -> Bool {
        switch wireType {
        case 0:
            return readVarint() != nil
        case 1:
            guard offset + 8 <= data.count else { return false }
            offset += 8
            return true
        case 2:
            return readLengthDelimited() != nil
        case 5:
            guard offset + 4 <= data.count else { return false }
            offset += 4
            return true
        default:
            return false
        }
    }
}

enum MihonRepoParser {
    /// Unwraps `tachiyomi://add-repo?url=...`, `mihon://add-repo?url=...`, and rewrites official
    /// `github.com/keiyoushi/extensions` or `keiyoushi.github.io/...` links to the live 2026 `index.json`.
    static func normalizedRepoURLString(from raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if (lower.hasPrefix("tachiyomi://") || lower.hasPrefix("mihon://")),
           let comps = URLComponents(string: trimmed),
           let embedded = comps.queryItems?.first(where: { $0.name.lowercased() == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
           !embedded.isEmpty {
            trimmed = embedded
        }
        let lowerAfter = trimmed.lowercased()
        if lowerAfter.contains("github.com/keiyoushi/extensions")
            || lowerAfter.contains("keiyoushi.github.io") {
            return "https://raw.githubusercontent.com/keiyoushi/extensions/repo/index.json"
        }
        return trimmed
    }

    static func isMihonRepoURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.hasPrefix("tachiyomi://add-repo") || lower.hasPrefix("mihon://add-repo") {
            return true
        }
        let unwrapped = normalizedRepoURLString(from: raw).lowercased()
        return unwrapped.hasSuffix("/index.pb")
            || unwrapped.contains("/index.pb?")
            || unwrapped.hasSuffix("/index.min.json")
            || unwrapped.contains("/index.min.json?")
            || unwrapped.hasSuffix("/index.json")
            || unwrapped.contains("/index.json?")
            || unwrapped.contains("keiyoushi.github.io")
            || (unwrapped.contains("keiyoushi") && unwrapped.contains("extensions"))
    }

    /// Fetches and decodes any Mihon/Keiyoushi/Aniyomi/Anikku/Aidoku extension repository (`index.pb` gzipped protobuf, 2026 `index.json`, or legacy `index.min.json`).
    static func fetchAndParse(from rawURL: String) async throws -> MihonRepoIndex {
        let trimmed = normalizedRepoURLString(from: rawURL)
        guard let url = CloudDriveDetector.normalizedHTTPURL(from: trimmed) else {
            throw NSError(domain: "MihonRepoParser", code: -1, userInfo: [NSLocalizedDescriptionKey: "URL repo không hợp lệ."])
        }

        // Preserve user's exact URL first; seamlessly fall back across `index.min.json` <-> `index.json` <-> `index.pb`
        // when a repo has migrated (e.g. Keiyoushi's `index.min.json` now returns a single "Outdated App" stub while `index.json` has 1,700+ real extensions!).
        var candidates: [URL] = [url]
        func appendCandidate(_ str: String) {
            if let u = URL(string: str), !candidates.contains(u) {
                candidates.append(u)
            }
        }
        let lowerAbs = url.absoluteString.lowercased()
        if lowerAbs.hasSuffix("/index.min.json") {
            let prefix = String(url.absoluteString.dropLast("index.min.json".count))
            appendCandidate(prefix + "index.json")
            appendCandidate(prefix + "index.pb")
        } else if lowerAbs.hasSuffix("/index.json") {
            let prefix = String(url.absoluteString.dropLast("index.json".count))
            appendCandidate(prefix + "index.pb")
            appendCandidate(prefix + "index.min.json")
        } else if lowerAbs.hasSuffix("/index.pb") {
            let prefix = String(url.absoluteString.dropLast("index.pb".count))
            appendCandidate(prefix + "index.json")
            appendCandidate(prefix + "index.min.json")
        } else if lowerAbs.contains("keiyoushi") && lowerAbs.contains("extensions") {
            let base = url.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            appendCandidate(base + "/index.json")
            appendCandidate(base + "/index.pb")
        }

        var lastError: Error = NSError(domain: "MihonRepoParser", code: -2, userInfo: [NSLocalizedDescriptionKey: "Không thể tải tệp repo."])
        var bestParsed: MihonRepoIndex? = nil
        for candidate in candidates {
            do {
                var req = URLRequest(url: candidate)
                req.timeoutInterval = 25
                req.setValue("Meine/5.20 (iOS)", forHTTPHeaderField: "User-Agent")
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                guard (200..<300).contains(code) else {
                    lastError = NSError(domain: "MihonRepoParser", code: code, userInfo: [NSLocalizedDescriptionKey: "Máy chủ trả về HTTP \(code)."])
                    continue
                }
                if let parsed = parse(data: data, repoURL: candidate.absoluteString), !parsed.extensions.isEmpty {
                    if bestParsed == nil || parsed.extensions.count > (bestParsed?.extensions.count ?? 0) {
                        bestParsed = parsed
                    }
                    if parsed.extensions.count >= 3 {
                        return parsed
                    }
                }
            } catch {
                lastError = error
            }
        }
        if let bestParsed {
            return bestParsed
        }
        throw lastError
    }

    /// Parses raw `index.pb` (gzipped or plain protobuf), Keiyoushi 2026 `index.json`, or legacy `index.min.json` bytes into `MihonRepoIndex`.
    static func parse(data: Data, repoURL: String) -> MihonRepoIndex? {
        guard !data.isEmpty else { return nil }

        // 1) Try JSON (`index.json` 2026 Keiyoushi schema, Aidoku, or legacy `index.min.json`)
        if let firstNonWS = data.first(where: { $0 != 0x20 && $0 != 0x0A && $0 != 0x0D && $0 != 0x09 }),
           firstNonWS == UInt8(ascii: "[") || firstNonWS == UInt8(ascii: "{") {
            if let parsedJSON = parseLegacyJSON(data: data, repoURL: repoURL), !parsedJSON.extensions.isEmpty {
                return parsedJSON
            }
        }

        // 2) Decompress gzip if `\x1f\x8b` magic header is present, then decode Protobuf wire schema
        let protoBytes: Data = GzipDecompressor.isGzip(data)
            ? (GzipDecompressor.decompress(data) ?? data)
            : data
        return parseProtobuf(protoBytes, repoURL: repoURL)
    }

    static func parseProtobuf(_ data: Data, repoURL: String) -> MihonRepoIndex? {
        var reader = ProtobufWireReader(data: data)
        var repoName = "Keiyoushi"
        var shortName = "KEI"
        var repoIcon: String? = nil
        var extensions: [MihonExtensionEntry] = []

        while reader.hasMore, let (field, wire) = reader.readTag() {
            switch (field, wire) {
            case (1, 2):
                if let s = reader.readString(), !s.isEmpty { repoName = s }
            case (2, 2):
                if let s = reader.readString(), !s.isEmpty { shortName = s }
            case (5, 2):
                if let s = reader.readString(), !s.isEmpty { repoIcon = s }
            case (101, 2):
                if let listData = reader.readLengthDelimited() {
                    var listReader = ProtobufWireReader(data: listData)
                    while listReader.hasMore, let (lf, lw) = listReader.readTag() {
                        if lf == 1 && lw == 2, let extData = listReader.readLengthDelimited(),
                           let ext = parseExtensionMessage(extData) {
                            extensions.append(ext)
                        } else if !listReader.skipField(wireType: lw) {
                            break
                        }
                    }
                }
            default:
                if !reader.skipField(wireType: wire) { return nil }
            }
        }

        guard !extensions.isEmpty else { return nil }
        return MihonRepoIndex(
            repoURL: repoURL,
            name: repoName,
            shortName: shortName,
            iconURL: repoIcon,
            extensions: extensions
        )
    }

    private static func parseExtensionMessage(_ data: Data) -> MihonExtensionEntry? {
        var r = ProtobufWireReader(data: data)
        var name = ""
        var pkg = ""
        var iconURL: String? = nil
        var versionName = "1.0"
        var nsfwLevel = 1
        var sources: [MihonSourceEntry] = []

        while r.hasMore, let (field, wire) = r.readTag() {
            switch (field, wire) {
            case (1, 2):
                name = r.readString() ?? name
            case (2, 2):
                pkg = r.readString() ?? pkg
            case (3, 2):
                if let artData = r.readLengthDelimited() {
                    var ar = ProtobufWireReader(data: artData)
                    while ar.hasMore, let (af, aw) = ar.readTag() {
                        if af == 2 && aw == 2 {
                            iconURL = ar.readString()
                        } else if !ar.skipField(wireType: aw) {
                            break
                        }
                    }
                }
            case (6, 2):
                versionName = r.readString() ?? versionName
            case (7, 0):
                if let v = r.readVarint() { nsfwLevel = Int(v) }
            case (8, 2):
                if let srcData = r.readLengthDelimited(), let src = parseSourceMessage(srcData) {
                    sources.append(src)
                }
            default:
                if !r.skipField(wireType: wire) { break }
            }
        }

        let lowerPkg = pkg.lowercased()
        let lowerName = name.lowercased()
        let isAnimePkg = lowerPkg.contains("aniyomi") || lowerPkg.contains("anikku")
            || lowerPkg.contains("animeextension") || lowerPkg.contains("anime")
            || lowerName.contains("anime") || lowerName.contains("aniyomi") || lowerName.contains("anikku")
        if isAnimePkg {
            sources = sources.map {
                MihonSourceEntry(id: $0.id, name: $0.name, lang: $0.lang, baseURL: $0.baseURL, mirrorURLs: $0.mirrorURLs, isAnime: true)
            }
        }
        guard !name.isEmpty, !pkg.isEmpty else { return nil }
        return MihonExtensionEntry(
            name: name,
            pkg: pkg,
            iconURL: iconURL,
            versionName: versionName,
            nsfwLevel: nsfwLevel,
            sources: sources
        )
    }

    private static func parseSourceMessage(_ data: Data) -> MihonSourceEntry? {
        var r = ProtobufWireReader(data: data)
        var sid = ""
        var name = ""
        var lang = "all"
        var baseURL = ""
        var mirrors: [String] = []

        while r.hasMore, let (field, wire) = r.readTag() {
            switch (field, wire) {
            case (1, 0):
                if let v = r.readVarint() { sid = String(v) }
            case (1, 2):
                sid = r.readString() ?? sid
            case (2, 2):
                name = r.readString() ?? name
            case (3, 2):
                lang = r.readString() ?? lang
            case (4, 2):
                baseURL = r.readString() ?? baseURL
            case (5, 2):
                if let m = r.readString(), !m.isEmpty { mirrors.append(m) }
            default:
                if !r.skipField(wireType: wire) { break }
            }
        }
        if baseURL.isEmpty {
            baseURL = mirrors.first ?? ""
        }
        guard !name.isEmpty else { return nil }
        return MihonSourceEntry(
            id: sid.isEmpty ? StableHash.sha256Hex(of: "\(name)|\(lang)|\(baseURL)").prefix(12).description : sid,
            name: name,
            lang: lang,
            baseURL: baseURL,
            mirrorURLs: mirrors
        )
    }

    private static func parseLegacyJSON(data: Data, repoURL: String) -> MihonRepoIndex? {
        guard let json = JSONValue.decodeFast(from: data) else { return nil }

        // 0) Keiyoushi 2026 JSON schema: `{ "name": "...", "shortName": "...", "extensionList": { "extensions": [...] } }`
        if let v2Extensions = json["extensionList"]?["extensions"]?.array, !v2Extensions.isEmpty {
            let repoName = json["name"]?.string ?? "Keiyoushi"
            let shortName = json["shortName"]?.string ?? "KEI"
            let repoIcon = json["iconUrl"]?.string ?? json["iconURL"]?.string
            let lowerRepo = repoURL.lowercased()
            let repoIsAnime = lowerRepo.contains("aniyomi") || lowerRepo.contains("anikku")
            var extensions: [MihonExtensionEntry] = []
            extensions.reserveCapacity(v2Extensions.count)

            for item in v2Extensions {
                guard let name = item["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
                let pkg = item["packageName"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? item["pkg"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? "ext.\(StableHash.sha256Hex(of: name).prefix(8))"
                let lowerPkg = pkg.lowercased()
                let lowerName = name.lowercased()
                let rawSources = item["sources"]?.array ?? []
                if lowerPkg.contains("outdated") || lowerName.contains("outdated") || lowerName.contains("obsolete") {
                    continue
                }
                let contentWarning = (item["contentWarning"]?.string ?? "").uppercased()
                let nsfwLevel: Int
                if contentWarning.contains("NSFW") {
                    nsfwLevel = 3
                } else if contentWarning.contains("MIXED") {
                    nsfwLevel = 2
                } else {
                    nsfwLevel = (item["nsfw"]?.int ?? 0) > 0 ? 3 : 1
                }
                let version = item["versionName"]?.string ?? item["version"]?.stringified ?? "1.0"
                let iconURL = item["resources"]?["iconUrl"]?.string ?? item["iconUrl"]?.string ?? item["icon"]?.string
                let isAnimeExt = repoIsAnime
                    || lowerPkg.contains("aniyomi")
                    || lowerPkg.contains("anikku")
                    || lowerPkg.contains("animeextension")
                    || lowerPkg.contains("anime")
                    || lowerName.contains("anime")

                let sources: [MihonSourceEntry] = rawSources.enumerated().compactMap { sIdx, s in
                    guard let sName = s["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !sName.isEmpty else { return nil }
                    let sLower = sName.lowercased()
                    if sLower.contains("(outdated)") || sLower.contains("(obsolete)") { return nil }
                    let rawURLField = s["homeUrl"]?.string
                        ?? s["baseUrl"]?.string
                        ?? s["baseURL"]?.string
                        ?? s["url"]?.string
                        ?? ""
                    let urlParts = rawURLField.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                    let rawMirrors = (s["mirrorUrls"]?.array?.compactMap(\.string) ?? [])
                        + (s["mirrors"]?.array?.compactMap(\.string) ?? [])
                    let bURL = urlParts.first ?? rawMirrors.first ?? ""
                    let extraMirrors = Array(urlParts.dropFirst()) + rawMirrors.filter { $0 != bURL }
                    let sLang = s["language"]?.string ?? s["lang"]?.string ?? "all"
                    let sAnime = isAnimeExt || sLower.contains("anime")
                    return MihonSourceEntry(
                        id: s["id"]?.stringified ?? "\(pkg)-\(sIdx)",
                        name: sName,
                        lang: sLang,
                        baseURL: bURL,
                        mirrorURLs: extraMirrors,
                        isAnime: sAnime
                    )
                }
                if !sources.isEmpty {
                    extensions.append(MihonExtensionEntry(
                        name: name,
                        pkg: pkg,
                        iconURL: iconURL,
                        versionName: version,
                        nsfwLevel: nsfwLevel,
                        sources: sources
                    ))
                }
            }
            if !extensions.isEmpty {
                return MihonRepoIndex(repoURL: repoURL, name: repoName, shortName: shortName, iconURL: repoIcon, extensions: extensions)
            }
        }

        // 1) Aidoku `index.min.json` / `index.json` format: { "name": "...", "sources": [ { id, name, lang, baseURL, iconURL, nsfw, version } ] }
        if let aidokuSources = json["sources"]?.array, !aidokuSources.isEmpty {
            let repoName = json["name"]?.string ?? "Aidoku Repo"
            let baseDir: String = {
                guard let u = URL(string: repoURL) else { return "" }
                return u.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }()
            var extensions: [MihonExtensionEntry] = []
            for s in aidokuSources {
                guard let sName = s["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !sName.isEmpty,
                      let sid = s["id"]?.stringified ?? Optional(StableHash.sha256Hex(of: sName).prefix(10).description),
                      !sid.isEmpty else { continue }
                let baseCandidate: String = s["baseURL"]?.string
                    ?? s["baseUrl"]?.string
                    ?? s["homeUrl"]?.string
                    ?? s["url"]?.string
                    ?? s["urls"]?.array?.first?.string
                    ?? ""
                let rawBase: String = baseCandidate
                    .split(separator: ",")
                    .first
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                let extraMirrors = (s["urls"]?.array?.compactMap(\.string) ?? []).filter { $0 != rawBase }
                let lang = s["lang"]?.string ?? s["language"]?.string ?? (s["languages"]?.array?.first?.string) ?? "all"
                let nsfwInt = s["nsfw"]?.int ?? s["contentRating"]?.int ?? ((s["nsfw"]?.bool == true) ? 2 : 0)
                let nsfwLevel = nsfwInt >= 2 ? 3 : (nsfwInt == 1 ? 2 : 1)
                let version = s["version"]?.stringified ?? "1.0"
                var icon = s["iconURL"]?.string ?? s["iconUrl"]?.string
                if let ic = icon, !ic.hasPrefix("http"), !baseDir.isEmpty {
                    icon = "\(baseDir)/icons/\(ic.trimmingCharacters(in: CharacterSet(charactersIn: "/")))"
                }
                let isAnime = (s["type"]?.string ?? "").lowercased().contains("anime")
                    || (s["isAnime"]?.bool == true)
                    || sid.lowercased().contains("aniyomi")
                    || sid.lowercased().contains("anikku")
                let entry = MihonSourceEntry(
                    id: sid,
                    name: sName,
                    lang: lang,
                    baseURL: rawBase.isEmpty ? (extraMirrors.first ?? "") : rawBase,
                    mirrorURLs: extraMirrors,
                    isAnime: isAnime
                )
                extensions.append(MihonExtensionEntry(
                    name: sName,
                    pkg: "aidoku.\(sid)",
                    iconURL: icon,
                    versionName: version,
                    nsfwLevel: nsfwLevel,
                    sources: [entry]
                ))
            }
            if !extensions.isEmpty {
                return MihonRepoIndex(repoURL: repoURL, name: repoName, shortName: "ADK", iconURL: nil, extensions: extensions)
            }
        }

        // 2) Legacy Mihon / Tachiyomi / Aniyomi / Anikku `index.min.json` or `index.json` array
        let arr: [JSONValue] = json.array
            ?? json["extensions"]?.array
            ?? json["data"]?.array
            ?? []
        guard !arr.isEmpty else { return nil }
        let lowerRepo = repoURL.lowercased()
        let repoIsAnime = lowerRepo.contains("aniyomi") || lowerRepo.contains("anikku")
        var extensions: [MihonExtensionEntry] = []
        extensions.reserveCapacity(arr.count)

        for item in arr {
            guard let name = item["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            let pkg = item["packageName"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? item["pkg"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                ?? item["id"]?.stringified
                ?? "ext.\(StableHash.sha256Hex(of: name).prefix(8))"
            let rawSources = item["sources"]?.array ?? []
            let lowerPkg = pkg.lowercased()
            let lowerName = name.lowercased()
            if lowerName.contains("outdated app")
                || lowerName.contains("update to mihon")
                || ((lowerPkg.contains("outdated") || lowerName.contains("outdated")) && rawSources.isEmpty) {
                continue
            }
            let nsfwInt = item["nsfw"]?.int ?? ((item["nsfw"]?.bool == true) ? 1 : 0)
            let nsfw = nsfwInt > 0 ? 3 : 1
            let version = item["version"]?.stringified ?? item["versionName"]?.string ?? "1.0"
            let itemLang = item["lang"]?.string ?? item["language"]?.string ?? "all"
            let isAnimeExt = repoIsAnime
                || lowerPkg.contains("aniyomi")
                || lowerPkg.contains("anikku")
                || lowerPkg.contains("animeextension")
                || lowerPkg.contains("anime")
                || (item["isAnime"]?.bool == true)
                || (item["type"]?.string ?? "").lowercased().contains("anime")
                || lowerName.contains("anime")
                || lowerName.contains("aniyomi")
                || lowerName.contains("anikku")

            var sources: [MihonSourceEntry] = rawSources.enumerated().compactMap { sIdx, s in
                guard let sName = s["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !sName.isEmpty else { return nil }
                let rawURLField = s["homeUrl"]?.string ?? s["baseUrl"]?.string ?? s["baseURL"]?.string ?? s["url"]?.string ?? ""
                let urlParts = rawURLField.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let rawMirrors = (s["mirrorUrls"]?.array?.compactMap(\.string) ?? [])
                    + (s["mirrors"]?.array?.compactMap(\.string) ?? [])
                let bURL = urlParts.first ?? rawMirrors.first ?? ""
                let extraMirrors = Array(urlParts.dropFirst()) + rawMirrors.filter { $0 != bURL }
                let sAnime = isAnimeExt || sName.lowercased().contains("anime")
                return MihonSourceEntry(
                    id: s["id"]?.stringified ?? "\(pkg)-\(sIdx)",
                    name: sName,
                    lang: s["language"]?.string ?? s["lang"]?.string ?? itemLang,
                    baseURL: bURL,
                    mirrorURLs: extraMirrors,
                    isAnime: sAnime
                )
            }
            if sources.isEmpty {
                let rawURLField = item["homeUrl"]?.string ?? item["baseUrl"]?.string ?? item["baseURL"]?.string ?? item["url"]?.string ?? ""
                let urlParts = rawURLField.split(separator: ",").map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
                let bURL = urlParts.first ?? ""
                if !bURL.isEmpty {
                    sources = [
                        MihonSourceEntry(
                            id: item["sourceId"]?.stringified ?? pkg,
                            name: name,
                            lang: itemLang,
                            baseURL: bURL,
                            mirrorURLs: Array(urlParts.dropFirst()),
                            isAnime: isAnimeExt
                        )
                    ]
                }
            }
            if !sources.isEmpty {
                extensions.append(MihonExtensionEntry(
                    name: name,
                    pkg: pkg,
                    iconURL: item["resources"]?["iconUrl"]?.string ?? item["icon"]?.string ?? item["iconURL"]?.string,
                    versionName: version,
                    nsfwLevel: nsfw,
                    sources: sources
                ))
            }
        }
        guard !extensions.isEmpty else { return nil }
        let title = repoIsAnime ? "Aniyomi / Anikku Repo" : (json["name"]?.string ?? "Mihon Repo")
        let short = repoIsAnime ? "ANI" : "MIH"
        return MihonRepoIndex(repoURL: repoURL, name: title, shortName: short, iconURL: nil, extensions: extensions)
    }

    enum CompatibilityTier: String, Sendable, Equatable {
        case nativeAPI     // Dedicated native REST API engine in Meine (MangaDex, Cứu Truyện, OTruyen)
        case templateCMS   // Verified HTML/CMS parser supported on iOS (WP-Madara, Themesia/ts_reader, WeebCentral, MangaPill, Bato, NetTruyen)
        case webViewOnly   // Adaptive HTML/WebView site (parsed via universal DOM + offscreen WKWebView when needed)

        var badgeLabel: String {
            switch self {
            case .nativeAPI: return "Native API · Nhanh"
            case .templateCMS: return "Tương thích CMS"
            case .webViewOnly: return "Web tự động"
            }
        }

        var isRecommendedOnIOS: Bool {
            self == .nativeAPI || self == .templateCMS
        }
    }

    private static let knownCompatibleCMSHosts: [String] = [
        "weebcentral.com", "mangapill.com", "bato.to", "battwo.com", "xbato.com",
        "asuracomic.net", "asurascans", "flamecomics", "reaperscans", "luminousscans",
        "mangakakalot", "manganato", "chapmanganato", "mangabuddy", "mangapark",
        "nettruyen", "nhattruyen", "truyenqq", "truyengg", "dualeotruyen", "blogtruyen", "toptruyen",
        "manhuavn", "truyentranh", "sayhentai", "manhwaclan", "toonily", "harimanga",
        "suicaodex", "hangtruyen", "goctruyentranh", "moetruyen", "zettruyen",
        "vihentai", "vi-hentai", "lxmanga", "lxhentai", "vitruyen", "luottruyen",
        "damconuong", "yurineko", "truyentuoitho", "cotruyenday", "doctruyen5s",
        "manga.io.vn", "khotruyen", "mangamori", "hentaivn", "truyentranhlh",
        "manhuarock", "truyenvn", "truyenhd", "truyengihot", "hamtruyen",
        "zinmanga", "kunmanga", "mangaclash", "hiperdex", "readmanganato", "comick",
        "cmanga", "baotangtruyen", "doctruyen", "mangabat", "mangareader", "mangafire",
        "mgeko", "tcbscans", "hianime", "gogoanime", "aniwatch", "zoro.to",
        "ophim", "kkphim", "nguonc", "animehay", "animevietsub", "vuighe", "motchill"
    ]

    /// Honest 3-tier iOS compatibility classification so users immediately see live-verified CMS sites vs adaptive Web sites.
    static func compatibilityTier(for source: MihonSourceEntry) -> CompatibilityTier {
        let kind = resolvedEngineKind(for: source)
        let lowerURL = source.baseURL.lowercased()
        let lowerName = source.name.lowercased()
        if kind == .mangadex || kind == .cuutruyen || kind == .otruyen || kind == .stremioAddon
            || LiveMangaSourceEngine.isComickHost(lowerURL) || lowerName.contains("comick") {
            return .nativeAPI
        }
        if knownCompatibleCMSHosts.contains(where: { lowerURL.contains($0) || lowerName.contains($0) }) {
            return .templateCMS
        }
        return .webViewOnly
    }

    /// Maps an external manga/anime repo entry to the optimal native Meine iOS engine.
    static func resolvedEngineKind(for source: MihonSourceEntry) -> UpstreamKind {
        let lowerURL = source.baseURL.lowercased()
        let lowerName = source.name.lowercased()
        let host = URL(string: source.baseURL)?.host?.lowercased() ?? ""
        if lowerURL.contains("stremio") || lowerURL.hasSuffix("/manifest.json") {
            return .stremioAddon
        }
        if host == "mangadex.org" || host.hasSuffix(".mangadex.org") || lowerURL.contains("mangadex.org") || lowerName.contains("mangadex") {
            return .mangadex
        }
        if host == "otruyenapi.com" || host == "otruyen.cc" || host.hasPrefix("otruyen.") || host.hasSuffix(".otruyen.cc")
            || lowerName == "otruyen" || lowerName.hasPrefix("otruyen ") {
            return .otruyen
        }
        if host.contains("cuutruyen") || lowerURL.contains("cuutruyen") || lowerName.contains("cuutruyen") || lowerName.contains("cứu truyện") {
            return .cuutruyen
        }
        return .wpManga
    }

    static func buildMeineManifest(for src: MihonSourceEntry, ext: MihonExtensionEntry?) -> SourceManifest {
        let kind = resolvedEngineKind(for: src)
        let tier = compatibilityTier(for: src)
        let slug = StableHash.sha256Hex(of: "\(src.baseURL)|\(src.lang)|\(src.id)|\(src.name)").prefix(10)
        let effectiveBaseURL: String = {
            if kind == .mangadex {
                return LiveMangaSourceEngine.normalizedMangaDexAPIBase(src.baseURL)
            }
            return src.baseURL
        }()
        let isNSFWSource = ext?.isNSFW ?? false
        let categoryLabel = isNSFWSource ? "18+ (NSFW)" : (src.isAnime ? "Anime" : "Truyện tranh")
        var config: [String: JSONValue] = [
            "baseURL": .string(effectiveBaseURL),
            "lang": .string(src.lang),
            "name": .string(src.name),
            "sourceName": .string(src.name),
            "category": .string(categoryLabel),
            "defaultKind": .string(src.isAnime ? "cinema" : "manga")
        ]
        if isNSFWSource {
            config["isNSFW"] = .bool(true)
        }
        if src.isAnime {
            config["isAnime"] = .bool(true)
        }
        if !src.mirrorURLs.isEmpty {
            config["mirrors"] = .array(src.mirrorURLs.map { .string($0) })
        }
        let langTag = src.lang.uppercased()
        let displayName = src.name.lowercased().contains("(\(src.lang.lowercased()))")
            ? src.name
            : "\(src.name) (\(langTag))"

        let accent = src.isAnime
            ? "#2563EB"
            : (kind == .mangadex ? "#FF6740" : (kind == .cuutruyen ? "#0EA5E9" : "#6366F1"))
        return SourceManifest(
            id: SourceID(rawValue: "\(src.isAnime ? "anime" : "manga").\(kind.rawValue).\(slug)"),
            name: displayName,
            version: ext?.versionName ?? "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: src.isAnime ? "ANIME · \(langTag)" : "\(tier.badgeLabel.uppercased()) · \(langTag)",
                tagline: src.isAnime ? "Anime / Video" : kind.displayName,
                iconSymbol: src.isAnime ? "play.tv.fill" : "books.vertical.fill",
                accentHex: accent,
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: src.isAnime ? "grid2" : "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "mng-\(slug)",
                    kind: kind,
                    config: .object(config),
                    name: src.name,
                    category: categoryLabel,
                    isNSFW: isNSFWSource
                )
            ],
            mirrors: src.mirrorURLs.compactMap { URL(string: $0) },
            home: nil,
            catalog: []
        )
    }

    /// Creates a curated 1-tap Vietnamese & Global Manga pack powered ONLY by verified live APIs (MangaDex VI, Cứu Truyện VI with DRM descrambler, MangaDex EN).
    static func buildCuratedBundleManifest(from repo: MihonRepoIndex? = nil) -> SourceManifest {
        let upstreams: [UpstreamDescriptor] = [
            UpstreamDescriptor(
                id: "manga-mangadex-vi",
                kind: .mangadex,
                config: .object([
                    "baseURL": .string("https://api.mangadex.org"),
                    "lang": .string("vi"),
                    "name": .string("MangaDex (API VI)"),
                    "sourceName": .string("MangaDex (API VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "MangaDex (API VI)",
                category: "Truyện tranh"
            ),
            UpstreamDescriptor(
                id: "manga-cuutruyen-vi",
                kind: .cuutruyen,
                config: .object([
                    "baseURL": .string("https://cuutruyen.net/api/v2"),
                    "mirrors": .array([.string("https://hetcuutruyen.net/api/v2")]),
                    "lang": .string("vi"),
                    "name": .string("Cứu Truyện (API VI)"),
                    "sourceName": .string("Cứu Truyện (API VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "Cứu Truyện (API VI)",
                category: "Truyện tranh"
            ),
            UpstreamDescriptor(
                id: "manga-mangadex-en",
                kind: .mangadex,
                config: .object([
                    "baseURL": .string("https://api.mangadex.org"),
                    "lang": .string("en"),
                    "name": .string("MangaDex (API EN)"),
                    "sourceName": .string("MangaDex (API EN)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "MangaDex (API EN)",
                category: "Truyện tranh"
            )
        ]

        return SourceManifest(
            id: SourceID(rawValue: "meine.manga.curated-api"),
            name: "Truyện Tranh Live API (VI + Global)",
            version: "5.16",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "LIVE MANGA API · ĐÃ KIỂM CHỨNG",
                tagline: "MangaDex VI/EN · Cứu Truyện (Tự giải mã ảnh)",
                iconSymbol: "books.vertical.fill",
                accentHex: "#FF6740",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            mirrors: [],
            home: nil,
            catalog: []
        )
    }
}

// MARK: - Native Live Manga Source Engine (MangaDex v5, OTruyen VI, CuuTruyen VI, Universal WP-Manga/HTML)

// MARK: - Tachimanga-Style Browse Models, Genre Matching & Fast TTL Caches

enum SourceBrowseSort: String, CaseIterable, Sendable, Identifiable {
    case popular
    case latest

    var id: String { rawValue }

    var label: String {
        switch self {
        case .popular: return "Phổ biến"
        case .latest: return "Mới nhất"
        }
    }

    var symbol: String {
        switch self {
        case .popular: return "flame.fill"
        case .latest: return "clock.arrow.trianglehead.counterclockwise.rotate.90"
        }
    }
}

struct SourceGenre: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var slug: String
}

struct CatalogPageResult: Sendable {
    var items: [CatalogItem]
    var hasNextPage: Bool
    var nextPage: Int
    var error: String?
}

/// Zero-regex, O(1) dictionary-backed Vietnamese + English genre normalizer & synonym matcher.
enum GenreSlugHelper {
    private static let synonymGroups: [[String]] = [
        ["action", "hanh dong", "hanh-dong"],
        ["adventure", "phieu luu", "phieu-luu"],
        ["romance", "tinh cam", "tinh-cam", "lang man", "ngon tinh"],
        ["comedy", "hai huoc", "hai-huoc", "hai"],
        ["drama", "chinh kich", "tam ly tinh cam"],
        ["fantasy", "gia tuong", "gia-tuong", "huyen huyen", "ky ao"],
        ["horror", "kinh di", "kinh-di"],
        ["mystery", "trinh tham", "trinh-tham", "bi an"],
        ["sci-fi", "sci fi", "science fiction", "khoa hoc vien tuong", "vien tuong", "khoa huyen"],
        ["slice of life", "doi thuong", "doi-thuong"],
        ["psychological", "tam ly", "tam-ly"],
        ["school life", "hoc duong", "hoc-duong"],
        ["sports", "sport", "the thao", "the-thao"],
        ["historical", "history", "lich su", "co trang", "co-trang"],
        ["supernatural", "sieu nhien", "sieu-nhien"],
        ["martial arts", "vo thuat", "vo-thuat", "kiem hiep", "kiem-hiep"],
        ["isekai", "xuyen khong", "xuyen-khong", "chuyen sinh"],
        ["animation", "hoat hinh", "hoat-hinh", "anime"],
        ["thriller", "giat gan", "giat-gan"],
        ["crime", "toi pham", "hinh su", "hinh-su"],
        ["family", "gia dinh", "gia-dinh"],
        ["documentary", "tai lieu", "tai-lieu"],
        ["war", "chien tranh", "chien-tranh"],
        ["music", "am nhac", "am-nhac"],
        ["biography", "tieu su", "tieu-su"],
        ["western", "vien tay", "vien-tay"],
        ["mythology", "than thoai", "than-thoai"],
        ["k-drama", "kdrama", "phim han", "han quoc", "han-quoc"],
        ["series", "phim bo", "phim-bo", "tv series"],
        ["movie", "phim le", "phim-le", "chieu rap", "chieu-rap"],
        ["shounen", "shonen"],
        ["shoujo", "shojo"],
        ["seinen", "seinen"],
        ["josei", "josei"],
        ["manhwa", "manhwa"],
        ["manhua", "manhua"],
        ["webtoon", "webtoon"]
    ]

    private static let synonymToCanonical: [String: String] = {
        var map: [String: String] = [:]
        map.reserveCapacity(160)
        for group in synonymGroups {
            let canonical = group[0]
            for variant in group {
                let norm = variant.replacingOccurrences(of: "-", with: " ")
                if map[norm] == nil {
                    map[norm] = canonical
                }
            }
        }
        return map
    }()

    /// Single-pass zero-regex ASCII fold (eliminates thousands of ICU NSRegularExpression compiles per SwiftUI render).
    static func fold(_ raw: String) -> String {
        guard !raw.isEmpty else { return "" }
        let pre = raw
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil)
        var out = ""
        out.reserveCapacity(pre.utf8.count)
        var lastWasSpace = true
        for scalar in pre.unicodeScalars {
            let v = scalar.value
            if (v >= 97 && v <= 122) || (v >= 48 && v <= 57) || v == 45 {
                out.unicodeScalars.append(scalar)
                lastWasSpace = false
            } else if v >= 65 && v <= 90 {
                out.unicodeScalars.append(UnicodeScalar(v + 32)!)
                lastWasSpace = false
            } else if !lastWasSpace {
                out.append(" ")
                lastWasSpace = true
            }
        }
        if out.last == " " { out.removeLast() }
        return out
    }

    static func slugify(_ raw: String) -> String {
        let folded = fold(raw)
        guard !folded.isEmpty else { return "" }
        var out = ""
        out.reserveCapacity(folded.utf8.count)
        var lastWasDash = true
        for ch in folded {
            if ch == " " || ch == "-" {
                if !lastWasDash {
                    out.append("-")
                    lastWasDash = true
                }
            } else {
                out.append(ch)
                lastWasDash = false
            }
        }
        if out.last == "-" { out.removeLast() }
        return out
    }

    static func canonicalKey(_ raw: String) -> String {
        let folded = fold(raw).replacingOccurrences(of: "-", with: " ")
        guard !folded.isEmpty else { return "" }
        return synonymToCanonical[folded] ?? folded
    }

    static func matches(_ candidate: String, query: String) -> Bool {
        let qFold = fold(query).replacingOccurrences(of: "-", with: " ")
        let cFold = fold(candidate).replacingOccurrences(of: "-", with: " ")
        guard !qFold.isEmpty, !cFold.isEmpty else { return false }
        if cFold == qFold { return true }
        let cKey = synonymToCanonical[cFold] ?? cFold
        let qKey = synonymToCanonical[qFold] ?? qFold
        if cKey == qKey { return true }
        // Only match compound phrases on whole-word boundaries when the shorter term is >= 4 chars
        // (prevents short words like "hai" matching "hai tac" or "action" matching "non-action")
        let minLen = min(cFold.count, qFold.count)
        if minLen >= 4 {
            let cPadded = " \(cFold) "
            let qPadded = " \(qFold) "
            if cPadded.contains(qPadded) || qPadded.contains(cPadded) {
                return true
            }
        }
        return false
    }

    static func matches(_ candidate: SourceGenre, selected: SourceGenre) -> Bool {
        if !selected.id.isEmpty && !candidate.id.isEmpty,
           candidate.id.caseInsensitiveCompare(selected.id) == .orderedSame {
            return true
        }
        if !selected.slug.isEmpty && !candidate.slug.isEmpty,
           candidate.slug.caseInsensitiveCompare(selected.slug) == .orderedSame {
            return true
        }
        if matches(candidate.name, query: selected.name) {
            return true
        }
        let cKey = canonicalKey(candidate.name)
        let sKey = canonicalKey(selected.name)
        return !cKey.isEmpty && cKey == sKey
    }
}

/// Zero-regex normalizer & enricher for movie, IPTV, cloud-folder, and series genre taxonomies.
enum MovieGenreNormalizer {
    private static let noiseTokens: Set<String> = [
        "1080p", "720p", "480p", "360p", "240p", "4k", "8k", "2160p", "1440p",
        "uhd", "fhd", "hd", "sd", "full hd", "fullhd", "cam", "hdcam", "ts", "tc",
        "web-dl", "webdl", "webrip", "web-rip", "bluray", "blu-ray", "bdrip", "brrip",
        "hdtv", "dvdrip", "remux", "x264", "x265", "h264", "h265", "hevc", "avc", "av1",
        "aac", "ac3", "eac3", "dts", "ddp", "dd5 1", "atmos", "flac", "mp3", "m4a",
        "wav", "ogg", "opus", "mp4", "mkv", "avi", "mov", "webm", "wmv", "m3u8", "hls",
        "drive", "google drive", "sub", "nosub", "raw", "vod", "live", "iptv", "rss",
        "opds", "lrc", "elrc", "srt", "ass", "ssa", "vtt", "cbz", "cbr", "pdf", "epub",
        "full", "tap", "part", "ep", "episode", "season", "phim", "cinema", "movie",
        "movies", "music", "nhac", "manga", "truyen", "novel", "uncut", "extended",
        "repack", "proper", "10bit", "8bit", "hdr", "hdr10", "dv", "dolby vision"
    ]

    private static let cinemaDisplayMap: [String: String] = [
        "action": "Hành động",
        "hanh dong": "Hành động",
        "adventure": "Phiêu lưu",
        "phieu luu": "Phiêu lưu",
        "romance": "Tình cảm",
        "tinh cam": "Tình cảm",
        "lang man": "Tình cảm",
        "comedy": "Hài hước",
        "hai huoc": "Hài hước",
        "hai": "Hài hước",
        "drama": "Chính kịch",
        "chinh kich": "Chính kịch",
        "tam ly tinh cam": "Tình cảm",
        "fantasy": "Giả tưởng",
        "gia tuong": "Giả tưởng",
        "huyen huyen": "Huyền huyễn",
        "ky ao": "Kỳ ảo",
        "horror": "Kinh dị",
        "kinh di": "Kinh dị",
        "mystery": "Bí ẩn",
        "bi an": "Bí ẩn",
        "trinh tham": "Trinh thám",
        "detective": "Trinh thám",
        "sci fi": "Khoa học viễn tưởng",
        "science fiction": "Khoa học viễn tưởng",
        "vien tuong": "Khoa học viễn tưởng",
        "khoa hoc vien tuong": "Khoa học viễn tưởng",
        "khoa huyen": "Khoa học viễn tưởng",
        "psychological": "Tâm lý",
        "tam ly": "Tâm lý",
        "school life": "Học đường",
        "hoc duong": "Học đường",
        "sports": "Thể thao",
        "sport": "Thể thao",
        "the thao": "Thể thao",
        "historical": "Lịch sử",
        "history": "Lịch sử",
        "lich su": "Lịch sử",
        "co trang": "Cổ trang",
        "costume": "Cổ trang",
        "supernatural": "Siêu nhiên",
        "sieu nhien": "Siêu nhiên",
        "martial arts": "Võ thuật",
        "vo thuat": "Võ thuật",
        "kiem hiep": "Kiếm hiệp",
        "isekai": "Xuyên không",
        "xuyen khong": "Xuyên không",
        "animation": "Hoạt hình",
        "hoat hinh": "Hoạt hình",
        "anime": "Anime",
        "thriller": "Giật gân",
        "giat gan": "Giật gân",
        "crime": "Hình sự",
        "hinh su": "Hình sự",
        "toi pham": "Hình sự",
        "family": "Gia đình",
        "gia dinh": "Gia đình",
        "documentary": "Tài liệu",
        "tai lieu": "Tài liệu",
        "war": "Chiến tranh",
        "chien tranh": "Chiến tranh",
        "music": "Âm nhạc",
        "am nhac": "Âm nhạc",
        "musical": "Âm nhạc",
        "biography": "Tiểu sử",
        "tieu su": "Tiểu sử",
        "western": "Viễn tây",
        "vien tay": "Viễn tây",
        "mythology": "Thần thoại",
        "than thoai": "Thần thoại",
        "k drama": "K-Drama",
        "kdrama": "K-Drama",
        "han quoc": "Hàn Quốc",
        "south korea": "Hàn Quốc",
        "korea": "Hàn Quốc",
        "nhat ban": "Nhật Bản",
        "japan": "Nhật Bản",
        "trung quoc": "Trung Quốc",
        "china": "Trung Quốc",
        "au my": "Âu Mỹ",
        "us uk": "Âu Mỹ",
        "usa": "Âu Mỹ",
        "united states": "Âu Mỹ",
        "viet nam": "Việt Nam",
        "vietnam": "Việt Nam",
        "thai lan": "Thái Lan",
        "thailand": "Thái Lan",
        "dai loan": "Đài Loan",
        "taiwan": "Đài Loan",
        "hong kong": "Hồng Kông",
        "hong kong tvb": "Hồng Kông",
        "phim bo": "Phim bộ",
        "series": "Phim bộ",
        "tv series": "Phim bộ",
        "tv show": "TV Shows",
        "tv shows": "TV Shows",
        "phim le": "Phim lẻ",
        "chieu rap": "Chiếu rạp",
        "theatrical": "Chiếu rạp",
        "vietsub": "Vietsub",
        "thuyet minh": "Thuyết minh",
        "long tieng": "Lồng tiếng",
        "kids": "Thiếu nhi",
        "thieu nhi": "Thiếu nhi"
    ]

    static func isNoiseTag(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if lower.isEmpty { return true }
        if lower.hasPrefix("up:") || lower.hasPrefix("epg:") || lower.hasPrefix("ch:") || lower.hasPrefix("series:") {
            return true
        }
        let folded = GenreSlugHelper.fold(raw).replacingOccurrences(of: "-", with: " ")
        if folded.isEmpty || folded.count <= 1 { return true }
        if noiseTokens.contains(folded) || noiseTokens.contains(lower) { return true }
        // Pure digits (e.g. "2024", "12", "1080")
        if folded.allSatisfy({ $0.isNumber || $0 == " " }) { return true }
        // Resolution patterns like 1920x1080 or e01 / s01 / ep12
        if folded.hasPrefix("s0") || folded.hasPrefix("e0"), folded.dropFirst(2).allSatisfy(\.isNumber) {
            return true
        }
        return false
    }

    static func splitTokens(_ raw: String) -> [String] {
        guard !raw.isEmpty else { return [] }
        let normalizedSep = raw
            .replacingOccurrences(of: "|", with: ",")
            .replacingOccurrences(of: "/", with: ",")
            .replacingOccurrences(of: ";", with: ",")
            .replacingOccurrences(of: "·", with: ",")
            .replacingOccurrences(of: "•", with: ",")
            .replacingOccurrences(of: "、", with: ",")
        return normalizedSep
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    static func normalize(_ raw: String, kind: MediaKind = .cinema) -> String? {
        let trimmed = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "[](){}#•·-")))
        guard !trimmed.isEmpty, !isNoiseTag(trimmed) else { return nil }
        let folded = GenreSlugHelper.fold(trimmed).replacingOccurrences(of: "-", with: " ")
        if (kind == .cinema || kind == .shortFilm), let mapped = cinemaDisplayMap[folded] {
            return mapped
        }
        if let mapped = cinemaDisplayMap[folded], (folded.contains("hanh") || folded.contains("tinh") || folded.contains("kinh") || folded.contains("hai") || folded.contains("phieu") || folded.contains("gia") || folded.contains("vo") || folded.contains("lich") || folded.contains("co ")) {
            return mapped
        }
        if trimmed == trimmed.lowercased() || trimmed.contains("-") || trimmed.contains("_") {
            let spaced = trimmed.replacingOccurrences(of: "-", with: " ").replacingOccurrences(of: "_", with: " ")
            return spaced.localizedCapitalized
        }
        return trimmed
    }

    static func enrichCinemaGenres(
        baseGenres: [String],
        rawTags: [String] = [],
        country: String? = nil,
        typeFacet: String? = nil,
        badge: String? = nil,
        kind: MediaKind = .cinema
    ) -> [String] {
        var result: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            for tok in splitTokens(raw) {
                guard let clean = normalize(tok, kind: kind) else { continue }
                let k = GenreSlugHelper.canonicalKey(clean)
                guard !k.isEmpty, seen.insert(k).inserted else { continue }
                result.append(clean)
            }
        }
        for g in baseGenres { add(g) }
        for t in rawTags { add(t) }
        if result.count < 4, let country, !country.isEmpty {
            add(country)
        }
        if result.count < 4, let typeFacet, !typeFacet.isEmpty {
            add(typeFacet)
        }
        if result.count < 3, let badge, !badge.isEmpty, (kind == .cinema || kind == .shortFilm) {
            let bFold = GenreSlugHelper.fold(badge).replacingOccurrences(of: "-", with: " ")
            if bFold.contains("vietsub") || bFold.contains("thuyet minh") || bFold.contains("long tieng") || bFold.contains("chieu rap") {
                add(badge)
            }
        }
        return Array(result.prefix(16))
    }

    private static let folderPhraseMatchPairs: [(paddedKey: String, rawKey: String, display: String)] = {
        let ambiguousShortKeys: Set<String> = ["hai"]
        return cinemaDisplayMap
            .filter { $0.key.count >= 4 && !ambiguousShortKeys.contains($0.key) }
            .sorted { $0.key.count > $1.key.count }
            .map { (paddedKey: " \($0.key) ", rawKey: $0.key, display: $0.value) }
    }()

    static func extractFromFolderPath(_ folderPath: String, filename: String = "", kind: MediaKind = .cinema) -> [String] {
        var candidates: [String] = []
        func collectBrackets(from raw: String) {
            var cur = ""
            var inBracket = false
            for ch in raw {
                if ch == "[" || ch == "(" {
                    inBracket = true
                    cur = ""
                } else if ch == "]" || ch == ")" {
                    if inBracket && !cur.isEmpty {
                        candidates.append(contentsOf: splitTokens(cur))
                    }
                    inBracket = false
                    cur = ""
                } else if inBracket {
                    cur.append(ch)
                }
            }
        }

        let segments = folderPath.split(separator: "/").map(String.init)
        for seg in segments {
            collectBrackets(from: seg)
            for tok in splitTokens(seg) {
                candidates.append(tok)
            }
        }
        if !filename.isEmpty {
            let stem = (filename as NSString).deletingPathExtension
            collectBrackets(from: stem)
        }

        var out: [String] = []
        var seen = Set<String>()
        func addCanonical(_ display: String) {
            let k = GenreSlugHelper.canonicalKey(display)
            if !k.isEmpty, seen.insert(k).inserted {
                out.append(display)
            }
        }

        for raw in candidates {
            let folded = GenreSlugHelper.fold(raw)
                .replacingOccurrences(of: "-", with: " ")
                .split(whereSeparator: \.isWhitespace)
                .joined(separator: " ")
            guard !folded.isEmpty, !isNoiseTag(raw) else { continue }
            if let exact = cinemaDisplayMap[folded] {
                addCanonical(normalize(exact, kind: kind) ?? exact)
            }
            let padded = " \(folded) "
            for pair in folderPhraseMatchPairs where padded.contains(pair.paddedKey) {
                addCanonical(pair.display)
            }
        }
        return Array(out.prefix(16))
    }
}

/// Lightweight atomic JSON snapshot cache under `Caches/meine-source-snapshots/` powering <10ms instant cold launches,
/// instant browse-tab SWR painting, and remembered CMS/mirror winners across app restarts.
enum SourceDiskSnapshotStore {
    private static let ioQueue = DispatchQueue(label: "meine.source.snapshot.io", qos: .utility)

    private static func baseDirectory(namespace: String) -> URL? {
        guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = caches
            .appendingPathComponent("meine-source-snapshots", isDirectory: true)
            .appendingPathComponent(namespace, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func fileURL(namespace: String, key: String) -> URL? {
        guard let dir = baseDirectory(namespace: namespace) else { return nil }
        return dir.appendingPathComponent("\(StableHash.sha256Hex(of: key)).json")
    }

    private static func writeDirect<T: Encodable>(_ value: T, namespace: String, key: String) {
        guard let url = fileURL(namespace: namespace, key: key),
              let data = try? JSONEncoder().encode(value) else { return }
        try? data.write(to: url, options: .atomic)
    }

    static func read<T: Decodable>(_ type: T.Type, namespace: String, key: String) -> T? {
        ioQueue.sync {
            guard let url = fileURL(namespace: namespace, key: key),
                  let data = try? Data(contentsOf: url) else {
                return nil
            }
            return try? JSONDecoder().decode(T.self, from: data)
        }
    }

    static func writeSync<T: Encodable>(_ value: T, namespace: String, key: String) {
        ioQueue.sync {
            writeDirect(value, namespace: namespace, key: key)
        }
    }

    static func writeAsync<T: Encodable & Sendable>(_ value: T, namespace: String, key: String) {
        ioQueue.async {
            writeDirect(value, namespace: namespace, key: key)
        }
    }

    static func remove(namespace: String, key: String) {
        ioQueue.sync {
            guard let url = fileURL(namespace: namespace, key: key) else { return }
            try? FileManager.default.removeItem(at: url)
        }
    }

    static func clearNamespace(_ namespace: String) {
        ioQueue.sync {
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
            let dir = caches
                .appendingPathComponent("meine-source-snapshots", isDirectory: true)
                .appendingPathComponent(namespace, isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
        }
    }

    static func clearAll() {
        ioQueue.sync {
            guard let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first else { return }
            let dir = caches.appendingPathComponent("meine-source-snapshots", isDirectory: true)
            try? FileManager.default.removeItem(at: dir)
        }
    }
}

actor WorkDetailCache {
    static let shared = WorkDetailCache()

    private struct DiskEntry: Codable, Sendable {
        var work: CatalogWork
        var expiresAt: Date
    }

    private var entries: [String: (work: CatalogWork, expiresAt: Date)] = [:]
    private var inFlight: [String: Task<CatalogWork?, Never>] = [:]
    private let ttl: TimeInterval = 10 * 60
    private let diskTTL: TimeInterval = 30 * 60
    private let diskNamespace = "work-detail"

    func get(_ key: String) -> CatalogWork? {
        let now = Date()
        if let hit = entries[key] {
            if hit.expiresAt > now {
                return hit.work
            }
            entries.removeValue(forKey: key)
        }
        if let disk = SourceDiskSnapshotStore.read(DiskEntry.self, namespace: diskNamespace, key: key) {
            if disk.expiresAt > now {
                entries[key] = (disk.work, min(disk.expiresAt, now.addingTimeInterval(ttl)))
                return disk.work
            }
            SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: key)
        }
        return nil
    }

    func set(_ key: String, work: CatalogWork, persistSync: Bool = false) {
        let now = Date()
        if entries.count > 160 {
            entries = entries.filter { $0.value.expiresAt > now }
        }
        entries[key] = (work, now.addingTimeInterval(ttl))
        let diskEntry = DiskEntry(work: work, expiresAt: now.addingTimeInterval(diskTTL))
        if persistSync {
            SourceDiskSnapshotStore.writeSync(diskEntry, namespace: diskNamespace, key: key)
        } else {
            SourceDiskSnapshotStore.writeAsync(diskEntry, namespace: diskNamespace, key: key)
        }
    }

    func resolveOrJoin(_ key: String, forceRefresh: Bool = false, loader: @Sendable @escaping () async -> CatalogWork?) async -> CatalogWork? {
        if !forceRefresh, let hit = get(key) { return hit }
        if !forceRefresh, let existing = inFlight[key] { return await existing.value }
        let task = Task<CatalogWork?, Never> { await loader() }
        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        if let result { set(key, work: result) }
        return result
    }

    func clearAll() {
        entries.removeAll()
        for t in inFlight.values { t.cancel() }
        inFlight.removeAll()
        SourceDiskSnapshotStore.clearNamespace(diskNamespace)
    }
}

actor MangaChapterPageCache {
    static let shared = MangaChapterPageCache()
    private var entries: [String: (pages: [String], expiresAt: Date)] = [:]
    private var inFlight: [String: Task<[String], Never>] = [:]
    private let ttl: TimeInterval = 9 * 60

    func get(_ key: String) -> [String]? {
        guard let hit = entries[key], hit.expiresAt > Date() else {
            entries.removeValue(forKey: key)
            return nil
        }
        return hit.pages
    }

    func set(_ key: String, pages: [String]) {
        guard !pages.isEmpty else { return }
        if entries.count > 200 {
            let now = Date()
            entries = entries.filter { $0.value.expiresAt > now }
        }
        entries[key] = (pages, Date().addingTimeInterval(ttl))
    }

    /// Coalesces overlapping chapter page-list fetches (e.g. WorkDetailView pre-warm + MangaReaderView tap) into 1 single network call!
    func resolveOrJoin(_ key: String, loader: @Sendable @escaping () async -> [String]) async -> [String] {
        if let hit = get(key) { return hit }
        if let existing = inFlight[key] { return await existing.value }
        let task = Task<[String], Never> { await loader() }
        inFlight[key] = task
        let pages = await task.value
        inFlight.removeValue(forKey: key)
        if !pages.isEmpty { set(key, pages: pages) }
        return pages
    }

    func invalidate(_ key: String) {
        entries.removeValue(forKey: key)
    }

    func clearAll() {
        entries.removeAll()
        for t in inFlight.values { t.cancel() }
        inFlight.removeAll()
    }
}

actor WPMangaPatternCache {
    static let shared = WPMangaPatternCache()

    private struct DiskPatternEntry: Codable, Sendable {
        var base: String
        var patternIndex: Int
        var expiresAt: Date
    }

    private var entries: [String: DiskPatternEntry] = [:]
    private var loadedFromDisk = false
    private let ttl: TimeInterval = 72 * 3600
    private let diskNamespace = "wp-pattern"
    private let diskKey = "winners"

    private func ensureLoaded() {
        guard !loadedFromDisk else { return }
        loadedFromDisk = true
        if let disk = SourceDiskSnapshotStore.read([String: DiskPatternEntry].self, namespace: diskNamespace, key: diskKey) {
            let now = Date()
            entries = disk.filter { $0.value.expiresAt > now }
        }
    }

    func winner(forBases bases: [String], mode: String) -> (base: String, patternIndex: Int)? {
        ensureLoaded()
        let now = Date()
        for base in bases {
            let key = "\(base)|\(mode)"
            if let hit = entries[key], hit.expiresAt > now {
                return (hit.base, hit.patternIndex)
            }
        }
        return nil
    }

    func record(base: String, mode: String, patternIndex: Int) {
        ensureLoaded()
        let now = Date()
        entries["\(base)|\(mode)"] = DiskPatternEntry(base: base, patternIndex: patternIndex, expiresAt: now.addingTimeInterval(ttl))
        if entries.count > 240 {
            entries = entries.filter { $0.value.expiresAt > now }
        }
        SourceDiskSnapshotStore.writeAsync(entries, namespace: diskNamespace, key: diskKey)
    }

    func invalidate(base: String, mode: String) {
        ensureLoaded()
        entries.removeValue(forKey: "\(base)|\(mode)")
        SourceDiskSnapshotStore.writeAsync(entries, namespace: diskNamespace, key: diskKey)
    }

    func clearAll() {
        entries.removeAll()
        loadedFromDisk = true
        SourceDiskSnapshotStore.clearNamespace(diskNamespace)
    }
}

actor SourceGenreCache {
    static let shared = SourceGenreCache()

    private struct DiskGenres: Codable, Sendable {
        var genres: [SourceGenre]
        var expiresAt: Date
    }

    private var entries: [String: (genres: [SourceGenre], expiresAt: Date)] = [:]
    private let ttl: TimeInterval = 24 * 3600
    private let diskNamespace = "source-genres"

    func get(_ sourceID: String) -> [SourceGenre]? {
        let now = Date()
        if let hit = entries[sourceID] {
            if hit.expiresAt > now {
                return hit.genres
            }
            entries.removeValue(forKey: sourceID)
        }
        if let disk = SourceDiskSnapshotStore.read(DiskGenres.self, namespace: diskNamespace, key: sourceID) {
            if disk.expiresAt > now, !disk.genres.isEmpty {
                entries[sourceID] = (disk.genres, disk.expiresAt)
                return disk.genres
            }
            SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: sourceID)
        }
        return nil
    }

    func set(_ sourceID: String, genres: [SourceGenre]) {
        guard !genres.isEmpty else { return }
        let exp = Date().addingTimeInterval(ttl)
        entries[sourceID] = (genres, exp)
        SourceDiskSnapshotStore.writeAsync(DiskGenres(genres: genres, expiresAt: exp), namespace: diskNamespace, key: sourceID)
    }

    func clear(sourceID: String) {
        let prefix = "\(sourceID)|"
        entries = entries.filter { $0.key != sourceID && !$0.key.hasPrefix(prefix) }
        SourceDiskSnapshotStore.clearNamespace(diskNamespace)
    }

    func clearAll() {
        entries.removeAll()
        SourceDiskSnapshotStore.clearNamespace(diskNamespace)
    }
}

/// Persistent Stale-While-Revalidate cache for Browse Tabs (`Phổ biến` / `Mới nhất` / `Thể loại`) plus predictive Page `N+1` prefetch,
/// giving <5ms instant cold-launch & tab switching with zero blank flash!
actor BrowsePageCache {
    static let shared = BrowsePageCache()

    struct CachedPage: Codable, Sendable {
        var items: [CatalogItem]
        var works: [CatalogWork]
        var hasNextPage: Bool
        var fetchedAt: Date
    }

    private struct PrefetchedSlice: Sendable {
        var result: CatalogPageResult
        var fetchedAt: Date
    }

    private var entries: [String: CachedPage] = [:]
    private var prefetchedPages: [String: PrefetchedSlice] = [:]
    private var keyIndexBySource: [String: Set<String>] = [:]
    private let softTTL: TimeInterval = 5 * 60
    private let hardTTL: TimeInterval = 30 * 60
    private let diskHardTTL: TimeInterval = 24 * 3600
    private let prefetchTTL: TimeInterval = 3 * 60
    private let diskNamespace = "browse-page"

    static func cacheKey(sourceID: String, upstreamID: String? = nil, sort: SourceBrowseSort, genreSlug: String?) -> String {
        "\(sourceID)|\(upstreamID ?? "")|\(sort.rawValue)|\(genreSlug ?? "")"
    }

    static func prefetchKey(sourceID: String, upstreamID: String? = nil, sort: SourceBrowseSort, genreSlug: String?, page: Int) -> String {
        "\(cacheKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug))|p\(page)"
    }

    func get(sourceID: String, upstreamID: String? = nil, sort: SourceBrowseSort, genreSlug: String?) -> (page: CachedPage, isStale: Bool)? {
        let key = Self.cacheKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug)
        let now = Date()
        if let hit = entries[key] {
            let age = now.timeIntervalSince(hit.fetchedAt)
            if age <= hardTTL {
                return (hit, age > softTTL)
            }
            entries.removeValue(forKey: key)
        }
        if let disk = SourceDiskSnapshotStore.read(CachedPage.self, namespace: diskNamespace, key: key),
           !disk.items.isEmpty {
            let age = now.timeIntervalSince(disk.fetchedAt)
            if age <= diskHardTTL {
                entries[key] = disk
                keyIndexBySource[sourceID, default: []].insert(key)
                return (disk, age > softTTL)
            }
            SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: key)
        }
        return nil
    }

    func set(
        sourceID: String,
        upstreamID: String? = nil,
        sort: SourceBrowseSort,
        genreSlug: String?,
        items: [CatalogItem],
        works: [CatalogWork],
        hasNextPage: Bool,
        persistSync: Bool = false
    ) {
        guard !items.isEmpty else { return }
        if entries.count > 80 {
            let cutoff = Date().addingTimeInterval(-hardTTL)
            entries = entries.filter { $0.value.fetchedAt > cutoff }
        }
        let key = Self.cacheKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug)
        let page = CachedPage(items: items, works: works, hasNextPage: hasNextPage, fetchedAt: Date())
        entries[key] = page
        keyIndexBySource[sourceID, default: []].insert(key)
        if persistSync {
            SourceDiskSnapshotStore.writeSync(page, namespace: diskNamespace, key: key)
        } else {
            SourceDiskSnapshotStore.writeAsync(page, namespace: diskNamespace, key: key)
        }
    }

    func storePrefetchedPage(
        sourceID: String,
        upstreamID: String? = nil,
        sort: SourceBrowseSort,
        genreSlug: String?,
        page: Int,
        result: CatalogPageResult
    ) {
        guard !result.items.isEmpty else { return }
        let now = Date()
        if prefetchedPages.count > 24 {
            prefetchedPages = prefetchedPages.filter { now.timeIntervalSince($0.value.fetchedAt) <= prefetchTTL }
        }
        let pKey = Self.prefetchKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug, page: page)
        prefetchedPages[pKey] = PrefetchedSlice(result: result, fetchedAt: now)
    }

    func takePrefetchedPage(
        sourceID: String,
        upstreamID: String? = nil,
        sort: SourceBrowseSort,
        genreSlug: String?,
        page: Int
    ) -> CatalogPageResult? {
        let pKey = Self.prefetchKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug, page: page)
        guard let slice = prefetchedPages.removeValue(forKey: pKey) else { return nil }
        guard Date().timeIntervalSince(slice.fetchedAt) <= prefetchTTL else { return nil }
        return slice.result
    }

    func hasPrefetchedPage(
        sourceID: String,
        upstreamID: String? = nil,
        sort: SourceBrowseSort,
        genreSlug: String?,
        page: Int
    ) -> Bool {
        let pKey = Self.prefetchKey(sourceID: sourceID, upstreamID: upstreamID, sort: sort, genreSlug: genreSlug, page: page)
        guard let slice = prefetchedPages[pKey] else { return false }
        return Date().timeIntervalSince(slice.fetchedAt) <= prefetchTTL
    }

    /// Evicts in-memory entries only (useful for deterministic disk-snapshot verification tests).
    func clearMemoryOnly() {
        entries.removeAll()
        prefetchedPages.removeAll()
    }

    func clear(sourceID: String) {
        let prefix = "\(sourceID)|"
        entries = entries.filter { !$0.key.hasPrefix(prefix) }
        prefetchedPages = prefetchedPages.filter { !$0.key.hasPrefix(prefix) }
        if let keys = keyIndexBySource.removeValue(forKey: sourceID), !keys.isEmpty {
            for k in keys {
                SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: k)
            }
        } else {
            // After app relaunch, keyIndexBySource is empty so disk files could survive stale unless cleared!
            SourceDiskSnapshotStore.clearNamespace(diskNamespace)
        }
    }

    func clearAll() {
        entries.removeAll()
        prefetchedPages.removeAll()
        keyIndexBySource.removeAll()
        SourceDiskSnapshotStore.clearNamespace(diskNamespace)
    }
}

actor MirrorFailoverCache {
    static let shared = MirrorFailoverCache()

    private struct Entry: Sendable {
        var healthyURL: URL
        var expiresAt: Date
    }

    private var entries: [String: Entry] = [:]
    private let ttl: TimeInterval = 12 * 60 // 12-minute TTL (consensus P4/F2: media/catalog only)

    private static func key(for primary: URL) -> String {
        let host = primary.host?.lowercased() ?? "local"
        return "\(primary.scheme?.lowercased() ?? "https")://\(host)\(primary.path)"
    }

    func preferredOrder(primary: URL, mirrors: [URL]) -> [URL] {
        var chain = [primary]
        for m in mirrors where !chain.contains(m) {
            chain.append(m)
        }
        let k = Self.key(for: primary)
        let now = Date()
        if let hit = entries[k], hit.expiresAt > now, let idx = chain.firstIndex(of: hit.healthyURL), idx > 0 {
            chain.remove(at: idx)
            chain.insert(hit.healthyURL, at: 0)
        } else if let hit = entries[k], hit.expiresAt <= now {
            entries.removeValue(forKey: k)
        }
        return chain
    }

    func recordHealthy(_ healthy: URL, forPrimary primary: URL) {
        let k = Self.key(for: primary)
        entries[k] = Entry(healthyURL: healthy, expiresAt: Date().addingTimeInterval(ttl))
        if entries.count > 256 {
            let now = Date()
            entries = entries.filter { $0.value.expiresAt > now }
        }
    }

    func invalidate(forPrimary primary: URL) {
        entries.removeValue(forKey: Self.key(for: primary))
    }

    func preferredStringBase(primary: String, candidates: [String]) -> String? {
        guard let pURL = URL(string: primary) else { return nil }
        let k = Self.key(for: pURL)
        let now = Date()
        guard let hit = entries[k], hit.expiresAt > now else {
            entries.removeValue(forKey: k)
            return nil
        }
        let s = hit.healthyURL.absoluteString
        return candidates.contains(s) ? s : nil
    }

    func recordHealthyBase(_ base: String, forPrimary primary: String) {
        guard let pURL = URL(string: primary), let hURL = URL(string: base) else { return }
        recordHealthy(hURL, forPrimary: pURL)
    }

    func invalidateBase(_ base: String, forPrimary primary: String) {
        guard let pURL = URL(string: primary) else { return }
        let k = Self.key(for: pURL)
        if entries[k]?.healthyURL.absoluteString == base {
            entries.removeValue(forKey: k)
        }
    }

    func clearAll() {
        entries.removeAll()
    }
}

actor CuuTruyenMirrorCache {
    static let shared = CuuTruyenMirrorCache()

    private struct DiskWinner: Codable, Sendable {
        var base: String
        var expiresAt: Date
    }

    private var cachedWinner: DiskWinner?
    private var loadedFromDisk = false
    private let diskNamespace = "cuutruyen-mirror"
    private let diskKey = "winner"

    private func ensureLoaded() {
        guard !loadedFromDisk else { return }
        loadedFromDisk = true
        if let disk = SourceDiskSnapshotStore.read(DiskWinner.self, namespace: diskNamespace, key: diskKey),
           disk.expiresAt > Date() {
            cachedWinner = disk
        }
    }

    func winner(for candidates: [String]) -> String? {
        ensureLoaded()
        guard let hit = cachedWinner, hit.expiresAt > Date(), candidates.contains(hit.base) else {
            return nil
        }
        return hit.base
    }

    func recordWinner(_ base: String) {
        let winner = DiskWinner(base: base, expiresAt: Date().addingTimeInterval(24 * 3600))
        cachedWinner = winner
        loadedFromDisk = true
        SourceDiskSnapshotStore.writeAsync(winner, namespace: diskNamespace, key: diskKey)
    }

    func invalidate(_ base: String) {
        ensureLoaded()
        if cachedWinner?.base == base {
            cachedWinner = nil
            SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: diskKey)
        }
    }

    func clearAll() {
        cachedWinner = nil
        loadedFromDisk = true
        SourceDiskSnapshotStore.remove(namespace: diskNamespace, key: diskKey)
    }
}

actor CuuTruyenGenreCache {
    static let shared = CuuTruyenGenreCache()
    private var cachedGenres: [SourceGenre] = []
    private var expiresAt: Date = .distantPast

    /// Parses Cứu Truyện `/tags/popular` responses whether `data` is a flat array OR an object with `common_tags`/`normal_tags`/`warning_tags` arrays.
    static func parseTags(from json: JSONValue) -> [SourceGenre] {
        var rows: [JSONValue] = []
        if let arr = json["data"]?.array {
            rows = arr
        } else if let obj = json["data"]?.object {
            for key in ["common_tags", "normal_tags", "warning_tags"] {
                if let group = obj[key]?.array {
                    rows.append(contentsOf: group)
                }
            }
            if rows.isEmpty {
                for (_, val) in obj {
                    if let group = val.array {
                        rows.append(contentsOf: group)
                    }
                }
            }
        }
        var parsed: [SourceGenre] = []
        var seen = Set<String>()
        for row in rows {
            guard let name = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
            let slug = row["slug"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? GenreSlugHelper.slugify(name)
            guard !slug.isEmpty, seen.insert(slug).inserted else { continue }
            parsed.append(SourceGenre(id: slug, name: name, slug: slug))
        }
        return parsed
    }

    func genres(for config: JSONValue) async -> [SourceGenre] {
        if !cachedGenres.isEmpty && expiresAt > Date() {
            return cachedGenres
        }
        var bases: [String] = []
        if let primary = config["baseURL"]?.string, !primary.isEmpty {
            let clean = primary.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            bases.append(clean.contains("/api/v2") ? clean : "\(clean)/api/v2")
        }
        for m in config["mirrors"]?.array?.compactMap(\.string) ?? [] {
            let clean = m.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let api = clean.contains("/api/v2") ? clean : "\(clean)/api/v2"
            if !bases.contains(api) { bases.append(api) }
        }
        for fallback in ["https://cuutruyen.net/api/v2", "https://hetcuutruyen.net/api/v2"] where !bases.contains(fallback) {
            bases.append(fallback)
        }
        bases = bases.filter { !$0.contains("cuutruyen.moe") && !$0.contains("cuutruyen5c844.site") }
        for base in bases {
            guard let url = URL(string: "\(base)/tags/popular") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 9.5
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            if let u = URL(string: base), let s = u.scheme, let h = u.host {
                req.setValue("\(s)://\(h)/", forHTTPHeaderField: "Referer")
                req.setValue("\(s)://\(h)", forHTTPHeaderField: "Origin")
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data) else { continue }
            let parsed = Self.parseTags(from: json)
            if !parsed.isEmpty {
                cachedGenres = parsed
                expiresAt = Date().addingTimeInterval(6 * 3600)
                return parsed
            }
        }
        return cachedGenres
    }
}

actor MangaDexTagCache {
    static let shared = MangaDexTagCache()
    private var cachedGenres: [SourceGenre] = []
    private var expiresAt: Date = .distantPast

    func genres(baseURL: String? = nil) async -> [SourceGenre] {
        if !cachedGenres.isEmpty && expiresAt > Date() {
            return cachedGenres
        }
        let apiBase = LiveMangaSourceEngine.normalizedMangaDexAPIBase(baseURL)
        guard let url = URL(string: "\(apiBase)/manga/tag") else { return cachedGenres }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.mangaDexUA, forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let rows = json["data"]?.array else {
            return cachedGenres
        }
        var parsed: [SourceGenre] = []
        for row in rows {
            guard let id = row["id"]?.string, !id.isEmpty,
                  let attrs = row["attributes"],
                  let group = attrs["group"]?.string,
                  group == "genre" || group == "theme" else { continue }
            let nameObj = attrs["name"]?.object ?? [:]
            let name = nameObj["vi"]?.string ?? nameObj["en"]?.string ?? nameObj.values.compactMap(\.string).first ?? ""
            guard !name.isEmpty else { continue }
            parsed.append(SourceGenre(id: id, name: name, slug: GenreSlugHelper.slugify(name)))
        }
        if !parsed.isEmpty {
            cachedGenres = parsed.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            expiresAt = Date().addingTimeInterval(24 * 60 * 60)
        }
        return cachedGenres
    }
}

actor OTruyenGenreCache {
    static let shared = OTruyenGenreCache()
    private var cachedGenres: [SourceGenre] = []
    private var expiresAt: Date = .distantPast

    func genres() async -> [SourceGenre] {
        if !cachedGenres.isEmpty && expiresAt > Date() {
            return cachedGenres
        }
        guard let url = URL(string: "https://otruyenapi.com/v1/api/the-loai") else { return cachedGenres }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let rows = json["data"]?["items"]?.array else {
            return cachedGenres
        }
        let parsed: [SourceGenre] = rows.compactMap { row in
            guard let name = row["name"]?.string, !name.isEmpty,
                  let slug = row["slug"]?.string, !slug.isEmpty else { return nil }
            return SourceGenre(id: slug, name: name, slug: slug)
        }
        if !parsed.isEmpty {
            cachedGenres = parsed.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            expiresAt = Date().addingTimeInterval(24 * 60 * 60)
        }
        return cachedGenres
    }
}

actor ComickGenreCache {
    static let shared = ComickGenreCache()
    private var cachedGenres: [SourceGenre] = []
    private var expiresAt: Date = .distantPast

    func genres() async -> [SourceGenre] {
        if !cachedGenres.isEmpty && expiresAt > Date() {
            return cachedGenres
        }
        for apiBase in ["https://api.comick.fun", "https://api.comick.io"] {
            guard let url = URL(string: "\(apiBase)/genre/") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("https://comick.io/", forHTTPHeaderField: "Referer")
            req.setValue("https://comick.io", forHTTPHeaderField: "Origin")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let rows = json.array else { continue }
            let parsed: [SourceGenre] = rows.compactMap { row in
                guard let name = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                      let slug = row["slug"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !slug.isEmpty else { return nil }
                return SourceGenre(id: slug, name: name, slug: slug)
            }
            if !parsed.isEmpty {
                cachedGenres = parsed.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
                expiresAt = Date().addingTimeInterval(24 * 60 * 60)
                return cachedGenres
            }
        }
        return cachedGenres
    }
}

actor WPMangaGenreCache {
    static let shared = WPMangaGenreCache()

    private struct Entry: Sendable {
        var genre: SourceGenre
        var urlString: String
    }

    private var byHost: [String: (entries: [Entry], expiresAt: Date)] = [:]
    private let ttl: TimeInterval = 6 * 60 * 60

    private func hostKey(for rawBase: String) -> String {
        URL(string: rawBase)?.host?.lowercased() ?? rawBase.lowercased()
    }

    func ingestHTML(_ html: String, pageURL: URL, rawBase: String) {
        let key = hostKey(for: rawBase)
        if let existing = byHost[key], existing.entries.count >= 6 && existing.expiresAt > Date() {
            return
        }
        let doc = HTMLParser.parse(html, baseURL: pageURL)
        let anchors = doc.select("a[href*='/genre/'], a[href*='/genres/'], a[href*='/the-loai/'], a[href*='/tim-truyen/'], a[href*='/manga-genre/'], a[href*='/genre-'], .genres a[href], .genre-list a[href], .c-genres a[href]")
        guard !anchors.isEmpty else { return }

        let rawHost = URL(string: rawBase)?.host?.lowercased()
        let finalHost = pageURL.host?.lowercased()
        var seenKey = Set<String>()
        var parsed: [Entry] = []
        for a in anchors {
            let rawHref = MediaFolderGrouper.decodeHTMLEntities(a.attr("href")).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawHref.isEmpty, !rawHref.hasPrefix("#"), !rawHref.lowercased().hasPrefix("javascript:"),
                  let absURL = URL(string: rawHref, relativeTo: pageURL)?.absoluteURL else { continue }
            if let linkHost = absURL.host?.lowercased() {
                let matchesFinal = (finalHost == nil || linkHost == finalHost)
                let matchesRaw = (rawHost == nil || linkHost == rawHost)
                if !matchesFinal && !matchesRaw { continue }
            }
            let path = absURL.path.lowercased()
            guard path.contains("/genre") || path.contains("/the-loai") || path.contains("/tim-truyen/") || path.contains("/manga-genre") else { continue }
            let cleanLabel = MediaFolderGrouper.decodeHTMLEntities(a.text().isEmpty ? a.attr("title") : a.text())
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard cleanLabel.count >= 2 && cleanLabel.count <= 36 else { continue }
            let slug = absURL.lastPathComponent.lowercased()
                .replacingOccurrences(of: ".html", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let effectiveSlug = (slug.isEmpty || slug == "genre" || slug == "the-loai" || slug == "tim-truyen" || slug == "genres")
                ? GenreSlugHelper.slugify(cleanLabel)
                : slug
            guard !effectiveSlug.isEmpty, seenKey.insert(effectiveSlug).inserted else { continue }
            parsed.append(Entry(
                genre: SourceGenre(id: effectiveSlug, name: cleanLabel, slug: effectiveSlug),
                urlString: absURL.absoluteString
            ))
        }
        guard parsed.count >= 3 else { return }
        parsed.sort { $0.genre.name.localizedStandardCompare($1.genre.name) == .orderedAscending }
        let exp = Date().addingTimeInterval(ttl)
        byHost[key] = (entries: parsed, expiresAt: exp)
        if let finalHost, finalHost != key {
            byHost[finalHost] = (entries: parsed, expiresAt: exp)
        }
    }

    func genres(for config: JSONValue) async -> [SourceGenre] {
        var bases: [String] = []
        if let primary = config["baseURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !primary.isEmpty {
            bases.append(primary)
        }
        for m in config["mirrors"]?.array?.compactMap(\.string) ?? [] {
            let clean = m.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !clean.isEmpty && !bases.contains(clean) { bases.append(clean) }
        }
        let now = Date()
        for b in bases {
            let k = hostKey(for: b)
            if let hit = byHost[k], !hit.entries.isEmpty, hit.expiresAt > now {
                return hit.entries.map(\.genre)
            }
        }
        if let first = bases.first, let url = URL(string: first) {
            var req = URLRequest(url: url)
            req.timeoutInterval = 6
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("\(first)/", forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                ingestHTML(html, pageURL: resp.url ?? url, rawBase: first)
                let k = hostKey(for: first)
                if let hit = byHost[k], !hit.entries.isEmpty {
                    return hit.entries.map(\.genre)
                }
            }
        }
        return []
    }

    func genreURL(forBase rawBase: String, genre: SourceGenre, page: Int) -> URL? {
        let key = hostKey(for: rawBase)
        guard let entries = byHost[key]?.entries, !entries.isEmpty,
              let hit = entries.first(where: { GenreSlugHelper.matches($0.genre, selected: genre) }) else {
            return nil
        }
        let safePage = max(1, page)
        guard safePage > 1 else { return URL(string: hit.urlString) }
        let raw = hit.urlString
        if raw.contains("page=") {
            if let rx = try? NSRegularExpression(pattern: #"([?&])page=\d+"#),
               let m = rx.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) {
                let prefixChar = (raw as NSString).substring(with: m.range(at: 1))
                let replaced = rx.stringByReplacingMatches(
                    in: raw,
                    range: NSRange(location: 0, length: (raw as NSString).length),
                    withTemplate: "\(prefixChar)page=\(safePage)"
                )
                return URL(string: replaced)
            }
        }
        if (key.contains("truyenqq") || key.contains("truyengg")) && raw.hasSuffix(".html") {
            let stem = String(raw.dropLast(5))
            return URL(string: "\(stem)/trang-\(safePage).html")
        }
        let trimmed = raw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if raw.contains("/manga-genre/") || raw.contains("/genres/") || raw.contains("/genre/") {
            return URL(string: "\(trimmed)/page/\(safePage)/")
        }
        if raw.hasSuffix("/1") {
            return URL(string: String(raw.dropLast(1)) + "\(safePage)")
        }
        let sep = raw.contains("?") ? "&" : "?"
        return URL(string: "\(raw)\(sep)page=\(safePage)")
    }
}

enum LiveMangaSourceEngine {
    static let browserUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    static let mangaDexUA = "Meine/5.18 (iOS)"

    /// Returns a clean non-browser User-Agent for MangaDex API & CDN hosts (preventing MangaDex's `Mozilla/5.0` `/edge/challenge` HTML trap),
    /// and standard mobile Safari User-Agent for regular web CMS sites.
    static func userAgent(for url: URL) -> String {
        let host = (url.host ?? "").lowercased()
        if host == "mangadex.org"
            || host.hasSuffix(".mangadex.org")
            || host == "mangadex.network"
            || host.hasSuffix(".mangadex.network") {
            return mangaDexUA
        }
        return browserUA
    }

    /// Infers the mandatory `Referer` header for well-known Vietnamese manga image CDNs so covers and chapter pages
    /// NEVER return HTTP 403 after cold app restarts (even before `CloudHTTPAuthRegistry` is populated!).
    static func inferredCDNReferer(for url: URL) -> String? {
        let host = (url.host ?? "").lowercased()
        guard !host.isEmpty else { return nil }
        if host.contains("imgdualeo") || host.contains("dualeotruyen") || host.contains("dualeo") {
            return "https://dualeotruyenxm.com/"
        }
        if host.contains("cuutruyen") || host.contains("hetcuutruyen") {
            return "https://cuutruyen.net/"
        }
        if host.contains("truyenvua") || host.contains("hinhhinh") || host.contains("truyenqq") || host.contains("qcdn") || host.contains("tintruyen") {
            return "https://truyenqqko.com/"
        }
        if host.contains("beercloudy") || host.contains("nhattruyen") {
            return "https://nhattruyenqq.com/"
        }
        if host.contains("nettruyen") || host.contains("kcgsbok") || host.contains("cdnntx") || host.contains("ntcdntemp") {
            return "https://nettruyenviet10.com/"
        }
        return nil
    }

    /// Normalizes MangaDex language codes (`vi-VN` -> `vi`, `en-US` -> `en`, `zh-Hant` -> `zh-hk`) so
    /// non-ISO locale strings from imported repos never trigger HTTP 400 Bad Request on `api.mangadex.org`!
    static func normalizedMangaDexLang(_ raw: String) -> String {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: "-")
            .lowercased()
        if clean.isEmpty || clean == "all" || clean == "multi" { return clean }
        switch clean {
        case "zh-hant", "zh-tw", "zh-hk": return "zh-hk"
        case "zh-hans", "zh-cn": return "zh"
        case "pt-br": return "pt-br"
        case "es-la", "es-419", "es-mx": return "es-la"
        case "ja-ro", "ko-ro", "zh-ro": return clean
        default:
            if let dash = clean.firstIndex(of: "-") {
                return String(clean[..<dash])
            }
            return clean
        }
    }

    /// Rewrites dead legacy Cứu Truyện storage hosts (`storage-ct.lrclib.net`, `storage-alpha.cuutruyen.net` — NXDOMAIN)
    /// to the live `storage-bravo.cuutruyen.net` CDN so older chapters load with HTTP 200!
    static func rewriteDeadCuuTruyenCDN(_ rawURL: String) -> String {
        guard !rawURL.isEmpty else { return rawURL }
        var out = rawURL
        for deadHost in ["storage-ct.lrclib.net", "storage-alpha.cuutruyen.net"] {
            if out.lowercased().contains(deadHost) {
                out = out.replacingOccurrences(of: deadHost, with: "storage-bravo.cuutruyen.net", options: [.caseInsensitive])
            }
        }
        return out
    }

    /// Normalizes ANY MangaDex URL (`https://mangadex.org`, `https://api.mangadex.org/manga?limit=24`, etc.)
    /// to the clean REST API origin `https://api.mangadex.org` so API calls NEVER hit `/manga/manga` 404!
    static func normalizedMangaDexAPIBase(_ rawBase: String?) -> String {
        let cleaned = (rawBase ?? "")
            .replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleaned.isEmpty, let url = URL(string: cleaned), let host = url.host?.lowercased() else {
            return "https://api.mangadex.org"
        }
        if host == "mangadex.org" || host == "www.mangadex.org" || host == "m.mangadex.org" || host == "api.mangadex.org" {
            return "https://api.mangadex.org"
        }
        if host.hasSuffix(".mangadex.org") {
            return "https://api.mangadex.org"
        }
        let scheme = url.scheme ?? "https"
        if let port = url.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    /// Normalizes ANY Cứu Truyện URL (`https://cuutruyen.net`, `https://cuutruyen.net/api/v2/home_a?page=1`, etc.)
    /// to clean `<scheme>://<host>/api/v2` so subpaths never double-append `/home_a/home_a` 404!
    static func normalizedCuuTruyenAPIBase(_ rawBase: String?) -> String {
        let cleaned = (rawBase ?? "")
            .replacingOccurrences(of: "{", with: "")
            .replacingOccurrences(of: "}", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleaned.isEmpty, let url = URL(string: cleaned), let host = url.host?.lowercased() else {
            return "https://cuutruyen.net/api/v2"
        }
        let scheme = url.scheme ?? "https"
        if let port = url.port {
            return "\(scheme)://\(host):\(port)/api/v2"
        }
        return "\(scheme)://\(host)/api/v2"
    }

    /// Chooses the MangaDex sort order query parameter that maximizes live readable chapters.
    /// Live benchmark (v5.16): for VI, `order[rating]=desc` + `hasAvailableChapters=true` yields 100% readable VI chapters,
    /// whereas `order[followedCount]=desc` surfaces post-DMCA titles with 0 VI chapters.
    static func mangaDexOrderQueryItem(sort: SourceBrowseSort, lang: String) -> URLQueryItem {
        let normLang = lang.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        switch sort {
        case .popular:
            if normLang == "vi" {
                return URLQueryItem(name: "order[rating]", value: "desc")
            }
            return URLQueryItem(name: "order[followedCount]", value: "desc")
        case .latest:
            return URLQueryItem(name: "order[latestUploadedChapter]", value: "desc")
        }
    }

    private static let stripHTMLRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<[^>]+>"#)
    private static let fastAnchorRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<a\b([^>]*)>(.*?)</a>"#)
    private static let hrefAttrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)\bhref=["']([^"']+)["']"#)
    private static let imgSrcAttrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<img\b[^>]*?(?:data-src|data-original|data-lazy-src|data-cdn|src)=["']([^"']+)["']"#)
    private static let titleAttrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)\b(?:title|alt)=["']([^"']{2,160})["']"#)
    private static let chapterLinkRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<a\b[^>]*href=["']([^"']+)["'][^>]*>(.*?)</a>"#)
    private static let genreAnchorRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<a\b[^>]*href=["'][^"']*(?:manga-genre|the-loai|genre)/[^"']*["'][^>]*>([^<]{2,40})</a>"#)

    private static func stripHTML(_ raw: String) -> String {
        guard raw.contains("<"), let stripHTMLRegex else {
            return MediaFolderGrouper.decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let range = NSRange(location: 0, length: (raw as NSString).length)
        let cleaned = stripHTMLRegex.stringByReplacingMatches(in: raw, range: range, withTemplate: " ")
        return MediaFolderGrouper.decodeHTMLEntities(cleaned).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func fetchCatalog(kind: UpstreamKind, upstreamID: String, config: JSONValue, includeNSFW: Bool = false) async -> (items: [CatalogItem], error: String?) {
        let res = await fetchCatalogPage(kind: kind, upstreamID: upstreamID, config: config, sort: .popular, page: 1, genre: nil, includeNSFW: includeNSFW)
        return (res.items, res.error)
    }

    static func fetchCatalogPage(
        kind: UpstreamKind,
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?,
        genres: [SourceGenre] = [],
        genreMatchAll: Bool = true,
        includeNSFW: Bool = false
    ) async -> CatalogPageResult {
        let effectiveGenres = genres.isEmpty ? (genre.map { [$0] } ?? []) : genres
        let allowNSFW = includeNSFW || (config["includeNSFW"]?.bool == true)
        switch kind {
        case .mangadex:
            return await fetchMangaDexList(
                upstreamID: upstreamID,
                baseURL: config["baseURL"]?.string,
                lang: config["lang"]?.string ?? "vi",
                query: nil,
                sort: sort,
                page: page,
                genres: effectiveGenres,
                matchAll: genreMatchAll,
                includeNSFW: allowNSFW
            )
        case .otruyen:
            var resolvedSlug = effectiveGenres.first?.slug
            if let g = effectiveGenres.first {
                let catalog = await OTruyenGenreCache.shared.genres()
                if let match = catalog.first(where: { GenreSlugHelper.matches($0, selected: g) }) {
                    resolvedSlug = match.slug
                }
            }
            return await fetchOTruyenList(
                upstreamID: upstreamID,
                baseURL: config["baseURL"]?.string,
                query: nil,
                sort: sort,
                page: page,
                genreSlug: resolvedSlug
            )
        case .cuutruyen:
            return await fetchCuuTruyenList(
                upstreamID: upstreamID,
                config: config,
                query: nil,
                sort: sort,
                page: page,
                genre: effectiveGenres.first
            )
        case .wpManga:
            var bases: [String] = []
            if let primary = config["baseURL"]?.string, !primary.isEmpty { bases.append(primary) }
            bases.append(contentsOf: config["mirrors"]?.array?.compactMap(\.string) ?? [])
            if bases.contains(where: { isComickHost($0) }) {
                return await fetchComickList(
                    upstreamID: upstreamID,
                    config: config,
                    query: nil,
                    sort: sort,
                    page: page,
                    genres: effectiveGenres
                )
            }
            return await fetchWPMangaList(
                upstreamID: upstreamID,
                config: config,
                query: nil,
                sort: sort,
                page: page,
                genre: effectiveGenres.first
            )
        default:
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
        }
    }

    static func fetchGenres(kind: UpstreamKind, config: JSONValue) async -> [SourceGenre] {
        switch kind {
        case .mangadex:
            return await MangaDexTagCache.shared.genres(baseURL: config["baseURL"]?.string)
        case .otruyen:
            return await OTruyenGenreCache.shared.genres()
        case .wpManga:
            var bases: [String] = []
            if let primary = config["baseURL"]?.string, !primary.isEmpty { bases.append(primary) }
            bases.append(contentsOf: config["mirrors"]?.array?.compactMap(\.string) ?? [])
            if bases.contains(where: { isComickHost($0) }) {
                let cmk = await ComickGenreCache.shared.genres()
                if !cmk.isEmpty { return cmk }
            }
            // Return ONLY scraped live site genres (empty before first HTML page loads so SourceGenreCache
            // is never poisoned for 12h with unrelated CuuTruyen/English fallback genres).
            return await WPMangaGenreCache.shared.genres(for: config)
        case .cuutruyen:
            let live = await CuuTruyenGenreCache.shared.genres(for: config)
            if !live.isEmpty { return live }
            return [
                "Action", "Adventure", "Comedy", "Drama", "Fantasy",
                "Romance", "Horror", "Mystery", "Slice of Life",
                "School Life", "Psychological", "Historical", "Isekai",
                "Martial Arts", "Supernatural", "Shounen", "Shoujo", "Seinen",
                "Manhwa", "Manhua"
            ].map { SourceGenre(id: GenreSlugHelper.slugify($0), name: $0, slug: GenreSlugHelper.slugify($0)) }
        default:
            return []
        }
    }

    static func search(kind: UpstreamKind, upstreamID: String, config: JSONValue, query: String, includeNSFW: Bool = false) async -> (items: [CatalogItem], error: String?) {
        let allowNSFW = includeNSFW || (config["includeNSFW"]?.bool == true)
        switch kind {
        case .mangadex:
            let res = await fetchMangaDexList(
                upstreamID: upstreamID,
                baseURL: config["baseURL"]?.string,
                lang: config["lang"]?.string ?? "vi",
                query: query,
                sort: .popular,
                page: 1,
                genres: [],
                includeNSFW: allowNSFW
            )
            return (res.items, res.error)
        case .otruyen:
            let res = await fetchOTruyenList(upstreamID: upstreamID, baseURL: config["baseURL"]?.string, query: query, sort: .latest, page: 1, genreSlug: nil)
            return (res.items, res.error)
        case .cuutruyen:
            let res = await fetchCuuTruyenList(upstreamID: upstreamID, config: config, query: query, sort: .latest, page: 1, genre: nil)
            return (res.items, res.error)
        case .wpManga:
            var bases: [String] = []
            if let primary = config["baseURL"]?.string, !primary.isEmpty { bases.append(primary) }
            bases.append(contentsOf: config["mirrors"]?.array?.compactMap(\.string) ?? [])
            if bases.contains(where: { isComickHost($0) }) {
                let res = await fetchComickList(upstreamID: upstreamID, config: config, query: query, sort: .popular, page: 1, genres: [])
                return (res.items, res.error)
            }
            let res = await fetchWPMangaList(upstreamID: upstreamID, config: config, query: query, sort: .latest, page: 1, genre: nil)
            return (res.items, res.error)
        default:
            return ([], nil)
        }
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        if detailSchemeURL.hasPrefix("mangadex://manga/") {
            let rest = String(detailSchemeURL.dropFirst("mangadex://manga/".count))
            let parts = rest.split(separator: "?").map(String.init)
            let mangaID = parts.first ?? ""
            let lang = parts.count > 1 ? parts[1].replacingOccurrences(of: "lang=", with: "") : "vi"
            let mdBase = source.upstreams.first(where: { $0.kind == .mangadex })?.config["baseURL"]?.string
            return await fetchMangaDexDetail(work: work, mangaID: mangaID, lang: lang, baseURL: mdBase)
        }
        if detailSchemeURL.hasPrefix("otruyen://manga/") {
            let slug = String(detailSchemeURL.dropFirst("otruyen://manga/".count))
            let otBase = source.upstreams.first(where: { $0.kind == .otruyen })?.config["baseURL"]?.string
            return await fetchOTruyenDetail(work: work, slug: slug, baseURL: otBase)
        }
        if detailSchemeURL.hasPrefix("cuutruyen://manga/") {
            let rest = String(detailSchemeURL.dropFirst("cuutruyen://manga/".count))
            let parts = rest.split(separator: "|", maxSplits: 1).map(String.init)
            let base = parts.count == 2 ? parts[0] : "https://cuutruyen.net/api/v2"
            let mangaID = parts.last ?? ""
            return await fetchCuuTruyenDetail(work: work, baseAPI: base, mangaID: mangaID)
        }
        if detailSchemeURL.hasPrefix("comick://manga|") {
            let rest = String(detailSchemeURL.dropFirst("comick://manga|".count))
            let parts = rest.split(separator: "|", maxSplits: 2).map(String.init)
            let slug = parts.count > 0 ? parts[0] : ""
            let hid = parts.count > 1 ? parts[1] : slug
            let lang = parts.count > 2 ? parts[2] : "en"
            return await fetchComickDetail(work: work, slug: slug, hid: hid, lang: lang)
        }
        if detailSchemeURL.hasPrefix("wpmanga://manga|") {
            let pageURL = String(detailSchemeURL.dropFirst("wpmanga://manga|".count))
            return await fetchWPMangaDetail(work: work, pageURLString: pageURL, isAnime: false)
        }
        if detailSchemeURL.hasPrefix("wpmanga://anime|") {
            let pageURL = String(detailSchemeURL.dropFirst("wpmanga://anime|".count))
            return await fetchWPMangaDetail(work: work, pageURLString: pageURL, isAnime: true)
        }
        return nil
    }

    // MARK: MangaDex v5 REST API (Fast `.256.jpg` grid thumbnails, >500-chapter pagination, sort & tags)

    private static func fetchMangaDexList(
        upstreamID: String,
        baseURL: String? = nil,
        lang: String,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genres: [SourceGenre],
        matchAll: Bool = true,
        includeNSFW: Bool = false
    ) async -> CatalogPageResult {
        CloudHTTPAuthRegistry.shared.register(host: "uploads.mangadex.org", headers: ["User-Agent": mangaDexUA])
        let apiBase = Self.normalizedMangaDexAPIBase(baseURL)
        let normLang = Self.normalizedMangaDexLang(lang)

        let limit = 24
        let offset = max(0, (max(1, page) - 1) * limit)
        var comps = URLComponents(string: "\(apiBase)/manga")
        var qItems: [URLQueryItem] = [
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset)),
            URLQueryItem(name: "includes[]", value: "cover_art"),
            URLQueryItem(name: "includes[]", value: "author"),
            URLQueryItem(name: "hasAvailableChapters", value: "true"),
            URLQueryItem(name: "contentRating[]", value: "safe"),
            URLQueryItem(name: "contentRating[]", value: "suggestive")
        ]
        if includeNSFW {
            qItems.append(URLQueryItem(name: "contentRating[]", value: "erotica"))
        }
        if !normLang.isEmpty && normLang != "all" && normLang != "multi" {
            qItems.append(URLQueryItem(name: "availableTranslatedLanguage[]", value: normLang))
        }
        if !genres.isEmpty {
            var resolvedTagIDs: [String] = []
            var allTags: [SourceGenre]?
            var unresolvedCount = 0
            for g in genres {
                if g.id.count >= 32 {
                    if !resolvedTagIDs.contains(g.id) { resolvedTagIDs.append(g.id) }
                } else {
                    if allTags == nil {
                        allTags = await MangaDexTagCache.shared.genres(baseURL: baseURL)
                    }
                    if let matched = allTags?.first(where: { GenreSlugHelper.matches($0, selected: g) }) {
                        if !resolvedTagIDs.contains(matched.id) { resolvedTagIDs.append(matched.id) }
                    } else {
                        unresolvedCount += 1
                    }
                }
            }
            // In strict AND mode, if ANY requested genre does not exist on MangaDex, return empty instead of leaking partial matches!
            if resolvedTagIDs.isEmpty || (matchAll && unresolvedCount > 0) {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            for tagID in resolvedTagIDs {
                qItems.append(URLQueryItem(name: "includedTags[]", value: tagID))
            }
            qItems.append(URLQueryItem(name: "includedTagsMode", value: matchAll ? "AND" : "OR"))
        }
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            qItems.append(URLQueryItem(name: "title", value: query))
            qItems.append(URLQueryItem(name: "order[relevance]", value: "desc"))
        } else {
            qItems.append(Self.mangaDexOrderQueryItem(sort: sort, lang: normLang))
        }
        comps?.queryItems = qItems
        guard let url = comps?.url else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "URL MangaDex không hợp lệ.")
        }

        var decodedJSON: JSONValue?
        var lastErrorDetail: String?
        for attempt in 0..<2 {
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue(mangaDexUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            do {
                let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
                guard let http = resp as? HTTPURLResponse else {
                    lastErrorDetail = "Phản hồi không hợp lệ từ MangaDex."
                    break
                }
                if http.statusCode == 429 && attempt == 0 {
                    let retrySec = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0.65
                    try? await Task.sleep(nanoseconds: UInt64(min(max(retrySec, 0.35), 2.0) * 1_000_000_000))
                    continue
                }
                if (200..<300).contains(http.statusCode) {
                    if let parsed = JSONValue.decodeFast(from: data) {
                        decodedJSON = parsed
                    } else {
                        lastErrorDetail = "MangaDex API trả về dữ liệu không phải JSON."
                    }
                } else {
                    lastErrorDetail = "MangaDex API lỗi HTTP \(http.statusCode)."
                }
                break
            } catch {
                lastErrorDetail = "Lỗi mạng MangaDex: \(error.localizedDescription)"
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 350_000_000)
                    continue
                }
                break
            }
        }
        guard let json = decodedJSON,
              let rows = json["data"]?.array else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: lastErrorDetail ?? "Không thể kết nối MangaDex API.")
        }

        let total = json["total"]?.int ?? (offset + rows.count)
        let displayLang = (normLang.isEmpty || normLang == "multi") ? "all" : normLang
        let items: [CatalogItem] = rows.compactMap { row in
            guard let id = row["id"]?.string, !id.isEmpty,
                  let attrs = row["attributes"] else { return nil }
            let titleObj = attrs["title"]?.object ?? [:]
            let altTitles = attrs["altTitles"]?.array ?? []
            var title = titleObj[displayLang]?.string ?? titleObj["en"]?.string ?? titleObj["ja-ro"]?.string ?? titleObj.values.compactMap(\.string).first ?? ""
            if displayLang == "vi", titleObj["vi"] == nil {
                for alt in altTitles {
                    if let vi = alt["vi"]?.string, !vi.isEmpty { title = vi; break }
                }
            }
            guard !title.isEmpty else { return nil }

            let descObj = attrs["description"]?.object ?? [:]
            let synopsis = descObj[displayLang]?.string ?? descObj["en"]?.string ?? descObj.values.compactMap(\.string).first

            var coverFile: String? = nil
            var authorName: String? = nil
            for rel in row["relationships"]?.array ?? [] {
                let rType = rel["type"]?.string
                if rType == "cover_art", let fn = rel["attributes"]?["fileName"]?.string {
                    coverFile = fn
                } else if rType == "author", let an = rel["attributes"]?["name"]?.string {
                    authorName = an
                }
            }
            let coverURL = coverFile.map { "https://uploads.mangadex.org/covers/\(id)/\($0).256.jpg" }
            let backdropURL = coverFile.map { "https://uploads.mangadex.org/covers/\(id)/\($0).512.jpg" }
            let genres = (attrs["tags"]?.array ?? []).compactMap { $0["attributes"]?["name"]?["en"]?.string }
            let year = attrs["year"]?.int.map(String.init)
            let status = attrs["status"]?.string?.capitalized

            return CatalogItem(
                id: "\(upstreamID)-md-\(id)",
                title: title,
                subtitle: authorName ?? "MangaDex (\(displayLang.uppercased()))",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: coverURL,
                backdropURL: backdropURL,
                synopsis: synopsis,
                year: year,
                status: status,
                author: authorName,
                genres: Array(genres.prefix(16)),
                badge: "MD · \(displayLang.uppercased())",
                tags: ["Manga", "MangaDex", displayLang.uppercased()],
                seriesID: "md-\(displayLang)-\(id)",
                seriesTitle: title,
                detailURL: "mangadex://manga/\(id)?lang=\(displayLang)"
            )
        }
        let hasNext = (offset + rows.count) < total && !rows.isEmpty
        return CatalogPageResult(
            items: items,
            hasNextPage: hasNext,
            nextPage: page + 1,
            error: items.isEmpty ? "Không tìm thấy truyện trên MangaDex." : nil
        )
    }

    private static func fetchMangaDexDetail(work: CatalogWork, mangaID: String, lang: String, baseURL: String? = nil) async -> CatalogWork? {
        guard !mangaID.isEmpty else { return nil }
        let apiBase = Self.normalizedMangaDexAPIBase(baseURL)
        let requestedLang = Self.normalizedMangaDexLang(lang)
        let maxChaptersFetch = 2500

        @Sendable
        func fetchFeedPage(offset: Int, feedLang: String) async -> (rows: [JSONValue], total: Int)? {
            var comps = URLComponents(string: "\(apiBase)/manga/\(mangaID)/feed")
            var qItems: [URLQueryItem] = [
                URLQueryItem(name: "limit", value: "500"),
                URLQueryItem(name: "offset", value: String(offset)),
                URLQueryItem(name: "order[volume]", value: "asc"),
                URLQueryItem(name: "order[chapter]", value: "asc"),
                URLQueryItem(name: "includeExternalUrl", value: "0"),
                URLQueryItem(name: "includeEmptyPages", value: "0"),
                URLQueryItem(name: "includeFuturePublishAt", value: "0"),
                URLQueryItem(name: "contentRating[]", value: "safe"),
                URLQueryItem(name: "contentRating[]", value: "suggestive"),
                URLQueryItem(name: "contentRating[]", value: "erotica")
            ]
            let cleanFeedLang = Self.normalizedMangaDexLang(feedLang)
            if !cleanFeedLang.isEmpty && cleanFeedLang != "all" && cleanFeedLang != "multi" {
                qItems.append(URLQueryItem(name: "translatedLanguage[]", value: cleanFeedLang))
            }
            comps?.queryItems = qItems
            guard let url = comps?.url else { return nil }

            for attempt in 0..<2 {
                var req = URLRequest(url: url)
                req.timeoutInterval = 10
                req.setValue(mangaDexUA, forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                      let http = resp as? HTTPURLResponse else { return nil }
                if http.statusCode == 429 && attempt == 0 {
                    let retrySec = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0.65
                    try? await Task.sleep(nanoseconds: UInt64(min(max(retrySec, 0.35), 2.0) * 1_000_000_000))
                    continue
                }
                guard (200..<300).contains(http.statusCode),
                      let json = JSONValue.decodeFast(from: data),
                      let rows = json["data"]?.array else { return nil }
                let total = json["total"]?.int ?? rows.count
                return (rows, total)
            }
            return nil
        }

        func buildChapters(from rows: [JSONValue], fallbackLang: String) -> [CatalogItem] {
            var chapters: [CatalogItem] = []
            var seenChapterNums = Set<String>()
            for (idx, row) in rows.enumerated() {
                guard let cid = row["id"]?.string, let attrs = row["attributes"] else { continue }
                if let ext = attrs["externalUrl"]?.string, !ext.isEmpty { continue }
                let pageCount = attrs["pages"]?.int ?? 0
                if let explicitPages = attrs["pages"]?.int, explicitPages <= 0 { continue }
                let chStr = attrs["chapter"]?.string ?? "\(idx + 1)"
                let rowLang = (attrs["translatedLanguage"]?.string ?? fallbackLang).lowercased()
                let dedupKey = "\(chStr)|\(rowLang)"
                guard seenChapterNums.insert(dedupKey).inserted else { continue }
                let chTitle = attrs["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let label = chTitle.isEmpty ? "Chương \(chStr)" : "Chương \(chStr) · \(chTitle)"
                let epNum = Int(Double(chStr) ?? Double(idx + 1))
                let isFallbackLang = !requestedLang.isEmpty && requestedLang != "all" && requestedLang != "multi" && rowLang != requestedLang
                let langPrefix = isFallbackLang ? "[\(rowLang.uppercased())] · " : ""
                let sub = pageCount > 0 ? "\(langPrefix)\(pageCount) trang · MangaDex" : "\(langPrefix)MangaDex"

                chapters.append(CatalogItem(
                    id: "md-ch-\(cid)",
                    title: label,
                    subtitle: sub,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: work.coverURL,
                    badge: isFallbackLang ? "\(rowLang.uppercased()) · Ch.\(chStr)" : "Ch.\(chStr)",
                    tags: ["Manga"],
                    seriesID: work.id,
                    seriesTitle: work.title,
                    episode: epNum,
                    episodeTotal: rows.count,
                    detailURL: "mangadex://chapter/\(cid)"
                ))
            }
            return chapters
        }

        var langCandidates: [String] = [lang]
        if lang != "en" && lang != "all" { langCandidates.append("en") }
        if lang != "all" { langCandidates.append("all") }

        var chapters: [CatalogItem] = []
        for candidateLang in langCandidates {
            guard let firstPage = await fetchFeedPage(offset: 0, feedLang: candidateLang),
                  !firstPage.rows.isEmpty else { continue }
            var allRows = firstPage.rows
            let total = min(firstPage.total, maxChaptersFetch)
            if firstPage.rows.count >= 500 && total > 500 {
                let remainingOffsets = stride(from: 500, to: total, by: 500).map { $0 }
                // Throttled (max 2 concurrent) to prevent MangaDex HTTP 429 rate-limits on long series
                var extraPages: [(Int, [JSONValue])] = []
                for chunkStart in stride(from: 0, to: remainingOffsets.count, by: 2) {
                    let slice = Array(remainingOffsets[chunkStart..<min(chunkStart + 2, remainingOffsets.count)])
                    let chunkOut: [(Int, [JSONValue])] = await withTaskGroup(of: (Int, [JSONValue]).self) { group in
                        for off in slice {
                            group.addTask {
                                let res = await fetchFeedPage(offset: off, feedLang: candidateLang)
                                return (off, res?.rows ?? [])
                            }
                        }
                        var buf: [(Int, [JSONValue])] = []
                        for await pair in group { buf.append(pair) }
                        return buf
                    }
                    extraPages.append(contentsOf: chunkOut)
                }
                for (_, rows) in extraPages.sorted(by: { $0.0 < $1.0 }) {
                    allRows.append(contentsOf: rows)
                }
            }
            chapters = buildChapters(from: allRows, fallbackLang: candidateLang)
            if !chapters.isEmpty { break }
        }

        guard !chapters.isEmpty else { return nil }
        var updated = work
        updated.episodes = chapters
        return updated
    }

    // MARK: OTruyen Vietnamese Manga REST API

    private static func normalizedOTruyenOrigin(_ rawBase: String?) -> String {
        let trimmed = (rawBase ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !trimmed.isEmpty, let u = URL(string: trimmed), let scheme = u.scheme, let host = u.host else {
            return "https://otruyenapi.com"
        }
        return "\(scheme)://\(host)"
    }

    private static func fetchOTruyenList(
        upstreamID: String,
        baseURL: String? = nil,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genreSlug: String?
    ) async -> CatalogPageResult {
        let safePage = max(1, page)
        let origin = normalizedOTruyenOrigin(baseURL)
        let endpoint: String
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            endpoint = "\(origin)/v1/api/tim-kiem?keyword=\(encoded)&page=\(safePage)"
        } else if let genreSlug, !genreSlug.isEmpty,
                  let encoded = genreSlug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            endpoint = "\(origin)/v1/api/the-loai/\(encoded)?page=\(safePage)"
        } else {
            let listSlug = sort == .popular ? "dang-phat-hanh" : "truyen-moi"
            endpoint = "\(origin)/v1/api/danh-sach/\(listSlug)?page=\(safePage)"
        }
        guard let url = URL(string: endpoint) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: safePage, error: "URL OTruyen không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let rows = json["data"]?["items"]?.array else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: safePage, error: "Máy chủ OTruyen API hiện không khả dụng (404/tạm ngưng).")
        }

        let cdnBase = (json["data"]?["APP_DOMAIN_CDN_IMAGE"]?.string ?? "https://img.otruyenapi.com")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let items: [CatalogItem] = rows.compactMap { row in
            guard let name = row["name"]?.string, !name.isEmpty,
                  let slug = row["slug"]?.string, !slug.isEmpty else { return nil }
            let thumb = row["thumb_url"]?.string
            let coverURL: String? = thumb.map { t in
                if t.hasPrefix("http://") || t.hasPrefix("https://") { return t }
                let cleanPath = t.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if cleanPath.hasPrefix("uploads/") { return "\(cdnBase)/\(cleanPath)" }
                return "\(cdnBase)/uploads/comics/\(cleanPath)"
            }
            let genres = (row["category"]?.array ?? []).compactMap { $0["name"]?.string }
            let latestChap = row["chaptersLatest"]?.array?.first?["chapter_name"]?.string
            let badge = latestChap.map { "Ch.\($0)" } ?? "VI"

            return CatalogItem(
                id: "\(upstreamID)-ot-\(slug)",
                title: name,
                subtitle: genres.prefix(2).joined(separator: " · ").isEmpty ? "OTruyen (VI)" : genres.prefix(2).joined(separator: " · "),
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: coverURL,
                status: row["status"]?.string?.capitalized,
                genres: Array(genres.prefix(6)),
                badge: badge,
                tags: ["Manga", "OTruyen", "VI"],
                seriesID: "ot-\(slug)",
                seriesTitle: name,
                detailURL: "otruyen://manga/\(slug)"
            )
        }
        let totalItems = json["data"]?["params"]?["pagination"]?["totalItems"]?.int ?? 0
        let perPage = max(1, json["data"]?["params"]?["pagination"]?["totalItemsPerPage"]?.int ?? 24)
        let hasNext = totalItems > 0 ? (safePage * perPage < totalItems) : (items.count >= 20)
        return CatalogPageResult(
            items: items,
            hasNextPage: hasNext,
            nextPage: safePage + 1,
            error: items.isEmpty ? "Không tìm thấy truyện trên OTruyen." : nil
        )
    }

    private static func fetchOTruyenDetail(work: CatalogWork, slug: String, baseURL: String? = nil) async -> CatalogWork? {
        guard !slug.isEmpty else { return nil }
        let origin = normalizedOTruyenOrigin(baseURL)
        let encSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? slug
        guard let url = URL(string: "\(origin)/v1/api/truyen-tranh/\(encSlug)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let item = json["data"]?["item"] else { return nil }

        var updated = work
        if let content = item["content"]?.string, !content.isEmpty {
            updated.synopsis = stripHTML(content)
        }
        if let authors = item["author"]?.array?.compactMap(\.string).filter({ !$0.isEmpty }), !authors.isEmpty {
            updated.author = authors.joined(separator: ", ")
        }
        let genres = (item["category"]?.array ?? []).compactMap { $0["name"]?.string }
        if !genres.isEmpty { updated.genres = genres }

        var chapters: [CatalogItem] = []
        if let servers = item["chapters"]?.array {
            for server in servers {
                let serverRows = server["server_data"]?.array ?? []
                var serverChapters: [CatalogItem] = []
                for (idx, row) in serverRows.enumerated() {
                    guard let apiData = row["chapter_api_data"]?.string, !apiData.isEmpty else { continue }
                    let chName = row["chapter_name"]?.string ?? "\(idx + 1)"
                    let chTitle = row["chapter_title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                    let display = chTitle.isEmpty ? "Chương \(chName)" : "Chương \(chName) · \(chTitle)"
                    let epNum = Int(Double(chName) ?? Double(idx + 1))
                    serverChapters.append(CatalogItem(
                        id: "ot-\(slug)-ch-\(chName)-\(idx)",
                        title: display,
                        subtitle: "OTruyen",
                        kind: .manga,
                        symbol: MediaKind.manga.symbol,
                        coverURL: updated.coverURL,
                        badge: "Ch.\(chName)",
                        tags: ["Manga"],
                        seriesID: updated.id,
                        seriesTitle: updated.title,
                        episode: epNum,
                        episodeTotal: serverRows.count,
                        detailURL: "otruyen://chapter|\(apiData)"
                    ))
                }
                if !serverChapters.isEmpty {
                    chapters = serverChapters
                    break
                }
            }
        }
        guard !chapters.isEmpty else { return nil }
        updated.episodes = chapters
        return updated
    }

    // MARK: CuuTruyen Vietnamese Manga REST API (Concurrent Mirror Race + `home_a` Fallback + DRM Descrambler)

    private static func cuuTruyenBaseCandidates(from config: JSONValue) -> [String] {
        var bases: [String] = []
        if let primary = config["baseURL"]?.string, !primary.isEmpty {
            let api = normalizedCuuTruyenAPIBase(primary)
            if !bases.contains(api) { bases.append(api) }
        }
        for m in config["mirrors"]?.array?.compactMap(\.string) ?? [] {
            let api = normalizedCuuTruyenAPIBase(m)
            if !bases.contains(api) { bases.append(api) }
        }
        for fallback in [
            "https://cuutruyen.net/api/v2",
            "https://hetcuutruyen.net/api/v2"
        ] {
            if !bases.contains(fallback) { bases.append(fallback) }
        }
        return bases.filter { !$0.contains("cuutruyen.moe") && !$0.contains("cuutruyen5c844.site") }
    }

    private static func cuuTruyenOrigin(for baseAPI: String) -> String {
        if let u = URL(string: baseAPI), let scheme = u.scheme, let host = u.host {
            return "\(scheme)://\(host)"
        }
        return "https://cuutruyen.net"
    }

    private static func mapCuuTruyenRows(_ rows: [JSONValue], base: String, upstreamID: String) -> [CatalogItem] {
        let origin = cuuTruyenOrigin(for: base)
        let referer = "\(origin)/"
        var seen = Set<String>()
        var registeredCoverHosts = Set<String>()
        return rows.compactMap { row in
            guard let id = row["id"]?.stringified, let name = row["name"]?.string, !name.isEmpty,
                  seen.insert(id).inserted else { return nil }
            let cover = (row["cover_url"]?.string ?? row["cover_mobile_url"]?.string ?? row["panorama_url"]?.string).map(rewriteDeadCuuTruyenCDN)
            let backdrop = (row["panorama_url"]?.string ?? row["cover_url"]?.string).map(rewriteDeadCuuTruyenCDN)
            for imgStr in [cover, backdrop].compactMap({ $0 }) {
                if let imgURL = URL(string: imgStr), let host = imgURL.host?.lowercased(), registeredCoverHosts.insert(host).inserted {
                    CloudHTTPAuthRegistry.shared.register(host: host, headers: ["Referer": referer, "Origin": origin, "User-Agent": browserUA])
                }
            }
            let author = row["author_name"]?.string ?? row["author"]?["name"]?.string
            let chNum = row["newest_chapter_number"]?.stringified
            return CatalogItem(
                id: "\(upstreamID)-ct-\(id)",
                title: name,
                subtitle: author ?? "Cứu Truyện (VI)",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: cover,
                backdropURL: backdrop,
                synopsis: row["description"]?.string.map { stripHTML($0) },
                author: author,
                badge: chNum.map { "Ch.\($0)" } ?? "CT",
                tags: ["Manga", "Cứu Truyện", "VI"],
                seriesID: "ct-\(id)",
                seriesTitle: name,
                detailURL: "cuutruyen://manga/\(base)|\(id)"
            )
        }
    }

    private static func fetchCuuTruyenSingleBase(
        base: String,
        upstreamID: String,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?
    ) async -> CatalogPageResult? {
        let safePage = max(1, page)
        let origin = cuuTruyenOrigin(for: base)
        let referer = "\(origin)/"
        let endpoint: String
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            endpoint = "\(base)/mangas/search?q=\(enc)&page=\(safePage)&per_page=24"
        } else if let genre, !genre.slug.isEmpty,
                  let enc = genre.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
            endpoint = "\(base)/tags/\(enc)?page=\(safePage)&per_page=24"
        } else if sort == .popular {
            endpoint = "\(base)/mangas/top?duration=week&page=\(safePage)&per_page=24"
        } else {
            endpoint = "\(base)/mangas/recently_updated?page=\(safePage)&per_page=24"
        }

        @Sendable
        func fetchJSON(_ urlStr: String, allowWebViewFallback: Bool = false) async -> JSONValue? {
            guard let url = URL(string: urlStr) else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = 8.5
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            req.setValue(origin, forHTTPHeaderField: "Origin")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                if (200..<300).contains(http.statusCode), let parsed = JSONValue.decodeFast(from: data) {
                    return parsed
                }
                if allowWebViewFallback,
                   (http.statusCode == 403 || http.statusCode == 503),
                   let originURL = URL(string: origin),
                   let wvData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(url: url, origin: originURL) {
                    return JSONValue.decodeFast(from: wvData)
                }
            }
            return nil
        }

        // On page 1 without query/genre, race primary endpoint and `/home_a` concurrently
        if safePage == 1 && query == nil && genre == nil {
            let directHit: CatalogPageResult? = await withTaskGroup(of: CatalogPageResult?.self) { group in
                group.addTask {
                    guard let json = await fetchJSON(endpoint) else { return nil }
                    let rows = json["data"]?["mangas"]?.array ?? json["data"]?.array ?? []
                    let items = mapCuuTruyenRows(rows, base: base, upstreamID: upstreamID)
                    guard !items.isEmpty else { return nil }
                    return CatalogPageResult(items: items, hasNextPage: items.count >= 18, nextPage: 2, error: nil)
                }
                group.addTask {
                    guard let homeJSON = await fetchJSON("\(base)/home_a"),
                          let dataNode = homeJSON["data"] else { return nil }
                    let topWeek = dataNode["top_week_mangas"]?.array ?? []
                    let spotlight = dataNode["spotlight_mangas"]?.array ?? []
                    let newCh = dataNode["new_chapter_mangas"]?.array ?? []
                    var combined: [JSONValue] = []
                    combined.reserveCapacity(topWeek.count + spotlight.count + newCh.count)
                    if sort == .popular {
                        combined.append(contentsOf: topWeek)
                        combined.append(contentsOf: spotlight)
                        combined.append(contentsOf: newCh)
                    } else {
                        combined.append(contentsOf: newCh)
                        combined.append(contentsOf: spotlight)
                        combined.append(contentsOf: topWeek)
                    }
                    let items = mapCuuTruyenRows(combined, base: base, upstreamID: upstreamID)
                    guard !items.isEmpty else { return nil }
                    return CatalogPageResult(items: items, hasNextPage: true, nextPage: 2, error: nil)
                }
                for await candidate in group {
                    if let hit = candidate, !hit.items.isEmpty {
                        group.cancelAll()
                        return hit
                    }
                }
                return nil
            }
            if let directHit { return directHit }
            // Cloudflare WebView JSON fallback (e.g. `hetcuutruyen.net/api/v2` when `cuutruyen.net` is ISP-blocked)
            if let wvJSON = await fetchJSON(endpoint, allowWebViewFallback: true) {
                let rows = wvJSON["data"]?["mangas"]?.array ?? wvJSON["data"]?.array ?? []
                let items = mapCuuTruyenRows(rows, base: base, upstreamID: upstreamID)
                if !items.isEmpty {
                    return CatalogPageResult(items: items, hasNextPage: items.count >= 18, nextPage: 2, error: nil)
                }
            }
            return nil
        }

        if let json = await fetchJSON(endpoint, allowWebViewFallback: true) {
            let rows = json["data"]?["mangas"]?.array ?? json["data"]?.array ?? []
            let items = mapCuuTruyenRows(rows, base: base, upstreamID: upstreamID)
            if !items.isEmpty {
                return CatalogPageResult(items: items, hasNextPage: items.count >= 18, nextPage: safePage + 1, error: nil)
            }
        }
        return nil
    }

    private static func fetchCuuTruyenList(
        upstreamID: String,
        config: JSONValue,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?
    ) async -> CatalogPageResult {
        let bases = cuuTruyenBaseCandidates(from: config)
        if let winner = await CuuTruyenMirrorCache.shared.winner(for: bases) {
            if let hit = await fetchCuuTruyenSingleBase(base: winner, upstreamID: upstreamID, query: query, sort: sort, page: page, genre: genre) {
                return hit
            }
            await CuuTruyenMirrorCache.shared.invalidate(winner)
        }
        let raced: (base: String, result: CatalogPageResult)? = await withTaskGroup(of: (String, CatalogPageResult?).self) { group in
            for base in bases {
                group.addTask {
                    let res = await fetchCuuTruyenSingleBase(base: base, upstreamID: upstreamID, query: query, sort: sort, page: page, genre: genre)
                    return (base, res)
                }
            }
            for await (base, res) in group {
                if let res, !res.items.isEmpty {
                    group.cancelAll()
                    return (base, res)
                }
            }
            return nil
        }
        if let raced {
            await CuuTruyenMirrorCache.shared.recordWinner(raced.base)
            return raced.result
        }
        return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không thể kết nối Cứu Truyện API (có thể bị nhà mạng chặn).")
    }

    private static func fetchCuuTruyenDetail(work: CatalogWork, baseAPI: String, mangaID: String) async -> CatalogWork? {
        guard !mangaID.isEmpty else { return nil }
        var baseCandidates: [String] = []
        let primaryClean = baseAPI.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if !primaryClean.isEmpty && !primaryClean.contains("cuutruyen.moe") && !primaryClean.contains("cuutruyen5c844.site") {
            baseCandidates.append(primaryClean)
        }
        for fb in [
            "https://cuutruyen.net/api/v2",
            "https://hetcuutruyen.net/api/v2"
        ] where !baseCandidates.contains(fb) {
            baseCandidates.append(fb)
        }

        @Sendable
        func fetchFromBase(_ candidateBase: String) async -> (base: String, work: CatalogWork)? {
            guard let chURL = URL(string: "\(candidateBase)/mangas/\(mangaID)/chapters") else { return nil }
            let infoURL = URL(string: "\(candidateBase)/mangas/\(mangaID)")
            let origin = cuuTruyenOrigin(for: candidateBase)
            let referer = "\(origin)/"

            async let chaptersData: (Data, URLResponse)? = {
                var req = URLRequest(url: chURL)
                req.timeoutInterval = 10.0
                req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.setValue(referer, forHTTPHeaderField: "Referer")
                req.setValue(origin, forHTTPHeaderField: "Origin")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                return try? await MeineNetwork.apiSession.data(for: req)
            }()
            async let infoData: (Data, URLResponse)? = {
                guard let infoURL else { return nil }
                var req = URLRequest(url: infoURL)
                req.timeoutInterval = 9.0
                req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                req.setValue(referer, forHTTPHeaderField: "Referer")
                req.setValue(origin, forHTTPHeaderField: "Origin")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                return try? await MeineNetwork.apiSession.data(for: req)
            }()

            var resolvedChapterBytes: Data? = nil
            if let (data, resp) = await chaptersData, let http = resp as? HTTPURLResponse {
                if (200..<300).contains(http.statusCode) {
                    resolvedChapterBytes = data
                } else if (http.statusCode == 403 || http.statusCode == 503), let originURL = URL(string: origin) {
                    resolvedChapterBytes = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(url: chURL, origin: originURL)
                }
            }
            guard let data = resolvedChapterBytes,
                  let json = JSONValue.decodeFast(from: data),
                  let rows = json["data"]?.array else {
                return nil
            }

            var updated = work
            if let (iData, iResp) = await infoData,
               (200..<300).contains((iResp as? HTTPURLResponse)?.statusCode ?? 0),
               let iJSON = JSONValue.decodeFast(from: iData),
               let mangaNode = iJSON["data"] {
                if let desc = mangaNode["full_description"]?.string ?? mangaNode["description"]?.string, !desc.isEmpty {
                    updated.synopsis = stripHTML(desc)
                }
                if let author = mangaNode["author"]?["name"]?.string, !author.isEmpty {
                    updated.author = author
                }
                let tags = (mangaNode["tags"]?.array ?? []).compactMap { $0["name"]?.string }
                if !tags.isEmpty { updated.genres = tags }
            }

            let ordered = rows.reversed()
            let chapters: [CatalogItem] = ordered.enumerated().compactMap { idx, row in
                guard let cid = row["id"]?.stringified else { return nil }
                let numStr = row["number"]?.stringified ?? "\(idx + 1)"
                let name = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                let title = name.isEmpty ? "Chương \(numStr)" : "Chương \(numStr) · \(name)"
                return CatalogItem(
                    id: "ct-\(mangaID)-ch-\(cid)",
                    title: title,
                    subtitle: "Cứu Truyện",
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: updated.coverURL,
                    badge: "Ch.\(numStr)",
                    tags: ["Manga"],
                    seriesID: updated.id,
                    seriesTitle: updated.title,
                    episode: Int(Double(numStr) ?? Double(idx + 1)),
                    episodeTotal: rows.count,
                    detailURL: "cuutruyen://chapter|\(candidateBase)|\(cid)"
                )
            }
            guard !chapters.isEmpty else { return nil }
            updated.episodes = chapters
            return (candidateBase, updated)
        }

        let raced: (base: String, work: CatalogWork)? = await withTaskGroup(of: (String, CatalogWork)?.self) { group in
            for candidateBase in baseCandidates {
                group.addTask { await fetchFromBase(candidateBase) }
            }
            for await hit in group {
                if let hit {
                    group.cancelAll()
                    return hit
                }
            }
            return nil
        }
        if let raced {
            await MirrorFailoverCache.shared.recordHealthyBase(raced.base, forPrimary: primaryClean.isEmpty ? "https://cuutruyen.net/api/v2" : primaryClean)
            await CuuTruyenMirrorCache.shared.recordWinner(raced.base)
            return raced.work
        }
        return nil
    }

    // MARK: Native Comick REST API (`api.comick.fun` / `api.comick.io`)

    static func isComickHost(_ rawBase: String) -> Bool {
        let lower = rawBase.lowercased()
        return lower.contains("comick.io")
            || lower.contains("comick.fun")
            || lower.contains("comick.cc")
            || lower.contains("comick.live")
            || lower.contains("comick.art")
    }

    static func parseComickSearchResponse(
        _ json: JSONValue,
        upstreamID: String,
        sourceName: String,
        lang: String
    ) -> [CatalogItem] {
        guard let arr = json.array else { return [] }
        CloudHTTPAuthRegistry.shared.register(
            host: "meo.comick.pictures",
            headers: ["Referer": "https://comick.io/", "User-Agent": browserUA]
        )
        var out: [CatalogItem] = []
        out.reserveCapacity(arr.count)
        for row in arr {
            guard let title = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty else { continue }
            let slug = row["slug"]?.string ?? ""
            let hid = row["hid"]?.string ?? slug
            guard !hid.isEmpty else { continue }
            let coverKey = row["md_covers"]?.array?.first?["b2key"]?.string
            let coverURL = coverKey.map { "https://meo.comick.pictures/\($0)" }
            let desc = row["desc"]?.string
            out.append(CatalogItem(
                id: "\(upstreamID)-cmk-\(hid)",
                title: title,
                subtitle: sourceName,
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: coverURL,
                synopsis: desc,
                badge: "COMICK",
                tags: ["Manga", "Comick"],
                seriesID: "cmk-\(hid)",
                seriesTitle: title,
                detailURL: "comick://manga|\(slug)|\(hid)|\(lang)"
            ))
        }
        return out
    }

    private static func fetchComickList(
        upstreamID: String,
        config: JSONValue,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre? = nil,
        genres: [SourceGenre] = []
    ) async -> CatalogPageResult {
        let safePage = max(1, page)
        let lang = config["lang"]?.string ?? "en"
        let sourceName = config["sourceName"]?.string ?? "Comick"
        var qParts = ["page=\(safePage)", "limit=30", "tachiyomi=true"]
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            qParts.append("q=\(enc)")
        } else {
            qParts.append(sort == .popular ? "sort=user_follow_count" : "sort=uploaded")
        }
        let effectiveGenres = genres.isEmpty ? (genre.map { [$0] } ?? []) : genres
        for g in effectiveGenres where !g.slug.isEmpty {
            if let encG = g.slug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                qParts.append("genres=\(encG)")
            }
        }
        let qStr = qParts.joined(separator: "&")
        for apiBase in ["https://api.comick.fun", "https://api.comick.io"] {
            guard let url = URL(string: "\(apiBase)/v1.0/search?\(qStr)") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("https://comick.io/", forHTTPHeaderField: "Referer")
            req.setValue("https://comick.io", forHTTPHeaderField: "Origin")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data) else { continue }
            let items = parseComickSearchResponse(json, upstreamID: upstreamID, sourceName: sourceName, lang: lang)
            if !items.isEmpty {
                return CatalogPageResult(items: items, hasNextPage: items.count >= 20, nextPage: safePage + 1, error: nil)
            }
        }
        return CatalogPageResult(items: [], hasNextPage: false, nextPage: safePage, error: "Không kết nối được Comick API.")
    }

    static func fetchComickDetail(work: CatalogWork, slug: String, hid: String, lang: String) async -> CatalogWork? {
        var resolvedHID = hid
        var updated = work
        CloudHTTPAuthRegistry.shared.register(
            host: "meo.comick.pictures",
            headers: ["Referer": "https://comick.io/", "User-Agent": browserUA]
        )
        let langAttempts: [String] = (lang == "all" || lang.isEmpty) ? ["all"] : [lang, "all"]

        for apiBase in ["https://api.comick.fun", "https://api.comick.io"] {
            if !slug.isEmpty,
               let encSlug = slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
               let metaURL = URL(string: "\(apiBase)/comic/\(encSlug)?tachiyomi=true") {
                var mReq = URLRequest(url: metaURL)
                mReq.timeoutInterval = 10
                mReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                mReq.setValue("https://comick.io/", forHTTPHeaderField: "Referer")
                mReq.setValue("https://comick.io", forHTTPHeaderField: "Origin")
                CloudHTTPAuthRegistry.shared.apply(to: &mReq)
                if let (mData, mResp) = try? await MeineNetwork.apiSession.data(for: mReq),
                   (200..<300).contains((mResp as? HTTPURLResponse)?.statusCode ?? 0),
                   let mJSON = JSONValue.decodeFast(from: mData),
                   let comic = mJSON["comic"] {
                    if let h = comic["hid"]?.string, !h.isEmpty { resolvedHID = h }
                    if let d = comic["desc"]?.string, !d.isEmpty { updated.synopsis = d }
                    if let coverKey = comic["md_covers"]?.array?.first?["b2key"]?.string {
                        updated.coverURL = "https://meo.comick.pictures/\(coverKey)"
                    }
                    if let genresArr = comic["md_comic_md_genres"]?.array {
                        let gNames = genresArr.compactMap { $0["md_genres"]?["name"]?.string }.filter { !$0.isEmpty }
                        if !gNames.isEmpty { updated.genres = gNames }
                    }
                }
            }
            guard !resolvedHID.isEmpty else { continue }
            for activeLang in langAttempts {
                let langParam = (activeLang == "all" || activeLang.isEmpty) ? "" : "&lang=\(activeLang)"
                var rows: [JSONValue] = []
                for p in 1...12 {
                    guard let chURL = URL(string: "\(apiBase)/comic/\(resolvedHID)/chapters?limit=100&page=\(p)\(langParam)&chap-order=1") else { break }
                    var req = URLRequest(url: chURL)
                    req.timeoutInterval = 10
                    req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                    req.setValue("https://comick.io/", forHTTPHeaderField: "Referer")
                    req.setValue("https://comick.io", forHTTPHeaderField: "Origin")
                    CloudHTTPAuthRegistry.shared.apply(to: &req)
                    guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                          (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                          let json = JSONValue.decodeFast(from: data),
                          let list = json["chapters"]?.array, !list.isEmpty else { break }
                    rows.append(contentsOf: list)
                    if list.count < 100 { break }
                }
                if !rows.isEmpty {
                    var seenChap = Set<String>()
                    var chapters: [(order: Double, item: CatalogItem)] = []
                    for (idx, row) in rows.enumerated() {
                        guard let chHID = row["hid"]?.string, !chHID.isEmpty else { continue }
                        let chapStr = row["chap"]?.stringified ?? "\(idx + 1)"
                        let dedupKey = "\(chapStr)|\(row["lang"]?.string ?? "")"
                        guard seenChap.insert(dedupKey).inserted else { continue }
                        let chTitle = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                        let display = chTitle.isEmpty ? "Chapter \(chapStr)" : "Ch.\(chapStr) — \(chTitle)"
                        let orderVal = Double(chapStr) ?? Double(idx + 1)
                        chapters.append((
                            order: orderVal,
                            item: CatalogItem(
                                id: "cmk-ch-\(chHID)",
                                title: display,
                                subtitle: row["group_name"]?.array?.first?.string ?? "Comick",
                                kind: .manga,
                                symbol: MediaKind.manga.symbol,
                                coverURL: updated.coverURL,
                                badge: "Ch.\(chapStr)",
                                tags: ["Manga", "Comick"],
                                seriesID: updated.id,
                                seriesTitle: updated.title,
                                episode: Int(orderVal.rounded()),
                                detailURL: "comick://chapter|\(chHID)"
                            )
                        ))
                    }
                    if !chapters.isEmpty {
                        chapters.sort { $0.order < $1.order }
                        updated.episodes = chapters.map(\.item)
                        return updated
                    }
                }
            }
        }
        return nil
    }

    static func resolveComickChapterPages(chapterHID: String) async -> [String] {
        CloudHTTPAuthRegistry.shared.register(
            host: "meo.comick.pictures",
            headers: ["Referer": "https://comick.io/", "User-Agent": browserUA]
        )
        for apiBase in ["https://api.comick.fun", "https://api.comick.io"] {
            guard let url = URL(string: "\(apiBase)/chapter/\(chapterHID)?tachiyomi=true") else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://comick.io/", forHTTPHeaderField: "Referer")
            req.setValue("https://comick.io", forHTTPHeaderField: "Origin")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let imgs = json["chapter"]?["md_images"]?.array else { continue }
            let pages = imgs.compactMap { row -> String? in
                guard let key = row["b2key"]?.string, !key.isEmpty else { return nil }
                return "https://meo.comick.pictures/\(key)"
            }
            if !pages.isEmpty { return pages }
        }
        return []
    }

    // MARK: DOM-Powered Auto-Fingerprinting CMS Engine (Madara · Themesia · WPComics/NetTruyen · MangaBox · Iken · WeebCentral · Anikku Anime)

    enum MangaCMSFamily: String, Codable, Sendable {
        case madara
        case themesia
        case wpComics
        case mangaBox
        case blogger
        case iken
        case weebCentral
        case generic
    }

    static func fingerprintCMS(html: String, url: URL) -> MangaCMSFamily {
        let lowerURL = url.absoluteString.lowercased()
        let sample = String(html.prefix(120_000)).lowercased()
        if lowerURL.contains("weebcentral") { return .weebCentral }
        if sample.contains("wp-manga") || sample.contains("page-item-detail") || sample.contains("c-tabs-item__content") {
            return .madara
        }
        if sample.contains("ts_reader") || (sample.contains("listupd") && sample.contains("bsx")) {
            return .themesia
        }
        if sample.contains("modulecontent") || (sample.contains("figcaption") && sample.contains("jtip"))
            || sample.contains("li_truyen") || sample.contains("box_list")
            || lowerURL.contains("dualeotruyen") || lowerURL.contains("nettruyen") || lowerURL.contains("nhattruyen")
            || lowerURL.contains("truyenqq") || lowerURL.contains("truyengg") || lowerURL.contains("baotangtruyen") {
            return .wpComics
        }
        if sample.contains("content-genres-item") || sample.contains("list-truyen-item-wrap")
            || lowerURL.contains("mangakakalot") || lowerURL.contains("manganato") || lowerURL.contains("mangabat") {
            return .mangaBox
        }
        if sample.contains("zeistmanga") || sample.contains("blogger.com/feeds") {
            return .blogger
        }
        if lowerURL.contains("asuracomic") || lowerURL.contains("flamecomics") || sample.contains("heancms") {
            return .iken
        }
        return .generic
    }

    /// Strict lazy-load image extractor (`data-original` > `data-src` > `data-lazy-src` > `data-cdn` > `data-sv1` > `srcset` > `src`)
    /// that rejects inline SVG/GIF placeholders, spinners, icons, and site logos.
    static func extractBestImageURL(from imgNode: HTMLNode, relativeTo baseURL: URL) -> String? {
        let orderedAttrs = ["data-original", "data-src", "data-lazy-src", "data-cdn", "data-sv1", "data-cfsrc", "data-lazy", "data-url", "src"]
        var candidates: [String] = []
        for attrName in orderedAttrs {
            let v = imgNode.attr(attrName).trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { candidates.append(v) }
        }
        var srcsetChoices: [(score: Double, url: String)] = []
        for ssAttr in ["data-srcset", "srcset"] {
            let srcset = imgNode.attr(ssAttr).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !srcset.isEmpty else { continue }
            for part in srcset.split(separator: ",") {
                let tokens = part.trimmingCharacters(in: .whitespacesAndNewlines).split(whereSeparator: { $0.isWhitespace })
                guard let urlToken = tokens.first.map(String.init), !urlToken.isEmpty else { continue }
                var score = 0.0
                if tokens.count >= 2 {
                    let desc = tokens[1].lowercased()
                    if desc.hasSuffix("w"), let w = Double(desc.dropLast()) {
                        score = w
                    } else if desc.hasSuffix("x"), let dpr = Double(desc.dropLast()) {
                        score = dpr * 500.0
                    }
                }
                srcsetChoices.append((score: score, url: urlToken))
            }
        }
        if !srcsetChoices.isEmpty {
            srcsetChoices.sort { $0.score > $1.score }
            candidates.insert(contentsOf: srcsetChoices.map(\.url), at: min(1, candidates.count))
        }
        for raw in candidates {
            let decoded = MediaFolderGrouper.decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = decoded.lowercased()
            let lowerPath = lower.components(separatedBy: "?").first ?? lower
            if lower.isEmpty || lower.hasPrefix("data:image/svg") || lower.hasPrefix("data:image/gif")
                || lowerPath.hasSuffix(".gif") || lowerPath.hasSuffix(".svg") || lowerPath.hasSuffix(".ico")
                || lower.contains("blank.gif") || lower.contains("loading.gif") || lower.contains("loader.gif")
                || lower.contains("placeholder") || lower.contains("pixel.png") || lower.contains("transparent.png")
                || lower.contains("/logo") || lower.contains("favicon") {
                continue
            }
            if let abs = URL(string: decoded, relativeTo: baseURL)?.absoluteURL {
                return abs.absoluteString
            }
            if let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
               let abs = URL(string: encoded, relativeTo: baseURL)?.absoluteURL {
                return abs.absoluteString
            }
        }
        return nil
    }

    /// Extracts cover URLs embedded in CSS `background-image: url(...)` / `data-bg` / `data-background-image`
    /// (used by Tailwind/SPA Vietnamese manga sites such as ViHentai & LXManga `.manga-vertical`).
    static func extractBackgroundImageURL(from node: HTMLNode, relativeTo baseURL: URL) -> String? {
        var candidates: [String] = []
        for attrName in ["data-bg", "data-background-image", "data-background", "data-src", "data-original"] {
            let v = node.attr(attrName).trimmingCharacters(in: .whitespacesAndNewlines)
            if !v.isEmpty { candidates.append(v) }
        }
        let style = node.attr("style")
        if !style.isEmpty,
           let rx = try? NSRegularExpression(pattern: #"url\(\s*["']?([^"')]+)["']?\s*\)"#, options: [.caseInsensitive]) {
            let ns = style as NSString
            for m in rx.matches(in: style, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                let raw = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty { candidates.append(raw) }
            }
        }
        for raw in candidates {
            let decoded = MediaFolderGrouper.decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            let lower = decoded.lowercased()
            let lowerPath = lower.components(separatedBy: "?").first ?? lower
            if lower.isEmpty || lower.hasPrefix("data:image/svg") || lower.hasPrefix("data:image/gif")
                || lowerPath.hasSuffix(".gif") || lowerPath.hasSuffix(".svg") || lowerPath.hasSuffix(".ico")
                || lower.contains("placeholder") || lower.contains("loading") || lower.contains("/logo") || lower.contains("favicon") {
                continue
            }
            if let abs = URL(string: decoded, relativeTo: baseURL)?.absoluteURL {
                return abs.absoluteString
            }
            if let encoded = decoded.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed),
               let abs = URL(string: encoded, relativeTo: baseURL)?.absoluteURL {
                return abs.absoluteString
            }
        }
        return nil
    }

    private static let genericImageAltPlaceholders: Set<String> = [
        "poster", "cover", "thumb", "thumbnail", "image", "img", "banner",
        "avatar", "logo", "icon", "ảnh bìa", "anh bia", "truyện tranh", "truyen tranh",
        "manga", "comic", "picture", "photo", "no image", "placeholder"
    ]

    private static func cleanTitleCandidate(_ raw: String) -> String {
        let decoded = MediaFolderGrouper.decodeHTMLEntities(raw)
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "\t", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard decoded.count >= 2 else { return "" }
        if genericImageAltPlaceholders.contains(decoded.lowercased()) {
            return ""
        }
        return decoded
    }

    private static func normalizedComparisonHost(_ url: URL) -> String {
        let h = (url.host ?? "").lowercased()
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    /// Extracts decimal chapter numbers (`Ch. 10.5` -> `10.5`) so half-chapters sort cleanly between integer chapters!
    static func parseDecimalChapterNumber(from text: String, urlString: String = "") -> Double? {
        let targets = [text, urlString]
        let patterns = [
            #"(?i)(?:chapter|chap|chương|chuong|ep|tập|tap|ch)[\s._:\-]*([0-9]+(?:\.[0-9]+)?)"#,
            #"(?i)\b([0-9]+(?:\.[0-9]+)?)\b"#
        ]
        for target in targets where !target.isEmpty {
            let ns = target as NSString
            let range = NSRange(location: 0, length: ns.length)
            for pat in patterns {
                if let rx = try? NSRegularExpression(pattern: pat),
                   let m = rx.firstMatch(in: target, range: range),
                   m.numberOfRanges >= 2 {
                    let numStr = ns.substring(with: m.range(at: 1))
                    if let val = Double(numStr), val < 50_000 {
                        return val
                    }
                }
            }
        }
        return nil
    }

    static func parseWPMangaHTML(
        _ html: String,
        targetURL: URL,
        rawBase: String,
        upstreamID: String,
        sourceName: String,
        isAnime: Bool = false
    ) -> [CatalogItem] {
        let cms = fingerprintCMS(html: html, url: targetURL)
        let doc = HTMLParser.parse(html, baseURL: targetURL)
        let baseLower = rawBase.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let effectiveOriginLower: String = {
            if let scheme = targetURL.scheme?.lowercased(), let host = targetURL.host?.lowercased() {
                return "\(scheme)://\(host)"
            }
            return baseLower
        }()
        let targetNormHost = normalizedComparisonHost(targetURL)
        let itemKind: MediaKind = isAnime ? .cinema : .manga
        let detailPrefix = isAnime ? "wpmanga://anime|" : "wpmanga://manga|"
        let badgeLabel = isAnime ? "ANIME" : cms.rawValue.uppercased()

        var items: [CatalogItem] = []
        var seenURLs = Set<String>()
        var registeredCoverHosts = Set<String>()
        let siteReferer: String = "\(effectiveOriginLower)/"

        func isInvalidWorkLink(_ linkStr: String) -> Bool {
            let lower = linkStr.lowercased()
            let trimmed = lower.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            if trimmed == baseLower || trimmed == effectiveOriginLower
                || lower.hasPrefix("javascript:") || lower.hasPrefix("#") || lower.hasPrefix("mailto:") {
                return true
            }
            let blockedTokens = [
                "/login", "/register", "/sign-in", "/signup", "/dang-nhap", "/dang-ky",
                "/tag/", "/the-loai/", "/genre/", "/genres/", "/manga-genre/", "/author/", "/artist/",
                "/contact", "/privacy", "/dmca", "/cdn-cgi/", "/theme", "/_nuxt/",
                "/tim-kiem", "/xem-nhieu", "/moi-cap-nhat", "/lich-su", "/theo-doi",
                "/chapter-", "/chap-", "/chuong-", "/read-", "/account", "/bookmark", "/history",
                "/discord", "discord.gg/", "discord.com/", "t.me/", "facebook.com/", "fb.com/",
                "twitter.com/", "x.com/", "youtube.com/", "youtu.be/", "tiktok.com/", "instagram.com/"
            ]
            return blockedTokens.contains { lower.contains($0) }
        }

        func appendWork(href: String, rawTitle: String, cover: String?, cardGenres: [String] = [], requireSameHost: Bool = false) {
            let safeHref = href.contains(" ")
                ? (href.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? href)
                : href
            guard !safeHref.isEmpty,
                  let absLink = URL(string: safeHref, relativeTo: targetURL)?.absoluteURL else { return }
            if requireSameHost && !targetNormHost.isEmpty {
                let linkHost = normalizedComparisonHost(absLink)
                if !linkHost.isEmpty && linkHost != targetNormHost {
                    return
                }
            }
            let linkStr = absLink.absoluteString
            guard !isInvalidWorkLink(linkStr), seenURLs.insert(linkStr).inserted else { return }
            let cleanTitle = cleanTitleCandidate(rawTitle)
            guard cleanTitle.count >= 2 else { return }
            if let cover, let cURL = URL(string: cover), let cHost = cURL.host?.lowercased(), registeredCoverHosts.insert(cHost).inserted {
                CloudHTTPAuthRegistry.shared.register(
                    host: cHost,
                    headers: ["Referer": siteReferer, "User-Agent": browserUA],
                    allowHTTP: cURL.scheme?.lowercased() == "http"
                )
            }
            let itemHash = String(StableHash.sha256Hex(of: linkStr).prefix(12))
            items.append(CatalogItem(
                id: "\(upstreamID)-wp-\(itemHash)",
                title: String(cleanTitle.prefix(120)),
                subtitle: sourceName,
                kind: itemKind,
                symbol: itemKind.symbol,
                coverURL: cover,
                genres: Array(cardGenres.prefix(16)),
                badge: badgeLabel,
                tags: [isAnime ? "Anime" : "Manga", sourceName],
                seriesID: "wp-\(itemHash)",
                seriesTitle: String(cleanTitle.prefix(120)),
                detailURL: "\(detailPrefix)\(linkStr)"
            ))
        }

        // Phase 1: Structural CMS-specific card extraction via HTMLParser (NetTruyen/NhatTruyen/TruyenQQ/DuaLeoTruyen/ViHentai/LXManga/ZetTruyen/ViTruyen/CoTruyenDay/Madara/Themesia)
        let cardSelectors: [String]
        let titleSelectors: [String]
        switch cms {
        case .wpComics:
            cardSelectors = [
                "div.items div.item", ".box_list .li_truyen", ".li_truyen",
                ".list_grid > li", ".list_grid .book_item", ".list_grid_out .book_item", ".book_item",
                ".v2-manga-card", ".manga-vertical", ".manga-item", ".manga-card",
                ".story-table-item", ".comic-item", ".list-story .item",
                "li.story-item", "figure", ".item-update"
            ]
            titleSelectors = [
                "figcaption h3 a", "h3 a", "h4 a", ".name", ".book_name a", ".title-book a",
                ".manga-title a", ".v2-manga-title", ".text-ellipsis", "div.p-2 a", ".jtip", "h2 a", "a[title]"
            ]
        case .madara:
            cardSelectors = [".page-item-detail", ".c-tabs-item__content", ".manga-item", ".item-summary", ".manga-vertical", ".v2-manga-card", ".story-table-item"]
            titleSelectors = [".post-title h3 a", ".post-title h4 a", ".post-title a", ".manga-title a", ".text-ellipsis", "h3 a", "h4 a", "a[title]"]
        case .themesia:
            cardSelectors = [".listupd .bsx", ".utao .uta", ".bs", ".bsx", ".manga-vertical", ".v2-manga-card"]
            titleSelectors = [".tt", ".bigor .tt", ".luf a.series", ".text-ellipsis", "h4", "h3 a", "a[title]"]
        case .mangaBox:
            cardSelectors = [".content-genres-item", ".list-truyen-item-wrap", ".story_item", ".search-story-item", ".story-table-item"]
            titleSelectors = ["h3 a", ".genres-item-name", ".story_name a", ".manga-title a", "a[title]"]
        case .iken, .weebCentral:
            cardSelectors = ["article", ".grid .card", ".v2-manga-card", ".manga-vertical", ".grid a", "a[href*='/series/']", "a[href*='/manga/']", "a[href*='/comic/']"]
            titleSelectors = ["h2", "h3", "h4", ".text-ellipsis", "span.font-bold", "span.block", "a[title]"]
        case .blogger, .generic:
            cardSelectors = [
                "div.items div.item", ".box_list .li_truyen", ".li_truyen",
                ".list_grid > li", ".list_grid .book_item", ".book_item",
                ".v2-manga-card", ".manga-vertical", ".manga-item", ".manga-card", ".story-table-item",
                ".comic-item", ".list-story .item", ".grid .card",
                ".page-item-detail", ".bsx", "article", ".film-poster", ".flw-item", ".movie-item"
            ]
            titleSelectors = [
                "figcaption h3 a", ".name", ".book_name a", ".post-title a", ".tt",
                ".manga-title a", ".v2-manga-title", ".text-ellipsis", "div.p-2 a",
                ".film-name a", "h3 a", "h4 a", "h2 a", "a[title]"
            ]
        }

        func pickValidCardAnchor(in card: HTMLNode) -> HTMLNode? {
            if card.tagName == "a" { return card }
            let preferred: [HTMLNode?] = [
                card.selectFirst("h3 a[href]"),
                card.selectFirst("h4 a[href]"),
                card.selectFirst(".manga-title a[href]"),
                card.selectFirst(".book_name a[href]"),
                card.selectFirst(".post-title a[href]"),
                card.selectFirst(".film-name a[href]"),
                card.selectFirst("a.text-ellipsis[href]"),
                card.selectFirst("a[href*='/truyen-tranh/']"),
                card.selectFirst("a[href*='/truyen/']")
            ]
            for cand in preferred {
                if let a = cand {
                    let href = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                    if let abs = URL(string: href, relativeTo: targetURL)?.absoluteString, !isInvalidWorkLink(abs) {
                        return a
                    }
                }
            }
            for a in card.select("a[href]") {
                let href = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                if let abs = URL(string: href, relativeTo: targetURL)?.absoluteString, !isInvalidWorkLink(abs) {
                    return a
                }
            }
            return nil
        }

        for cardSel in cardSelectors {
            let cards = doc.select(cardSel)
            guard !cards.isEmpty else { continue }
            for card in cards {
                guard let a = pickValidCardAnchor(in: card) else { continue }
                let href = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                let img = card.selectFirst("img")
                var cover = img.flatMap { extractBestImageURL(from: $0, relativeTo: targetURL) }
                if cover == nil {
                    cover = extractBackgroundImageURL(from: card, relativeTo: targetURL)
                }
                if cover == nil {
                    for bgNode in card.select("[style*='url('], [data-bg], [data-background-image], [data-background]") {
                        if let bg = extractBackgroundImageURL(from: bgNode, relativeTo: targetURL) {
                            cover = bg
                            break
                        }
                    }
                }
                let cardGenres = card.select(".genre a, .genres a, .tags a, .mgen a")
                    .map { $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty && $0.count <= 40 }

                var title = ""
                for tSel in titleSelectors {
                    if let tNode = card.selectFirst(tSel) {
                        let rawText = tNode.text().isEmpty ? tNode.attr("title") : tNode.text()
                        let candidate = cleanTitleCandidate(rawText)
                        if !candidate.isEmpty {
                            title = candidate
                            break
                        }
                    }
                }
                if title.isEmpty { title = cleanTitleCandidate(a.attr("title")) }
                if title.isEmpty { title = cleanTitleCandidate(a.attr("aria-label")) }
                if title.isEmpty {
                    // Check sibling anchors inside the same card pointing to the same work href (e.g. ViTruyen `.v2-manga-card`, ZetTruyen)
                    for sib in card.select("a[href]") where sib.attr("href").trimmingCharacters(in: .whitespacesAndNewlines) == href {
                        let cand = cleanTitleCandidate(sib.text().isEmpty ? (sib.attr("title").isEmpty ? sib.attr("aria-label") : sib.attr("title")) : sib.text())
                        if !cand.isEmpty {
                            title = cand
                            break
                        }
                    }
                }
                if title.isEmpty, let img { title = cleanTitleCandidate(img.attr("alt")) }
                if title.isEmpty { title = cleanTitleCandidate(a.text()) }
                appendWork(href: href, rawTitle: title, cover: cover, cardGenres: cardGenres)
                if items.count >= 48 { break }
            }
            if items.count >= 4 { break }
        }

        // Phase 2: Resilient anchor+img DOM fallback if site uses custom class names (same-host link guard prevents scraping social badges like t.me/facebook)
        if items.count < 4 {
            for a in doc.select("a[href]") {
                let img = a.selectFirst("img")
                let cover = img.flatMap { extractBestImageURL(from: $0, relativeTo: targetURL) }
                    ?? extractBackgroundImageURL(from: a, relativeTo: targetURL)
                guard let cover else { continue }
                let href = a.attr("href").trimmingCharacters(in: .whitespacesAndNewlines)
                var title = cleanTitleCandidate(a.attr("title"))
                if title.isEmpty { title = cleanTitleCandidate(a.attr("aria-label")) }
                if title.isEmpty, let img { title = cleanTitleCandidate(img.attr("alt")) }
                if title.isEmpty { title = cleanTitleCandidate(a.text()) }
                appendWork(href: href, rawTitle: title, cover: cover, requireSameHost: true)
                if items.count >= 48 { break }
            }
        }
        return items
    }

    private enum WPMangaFetchOutcome: Sendable {
        case items([CatalogItem])
        case cloudflareOrSPA(URL)
        case networkFailed
        case empty
    }

    private static func fetchWPMangaList(
        upstreamID: String,
        config: JSONValue,
        query: String?,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?
    ) async -> CatalogPageResult {
        var bases: [String] = []
        if let primary = config["baseURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")), !primary.isEmpty {
            bases.append(primary)
        }
        for m in config["mirrors"]?.array?.compactMap(\.string) ?? [] {
            let clean = m.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            if !clean.isEmpty && !bases.contains(clean) { bases.append(clean) }
        }
        guard let firstBase = bases.first, let firstOrigin = URL(string: firstBase) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Thiếu baseURL nguồn truyện.")
        }

        // Fast native API route for Comick (`comick.io` / `comick.fun`)
        if bases.contains(where: { isComickHost($0) }) {
            return await fetchComickList(upstreamID: upstreamID, config: config, query: query, sort: sort, page: page, genre: genre)
        }

        let safePage = max(1, page)
        let isAnime = config["isAnime"]?.bool == true || config["defaultKind"]?.string == "cinema"
        let sourceName = config["sourceName"]?.string ?? firstOrigin.host ?? (isAnime ? "Anime Web" : "Manga Web")
        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pageBucket = safePage == 1 ? "p1" : "pN"
        let modeKey = (!trimmedQuery.isEmpty ? "search" : (genre != nil ? "genre" : sort.rawValue)) + ":\(pageBucket)"

        // Dedicated TruyệnQQ live search endpoint: `POST /frontend/search/search` (`search=<query>`)
        // (GET search returns 0 bytes on TruyệnQQ!)
        if !trimmedQuery.isEmpty && bases.contains(where: { $0.lowercased().contains("truyenqq") }) {
            for rawBase in bases.prefix(3) where rawBase.lowercased().contains("truyenqq") {
                guard let postURL = URL(string: "\(rawBase)/frontend/search/search") else { continue }
                var req = URLRequest(url: postURL)
                req.httpMethod = "POST"
                req.timeoutInterval = 6.0
                req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                req.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                req.setValue("\(rawBase)/", forHTTPHeaderField: "Referer")
                req.setValue(rawBase, forHTTPHeaderField: "Origin")
                let encQ = trimmedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? trimmedQuery
                req.httpBody = Data("search=\(encQ)".utf8)
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                   let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                   !html.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let parsed = parseWPMangaHTML(html, targetURL: resp.url ?? postURL, rawBase: rawBase, upstreamID: upstreamID, sourceName: sourceName, isAnime: isAnime)
                    if !parsed.isEmpty {
                        return CatalogPageResult(items: parsed, hasNextPage: false, nextPage: safePage + 1, error: nil)
                    }
                }
            }
        }

        func candidateURLs(for rawBase: String, originURL: URL) -> [URL] {
            let lowerBase = rawBase.lowercased()
            if !trimmedQuery.isEmpty,
               let enc = trimmedQuery.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                var urls: [URL?] = [
                    URL(string: "\(rawBase)/tim-truyen?keyword=\(enc)&page=\(safePage)"),
                    URL(string: "\(rawBase)/tim-kiem?key=\(enc)"),
                    URL(string: "\(rawBase)/tim-kiem?filter[name]=\(enc)&page=\(safePage)"),
                    URL(string: "\(rawBase)/tim-kiem.html?q=\(enc)"),
                    URL(string: "\(rawBase)/?s=\(enc)&post_type=wp-manga&paged=\(safePage)"),
                    URL(string: "\(rawBase)/search?keyword=\(enc)&page=\(safePage)"),
                    URL(string: "\(rawBase)/search?q=\(enc)"),
                    URL(string: "\(rawBase)/?s=\(enc)")
                ]
                if lowerBase.contains("dualeotruyen") {
                    urls.insert(URL(string: "\(rawBase)/tim-kiem?key=\(enc)"), at: 0)
                } else if lowerBase.contains("vihentai") || lowerBase.contains("vi-hentai") || lowerBase.contains("lxmanga") || lowerBase.contains("lxhentai") {
                    urls.insert(URL(string: "\(rawBase)/tim-kiem?filter[name]=\(enc)&page=\(safePage)"), at: 0)
                } else if lowerBase.contains("weebcentral") {
                    urls.insert(URL(string: "\(rawBase)/search/data?text=\(enc)&sort=Best+Match&display_mode=Full+Display"), at: 0)
                }
                return urls.compactMap { $0 }
            } else if let genre, !genre.slug.isEmpty {
                let slug = genre.slug.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? genre.slug
                return [
                    URL(string: "\(rawBase)/tim-truyen/\(slug)?page=\(safePage)"),
                    URL(string: "\(rawBase)/the-loai/\(slug)?page=\(safePage)"),
                    URL(string: "\(rawBase)/the-loai/\(slug)/trang-\(safePage).html"),
                    URL(string: "\(rawBase)/manga-genre/\(slug)/page/\(safePage)/"),
                    URL(string: "\(rawBase)/genre-\(slug)/\(safePage)"),
                    URL(string: "\(rawBase)/genres/\(slug)/page/\(safePage)/"),
                    URL(string: "\(rawBase)/genre/\(slug)/page/\(safePage)/"),
                    URL(string: "\(rawBase)/genres/\(slug)?page=\(safePage)")
                ].compactMap { $0 }
            } else if isAnime {
                if safePage == 1 {
                    return [
                        originURL,
                        URL(string: "\(rawBase)/home"),
                        URL(string: "\(rawBase)/recently-updated"),
                        URL(string: "\(rawBase)/popular"),
                        URL(string: "\(rawBase)/anime")
                    ].compactMap { $0 }
                } else {
                    return [
                        URL(string: "\(rawBase)/recently-updated?page=\(safePage)"),
                        URL(string: "\(rawBase)/popular?page=\(safePage)"),
                        URL(string: "\(rawBase)/anime?page=\(safePage)"),
                        URL(string: "\(rawBase)/page/\(safePage)/")
                    ].compactMap { $0 }
                }
            } else {
                let order = sort == .popular ? "views" : "latest"
                if lowerBase.contains("dualeotruyen") {
                    return [
                        URL(string: "\(rawBase)/\(sort == .popular ? "truyen-tranh-hot" : "truyen-moi-cap-nhat")?page=\(safePage)"),
                        safePage == 1 ? originURL : URL(string: "\(rawBase)/?page=\(safePage)")
                    ].compactMap { $0 }
                }
                if lowerBase.contains("truyenqq") || lowerBase.contains("truyengg") {
                    // TruyệnQQ root `/` is a landing page; jump straight to `/top-thang` & `/truyen-moi-cap-nhat` without `.html` 301 redirect!
                    let path = sort == .popular ? "top-thang" : "truyen-moi-cap-nhat"
                    return [
                        safePage == 1 ? URL(string: "\(rawBase)/\(path)") : URL(string: "\(rawBase)/\(path)/trang-\(safePage)"),
                        safePage == 1 ? URL(string: "\(rawBase)/\(path).html") : URL(string: "\(rawBase)/\(path)/trang-\(safePage).html")
                    ].compactMap { $0 }
                }
                if lowerBase.contains("nettruyen") || lowerBase.contains("nhattruyen") {
                    if sort == .popular {
                        return [
                            URL(string: "\(rawBase)/tim-truyen?sort=10&page=\(safePage)"),
                            safePage == 1 ? originURL : URL(string: "\(rawBase)/?page=\(safePage)")
                        ].compactMap { $0 }
                    } else {
                        return [
                            URL(string: "\(rawBase)/tim-truyen?sort=0&page=\(safePage)"),
                            safePage == 1 ? originURL : URL(string: "\(rawBase)/?page=\(safePage)"),
                            URL(string: "\(rawBase)/truyen-tranh-moi?page=\(safePage)")
                        ].compactMap { $0 }
                    }
                }
                if lowerBase.contains("vihentai") || lowerBase.contains("vi-hentai") || lowerBase.contains("lxmanga") || lowerBase.contains("lxhentai") {
                    let sortParam = sort == .popular ? "-views" : "-updated_at"
                    return [
                        URL(string: "\(rawBase)/danh-sach?sort=\(sortParam)&page=\(safePage)"),
                        URL(string: "\(rawBase)/danh-sach?page=\(safePage)"),
                        safePage == 1 ? originURL : URL(string: "\(rawBase)/?page=\(safePage)")
                    ].compactMap { $0 }
                }
                if safePage == 1 {
                    var urls: [URL?] = [
                        originURL,
                        URL(string: "\(rawBase)/danh-sach?page=1"),
                        URL(string: "\(rawBase)/tim-truyen?status=-1&sort=\(sort == .popular ? "10" : "0")&page=1"),
                        URL(string: "\(rawBase)/manga/?m_orderby=\(order)"),
                        URL(string: "\(rawBase)/manga/?order=\(sort == .popular ? "popular" : "update")"),
                        URL(string: "\(rawBase)/genre-all/1\(sort == .popular ? "?type=topview" : "")"),
                        URL(string: "\(rawBase)/truyen-tranh/")
                    ]
                    if lowerBase.contains("mangapill") {
                        urls.insert(URL(string: "\(rawBase)/chapters"), at: 0)
                    } else if lowerBase.contains("weebcentral") {
                        urls.insert(URL(string: "\(rawBase)/hot-updates"), at: 0)
                    }
                    return urls.compactMap { $0 }
                } else {
                    return [
                        URL(string: "\(rawBase)/?page=\(safePage)"),
                        URL(string: "\(rawBase)/danh-sach?page=\(safePage)"),
                        URL(string: "\(rawBase)/tim-truyen?status=-1&sort=\(sort == .popular ? "10" : "0")&page=\(safePage)"),
                        URL(string: "\(rawBase)/manga/page/\(safePage)/?m_orderby=\(order)"),
                        URL(string: "\(rawBase)/manga/?page=\(safePage)&order=\(sort == .popular ? "popular" : "update")"),
                        URL(string: "\(rawBase)/genre-all/\(safePage)\(sort == .popular ? "?type=topview" : "")"),
                        URL(string: "\(rawBase)/page/\(safePage)/"),
                        URL(string: "\(rawBase)/truyen-tranh?page=\(safePage)")
                    ].compactMap { $0 }
                }
            }
        }

        let hasGenreFilter = (genre != nil && !(genre?.slug.isEmpty ?? true))

        @Sendable
        func fetchOne(targetURL: URL, rawBase: String) async -> WPMangaFetchOutcome {
            var req = URLRequest(url: targetURL)
            req.timeoutInterval = 5.5
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8,en;q=0.7", forHTTPHeaderField: "Accept-Language")
            req.setValue("\(rawBase)/", forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                guard let http = resp as? HTTPURLResponse else { return .networkFailed }
                let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
                let cfHeader = (http.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased()
                let lowerHead = html.prefix(12_000).lowercased()
                if http.statusCode == 403 || http.statusCode == 503 || cfHeader.contains("challenge")
                    || lowerHead.contains("just a moment")
                    || lowerHead.contains("one moment, please")
                    || lowerHead.contains("checking your browser")
                    || lowerHead.contains("ddos-guard") {
                    return .cloudflareOrSPA(http.url ?? targetURL)
                }
                guard (200..<300).contains(http.statusCode) else { return .empty }
                if hasGenreFilter, let finalURL = http.url {
                    let finalPath = finalURL.path
                    if (finalPath.isEmpty || finalPath == "/") && targetURL.path.count > 2 {
                        return .empty
                    }
                }
                let effectiveBase = http.url ?? targetURL
                await WPMangaGenreCache.shared.ingestHTML(html, pageURL: effectiveBase, rawBase: rawBase)
                let parsed = parseWPMangaHTML(html, targetURL: effectiveBase, rawBase: rawBase, upstreamID: upstreamID, sourceName: sourceName, isAnime: isAnime)
                if !parsed.isEmpty {
                    return .items(parsed)
                }
                let lowerSample = html.prefix(24_000).lowercased()
                let looksLikeSPAOrJSGate = lowerSample.contains("id=\"__next\"")
                    || lowerSample.contains("id=\"__nuxt\"")
                    || lowerSample.contains("window.__nuxt")
                    || lowerSample.contains("window.__remix")
                    || lowerSample.contains("id=\"app\"")
                    || lowerSample.contains("id=\"root\"")
                    || lowerSample.contains("window.location.reload")
                    || lowerSample.contains("please wait")
                    || (html.count < 25_000 && lowerSample.contains("<script"))
                if looksLikeSPAOrJSGate {
                    return .cloudflareOrSPA(effectiveBase)
                }
                return .empty
            } catch {
                return .networkFailed
            }
        }

        func tryHeadlessWebView(for targetURL: URL, rawBase: String) async -> (items: [CatalogItem], needsInteractive: Bool) {
            let res = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: targetURL, referer: "\(rawBase)/", timeout: 9.5)
            switch res {
            case .html(let renderedHTML, let finalURL):
                await WPMangaGenreCache.shared.ingestHTML(renderedHTML, pageURL: finalURL, rawBase: rawBase)
                let parsed = parseWPMangaHTML(renderedHTML, targetURL: finalURL, rawBase: rawBase, upstreamID: upstreamID, sourceName: sourceName, isAnime: isAnime)
                return (parsed, false)
            case .needsInteractiveChallenge:
                return ([], true)
            case .failed:
                return ([], false)
            }
        }

        // 0) Direct scraped genre link on cached site map (1 RTT, zero guessing)
        if let genre, !genre.slug.isEmpty {
            for rawBase in bases.prefix(2) {
                if let directURL = await WPMangaGenreCache.shared.genreURL(forBase: rawBase, genre: genre, page: safePage) {
                    if let originURL = URL(string: rawBase), let host = originURL.host {
                        CloudHTTPAuthRegistry.shared.register(host: host, headers: ["Referer": "\(rawBase)/", "User-Agent": browserUA])
                    }
                    let outcome = await fetchOne(targetURL: directURL, rawBase: rawBase)
                    if case .items(let directItems) = outcome, !directItems.isEmpty {
                        return CatalogPageResult(items: directItems, hasNextPage: directItems.count >= 12, nextPage: safePage + 1, error: nil)
                    }
                }
            }
        }

        // 1) Fast path: try previously cached winning (base, patternIndex) in 1 single RTT!
        if let cached = await WPMangaPatternCache.shared.winner(forBases: bases, mode: modeKey),
           let originURL = URL(string: cached.base) {
            if let host = originURL.host {
                CloudHTTPAuthRegistry.shared.register(host: host, headers: ["Referer": "\(cached.base)/", "User-Agent": browserUA])
            }
            let urls = candidateURLs(for: cached.base, originURL: originURL)
            if urls.indices.contains(cached.patternIndex) {
                let outcome = await fetchOne(targetURL: urls[cached.patternIndex], rawBase: cached.base)
                if case .items(let items) = outcome, !items.isEmpty {
                    return CatalogPageResult(items: items, hasNextPage: items.count >= 12, nextPage: safePage + 1, error: nil)
                }
                if case .cloudflareOrSPA(let cfURL) = outcome {
                    let wv = await tryHeadlessWebView(for: cfURL, rawBase: cached.base)
                    if !wv.items.isEmpty {
                        return CatalogPageResult(items: wv.items, hasNextPage: wv.items.count >= 12, nextPage: safePage + 1, error: nil)
                    }
                }
                await WPMangaPatternCache.shared.invalidate(base: cached.base, mode: modeKey)
            }
        }

        // 2) Fast mirror-aware probing: on network failure/timeout break immediately to `bases[1]`;
        // on Cloudflare 403/503 or SPA shell escalate immediately to offscreen `HeadlessWebViewFetcher`!
        var sawInteractiveChallenge = false
        var deferredCFTarget: (url: URL, rawBase: String)? = nil

        for rawBase in bases.prefix(3) {
            guard let originURL = URL(string: rawBase) else { continue }
            if let host = originURL.host {
                CloudHTTPAuthRegistry.shared.register(host: host, headers: ["Referer": "\(rawBase)/", "User-Agent": browserUA])
            }
            let urls = candidateURLs(for: rawBase, originURL: originURL)
            var offset = 0
            var baseUnreachable = false
            while offset < urls.count && !baseUnreachable {
                let batchEnd = min(offset + 2, urls.count)
                let slice = Array(offset..<batchEnd)
                let outcomes: [(idx: Int, outcome: WPMangaFetchOutcome)] = await withTaskGroup(of: (Int, WPMangaFetchOutcome).self) { group in
                    for uIdx in slice {
                        let targetURL = urls[uIdx]
                        group.addTask {
                            let res = await fetchOne(targetURL: targetURL, rawBase: rawBase)
                            return (uIdx, res)
                        }
                    }
                    var collected: [(Int, WPMangaFetchOutcome)] = []
                    for await pair in group {
                        if case .items(let items) = pair.1, !items.isEmpty {
                            group.cancelAll()
                            return [pair]
                        }
                        collected.append(pair)
                    }
                    return collected
                }
                if let win = outcomes.first(where: { if case .items = $0.outcome { return true }; return false }),
                   case .items(let items) = win.outcome {
                    await WPMangaPatternCache.shared.record(base: rawBase, mode: modeKey, patternIndex: win.idx)
                    return CatalogPageResult(items: items, hasNextPage: items.count >= 12, nextPage: safePage + 1, error: nil)
                }
                // Record first CF/SPA target; for non-search listing break early so mirrors get tried fast before booting WebKit.
                // For search queries, allow subsequent search URL patterns on the same host to try too!
                if let cf = outcomes.first(where: { if case .cloudflareOrSPA = $0.outcome { return true }; return false }),
                   case .cloudflareOrSPA(let cfURL) = cf.outcome {
                    if deferredCFTarget == nil { deferredCFTarget = (cfURL, rawBase) }
                    if trimmedQuery.isEmpty {
                        baseUnreachable = true
                        break
                    }
                }
                // If ALL probes in this batch suffered network/DNS/timeout errors, this mirror is dead -> switch immediately!
                if !outcomes.isEmpty && outcomes.allSatisfy({ if case .networkFailed = $0.outcome { return true }; return false }) {
                    baseUnreachable = true
                    break
                }
                offset = batchEnd
            }
        }

        // 3) Offscreen Headless WKWebView escalation for Cloudflare JS / SPA sites
        if let cf = deferredCFTarget {
            let wv = await tryHeadlessWebView(for: cf.url, rawBase: cf.rawBase)
            if !wv.items.isEmpty {
                return CatalogPageResult(items: wv.items, hasNextPage: wv.items.count >= 12, nextPage: safePage + 1, error: nil)
            }
            sawInteractiveChallenge = wv.needsInteractive
        }

        let errMsg = sawInteractiveChallenge
            ? "Trang \(sourceName) yêu cầu xác minh người dùng (Cloudflare). Chạm 'Mở WebView' để xác thực 1 chạm rồi tải lại."
            : "Trang \(sourceName) tạm thời không phản hồi hoặc đổi tên miền. Hãy mở WebView hoặc kiểm tra Mirror trong Quản lý nguồn."
        return CatalogPageResult(
            items: [],
            hasNextPage: false,
            nextPage: safePage,
            error: errMsg
        )
    }

    static func parseWPMangaChapters(
        from html: String,
        baseURL: URL,
        work: CatalogWork,
        isAnime: Bool = false,
        allowWholePageFallback: Bool = true
    ) -> [CatalogItem] {
        let doc = HTMLParser.parse(html, baseURL: baseURL)
        let scopedSelectors = isAnime
            ? [
                "#list-episode a[href]", ".list-episode a[href]", ".eplister a[href]",
                ".ss-list a[href]", ".episodes-list a[href]", ".episode-list a[href]",
                ".video-item a[href]", ".list-server a[href]", "a[href]"
            ]
            : [
                ".wp-manga-chapter a[href]", "ul.version-chap a[href]", "#manga-chapters-holder a[href]",
                "#chapterlist a[href]", "#chapter_list a[href]", ".list_chapter a[href]",
                ".listing-chapters_wrap a[href]", ".list-chapter a[href]", ".list-chapters a[href]",
                ".list-chapters-wrapper a[href]", ".chapter-box a[href]", ".list-chap a[href]",
                ".chapter-item .chap_name a[href]", ".chapter-item a[href]",
                ".chapter-list a[href]", "#nt_listchapter a[href]", ".works-chapter-list a[href]",
                ".row-content-chapter a[href]", ".eplister a[href]", ".clstyle a[href]",
                "#chapters a[href]", "#chapter-list a[href]", ".list .element .title a[href]",
                "ul.overflow-y-auto a[href]", "div.overflow-y-auto a[href]", "table.listing a[href]",
                "a[href]"
            ]

        let baseNormHost = normalizedComparisonHost(baseURL)
        var entries: [(order: Double, idx: Int, item: CatalogItem)] = []
        var seen = Set<String>()

        for sel in scopedSelectors {
            let isFallbackAll = (sel == "a[href]")
            if isFallbackAll && (!allowWholePageFallback || !entries.isEmpty) { break }
            let anchors = doc.select(sel)
            for a in anchors {
                let rawHref0 = MediaFolderGrouper.decodeHTMLEntities(a.attr("href")).trimmingCharacters(in: .whitespacesAndNewlines)
                let rawHref = rawHref0.contains(" ")
                    ? (rawHref0.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? rawHref0)
                    : rawHref0
                let rawText = a.text().isEmpty ? a.attr("title") : a.text()
                guard !rawHref.isEmpty, !rawHref.hasPrefix("#"), !rawHref.lowercased().hasPrefix("javascript:"),
                      !rawText.isEmpty, rawText.count <= 180,
                      let absURL = URL(string: rawHref, relativeTo: baseURL)?.absoluteURL else { continue }
                let lowerHref = absURL.absoluteString.lowercased()
                let lowerText = rawText.lowercased()

                if isFallbackAll {
                    if !baseNormHost.isEmpty {
                        let candHost = normalizedComparisonHost(absURL)
                        if !candHost.isEmpty && candHost != baseNormHost { continue }
                    }
                    if isAnime {
                        let looksLikeEp = lowerHref.contains("tap-") || lowerHref.contains("episode") || lowerHref.contains("ep-")
                            || lowerHref.contains("/watch/") || lowerHref.contains("/xem-phim/")
                            || lowerText.contains("tập ") || lowerText.contains("ep ") || lowerText.contains("episode")
                        if !looksLikeEp { continue }
                    } else {
                        let looksLikeChapter = lowerHref.contains("chapter") || lowerHref.contains("chap-") || lowerHref.contains("chuong-")
                            || lowerHref.contains("/chapters/") || lowerHref.contains("/read/") || lowerHref.contains("/doc-")
                            || lowerHref.contains("/doc-truyen/") || lowerHref.contains("/xem-truyen/")
                            || lowerHref.contains("oneshot") || lowerHref.contains("one-shot")
                            || lowerText.contains("chapter") || lowerText.contains("chap ") || lowerText.contains("chap.")
                            || lowerText.contains("ch.") || lowerText.contains("chương ") || lowerText.contains("chuong ")
                            || lowerText.contains("oneshot") || lowerText.contains("one-shot")
                            || lowerText == "full" || lowerText.contains("tập ") || lowerText.contains("phần ") || lowerText.contains("vol")
                        if !looksLikeChapter { continue }
                    }
                }
                guard seen.insert(absURL.absoluteString).inserted else { continue }

                let decNum = parseDecimalChapterNumber(from: rawText, urlString: absURL.lastPathComponent)
                let intEp = decNum.map { Int($0.rounded(.down)) } ?? LocalFolderScanner.parseFilename(rawText).episode
                let badgeStr: String = {
                    if let d = decNum {
                        let formatted = (d.truncatingRemainder(dividingBy: 1) == 0) ? "\(Int(d))" : String(format: "%.1f", d)
                        return isAnime ? "Tập \(formatted)" : "Ch.\(formatted)"
                    }
                    return isAnime ? "EP" : "CH"
                }()
                let chHash = String(StableHash.sha256Hex(of: absURL.absoluteString).prefix(10))
                let item = CatalogItem(
                    id: "wp-ch-\(chHash)",
                    title: rawText,
                    subtitle: baseURL.host ?? (isAnime ? "Anime Web" : "Manga Web"),
                    kind: isAnime ? .cinema : .manga,
                    symbol: (isAnime ? MediaKind.cinema : MediaKind.manga).symbol,
                    coverURL: work.coverURL,
                    badge: badgeStr,
                    tags: [isAnime ? "Anime" : "Manga"],
                    seriesID: work.id,
                    seriesTitle: work.title,
                    episode: intEp,
                    detailURL: isAnime ? "wpmanga://anime-ep|\(absURL.absoluteString)" : "wpmanga://chapter|\(absURL.absoluteString)"
                )
                entries.append((order: decNum ?? Double(entries.count + 100_000), idx: entries.count, item: item))
            }
            if !entries.isEmpty && !isFallbackAll { break }
        }
        entries.sort { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.idx < rhs.idx
        }
        return entries.map(\.item)
    }

    /// Parses WPComics (NetTruyen / NhatTruyen) AJAX JSON chapter lists:
    /// - Schema A (`ProcessChapterList?comicId=<id>`): `{"chapters": [{"name": ..., "url": ...}]}`
    /// - Schema B (`ChapterList?slug=<slug>`): `{"data": [{"chapter_slug": ..., "chapter_name": ..., "chapter_num": ...}]}`
    static func parseWPComicsChapterListJSON(_ data: Data, mangaURL: URL, work: CatalogWork) -> [CatalogItem] {
        guard let json = JSONValue.decodeFast(from: data) else { return [] }
        let originBase: String = {
            if let s = mangaURL.scheme, let h = mangaURL.host {
                return "\(s)://\(h)"
            }
            return ""
        }()
        let rawSlug = mangaURL.lastPathComponent
            .replacingOccurrences(of: ".html", with: "")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))

        let rows: [JSONValue] = json["chapters"]?.array
            ?? json["data"]?["chapters"]?.array
            ?? json["data"]?.array
            ?? json.array
            ?? []
        guard !rows.isEmpty else { return [] }

        var entries: [(order: Double, idx: Int, item: CatalogItem)] = []
        var seen = Set<String>()

        for row in rows {
            let rawName = (row["name"]?.string
                ?? row["chapter_name"]?.string
                ?? row["title"]?.string
                ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let directURL = (row["url"]?.string
                ?? row["chapter_url"]?.string
                ?? row["href"]?.string
                ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let chSlug = (row["chapter_slug"]?.string ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))

            let resolvedURL: URL? = {
                if !directURL.isEmpty {
                    let clean = directURL.contains(" ")
                        ? (directURL.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? directURL)
                        : directURL
                    return URL(string: clean, relativeTo: mangaURL)?.absoluteURL
                }
                if !chSlug.isEmpty, !originBase.isEmpty {
                    let path = rawSlug.isEmpty ? "/\(chSlug)" : "/truyen-tranh/\(rawSlug)/\(chSlug)"
                    return URL(string: "\(originBase)\(path)")
                }
                return nil
            }()
            guard let absURL = resolvedURL,
                  seen.insert(absURL.absoluteString).inserted else { continue }

            let numField = row["chapter_num"]?.double ?? row["chapter_num"]?.int.map(Double.init)
            let titleText: String = {
                if !rawName.isEmpty { return rawName }
                if let n = numField {
                    let fmt = (n.truncatingRemainder(dividingBy: 1) == 0) ? "\(Int(n))" : String(format: "%.1f", n)
                    return "Chapter \(fmt)"
                }
                return chSlug.isEmpty ? "Chapter" : chSlug
            }()
            let decNum = numField ?? parseDecimalChapterNumber(from: titleText, urlString: absURL.lastPathComponent)
            let intEp = decNum.map { Int($0.rounded(.down)) } ?? LocalFolderScanner.parseFilename(titleText).episode
            let badgeStr: String = {
                if let d = decNum {
                    let formatted = (d.truncatingRemainder(dividingBy: 1) == 0) ? "\(Int(d))" : String(format: "%.1f", d)
                    return "Ch.\(formatted)"
                }
                return "CH"
            }()
            let chHash = String(StableHash.sha256Hex(of: absURL.absoluteString).prefix(10))
            let item = CatalogItem(
                id: "wp-ch-\(chHash)",
                title: titleText,
                subtitle: absURL.host ?? mangaURL.host ?? "Manga Web",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: work.coverURL,
                badge: badgeStr,
                tags: ["Manga"],
                seriesID: work.id,
                seriesTitle: work.title,
                episode: intEp,
                detailURL: "wpmanga://chapter|\(absURL.absoluteString)"
            )
            entries.append((order: decNum ?? Double(entries.count + 100_000), idx: entries.count, item: item))
        }

        entries.sort { lhs, rhs in
            if lhs.order != rhs.order { return lhs.order < rhs.order }
            return lhs.idx < rhs.idx
        }
        return entries.map(\.item)
    }

    private static func fetchWPMangaDetail(work: CatalogWork, pageURLString: String, isAnime: Bool = false) async -> CatalogWork? {
        guard let url = URL(string: pageURLString) else { return nil }
        let originBase: String? = (url.scheme != nil && url.host != nil) ? "\(url.scheme!)://\(url.host!)" : nil
        let originReferer = originBase.map { "\($0)/" } ?? pageURLString

        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        req.setValue(originReferer, forHTTPHeaderField: "Referer")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if url.scheme?.lowercased() == "http",
           let host = url.host?.lowercased(),
           req.value(forHTTPHeaderField: "Cookie") == nil,
           req.value(forHTTPHeaderField: "Authorization") == nil {
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: ["Referer": originReferer, "User-Agent": browserUA],
                allowHTTP: true
            )
        }

        var html: String = ""
        var effectiveURL: URL = url
        var needsWebViewFallback = false

        if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) {
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status),
               let decoded = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                if HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: decoded, title: "") {
                    needsWebViewFallback = true
                } else {
                    html = decoded
                    effectiveURL = resp.url ?? url
                }
            } else if status == 403 || status == 503 || status == 520 || status == 521 || status == 429 {
                needsWebViewFallback = true
            }
        } else {
            needsWebViewFallback = true
        }

        if needsWebViewFallback {
            if case .html(let rendered, let finalURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: originReferer) {
                html = rendered
                effectiveURL = finalURL
            }
        }
        guard !html.isEmpty else { return nil }

        let effectiveOriginBase: String? = (effectiveURL.scheme != nil && effectiveURL.host != nil)
            ? "\(effectiveURL.scheme!)://\(effectiveURL.host!)"
            : originBase
        let effectiveReferer = effectiveOriginBase.map { "\($0)/" } ?? effectiveURL.absoluteString
        if let eHost = effectiveURL.host?.lowercased() {
            CloudHTTPAuthRegistry.shared.register(
                host: eHost,
                headers: ["Referer": effectiveReferer, "User-Agent": browserUA],
                allowHTTP: effectiveURL.scheme?.lowercased() == "http"
            )
        }

        var chapters = parseWPMangaChapters(from: html, baseURL: effectiveURL, work: work, isAnime: isAnime, allowWholePageFallback: false)

        // WPComics (NetTruyen / NhatTruyen) AJAX full chapter-list APIs when SSR is truncated (<= 80 chapters — NetTruyen/NhatTruyen SSR often shows ~43 chapters!)
        if !isAnime && chapters.count <= 80, let ajaxOrigin = effectiveOriginBase {
            let ns = html as NSString
            let comicIDPatterns = [
                #"gOpts\.comicId\s*=\s*["']?(\d+)"#,
                #"comicId\s*[:=]\s*["']?(\d+)"#,
                #"data-comic-id=["'](\d+)["']"#
            ]
            var comicID: String?
            for pat in comicIDPatterns {
                if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
                   let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
                   m.numberOfRanges >= 2 {
                    comicID = ns.substring(with: m.range(at: 1))
                    break
                }
            }
            if let comicID, !comicID.isEmpty,
               let procURL = URL(string: "\(ajaxOrigin)/Comic/Services/ComicService.asmx/ProcessChapterList?comicId=\(comicID)") {
                var pReq = URLRequest(url: procURL)
                pReq.timeoutInterval = 8
                pReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                pReq.setValue(effectiveURL.absoluteString, forHTTPHeaderField: "Referer")
                pReq.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                pReq.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
                CloudHTTPAuthRegistry.shared.apply(to: &pReq)
                if let (pData, pResp) = try? await MeineNetwork.apiSession.data(for: pReq),
                   (200..<300).contains((pResp as? HTTPURLResponse)?.statusCode ?? 0) {
                    let ajaxList = parseWPComicsChapterListJSON(pData, mangaURL: effectiveURL, work: work)
                    if ajaxList.count > chapters.count { chapters = ajaxList }
                }
            }

            let effectiveHost = effectiveURL.host?.lowercased() ?? ""
            if chapters.count <= 80,
               (effectiveHost.contains("nettruyen") || effectiveHost.contains("nhattruyen") || html.contains("ComicService.asmx")) {
                let rawSlug = effectiveURL.lastPathComponent
                    .replacingOccurrences(of: ".html", with: "")
                    .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !rawSlug.isEmpty,
                   let encSlug = rawSlug.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
                   let slugURL = URL(string: "\(ajaxOrigin)/Comic/Services/ComicService.asmx/ChapterList?slug=\(encSlug)") {
                    var sReq = URLRequest(url: slugURL)
                    sReq.timeoutInterval = 8
                    sReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                    sReq.setValue(effectiveURL.absoluteString, forHTTPHeaderField: "Referer")
                    sReq.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                    sReq.setValue("application/json, text/javascript, */*; q=0.01", forHTTPHeaderField: "Accept")
                    CloudHTTPAuthRegistry.shared.apply(to: &sReq)
                    if let (sData, sResp) = try? await MeineNetwork.apiSession.data(for: sReq),
                       (200..<300).contains((sResp as? HTTPURLResponse)?.statusCode ?? 0) {
                        let ajaxList = parseWPComicsChapterListJSON(sData, mangaURL: effectiveURL, work: work)
                        if ajaxList.count > chapters.count { chapters = ajaxList }
                    }
                }
            }
        }

        if !isAnime && chapters.count < 2 {
            var cleanComps = URLComponents(url: effectiveURL, resolvingAgainstBaseURL: false)
            cleanComps?.query = nil
            cleanComps?.fragment = nil
            let cleanBaseStr = (cleanComps?.url?.absoluteString ?? effectiveURL.absoluteString).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let lowerHTML = html.lowercased()
            let looksLikeMadaraOrWP = lowerHTML.contains("wp-manga")
                || lowerHTML.contains("wp-content")
                || lowerHTML.contains("wp-admin")
                || lowerHTML.contains("manga-chapters-holder")

            // 1) Modern Madara AJAX endpoint: `POST <cleanMangaURL>/ajax/chapters/` (gated on actual WP/Madara markers!)
            if looksLikeMadaraOrWP, let ajaxURL = URL(string: "\(cleanBaseStr)/ajax/chapters/") {
                var ajaxReq = URLRequest(url: ajaxURL)
                ajaxReq.httpMethod = "POST"
                ajaxReq.timeoutInterval = 8
                ajaxReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                ajaxReq.setValue(effectiveURL.absoluteString, forHTTPHeaderField: "Referer")
                if let effectiveOriginBase { ajaxReq.setValue(effectiveOriginBase, forHTTPHeaderField: "Origin") }
                ajaxReq.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                CloudHTTPAuthRegistry.shared.apply(to: &ajaxReq)
                if let (aData, aResp) = try? await MeineNetwork.apiSession.data(for: ajaxReq),
                   (200..<300).contains((aResp as? HTTPURLResponse)?.statusCode ?? 0),
                   let ajaxHTML = String(data: aData, encoding: .utf8) ?? String(data: aData, encoding: .isoLatin1),
                   ajaxHTML.contains("<a") {
                    let ajaxChapters = parseWPMangaChapters(from: ajaxHTML, baseURL: effectiveURL, work: work, allowWholePageFallback: true)
                    if ajaxChapters.count > chapters.count { chapters = ajaxChapters }
                }
            }
            // 2) Classic Madara `POST /wp-admin/admin-ajax.php` (`action=manga_get_chapters&manga=<postID>`)
            if looksLikeMadaraOrWP,
               chapters.count < 2,
               let effectiveOriginBase,
               let adminAjaxURL = URL(string: "\(effectiveOriginBase)/wp-admin/admin-ajax.php") {
                let ns = html as NSString
                let idPatterns = [
                    #"id=["']manga-chapters-holder["'][^>]+data-id=["'](\d+)["']"#,
                    #"data-id=["'](\d+)["'][^>]+id=["']manga-chapters-holder["']"#,
                    #"postid-(\d+)"#,
                    #"manga_id\s*[:=]\s*["']?(\d+)"#
                ]
                var postID: String?
                for pat in idPatterns {
                    if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
                       let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
                       m.numberOfRanges >= 2 {
                        postID = ns.substring(with: m.range(at: 1))
                        break
                    }
                }
                if let postID, !postID.isEmpty {
                    var wpReq = URLRequest(url: adminAjaxURL)
                    wpReq.httpMethod = "POST"
                    wpReq.timeoutInterval = 8
                    wpReq.setValue("application/x-www-form-urlencoded; charset=UTF-8", forHTTPHeaderField: "Content-Type")
                    wpReq.setValue("XMLHttpRequest", forHTTPHeaderField: "X-Requested-With")
                    wpReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                    wpReq.setValue(effectiveURL.absoluteString, forHTTPHeaderField: "Referer")
                    wpReq.setValue(effectiveOriginBase, forHTTPHeaderField: "Origin")
                    wpReq.httpBody = Data("action=manga_get_chapters&manga=\(postID)".utf8)
                    CloudHTTPAuthRegistry.shared.apply(to: &wpReq)
                    if let (wData, wResp) = try? await MeineNetwork.apiSession.data(for: wpReq),
                       (200..<300).contains((wResp as? HTTPURLResponse)?.statusCode ?? 0),
                       let wpHTML = String(data: wData, encoding: .utf8) ?? String(data: wData, encoding: .isoLatin1),
                       wpHTML.contains("<a") {
                        let wpChapters = parseWPMangaChapters(from: wpHTML, baseURL: effectiveURL, work: work, allowWholePageFallback: true)
                        if wpChapters.count > chapters.count { chapters = wpChapters }
                    }
                }
            }
            // 3) WeebCentral HTMX `GET <cleanMangaURL>/full-chapter-list`
            if chapters.count < 2,
               (effectiveURL.host?.lowercased().contains("weebcentral") == true || html.contains("full-chapter-list")),
               let fullURL = URL(string: "\(cleanBaseStr)/full-chapter-list") {
                var fullReq = URLRequest(url: fullURL)
                fullReq.timeoutInterval = 10
                fullReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                fullReq.setValue(effectiveURL.absoluteString, forHTTPHeaderField: "Referer")
                fullReq.setValue("true", forHTTPHeaderField: "HX-Request")
                CloudHTTPAuthRegistry.shared.apply(to: &fullReq)
                if let (fData, fResp) = try? await MeineNetwork.apiSession.data(for: fullReq),
                   (200..<300).contains((fResp as? HTTPURLResponse)?.statusCode ?? 0),
                   let fullHTML = String(data: fData, encoding: .utf8) ?? String(data: fData, encoding: .isoLatin1),
                   fullHTML.contains("<a") {
                    let fullChapters = parseWPMangaChapters(from: fullHTML, baseURL: effectiveURL, work: work, allowWholePageFallback: true)
                    if fullChapters.count > chapters.count { chapters = fullChapters }
                }
            }
        }
        if chapters.isEmpty {
            chapters = parseWPMangaChapters(from: html, baseURL: effectiveURL, work: work, isAnime: isAnime, allowWholePageFallback: true)
        }
        // SPA / JS-rendered detail page fallback: if HTTP HTML yielded 0 chapters and we haven't tried WebKit yet, render once!
        if chapters.isEmpty && !needsWebViewFallback {
            if case .html(let rendered, let finalURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: effectiveURL, referer: effectiveReferer, timeout: 9.5) {
                html = rendered
                effectiveURL = finalURL
                chapters = parseWPMangaChapters(from: rendered, baseURL: finalURL, work: work, isAnime: isAnime, allowWholePageFallback: true)
            }
        }

        var updated = work
        let doc = HTMLParser.parse(html, baseURL: effectiveURL)

        // Rich metadata extraction (DuaLeoTruyen, NetTruyen, NhatTruyen, TruyenQQ, Madara)
        var foundGenres: [String] = []
        for gSel in [".list-tag-story a", "li.kind a", ".genres-content a", ".list01 li a"] {
            let nodes = doc.select(gSel)
            guard !nodes.isEmpty else { continue }
            for node in nodes {
                let g = node.text().trimmingCharacters(in: .whitespacesAndNewlines)
                if !g.isEmpty && g.count <= 42 && !foundGenres.contains(g) {
                    foundGenres.append(g)
                }
                if foundGenres.count >= 10 { break }
            }
            if !foundGenres.isEmpty { break }
        }
        if foundGenres.isEmpty, let genreRegex = genreAnchorRegex {
            let ns = html as NSString
            for m in genreRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges >= 2 {
                let g = MediaFolderGrouper.decodeHTMLEntities(ns.substring(with: m.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                if !g.isEmpty && !foundGenres.contains(g) { foundGenres.append(g) }
                if foundGenres.count >= 8 { break }
            }
        }
        if !foundGenres.isEmpty { updated.genres = foundGenres }

        for sSel in [".story-detail-info", "div.detail-content p", ".summary__content p", ".story-info-right-extent", ".description-summary"] {
            let text = doc.select(sSel).map { $0.text().trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: "\n")
            if text.count >= 20, (updated.synopsis ?? "").count < text.count {
                updated.synopsis = String(text.prefix(1200))
                break
            }
        }

        if let authorNode = doc.select("li.author p.col-xs-8, .author-content a, .info-author").first {
            let a = authorNode.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if !a.isEmpty && a.lowercased() != "đang cập nhật" { updated.author = a }
        }
        if let statusNode = doc.select("li.status p.col-xs-8, .post-status .summary-content").first {
            let st = statusNode.text().trimmingCharacters(in: .whitespacesAndNewlines)
            if !st.isEmpty { updated.status = st }
        }
        for info in doc.select(".info-item") {
            let txt = info.text().trimmingCharacters(in: .whitespacesAndNewlines)
            let low = txt.lowercased()
            if low.hasPrefix("nhóm dịch:") || low.hasPrefix("tác giả:") {
                let val = txt.split(separator: ":", maxSplits: 1).dropFirst().first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                if !val.isEmpty && (updated.author == nil || updated.author?.isEmpty == true) {
                    updated.author = val
                }
            } else if low.hasPrefix("tình trang:") || low.hasPrefix("tình trạng:") {
                let val = txt.split(separator: ":", maxSplits: 1).dropFirst().first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                if !val.isEmpty { updated.status = val }
            }
        }

        guard !chapters.isEmpty else { return nil }
        updated.episodes = chapters
        return updated
    }

    /// Resolves an Anikku/Aniyomi HTML anime episode page (`wpmanga://anime-ep|<url>`) into a playable `.m3u8`/`.mp4` stream URL
    /// by inspecting `<video><source>`, inline JS stream strings, query-param player embeds, and one-hop player `<iframe>` embeds.
    static func resolveAnimeEpisodeStream(detailSchemeURL: String) async -> (streamURL: String, headers: [String: String])? {
        let pageURLStr = detailSchemeURL.hasPrefix("wpmanga://anime-ep|")
            ? String(detailSchemeURL.dropFirst("wpmanga://anime-ep|".count))
            : detailSchemeURL
        guard let pageURL = URL(string: pageURLStr) else { return nil }
        let originReferer = (pageURL.scheme != nil && pageURL.host != nil) ? "\(pageURL.scheme!)://\(pageURL.host!)/" : pageURLStr

        func normalizeMatchedStream(_ raw: String, base: URL) -> String? {
            let decoded = MediaFolderGrouper.decodeHTMLEntities(raw).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !decoded.isEmpty else { return nil }
            if decoded.hasPrefix("//") {
                return "\(base.scheme ?? "https"):\(decoded)"
            }
            return URL(string: decoded, relativeTo: base)?.absoluteURL.absoluteString ?? decoded
        }

        func extractQueryEmbeddedStream(from url: URL) -> String? {
            guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
                  let items = comps.queryItems else { return nil }
            for key in ["url", "file", "src", "source", "stream", "link"] {
                if let val = items.first(where: { $0.name.lowercased() == key })?.value?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                   !val.isEmpty {
                    let lower = val.lowercased()
                    if lower.contains(".m3u8") || lower.contains(".mp4") || lower.contains(".mkv") {
                        return normalizeMatchedStream(val, base: url)
                    }
                }
            }
            return nil
        }

        func extractDirectStream(from html: String, base: URL) -> String? {
            let doc = HTMLParser.parse(html, baseURL: base)
            for src in doc.select("video source[src], video[src], source[src]") {
                let raw = src.attr("src").trimmingCharacters(in: .whitespacesAndNewlines)
                if !raw.isEmpty, let resolved = normalizeMatchedStream(raw, base: base) {
                    return resolved
                }
            }
            let unescaped = html
                .replacingOccurrences(of: #"\/"#, with: "/")
                .replacingOccurrences(of: #"\u0026"#, with: "&")
                .replacingOccurrences(of: #"\u002F"#, with: "/")
            let streamRx = try? NSRegularExpression(
                pattern: #"(?:https?:)?//[^"'\s<>]+\.(?:m3u8|mp4)(?:\?[^"'\s<>]*)?"#,
                options: [.caseInsensitive]
            )
            if let streamRx,
               let m = streamRx.firstMatch(in: unescaped, range: NSRange(location: 0, length: (unescaped as NSString).length)) {
                let matched = (unescaped as NSString).substring(with: m.range)
                return normalizeMatchedStream(matched, base: base)
            }
            return nil
        }

        func fetchHTML(_ target: URL, referer: String) async -> String? {
            var req = URLRequest(url: target)
            req.timeoutInterval = 10
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1)
        }

        func registerAndReturn(_ stream: String, referer: String) -> (streamURL: String, headers: [String: String]) {
            let headers = ["Referer": referer, "User-Agent": browserUA]
            if let sURL = URL(string: stream), let host = sURL.host?.lowercased() {
                CloudHTTPAuthRegistry.shared.register(
                    host: host,
                    headers: headers,
                    allowHTTP: sURL.scheme?.lowercased() == "http"
                )
            }
            return (stream, headers)
        }

        guard let html = await fetchHTML(pageURL, referer: originReferer) else { return nil }
        if let direct = extractDirectStream(from: html, base: pageURL) {
            return registerAndReturn(direct, referer: originReferer)
        }

        // One-hop iframe embed extraction
        let doc = HTMLParser.parse(html, baseURL: pageURL)
        for frame in doc.select("iframe[src], iframe[data-src], iframe[data-lazy-src]").prefix(6) {
            let raw = [frame.attr("src"), frame.attr("data-src"), frame.attr("data-lazy-src")]
                .first(where: { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) ?? ""
            guard !raw.isEmpty,
                  let frameURL = URL(string: raw, relativeTo: pageURL)?.absoluteURL else { continue }
            let frameHost = frameURL.host?.lowercased() ?? ""
            if frameHost.contains("googlesyndication") || frameHost.contains("doubleclick") || frameHost.contains("facebook.com") {
                continue
            }
            let frameRef = (frameURL.scheme != nil && frameURL.host != nil) ? "\(frameURL.scheme!)://\(frameURL.host!)/" : originReferer
            if let queryStream = extractQueryEmbeddedStream(from: frameURL) {
                return registerAndReturn(queryStream, referer: frameRef)
            }
            if let frameHTML = await fetchHTML(frameURL, referer: pageURL.absoluteString),
               let stream = extractDirectStream(from: frameHTML, base: frameURL) {
                return registerAndReturn(stream, referer: frameRef)
            }
        }
        return nil
    }
}

/// Fast native CryptoKit decoder for Dưa Leo Truyện v10 script-encoded chapters (SHA-256 counter keystream + HMAC-SHA256 decoy verification).
/// Falls back cleanly to `HeadlessWebViewFetcher.extractChapterImagesViaWebView` when a chapter uses live `<canvas>` JS rendering.
enum DuaLeoV10Decoder {
    private static let scriptAttrRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<script\b[^>]*\bdata-([a-z][a-z0-9]{4,10})=["']([^"']+)["'][^>]*>"#
    )

    /// Generates `length` bytes of deterministic SHA-256 keystream: `SHA256(seed2 || tag || UInt16(counter).bigEndian)`.
    static func xorKeystream(seed2: Data, length: Int, tag: String = "cfgA") -> Data {
        guard length > 0 else { return Data() }
        let tagBytes = Data(tag.utf8)
        var out = Data()
        out.reserveCapacity(length + 32)
        var counter: UInt16 = 0
        while out.count < length {
            var block = Data()
            block.reserveCapacity(seed2.count + tagBytes.count + 2)
            block.append(seed2)
            block.append(tagBytes)
            var be = counter.bigEndian
            withUnsafeBytes(of: &be) { block.append(contentsOf: $0) }
            let digest = SHA256.hash(data: block)
            out.append(contentsOf: digest)
            if counter == UInt16.max { break }
            counter &+= 1
        }
        return Data(out.prefix(length))
    }

    /// XORs `payload` against the deterministic SHA-256 keystream derived from `seed2`.
    static func xorPayload(_ payload: Data, seed2: Data, tag: String = "cfgA") -> Data {
        guard !payload.isEmpty else { return Data() }
        let stream = xorKeystream(seed2: seed2, length: payload.count, tag: tag)
        var result = Data(count: payload.count)
        result.withUnsafeMutableBytes { outBuf in
            payload.withUnsafeBytes { pBuf in
                stream.withUnsafeBytes { sBuf in
                    guard let o = outBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let p = pBuf.baseAddress?.assumingMemoryBound(to: UInt8.self),
                          let s = sBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return }
                    for i in 0..<payload.count {
                        o[i] = p[i] ^ s[i]
                    }
                }
            }
        }
        return result
    }

    /// Verifies the first 24 lowercase hex characters of `HMAC-SHA256(key, message)` against `expectedHex24`.
    static func verifyHMAC24(message: String, key: Data, expectedHex24: String) -> Bool {
        let trimmed = expectedHex24.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard trimmed.count == 24 else { return false }
        let mac = HMAC<SHA256>.authenticationCode(for: Data(message.utf8), using: SymmetricKey(data: key))
        let hex = mac.map { String(format: "%02x", $0) }.joined()
        return String(hex.prefix(24)) == trimmed
    }

    private static func decodeBase64Flexible(_ raw: String) -> Data? {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem != 0 { s += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: s)
    }

    private static func upgradeATSIfNeeded(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasPrefix("http://") {
            return "https://" + trimmed.dropFirst("http://".count)
        }
        return trimmed
    }

    /// Attempts fast native extraction of v10 script-encoded chapter pages from Dưa Leo Truyện HTML.
    /// Returns `[]` cleanly when the HTML does not carry a v10 payload (allowing WebView fallback).
    static func extractPages(fromHTML html: String, pageURL: URL) -> [String] {
        guard let scriptAttrRegex else { return [] }
        let ns = html as NSString
        var decodedConfig: JSONValue?
        var hmacKeyData: Data?

        for match in scriptAttrRegex.matches(in: html, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 3 {
            let value = ns.substring(with: match.range(at: 2))
            let sep: Character = value.contains("|") ? "|" : "."
            let parts = value.split(separator: sep, omittingEmptySubsequences: false).map(String.init)
            guard parts.count == 5 else { continue }
            guard let seed2 = decodeBase64Flexible(parts[2]), !seed2.isEmpty,
                  let encCfg = decodeBase64Flexible(parts[3]), !encCfg.isEmpty else { continue }
            let decrypted = xorPayload(encCfg, seed2: seed2, tag: "cfgA")
            if let cfg = JSONValue.decodeFast(from: decrypted), cfg.object != nil {
                decodedConfig = cfg
                if let keyStr = cfg["hmacKey"]?.string ?? cfg["key"]?.string {
                    hmacKeyData = decodeBase64Flexible(keyStr) ?? Data(keyStr.utf8)
                } else {
                    hmacKeyData = seed2
                }
                break
            }
        }
        guard let cfg = decodedConfig else { return [] }

        let attrName = cfg["attr"]?.string ?? cfg["srcAttr"]?.string ?? "data-original"
        let hmacAttr = cfg["sigAttr"]?.string ?? cfg["hmacAttr"]?.string
        let partAttrs = cfg["partAttrs"]?.array?.compactMap(\.string) ?? []
        let prefix = cfg["prefix"]?.string ?? ""
        let suffix = cfg["suffix"]?.string ?? ""

        let doc = HTMLParser.parse(html, baseURL: pageURL)
        let selector = cfg["selector"]?.string ?? ".content_view_chap img, .content_view_chap canvas, .box_doc img"
        let nodes = doc.select(selector)
        var pages: [String] = []
        var seen = Set<String>()

        for node in nodes {
            var rawCandidate: String = ""
            if !partAttrs.isEmpty {
                let joined = partAttrs.map { node.attr($0) }.joined()
                if !joined.isEmpty { rawCandidate = joined }
            }
            if rawCandidate.isEmpty {
                rawCandidate = node.attr(attrName)
            }
            rawCandidate = rawCandidate.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawCandidate.isEmpty else { continue }

            // Decode base64-encoded image path if not already a URL/path
            let unpacked: String = {
                if rawCandidate.hasPrefix("http://") || rawCandidate.hasPrefix("https://") || rawCandidate.hasPrefix("/") {
                    return rawCandidate
                }
                if let d = decodeBase64Flexible(rawCandidate),
                   let s = String(data: d, encoding: .utf8),
                   (s.hasPrefix("http://") || s.hasPrefix("https://") || s.hasPrefix("/")) {
                    return s
                }
                return rawCandidate
            }()

            if let hmacAttr, let key = hmacKeyData {
                let sig = node.attr(hmacAttr)
                if !sig.isEmpty && !verifyHMAC24(message: unpacked, key: key, expectedHex24: sig) {
                    continue
                }
            }

            let assembled = prefix + unpacked + suffix
            guard let resolved = DynamicAPIMapper.resolveAssetURL(assembled, baseURL: nil, fallbackOrigin: pageURL) else { continue }
            let upgraded = upgradeATSIfNeeded(resolved)
            let low = upgraded.lowercased()
            if CSSWebScraperEngine.isProbableAdAssetURL(low) || low.contains("upbia") || low.hasSuffix(".gif") {
                continue
            }
            if seen.insert(upgraded).inserted {
                pages.append(upgraded)
            }
        }
        return pages
    }
}

/// On-demand chapter page resolver invoked by `MangaReaderView` for MangaDex, OTruyen, CuuTruyen (with DRM descrambler), WP-Manga/Themesia (`ts_reader.run`), Suwayomi, and generic REST manga chapters.
enum MangaChapterPageResolver {
    private static let browserUA = LiveMangaSourceEngine.browserUA
    private static let mangaDexUA = LiveMangaSourceEngine.mangaDexUA
    private static let chapterImgRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<img\b[^>]*?(?:data-src|data-original|data-lazy-src|data-cdn|src)=["']([^"']+)["'][^>]*>"#
    )
    private static let tsReaderRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?s)ts_reader\.run\(\s*(\{.*?\})\s*\)"#
    )

    private static func originString(for url: URL) -> String? {
        guard let scheme = url.scheme, let host = url.host else { return nil }
        if let port = url.port { return "\(scheme)://\(host):\(port)/" }
        return "\(scheme)://\(host)/"
    }

    private static func isUniversalPublicImageHost(_ host: String) -> Bool {
        let low = host.lowercased()
        let universalDomains = [
            "googleusercontent.com", "blogspot.com", "bp.blogspot.com",
            "imgur.com", "pbs.twimg.com", "cdn.discordapp.com",
            "media.discordapp.net", "gravatar.com"
        ]
        return universalDomains.contains { low == $0 || low.hasSuffix(".\($0)") }
    }

    private static func registerImageHosts(_ urls: [String], referer: String, userAgent: String = browserUA) {
        var seenHosts = Set<String>()
        let hdrs = ["Referer": referer, "User-Agent": userAgent]
        for raw in urls {
            guard let u = URL(string: raw),
                  let host = u.host?.lowercased(),
                  seenHosts.insert(host).inserted else { continue }
            // NEVER overwrite MangaDex hosts (`uploads.mangadex.org` / `*.mangadex.network`) with browser UA or foreign Referer!
            if host == "mangadex.org" || host.hasSuffix(".mangadex.org") || host.hasSuffix(".mangadex.network") {
                CloudHTTPAuthRegistry.shared.register(host: host, headers: ["User-Agent": mangaDexUA])
                continue
            }
            // Never attach unrelated site Referers onto universal public CDNs (blogspot, imgur, googleusercontent, etc.)
            if isUniversalPublicImageHost(host) {
                continue
            }
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: hdrs,
                allowHTTP: u.scheme?.lowercased() == "http"
            )
        }
    }

    static func resolvePages(for item: CatalogItem, source: SourceManifest? = nil, forceRefresh: Bool = false) async -> [String] {
        if !item.pageURLs.isEmpty {
            if let source, let webURL = UpstreamRunner.webURL(forSource: source)?.absoluteString {
                registerImageHosts(item.pageURLs, referer: webURL)
            } else if let ref = item.detailURL, ref.hasPrefix("http://") || ref.hasPrefix("https://"),
                      let u = URL(string: ref), let origin = originString(for: u) {
                registerImageHosts(item.pageURLs, referer: origin)
            }
            return item.pageURLs
        }
        guard let detail = item.detailURL else { return [] }
        if forceRefresh {
            await MangaChapterPageCache.shared.invalidate(detail)
        }
        let scraperConfig = source?.upstreams.first(where: { $0.kind == .scraper })?.config
        let mangaDexBaseURL = source?.upstreams.first(where: { $0.kind == .mangadex })?.config["baseURL"]?.string
        return await MangaChapterPageCache.shared.resolveOrJoin(detail) {
            await resolvePagesUncached(
                detail: detail,
                scraperConfig: scraperConfig,
                mangaDexBaseURL: mangaDexBaseURL,
                preferFullQuality: forceRefresh
            )
        }
    }

    private static func resolvePagesUncached(
        detail: String,
        scraperConfig: JSONValue? = nil,
        mangaDexBaseURL: String? = nil,
        preferFullQuality: Bool = false
    ) async -> [String] {
        // 0) vBook JS Extension chapter (`vbook://chap|<zipURL>|<chapURL>`)
        if detail.hasPrefix("vbook://chap|") {
            return await VBookUpstreamEngine.resolveComicPages(detailSchemeURL: detail)
        }
        // 0b) Hentai-Park Plugin chapter (`hentaipark://chap|<key>|<workID>|<chapID>|<scriptURL>`)
        if detail.hasPrefix("hentaipark://chap|") {
            return await HentaiParkUpstreamEngine.fetchComicPages(chapSchemeURL: detail)
        }

        // 1) MangaDex at-home server (`mangadex://chapter/<id>`) — ALWAYS cookie-free `ephemeralSession` with 429 retry-after support
        if detail.hasPrefix("mangadex://chapter/") {
            let cid = String(detail.dropFirst("mangadex://chapter/".count))
            let apiBase = LiveMangaSourceEngine.normalizedMangaDexAPIBase(mangaDexBaseURL)
            guard let url = URL(string: "\(apiBase)/at-home/server/\(cid)?forcePort443=true") else { return [] }
            var decoded: JSONValue?
            for attempt in 0..<2 {
                var req = URLRequest(url: url)
                req.timeoutInterval = 12
                req.setValue(mangaDexUA, forHTTPHeaderField: "User-Agent")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                      let http = resp as? HTTPURLResponse else { break }
                if http.statusCode == 429 && attempt == 0 {
                    let retrySec = Double(http.value(forHTTPHeaderField: "Retry-After") ?? "") ?? 0.65
                    try? await Task.sleep(nanoseconds: UInt64(min(max(retrySec, 0.35), 2.0) * 1_000_000_000))
                    continue
                }
                if (200..<300).contains(http.statusCode), let parsed = JSONValue.decodeFast(from: data) {
                    decoded = parsed
                }
                break
            }
            guard let json = decoded,
                  let baseURL = json["baseUrl"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/")),
                  let hash = json["chapter"]?["hash"]?.string else { return [] }
            if let cdnHost = URL(string: baseURL)?.host {
                CloudHTTPAuthRegistry.shared.register(host: cdnHost, headers: ["User-Agent": mangaDexUA])
            }
            CloudHTTPAuthRegistry.shared.register(host: "uploads.mangadex.org", headers: ["User-Agent": mangaDexUA])
            let saverFiles = json["chapter"]?["dataSaver"]?.array?.compactMap(\.string).filter { !$0.isEmpty } ?? []
            let fullFiles = json["chapter"]?["data"]?.array?.compactMap(\.string).filter { !$0.isEmpty } ?? []
            let useSaver = preferFullQuality ? fullFiles.isEmpty : !saverFiles.isEmpty
            let files = useSaver ? saverFiles : (fullFiles.isEmpty ? saverFiles : fullFiles)
            let mode = useSaver ? "data-saver" : "data"
            let effectiveBase = baseURL.isEmpty ? "https://uploads.mangadex.org" : baseURL
            return files.map { "\(effectiveBase)/\(mode)/\(hash)/\($0)" }
        }

        // 2) OTruyen chapter API (`otruyen://chapter|<chapter_api_data>`)
        if detail.hasPrefix("otruyen://chapter|") {
            let apiURLStr = String(detail.dropFirst("otruyen://chapter|".count))
            guard let url = URL(string: apiURLStr) else { return [] }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("https://otruyen.cc/", forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let domainRaw = json["data"]?["domain_cdn"]?.string,
                  let itemNode = json["data"]?["item"],
                  let chPathRaw = itemNode["chapter_path"]?.string,
                  let images = itemNode["chapter_image"]?.array else { return [] }
            let cleanDomain = domainRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let cleanChPath = chPathRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let pages: [String] = images.compactMap { row in
                guard let fileRaw = row["image_file"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !fileRaw.isEmpty else { return nil }
                if fileRaw.hasPrefix("http://") || fileRaw.hasPrefix("https://") {
                    return DynamicAPIMapper.resolveAssetURL(fileRaw, baseURL: nil, fallbackOrigin: URL(string: cleanDomain))
                }
                let cleanFile = fileRaw.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let assembled = cleanChPath.isEmpty ? "\(cleanDomain)/\(cleanFile)" : "\(cleanDomain)/\(cleanChPath)/\(cleanFile)"
                return DynamicAPIMapper.resolveAssetURL(assembled, baseURL: nil, fallbackOrigin: URL(string: cleanDomain))
            }
            if !pages.isEmpty {
                registerImageHosts(pages, referer: "https://otruyen.cc/")
            }
            return pages
        }

        // 3) CuuTruyen chapter API (`cuutruyen://chapter|<baseAPI>|<chapterID>`) with parallel mirror race, dead CDN rewrite, WebView JSON fallback & DRM descrambler!
        if detail.hasPrefix("cuutruyen://chapter|") {
            let rest = String(detail.dropFirst("cuutruyen://chapter|".count))
            let parts = rest.split(separator: "|", maxSplits: 1).map(String.init)
            guard parts.count == 2 else { return [] }
            var candidateBases: [String] = []
            if !parts[0].isEmpty && !parts[0].contains("cuutruyen.moe") && !parts[0].contains("cuutruyen5c844.site") {
                candidateBases.append(parts[0])
            }
            for mirror in [
                "https://cuutruyen.net/api/v2",
                "https://hetcuutruyen.net/api/v2"
            ] where !candidateBases.contains(mirror) {
                candidateBases.append(mirror)
            }
            let chapterID = parts[1]

            func decodeCuuTruyenPages(from data: Data) -> [String] {
                guard let json = JSONValue.decodeFast(from: data),
                      let pages = json["data"]?["pages"]?.array else { return [] }
                return pages.compactMap { page -> String? in
                    guard let rawImg = page["image_url"]?.string, !rawImg.isEmpty else { return nil }
                    let healthyImg = LiveMangaSourceEngine.rewriteDeadCuuTruyenCDN(rawImg)
                    return CuuTruyenDRMDescrambler.attachDRM(page["drm_data"]?.string, to: healthyImg)
                }
            }

            let raced: (base: String, referer: String, pages: [String])? = await withTaskGroup(of: (String, String, [String])?.self) { group in
                for baseAPI in candidateBases {
                    group.addTask {
                        guard let url = URL(string: "\(baseAPI)/chapters/\(chapterID)") else { return nil }
                        let referer = originString(for: url) ?? "https://cuutruyen.net/"
                        let origin = referer.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                        var req = URLRequest(url: url)
                        req.timeoutInterval = 10.0
                        req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
                        req.setValue("application/json", forHTTPHeaderField: "Accept")
                        req.setValue(referer, forHTTPHeaderField: "Referer")
                        req.setValue(origin, forHTTPHeaderField: "Origin")
                        CloudHTTPAuthRegistry.shared.apply(to: &req)
                        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
                            return nil
                        }
                        let resolvedPages = decodeCuuTruyenPages(from: data)
                        return resolvedPages.isEmpty ? nil : (baseAPI, referer, resolvedPages)
                    }
                }
                for await hit in group {
                    if let hit {
                        group.cancelAll()
                        return hit
                    }
                }
                return nil
            }
            if let raced {
                await MirrorFailoverCache.shared.recordHealthyBase(raced.base, forPrimary: parts[0])
                await CuuTruyenMirrorCache.shared.recordWinner(raced.base)
                registerImageHosts(raced.pages, referer: raced.referer)
                return raced.pages
            }

            // Fallback: fetch chapter JSON inside offscreen WKWebView (`credentials: 'include'`) for CF-fronted mirrors (e.g. `hetcuutruyen.net`)
            for baseAPI in candidateBases {
                guard let url = URL(string: "\(baseAPI)/chapters/\(chapterID)"),
                      let referer = originString(for: url),
                      let originURL = URL(string: referer),
                      let data = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(url: url, origin: originURL) else { continue }
                let resolvedPages = decodeCuuTruyenPages(from: data)
                if !resolvedPages.isEmpty {
                    await MirrorFailoverCache.shared.recordHealthyBase(baseAPI, forPrimary: parts[0])
                    await CuuTruyenMirrorCache.shared.recordWinner(baseAPI)
                    registerImageHosts(resolvedPages, referer: referer)
                    return resolvedPages
                }
            }
            return []
        }

        // 3b) Comick native REST chapter (`comick://chapter|<hid>`)
        if detail.hasPrefix("comick://chapter|") {
            let hid = String(detail.dropFirst("comick://chapter|".count))
            return await LiveMangaSourceEngine.resolveComickChapterPages(chapterHID: hid)
        }

        // 4) Suwayomi Server chapter (`suwayomi://chapter|...` or GraphQL `suwayomi://gql-chapter|...`)
        if detail.hasPrefix("suwayomi://chapter|") || detail.hasPrefix("suwayomi://gql-chapter|") {
            return await SuwayomiEngine.resolveChapterPages(detailSchemeURL: detail)
        }

        // 5) Universal WP-Manga / Themesia (`ts_reader.run`) / HTML chapter page (`wpmanga://chapter|<chapterURL>`)
        if detail.hasPrefix("wpmanga://chapter|") {
            let pageURLStr = String(detail.dropFirst("wpmanga://chapter|".count))
            return await resolveHTMLChapterPages(from: pageURLStr)
        }

        // 6) Generic HTTP(S) REST JSON or HTML manga chapter URL (prefer CSS chapterImageSelector when configured)
        if detail.hasPrefix("http://") || detail.hasPrefix("https://") {
            guard let url = URL(string: detail) else { return [] }
            let referer = originString(for: url) ?? detail
            if let cfg = scraperConfig,
               let sel = cfg["chapterImageSelector"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !sel.isEmpty {
                let cssPages = await CSSWebScraperEngine.fetchWebChapterImages(url: url, config: cfg)
                if !cssPages.isEmpty { return cssPages }
            }
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else { return [] }

            // Try JSON payload first (`pages`, `images`, `data.pages`, `data.item.chapter_image`)
            if let json = JSONValue.decodeFast(from: data) {
                let cdnBase = JSONPathResolver.extractString(from: json, path: "data.domain_cdn|domain_cdn|cdn|baseUrl")
                let chPath = JSONPathResolver.extractString(from: json, path: "data.item.chapter_path|chapter_path")
                let candidateLists = [
                    JSONPathResolver.extractStringArray(from: json, path: "data.pages.*.image_url|pages.*.image_url|data.pages|pages|images|data.images"),
                    JSONPathResolver.extractStringArray(from: json, path: "data.item.chapter_image.*.image_file|chapter_image.*.image_file")
                ]
                for list in candidateLists where !list.isEmpty {
                    let base: String? = {
                        if let cdnBase, let chPath, !chPath.isEmpty { return "\(cdnBase)/\(chPath)" }
                        return cdnBase
                    }()
                    let resolved = list.compactMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: base, fallbackOrigin: url) }
                    if !resolved.isEmpty {
                        registerImageHosts(resolved, referer: referer)
                        return resolved
                    }
                }
            }
            if let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                let effectiveURL = resp.url ?? url
                let cssFallback: [String] = {
                    if let cfg = scraperConfig {
                        let sel = (cfg["chapterImageSelector"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let doc = HTMLParser.parse(html, baseURL: effectiveURL)
                        return CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: effectiveURL, selector: sel)
                    }
                    return []
                }()
                let extracted = extractHTMLChapterImages(html: html, pageURL: effectiveURL)
                let final = extracted.isEmpty ? cssFallback : extracted
                if !final.isEmpty { registerImageHosts(final, referer: referer) }
                return final
            }
        }
        return []
    }

    private static func resolveHTMLChapterPages(from pageURLStr: String) async -> [String] {
        guard let rawURL = URL(string: pageURLStr) else { return [] }
        let referer = originString(for: rawURL) ?? pageURLStr
        if let host = rawURL.host {
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: ["Referer": referer, "User-Agent": browserUA],
                allowHTTP: rawURL.scheme?.lowercased() == "http"
            )
        }

        // WeebCentral chapters load pages via HTMX `/chapters/<id>/images?is_prev=False&reading_style=long_strip`
        if rawURL.host?.lowercased().contains("weebcentral") == true,
           rawURL.path.contains("/chapters/"),
           !rawURL.path.hasSuffix("/images"),
           let wcImagesURL = URL(string: rawURL.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/images?is_prev=False&reading_style=long_strip") {
            var wcReq = URLRequest(url: wcImagesURL)
            wcReq.timeoutInterval = 12
            wcReq.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            wcReq.setValue(rawURL.absoluteString, forHTTPHeaderField: "Referer")
            wcReq.setValue("true", forHTTPHeaderField: "HX-Request")
            CloudHTTPAuthRegistry.shared.apply(to: &wcReq)
            if let (wcData, wcResp) = try? await MeineNetwork.apiSession.data(for: wcReq),
               (200..<300).contains((wcResp as? HTTPURLResponse)?.statusCode ?? 0),
               let wcHTML = String(data: wcData, encoding: .utf8) ?? String(data: wcData, encoding: .isoLatin1) {
                let wcPages = extractHTMLChapterImages(html: wcHTML, pageURL: wcResp.url ?? wcImagesURL)
                if !wcPages.isEmpty { return wcPages }
            }
        }

        // Try `rawURL` FIRST (prevents breaking non-Madara sites with `?style=list`), and only try `?style=list`
        // AFTER if `rawURL` yielded <= 1 page AND the HTML has Madara/WP markers!
        let lowerRaw = rawURL.absoluteString.lowercased()
        let isDuaLeo = lowerRaw.contains("dualeotruyen")
        var bestPages: [String] = []
        var bestMatchedContainer = false
        var sawCloudflare = false
        var sawCanvasOrObfuscated = isDuaLeo
        var effectivePageURL: URL = rawURL
        var shouldTryMadaraStyleList = false

        func probeChapterURL(_ candidateURL: URL) async -> (pages: [String], matchedContainer: Bool, isMadara: Bool)? {
            var req = URLRequest(url: candidateURL)
            req.timeoutInterval = 12
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else {
                return nil
            }
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if status == 403 || status == 503 || status == 520 || status == 521 || status == 429 {
                sawCloudflare = true
                return nil
            }
            guard (200..<300).contains(status),
                  let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
                return nil
            }
            if HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: html, title: "") {
                sawCloudflare = true
                return nil
            }
            let effectiveURL = resp.url ?? candidateURL
            effectivePageURL = effectiveURL
            let lowerHTML = html.lowercased()
            if lowerHTML.contains("<canvas")
                || lowerHTML.contains("data:image/gif")
                || lowerHTML.contains("content_view_chap")
                || lowerHTML.contains("id=\"__next\"")
                || lowerHTML.contains("id=\"__nuxt\"")
                || lowerHTML.contains("div class=\"lazy") {
                sawCanvasOrObfuscated = true
            }
            let isMadara = lowerHTML.contains("wp-manga") || lowerHTML.contains("wp-content") || lowerHTML.contains("reading-content")
            let detailed = extractHTMLChapterImagesDetailed(html: html, pageURL: effectiveURL)
            return (detailed.pages, detailed.matchedContainer, isMadara)
        }

        if let first = await probeChapterURL(rawURL) {
            bestPages = first.pages
            bestMatchedContainer = first.matchedContainer
            if first.isMadara && !isDuaLeo && !lowerRaw.contains("style=") && (!first.matchedContainer || first.pages.count <= 1) {
                shouldTryMadaraStyleList = true
            }
        }

        if shouldTryMadaraStyleList,
           var comps = URLComponents(url: rawURL, resolvingAgainstBaseURL: false) {
            var q = comps.queryItems ?? []
            q.append(URLQueryItem(name: "style", value: "list"))
            comps.queryItems = q
            if let listURL = comps.url, listURL != rawURL,
               let second = await probeChapterURL(listURL) {
                if (second.matchedContainer && !bestMatchedContainer) || second.pages.count > bestPages.count {
                    bestPages = second.pages
                    bestMatchedContainer = second.matchedContainer
                }
            }
        }

        // Escalate to offscreen WKWebView canvas/DOM extractor (`dualeo_hook.js` + `dualeo_pages.js` pattern)
        // whenever HTML scraping hits Cloudflare, canvas/SPA obfuscation, incoherent fallback URLs, or returns <= 2 pages!
        let coherent = looksLikeCoherentChapterSeries(bestPages)
        if bestPages.count <= 2
            || sawCloudflare
            || (!bestMatchedContainer && !coherent)
            || (sawCanvasOrObfuscated && (!bestMatchedContainer || bestPages.count <= 3)) {
            let effectiveRef = originString(for: effectivePageURL) ?? referer
            let wvPages = await HeadlessWebViewFetcher.shared.extractChapterImagesViaWebView(
                url: effectivePageURL,
                referer: effectiveRef
            )
            if (!bestMatchedContainer && wvPages.count >= 2)
                || (wvPages.count >= 3 && !coherent)
                || wvPages.count > bestPages.count {
                registerImageHosts(wvPages, referer: effectiveRef)
                return wvPages
            }
        }
        return bestPages
    }

    private static func looksLikeCoherentChapterSeries(_ pages: [String]) -> Bool {
        guard pages.count >= 3 else { return false }
        var parentCounts: [String: Int] = [:]
        var numberedCount = 0
        let numRx = try? NSRegularExpression(
            pattern: #"(?:^|[\/_-])(?:p|page|img|chap|ch)?0*[0-9]{1,4}(?:\.(?:jpg|jpeg|png|webp|avif)|$|[\/_-])"#,
            options: [.caseInsensitive]
        )
        for p in pages {
            if let u = URL(string: p) {
                let host = (u.host ?? "").lowercased()
                let parent = (u.deletingLastPathComponent().path).lowercased()
                let key = "\(host)\(parent)"
                parentCounts[key, default: 0] += 1
                let tail = u.lastPathComponent
                if let numRx,
                   numRx.firstMatch(in: tail, range: NSRange(location: 0, length: (tail as NSString).length)) != nil {
                    numberedCount += 1
                }
            }
        }
        let topParentCount = parentCounts.values.max() ?? 0
        if Double(topParentCount) / Double(pages.count) >= 0.6 {
            return true
        }
        return numberedCount >= 2
    }

    private static func cleanJSONTrailingCommas(_ raw: String) -> String {
        guard let rx = try? NSRegularExpression(pattern: #",\s*([}\]])"#) else { return raw }
        let ns = raw as NSString
        return rx.stringByReplacingMatches(in: raw, range: NSRange(location: 0, length: ns.length), withTemplate: "$1")
    }

    static func extractHTMLChapterImages(html: String, pageURL: URL) -> [String] {
        extractHTMLChapterImagesDetailed(html: html, pageURL: pageURL).pages
    }

    private static func extractHTMLChapterImagesDetailed(html: String, pageURL: URL) -> (pages: [String], matchedContainer: Bool) {
        let referer = originString(for: pageURL) ?? pageURL.absoluteString
        var registeredHosts = Set<String>()
        func registerHostOnce(_ abs: URL) {
            if let imgHost = abs.host?.lowercased(),
               !isUniversalPublicImageHost(imgHost),
               registeredHosts.insert(imgHost).inserted {
                CloudHTTPAuthRegistry.shared.register(
                    host: imgHost,
                    headers: ["Referer": referer, "User-Agent": browserUA],
                    allowHTTP: abs.scheme?.lowercased() == "http"
                )
            }
        }

        // Strategy 0: Native CryptoKit Dưa Leo Truyện v10 script-encoded chapter fast path
        let v10Pages = DuaLeoV10Decoder.extractPages(fromHTML: html, pageURL: pageURL)
        if !v10Pages.isEmpty {
            for raw in v10Pages {
                if let abs = URL(string: raw) { registerHostOnce(abs) }
            }
            return (v10Pages, true)
        }

        // Strategy A: Themesia / MangaStream `ts_reader.run({...})` clean JSON image list
        if html.contains("ts_reader.run"), let tsReaderRegex {
            let ns = html as NSString
            if let match = tsReaderRegex.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
               match.numberOfRanges >= 2 {
                let jsonStr = cleanJSONTrailingCommas(ns.substring(with: match.range(at: 1)))
                if let jsonData = jsonStr.data(using: .utf8),
                   let parsed = JSONValue.decodeFast(from: jsonData),
                   let sources = parsed["sources"]?.array {
                    var pages: [String] = []
                    for src in sources {
                        for img in src["images"]?.array?.compactMap(\.string) ?? [] {
                            if let resolved = DynamicAPIMapper.resolveAssetURL(img, baseURL: nil, fallbackOrigin: pageURL),
                               let abs = URL(string: resolved) {
                                registerHostOnce(abs)
                                pages.append(resolved)
                            }
                        }
                        if !pages.isEmpty { return (pages, true) }
                    }
                }
            }
        }

        // Strategy B: Madara `chapter_preloaded_images` & JS `imgHttps` / `chapterImages` arrays
        if html.contains("chapter_preloaded_images") || html.contains("imgHttps") || html.contains("chapterImages") || html.contains("lstImages") {
            let patterns = [
                #"(?s)chapter_preloaded_images\s*=\s*(\[[^\]]+\]|\{[^}]+\})"#,
                #"(?s)(?:var|let|const)\s+(?:imgHttps|chapterImages|lstImages)\s*=\s*(\[[^\]]+\])"#
            ]
            let ns = html as NSString
            for pat in patterns {
                guard let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]),
                      let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
                      m.numberOfRanges >= 2 else { continue }
                let rawBlock = ns.substring(with: m.range(at: 1))
                    .replacingOccurrences(of: #"\/"#, with: "/")
                if let urlRx = try? NSRegularExpression(pattern: #"["']((?:https?:)?//[^"'\s\\]+|/[^"'\s\\]+\.(?:jpg|jpeg|png|webp|avif|gif)[^"'\s\\]*)["']"#, options: [.caseInsensitive]) {
                    let bNS = rawBlock as NSString
                    var pages: [String] = []
                    var seen = Set<String>()
                    for um in urlRx.matches(in: rawBlock, range: NSRange(location: 0, length: bNS.length)) where um.numberOfRanges >= 2 {
                        let rawURL = MediaFolderGrouper.decodeHTMLEntities(bNS.substring(with: um.range(at: 1)))
                        guard let resolved = DynamicAPIMapper.resolveAssetURL(rawURL, baseURL: nil, fallbackOrigin: pageURL),
                              !CSSWebScraperEngine.isProbableAdAssetURL(resolved.lowercased()),
                              let abs = URL(string: resolved),
                              seen.insert(resolved).inserted else { continue }
                        registerHostOnce(abs)
                        pages.append(resolved)
                    }
                    if !pages.isEmpty { return (pages, true) }
                }
            }
        }

        // Strategy C: DOM-scoped reader containers FIRST (eliminates ads, site logos, and related-manga covers!)
        // Also extract inline CSS `display:none` decoy classes (e.g. Dưa Leo Truyện randomized `.er1n30{display:none!important}`)
        // so honeypot `<img>` elements inside `.content_view_chap` are cleanly dropped!
        var hiddenCSSClasses = Set<String>()
        if let cssRx = try? NSRegularExpression(
            pattern: #"\.([a-zA-Z0-9_-]+)\s*\{[^}]*display\s*:\s*none"#,
            options: [.caseInsensitive]
        ) {
            let nsHTML = html as NSString
            let matches = cssRx.matches(in: html, range: NSRange(location: 0, length: nsHTML.length))
            for m in matches where m.numberOfRanges >= 2 {
                let cls = nsHTML.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if !cls.isEmpty { hiddenCSSClasses.insert(cls) }
            }
        }
        func isHiddenDecoyNode(_ img: HTMLNode) -> Bool {
            var cur: HTMLNode? = img
            var hops = 0
            while let node = cur, hops < 3 {
                let inlineStyle = node.attr("style").lowercased().replacingOccurrences(of: " ", with: "")
                if inlineStyle.contains("display:none") || inlineStyle.contains("visibility:hidden") {
                    return true
                }
                if !hiddenCSSClasses.isEmpty {
                    let clsTokens = node.attr("class").lowercased().split(whereSeparator: { $0.isWhitespace })
                    if clsTokens.contains(where: { hiddenCSSClasses.contains(String($0)) }) {
                        return true
                    }
                }
                cur = node.parent
                hops += 1
            }
            return false
        }
        func isInsideExcludedNonReaderSubtree(_ img: HTMLNode) -> Bool {
            let excludedTags: Set<String> = ["header", "footer", "nav", "aside", "form"]
            let badSubtreeTokens = [
                "comment", "disqus", "fb-comments", "cmt", "binhluan", "reply",
                "sidebar", "widget", "footer", "header", "navbar", "menu",
                "related", "recommend", "suggest", "popular", "trending", "ranking",
                "banner", "advert", "adsbox", "popup", "modal",
                "social", "share", "donate", "author-box", "user-info", "profile",
                "breadcrumb", "pagination", "chap-nav", "chapter-nav"
            ]
            var cur: HTMLNode? = img.parent
            var hops = 0
            while let node = cur, hops < 10 {
                if excludedTags.contains(node.tagName.lowercased()) {
                    return true
                }
                let idLow = node.attr("id").lowercased()
                let clsLow = node.attr("class").lowercased()
                let combined = "\(idLow) \(clsLow)"
                if badSubtreeTokens.contains(where: { combined.contains($0) }) {
                    return true
                }
                cur = node.parent
                hops += 1
            }
            return false
        }
        func isBannerOrPlaceholderImage(_ lowerURL: String) -> Bool {
            let strippedPath = lowerURL.components(separatedBy: "?").first ?? lowerURL
            if strippedPath.hasSuffix(".svg") || strippedPath.hasSuffix(".gif") { return true }
            let blockedSubstrings = [
                "/upbia/", "upbia", "prod_loading", "no-image",
                "dualeotruyen.png", "nettruyenviet.webp", "googleg_standard_color",
                "donate", "credit", "discord",
                "avatar", "emoji", "sticker", "emoticon", "smiley", "reaction",
                "gravatar", "fbcdn.net/v/", "meme", "troll", "comment", "binhluan",
                "watermark", "thongbao", "notice", "warning", "quangcao", "banner",
                "recruit", "tuyendung", "fanpage", "facebook.com", "zalo", "tiktok", "youtube",
                "loader", "spinner", "loading", "blank", "spacer", "pixel", "1x1",
                "/themes/", "/assets/img/", "/icons/", "logo"
            ]
            return blockedSubstrings.contains(where: { lowerURL.contains($0) })
        }
        func isSuspiciousNonPageImg(_ img: HTMLNode, lowerURL: String) -> Bool {
            let wRaw = img.attr("width").trimmingCharacters(in: .whitespacesAndNewlines)
            if !wRaw.isEmpty, let w = Int(wRaw.replacingOccurrences(of: "px", with: "")), w > 0, w < 160 {
                return true
            }
            let hRaw = img.attr("height").trimmingCharacters(in: .whitespacesAndNewlines)
            if !hRaw.isEmpty, let h = Int(hRaw.replacingOccurrences(of: "px", with: "")), h > 0, h < 160 {
                return true
            }
            let ownMeta = "\(img.attr("class")) \(img.attr("id")) \(img.attr("alt"))".lowercased()
            let badOwnTokens = [
                "avatar", "emoji", "sticker", "emoticon", "smiley", "meme",
                "logo", "icon", "badge", "flag", "thumb", "cover", "poster", "banner", "ads"
            ]
            if badOwnTokens.contains(where: { ownMeta.contains($0) }) {
                return true
            }
            return isBannerOrPlaceholderImage(lowerURL)
        }

        let doc = HTMLParser.parse(html, baseURL: pageURL)
        let readerSelectors = [
            "#image-container img",
            "#image-container .lazy[data-src]",
            "div.lazy[data-src]",
            "#vungdoc img",
            ".vung_doc img",
            "#readerarea img",
            ".reading-content img",
            ".page-break img",
            ".reader-area img",
            ".page-chapter img",
            ".reading-detail img",
            ".content_view_chap img",
            ".chap_view img",
            ".content_detail img",
            ".container-chapter-reader img",
            ".chapter-content img",
            ".chapter-images img",
            ".list-image-detail img",
            ".vung-doc img",
            ".chapter_content img",
            "#chapter-content img",
            "#image-list img",
            "img.wp-manga-chapter-img",
            "img.ts-main-image",
            ".box_doc img",
            ".viewer-cnt img",
            ".comic_wraCon img"
        ]
        for sel in readerSelectors {
            let nodes = doc.select(sel)
            guard !nodes.isEmpty else { continue }
            var scopedPages: [String] = []
            var seen = Set<String>()
            for img in nodes {
                if isHiddenDecoyNode(img) || isInsideExcludedNonReaderSubtree(img) { continue }
                let resolvedOpt = LiveMangaSourceEngine.extractBestImageURL(from: img, relativeTo: pageURL)
                    ?? LiveMangaSourceEngine.extractBackgroundImageURL(from: img, relativeTo: pageURL)
                guard let resolved = resolvedOpt,
                      let abs = URL(string: resolved) else { continue }
                let lower = resolved.lowercased()
                if isSuspiciousNonPageImg(img, lowerURL: lower) { continue }
                registerHostOnce(abs)
                if seen.insert(abs.absoluteString).inserted {
                    scopedPages.append(abs.absoluteString)
                }
            }
            if !scopedPages.isEmpty { return (scopedPages, true) }
        }

        // Strategy D: Whole-page DOM `<img>` fallback with strict lazy-attr priority, subtree exclusion & ad/icon rejection (never blocks /uploads/)
        var pages: [String] = []
        var seen = Set<String>()
        for img in doc.select("img") {
            if isHiddenDecoyNode(img) || isInsideExcludedNonReaderSubtree(img) { continue }
            guard let resolved = LiveMangaSourceEngine.extractBestImageURL(from: img, relativeTo: pageURL),
                  let abs = URL(string: resolved) else { continue }
            let lower = resolved.lowercased()
            if CSSWebScraperEngine.isProbableAdAssetURL(lower)
                || isSuspiciousNonPageImg(img, lowerURL: lower)
                || lower.contains("favicon") {
                continue
            }
            registerHostOnce(abs)
            if seen.insert(abs.absoluteString).inserted {
                pages.append(abs.absoluteString)
            }
        }
        return (pages, false)
    }
}

// MARK: - Stremio Addon (`manifest.json`) Engine (Multi-Catalog + TV Series `/meta/` + Subtitles + ProxyHeaders)

enum StremioAddonEngine {
    static func parseManifestIfStremio(data: Data, manifestURL: URL) -> SourceManifest? {
        guard let json = JSONValue.decodeFast(from: data),
              let name = json["name"]?.string, !name.isEmpty,
              let catalogs = json["catalogs"]?.array, !catalogs.isEmpty,
              json["resources"] != nil else { return nil }

        let baseStr = manifestURL.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let firstCat = catalogs.first
        let catType = firstCat?["type"]?.string ?? "movie"
        let catID = firstCat?["id"]?.string ?? "top"
        let addonID = json["id"]?.string ?? StableHash.sha256Hex(of: baseStr).prefix(10).description
        let desc = json["description"]?.string ?? "Stremio Addon"

        var declaredGenres: [String] = []
        var compactCatalogs: [JSONValue] = []
        for cat in catalogs.prefix(6) {
            if let ct = cat["type"]?.string, let cid = cat["id"]?.string {
                compactCatalogs.append(.object(["type": .string(ct), "id": .string(cid)]))
            }
            for g in cat["genres"]?.array?.compactMap(\.string) ?? [] where !declaredGenres.contains(g) {
                declaredGenres.append(g)
            }
            for ex in cat["extra"]?.array ?? [] where ex["name"]?.string == "genre" {
                for opt in ex["options"]?.array?.compactMap(\.string) ?? [] where !declaredGenres.contains(opt) {
                    declaredGenres.append(opt)
                }
            }
        }
        let latestCatID = catalogs.first(where: {
            let id = ($0["id"]?.string ?? "").lowercased()
            let nm = ($0["name"]?.string ?? "").lowercased()
            return id.contains("new") || id.contains("latest") || id.contains("recent") || nm.contains("new")
        })?["id"]?.string ?? catID

        let declaredResources: [String] = (json["resources"]?.array ?? []).compactMap { entry in
            entry.string ?? entry["name"]?.string
        }

        let isAdult = json["behaviorHints"]?["adult"]?.bool ?? json["adult"]?.bool ?? json["nsfw"]?.bool ?? false

        var cfgDict: [String: JSONValue] = [
            "baseURL": .string(baseStr),
            "catalogType": .string(catType),
            "catalogID": .string(catID),
            "latestCatalogID": .string(latestCatID),
            "catalogs": .array(compactCatalogs)
        ]
        if !declaredResources.isEmpty {
            cfgDict["resources"] = .array(declaredResources.map { .string($0) })
        }
        if !declaredGenres.isEmpty {
            cfgDict["genres"] = .array(declaredGenres.map { .string($0) })
        }

        return SourceManifest(
            id: SourceID(rawValue: "stremio.\(addonID.replacingOccurrences(of: " ", with: "-").lowercased())"),
            name: name,
            version: json["version"]?.string ?? "1.0",
            updateURL: manifestURL,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "STREMIO ADDON",
                tagline: desc,
                iconSymbol: "film.stack.fill",
                accentHex: "#8B5CF6",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "stremio-main",
                    kind: .stremioAddon,
                    config: .object(cfgDict),
                    name: name,
                    category: isAdult ? "18+ (NSFW)" : "Phim & Series",
                    isNSFW: isAdult,
                    enabled: true
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    static func genres(from config: JSONValue) -> [SourceGenre] {
        let declared = config["genres"]?.array?.compactMap(\.string) ?? []
        let fallback = [
            "Action", "Adventure", "Animation", "Biography", "Comedy", "Crime",
            "Documentary", "Drama", "Family", "Fantasy", "History", "Horror",
            "Music", "Mystery", "Romance", "Sci-Fi", "Sport", "Thriller", "War",
            "Western", "Anime", "K-Drama"
        ]
        let rawList = declared.isEmpty ? fallback : declared
        var seen = Set<String>()
        var out: [SourceGenre] = []
        for raw in rawList {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !MovieGenreNormalizer.isNoiseTag(trimmed) else { continue }
            let display = MovieGenreNormalizer.normalize(trimmed, kind: .cinema) ?? trimmed
            let slug = GenreSlugHelper.slugify(display)
            guard !slug.isEmpty, seen.insert(slug).inserted else { continue }
            out.append(SourceGenre(id: raw, name: display, slug: slug))
        }
        return out
    }

    static func fetchCatalog(upstreamID: String, config: JSONValue) async -> (items: [CatalogItem], error: String?) {
        let res = await fetchCatalogPage(upstreamID: upstreamID, config: config, sort: .popular, page: 1, genre: nil)
        return (res.items, res.error)
    }

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?
    ) async -> CatalogPageResult {
        guard let base = config["baseURL"]?.string else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Thiếu baseURL Stremio Addon.")
        }
        let safePage = max(1, page)
        let skip = (safePage - 1) * 24

        // Support multi-catalog Stremio addons (e.g. Cinemeta Movies + Series) on page 1
        var targets: [(type: String, id: String)] = []
        if let cats = config["catalogs"]?.array, !cats.isEmpty, sort == .popular, safePage == 1 {
            for c in cats.prefix(2) {
                if let t = c["type"]?.string, let i = c["id"]?.string {
                    targets.append((t, i))
                }
            }
        }
        if targets.isEmpty {
            let type = config["catalogType"]?.string ?? "movie"
            let catID = sort == .latest
                ? (config["latestCatalogID"]?.string ?? config["catalogID"]?.string ?? "top")
                : (config["catalogID"]?.string ?? "top")
            targets = [(type, catID)]
        }

        var extras: [String] = []
        if let genre, !genre.name.isEmpty {
            let addonGenres = genres(from: config)
            let resolvedRawGenre = addonGenres.first(where: { GenreSlugHelper.matches($0, selected: genre) })?.id
                ?? (addonGenres.contains(where: { $0.id.caseInsensitiveCompare(genre.id) == .orderedSame }) ? genre.id : genre.name)
            if let enc = resolvedRawGenre.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) {
                extras.append("genre=\(enc)")
            }
        }
        if skip > 0 {
            extras.append("skip=\(skip)")
        }

        let extraSuffix = extras.isEmpty ? "" : "/\(extras.joined(separator: "&"))"
        let fetchedBatches: [(Int, (items: [CatalogItem], error: String?))] = await withTaskGroup(of: (Int, (items: [CatalogItem], error: String?)).self) { group in
            for (idx, target) in targets.enumerated() {
                group.addTask {
                    let path = "\(base)/catalog/\(target.type)/\(target.id)\(extraSuffix).json"
                    guard let url = URL(string: path) else { return (idx, ([], nil)) }
                    let res = await loadMetas(url: url, base: base, upstreamID: upstreamID, defaultType: target.type)
                    return (idx, res)
                }
            }
            var out: [(Int, (items: [CatalogItem], error: String?))] = []
            for await pair in group { out.append(pair) }
            return out.sorted { $0.0 < $1.0 }
        }

        var allItems: [CatalogItem] = []
        var seen = Set<String>()
        var lastErr: String?
        for (_, res) in fetchedBatches {
            if let err = res.error { lastErr = err }
            for item in res.items where seen.insert(item.id).inserted {
                allItems.append(item)
            }
        }
        return CatalogPageResult(
            items: allItems,
            hasNextPage: allItems.count >= 16,
            nextPage: safePage + 1,
            error: allItems.isEmpty ? lastErr : nil
        )
    }

    static func search(upstreamID: String, config: JSONValue, query: String) async -> (items: [CatalogItem], error: String?) {
        guard let base = config["baseURL"]?.string,
              let enc = query.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) else { return ([], nil) }
        let type = config["catalogType"]?.string ?? "movie"
        let catID = config["catalogID"]?.string ?? "top"
        guard let url = URL(string: "\(base)/catalog/\(type)/\(catID)/search=\(enc).json") else { return ([], nil) }
        return await loadMetas(url: url, base: base, upstreamID: "\(upstreamID)-s", defaultType: type)
    }

    private static func loadMetas(url: URL, base: String, upstreamID: String, defaultType: String) async -> (items: [CatalogItem], error: String?) {
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let metas = json["metas"]?.array else {
            return ([], "Không thể tải danh mục từ Stremio Addon.")
        }
        let items: [CatalogItem] = metas.compactMap { m in
            guard let id = m["id"]?.string, let name = m["name"]?.string else { return nil }
            let type = m["type"]?.string ?? defaultType
            return CatalogItem(
                id: "\(upstreamID)-\(type)-\(id)",
                title: name,
                subtitle: m["releaseInfo"]?.string ?? type.capitalized,
                kind: .cinema,
                symbol: MediaKind.cinema.symbol,
                coverURL: m["poster"]?.string,
                backdropURL: m["background"]?.string,
                synopsis: m["description"]?.string,
                year: m["releaseInfo"]?.string,
                genres: m["genres"]?.array?.compactMap(\.string) ?? [],
                rating: m["imdbRating"]?.string.flatMap(Double.init),
                badge: type.uppercased(),
                seriesID: id,
                seriesTitle: name,
                detailURL: "stremio://meta|\(base)|\(type)|\(id)"
            )
        }
        return (items, items.isEmpty ? "Addon Stremio trả về 0 mục." : nil)
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        let isStreamOnly = detailSchemeURL.hasPrefix("stremio://stream|")
        let prefix = isStreamOnly ? "stremio://stream|" : "stremio://meta|"
        let rest = String(detailSchemeURL.dropFirst(prefix.count))
        let parts = rest.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3 else { return nil }
        let (base, type, id) = (parts[0], parts[1], parts[2])
        var idAllowed = CharacterSet.urlPathAllowed
        idAllowed.remove(charactersIn: "/?#")
        let encID = id.addingPercentEncoding(withAllowedCharacters: idAllowed) ?? id

        // Check declared Stremio addon resources so metadata-only addons never stall 12s on nonexistent /stream or /subtitles!
        let declaredRes: Set<String> = {
            let list = source.upstreams
                .first(where: { $0.kind == .stremioAddon })?
                .config["resources"]?.array?
                .compactMap { $0.string?.lowercased() } ?? []
            return Set(list)
        }()
        let supportsStream = declaredRes.isEmpty || declaredRes.contains("stream") || isStreamOnly
        let supportsSubtitles = declaredRes.contains("subtitles")

        @Sendable
        func fetchJSON(_ urlStr: String) async -> JSONValue? {
            guard let u = URL(string: urlStr) else { return nil }
            var req = URLRequest(url: u)
            req.timeoutInterval = 8
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (d, r) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((r as? HTTPURLResponse)?.statusCode ?? 0) else { return nil }
            return JSONValue.decodeFast(from: d)
        }

        async let metaTask: JSONValue? = isStreamOnly ? nil : fetchJSON("\(base)/meta/\(type)/\(encID).json")
        async let streamTask: JSONValue? = supportsStream ? fetchJSON("\(base)/stream/\(type)/\(encID).json") : nil
        async let subTask: JSONValue? = supportsSubtitles ? fetchJSON("\(base)/subtitles/\(type)/\(encID).json") : nil

        let (metaJSON, streamJSON, subJSON) = await (metaTask, streamTask, subTask)
        var updated = work
        let firstSubtitle = subJSON?["subtitles"]?.array?.first?["url"]?.string
        var resolvedSeriesEpisodes: [CatalogItem] = []

        // 1) Enrich metadata & TV series `videos[]` episodes from `/meta/{type}/{id}.json`
        if let meta = metaJSON?["meta"] {
            if let desc = meta["description"]?.string, !desc.isEmpty { updated.synopsis = desc }
            if let bg = meta["background"]?.string, !bg.isEmpty { updated.backdropURL = bg }
            if let yr = meta["releaseInfo"]?.string, !yr.isEmpty { updated.year = yr }
            if let cast = meta["cast"]?.array?.compactMap(\.string), !cast.isEmpty { updated.cast = cast }
            if let dir = meta["director"]?.array?.compactMap(\.string).first { updated.director = dir }
            if let genres = meta["genres"]?.array?.compactMap(\.string), !genres.isEmpty { updated.genres = genres }
            if let videos = meta["videos"]?.array, !videos.isEmpty {
                for (idx, v) in videos.enumerated() {
                    guard let vid = v["id"]?.string, !vid.isEmpty else { continue }
                    let season = v["season"]?.int ?? 1
                    let ep = v["episode"]?.int ?? v["number"]?.int ?? (idx + 1)
                    let epTitle = v["title"]?.string ?? v["name"]?.string ?? "Tập \(ep)"
                    resolvedSeriesEpisodes.append(CatalogItem(
                        id: "\(work.id)-vid-\(vid)",
                        title: "S\(season)E\(ep) · \(epTitle)",
                        subtitle: v["overview"]?.string ?? updated.title,
                        kind: .cinema,
                        symbol: MediaKind.cinema.symbol,
                        coverURL: v["thumbnail"]?.string ?? updated.coverURL,
                        backdropURL: updated.backdropURL,
                        synopsis: v["overview"]?.string ?? updated.synopsis,
                        subtitleURL: firstSubtitle,
                        seriesID: updated.id,
                        seriesTitle: updated.title,
                        season: season,
                        episode: ep,
                        episodeTotal: videos.count,
                        detailURL: "stremio://stream|\(base)|\(type)|\(vid)"
                    ))
                }
                if !resolvedSeriesEpisodes.isEmpty {
                    updated.episodes = resolvedSeriesEpisodes
                }
            }
        }

        // 2) Resolve direct HTTP/HLS streams AND bridge `infoHash` P2P torrent streams directly through TorrServer!
        var resolvedPlayable: [CatalogItem] = []
        if resolvedSeriesEpisodes.isEmpty, let streams = streamJSON?["streams"]?.array {
            resolvedPlayable = streams.enumerated().compactMap { idx, s in
                if let direct = s["url"]?.string, !direct.isEmpty {
                    if let proxyHeaders = s["behaviorHints"]?["proxyHeaders"]?["request"]?.object,
                       let u = URL(string: direct), let host = u.host {
                        var map: [String: String] = [:]
                        for (k, v) in proxyHeaders {
                            if let sv = v.stringified { map[k] = sv }
                        }
                        if !map.isEmpty {
                            CloudHTTPAuthRegistry.shared.register(host: host, headers: map, allowHTTP: u.scheme?.lowercased() == "http", sourceID: source.id.rawValue)
                        }
                    }
                    let label = s["title"]?.string ?? s["name"]?.string ?? "Nguồn \(idx + 1)"
                    return CatalogItem(
                        id: "\(work.id)-stream-\(idx)",
                        title: label,
                        subtitle: s["name"]?.string ?? "Stremio",
                        kind: .cinema,
                        symbol: MediaKind.cinema.symbol,
                        streamURL: direct,
                        coverURL: updated.coverURL,
                        backdropURL: updated.backdropURL,
                        synopsis: updated.synopsis,
                        subtitleURL: firstSubtitle,
                        seriesID: updated.id,
                        seriesTitle: updated.title,
                        episode: idx + 1,
                        episodeTotal: streams.count
                    )
                } else if let hash = s["infoHash"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !hash.isEmpty {
                    let fileIdx = s["fileIdx"]?.int
                    let trackers = s["sources"]?.array?.compactMap(\.string) ?? []
                    let fileName = s["behaviorHints"]?["filename"]?.string
                    let rawLabel = s["title"]?.string ?? s["description"]?.string
                    let label = rawLabel ?? fileName ?? s["name"]?.string ?? "Torrent \(idx + 1)"
                    let synthetic = TorrServerEngine.buildSyntheticEpisodeURL(
                        infoHash: hash,
                        fileIdx: fileIdx,
                        title: updated.title,
                        trackers: trackers
                    )
                    return CatalogItem(
                        id: "\(work.id)-torrent-\(idx)",
                        title: label,
                        subtitle: "TorrServer · \(s["name"]?.string ?? "P2P")",
                        kind: .cinema,
                        symbol: "externaldrive.connected.to.line.below",
                        streamURL: synthetic,
                        coverURL: updated.coverURL,
                        backdropURL: updated.backdropURL,
                        synopsis: updated.synopsis,
                        badge: "P2P",
                        subtitleURL: firstSubtitle,
                        seriesID: updated.id,
                        seriesTitle: updated.title,
                        episode: idx + 1,
                        episodeTotal: streams.count
                    )
                }
                return nil
            }
            if !resolvedPlayable.isEmpty {
                updated.episodes = resolvedPlayable
            }
        }
        guard !resolvedSeriesEpisodes.isEmpty || !resolvedPlayable.isEmpty else { return nil }
        return updated
    }
}

// MARK: - OPDS 1.2 (Atom XML) & OPDS 2.0 (JSON) Ebook / Novel Engine

enum OPDSEngine {
    private static let entryRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<entry\b[^>]*>(.*?)</entry>"#)
    private static let tagContentRegexCache: [String: NSRegularExpression] = {
        var map: [String: NSRegularExpression] = [:]
        for tag in ["title", "id", "summary", "content", "name"] {
            if let rx = try? NSRegularExpression(pattern: "(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)>") {
                map[tag] = rx
            }
        }
        return map
    }()
    private static let linkTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<link\b([^>]+)/?>"#)
    private static let attrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)([a-zA-Z0-9:_-]+)=["']([^"']+)["']"#)
    private static let categoryTermRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<category\b[^>]*?(?:label|term)=["']([^"']+)["']"#)

    static func parseManifestIfOPDS(data: Data, feedURL: URL) -> SourceManifest? {
        let slug = String(StableHash.sha256Hex(of: feedURL.absoluteString).prefix(10))
        let upstreamID = "opds-\(slug)"
        // OPDS 2.0 JSON (`publications` + `metadata.title`)
        if let json = JSONValue.decodeFast(from: data),
           let pubs = json["publications"]?.array {
            let name = json["metadata"]?["title"]?.string ?? feedURL.host ?? "OPDS 2.0 Library"
            let items = parseOPDS2Publications(pubs, origin: feedURL, upstreamID: upstreamID)
            return buildManifest(name: name, feedURL: feedURL, preloadedCatalog: items)
        }
        // OPDS 1.2 Atom XML (`<feed` + `opds-spec.org` or `<entry`)
        if let xml = String(data: data, encoding: .utf8),
           xml.contains("<feed") && (xml.contains("opds-spec.org") || xml.contains("application/epub+zip") || xml.contains("<entry")) {
            let title = extractTag("title", in: xml) ?? feedURL.host ?? "OPDS Library"
            let items = parseOPDS1Atom(xml: xml, origin: feedURL, upstreamID: upstreamID)
            return buildManifest(name: title, feedURL: feedURL, preloadedCatalog: items)
        }
        return nil
    }

    static func buildManifest(name: String, feedURL: URL, preloadedCatalog: [CatalogItem] = []) -> SourceManifest {
        let slug = String(StableHash.sha256Hex(of: feedURL.absoluteString).prefix(10))
        return SourceManifest(
            id: SourceID(rawValue: "opds.\(slug)"),
            name: name,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "OPDS EBOOK CATALOG",
                tagline: feedURL.host ?? "Thư viện Sách & Truyện chữ",
                iconSymbol: "book.closed.fill",
                accentHex: "#D97706",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "opds-\(slug)",
                    kind: .opds,
                    config: .object(["url": .string(feedURL.absoluteString)])
                )
            ],
            mirrors: [],
            home: nil,
            catalog: preloadedCatalog
        )
    }

    private actor OPDSFeedCache {
        static let shared = OPDSFeedCache()
        private var entries: [String: (items: [CatalogItem], expiresAt: Date)] = [:]
        private var inFlight: [String: Task<(items: [CatalogItem], error: String?), Never>] = [:]
        private let ttl: TimeInterval = 5 * 60

        func resolveOrJoin(
            key: String,
            loader: @escaping @Sendable () async -> (items: [CatalogItem], error: String?)
        ) async -> (items: [CatalogItem], error: String?) {
            let now = Date()
            if let hit = entries[key], hit.expiresAt > now {
                return (hit.items, nil)
            }
            if let existing = inFlight[key] {
                return await existing.value
            }
            let task = Task<(items: [CatalogItem], error: String?), Never> {
                await loader()
            }
            inFlight[key] = task
            let res = await task.value
            inFlight.removeValue(forKey: key)
            if !res.items.isEmpty {
                if entries.count > 32 {
                    entries = entries.filter { $0.value.expiresAt > now }
                }
                entries[key] = (res.items, now.addingTimeInterval(ttl))
            }
            return res
        }
    }

    static func fetchCatalog(upstreamID: String, config: JSONValue) async -> (items: [CatalogItem], error: String?) {
        guard let urlStr = config["url"]?.string ?? config["baseURL"]?.string,
              let url = URL(string: urlStr) else {
            return ([], "Thiếu URL OPDS.")
        }
        let cacheKey = "\(upstreamID)|\(urlStr)"
        return await OPDSFeedCache.shared.resolveOrJoin(key: cacheKey) {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/opds+json, application/atom+xml, application/xml, */*", forHTTPHeaderField: "Accept")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
                return ([], "Không thể kết nối máy chủ OPDS.")
            }

            // OPDS 2.0 JSON
            if let json = JSONValue.decodeFast(from: data), let pubs = json["publications"]?.array {
                let items = parseOPDS2Publications(pubs, origin: url, upstreamID: upstreamID)
                return (items, items.isEmpty ? "OPDS 2.0 không có ấn phẩm nào." : nil)
            }
            // OPDS 1.2 Atom XML
            if let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) {
                let items = parseOPDS1Atom(xml: xml, origin: url, upstreamID: upstreamID)
                return (items, items.isEmpty ? "OPDS không có sách đọc trực tiếp." : nil)
            }
            return ([], "Định dạng OPDS không hợp lệ.")
        }
    }

    static func search(upstreamID: String, config: JSONValue, query: String) async -> (items: [CatalogItem], error: String?) {
        let base = await fetchCatalog(upstreamID: upstreamID, config: config)
        let qFold = GenreSlugHelper.fold(query)
        let filtered = base.items.filter { item in
            GenreSlugHelper.fold(item.title).contains(qFold)
                || GenreSlugHelper.fold(item.author ?? "").contains(qFold)
                || GenreSlugHelper.fold(item.synopsis ?? "").contains(qFold)
        }
        return (filtered, filtered.isEmpty ? base.error : nil)
    }

    private static func parseOPDS2Publications(_ pubs: [JSONValue], origin: URL, upstreamID: String) -> [CatalogItem] {
        pubs.enumerated().compactMap { idx, pub in
            let meta = pub["metadata"] ?? pub
            guard let title = meta["title"]?.string, !title.isEmpty else { return nil }
            let author = meta["author"]?["name"]?.string
                ?? meta["author"]?.array?.first?["name"]?.string
                ?? meta["author"]?.string
            let synopsis = DynamicAPIMapper.cleanHTMLText(meta["description"]?.string)
            let cover = (pub["images"]?.array ?? []).first?["href"]?.string
                .flatMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: nil, fallbackOrigin: origin) }
            var streamURL: String?
            for link in pub["links"]?.array ?? [] {
                let type = (link["type"]?.string ?? "").lowercased()
                let rel = (link["rel"]?.string ?? "").lowercased()
                if type.contains("epub") || type.contains("text/plain") || type.contains("text/html") || rel.contains("acquisition") {
                    if let href = link["href"]?.string,
                       let resolved = DynamicAPIMapper.resolveAssetURL(href, baseURL: nil, fallbackOrigin: origin) {
                        streamURL = resolved
                        if type.contains("epub") || type.contains("text/plain") { break }
                    }
                }
            }
            let genres = (meta["subject"]?.array ?? []).compactMap { $0["name"]?.string ?? $0.string }
            let hash = String(StableHash.sha256Hex(of: "\(title)|\(streamURL ?? "\(idx)")").prefix(10))
            return CatalogItem(
                id: "\(upstreamID)-opds-\(hash)",
                title: title,
                subtitle: author ?? origin.host ?? "OPDS",
                kind: .novel,
                symbol: MediaKind.novel.symbol,
                streamURL: streamURL,
                coverURL: cover,
                synopsis: synopsis,
                author: author,
                genres: Array(genres.prefix(6)),
                badge: "OPDS",
                tags: ["Novel", "OPDS"]
            )
        }
    }

    static func parseOPDS1Atom(xml: String, origin: URL, upstreamID: String) -> [CatalogItem] {
        guard let entryRegex else { return [] }
        let ns = xml as NSString
        var items: [CatalogItem] = []
        for (idx, m) in entryRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).enumerated() where m.numberOfRanges >= 2 {
            let chunk = ns.substring(with: m.range(at: 1))
            guard let title = extractTag("title", in: chunk), !title.isEmpty else { continue }
            let author = extractTag("name", in: chunk)
            let summary = extractTag("summary", in: chunk) ?? extractTag("content", in: chunk)

            var cover: String?
            var acquisition: String?
            if let linkTagRegex, let attrRegex {
                let cns = chunk as NSString
                for lm in linkTagRegex.matches(in: chunk, range: NSRange(location: 0, length: cns.length)) where lm.numberOfRanges >= 2 {
                    let attrStr = cns.substring(with: lm.range(at: 1))
                    let ans = attrStr as NSString
                    var attrs: [String: String] = [:]
                    for am in attrRegex.matches(in: attrStr, range: NSRange(location: 0, length: ans.length)) where am.numberOfRanges >= 3 {
                        attrs[ans.substring(with: am.range(at: 1)).lowercased()] = MediaFolderGrouper.decodeHTMLEntities(ans.substring(with: am.range(at: 2)))
                    }
                    guard let href = attrs["href"], let resolved = DynamicAPIMapper.resolveAssetURL(href, baseURL: nil, fallbackOrigin: origin) else { continue }
                    let rel = (attrs["rel"] ?? "").lowercased()
                    let type = (attrs["type"] ?? "").lowercased()
                    if rel.contains("image") || type.hasPrefix("image/") {
                        if cover == nil || !rel.contains("thumbnail") { cover = resolved }
                    } else if rel.contains("acquisition") || type.contains("epub") || type.contains("text/plain") {
                        if acquisition == nil || type.contains("epub") || type.contains("text/plain") {
                            acquisition = resolved
                        }
                    }
                }
            }

            var genres: [String] = []
            if let categoryTermRegex {
                let cns = chunk as NSString
                for cm in categoryTermRegex.matches(in: chunk, range: NSRange(location: 0, length: cns.length)) where cm.numberOfRanges >= 2 {
                    let g = MediaFolderGrouper.decodeHTMLEntities(cns.substring(with: cm.range(at: 1))).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !g.isEmpty && !genres.contains(g) { genres.append(g) }
                }
            }
            guard acquisition != nil || summary != nil else { continue }
            let hash = String(StableHash.sha256Hex(of: "\(title)|\(acquisition ?? "\(idx)")").prefix(10))
            items.append(CatalogItem(
                id: "\(upstreamID)-opds-\(hash)",
                title: title,
                subtitle: author ?? origin.host ?? "OPDS",
                kind: .novel,
                symbol: MediaKind.novel.symbol,
                streamURL: acquisition,
                coverURL: cover,
                synopsis: summary,
                author: author,
                genres: Array(genres.prefix(6)),
                badge: "EPUB",
                tags: ["Novel", "OPDS"]
            ))
            if items.count >= 80 { break }
        }
        return items
    }

    private static func extractTag(_ tag: String, in xml: String) -> String? {
        guard let rx = tagContentRegexCache[tag] else { return nil }
        let ns = xml as NSString
        guard let m = rx.firstMatch(in: xml, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return DynamicAPIMapper.cleanHTMLText(ns.substring(with: m.range(at: 1)))
    }
}

// MARK: - IPTV / M3U / M3U8 Live Playlist Engine

/// In-memory HTTP `ETag` / `Last-Modified` conditional-GET cache for M3U playlists so `HTTP 304 Not Modified`
/// returns previously parsed items immediately with zero re-download and zero CPU re-parsing!
private actor IPTVPlaylistETagCache {
    static let shared = IPTVPlaylistETagCache()

    struct Entry: Sendable {
        let etag: String?
        let lastModified: String?
        let items: [CatalogItem]
        let epgURL: String?
    }

    private var entries: [String: Entry] = [:]

    func cached(for key: String) -> Entry? {
        entries[key]
    }

    func store(_ entry: Entry, for key: String) {
        if entries.count >= 24, entries[key] == nil, let oldest = entries.keys.first {
            entries.removeValue(forKey: oldest)
        }
        entries[key] = entry
    }
}

enum IPTVM3UEngine {
    static func parseManifestIfM3U(data: Data, playlistURL: URL) -> SourceManifest? {
        let unzipped = IPTVExtendedParser.gunzipIfNeeded(data)
        guard let rawText = String(data: unzipped, encoding: .utf8) ?? String(data: unzipped, encoding: .isoLatin1) else {
            return nil
        }
        let text = rawText.hasPrefix("\u{FEFF}") ? String(rawText.dropFirst()) : rawText
        guard text.contains("#EXTM3U") && text.contains("#EXTINF") else { return nil }

        let baseName = playlistURL.deletingPathExtension().lastPathComponent
        let cleanName = baseName.lowercased().hasSuffix(".m3u") || baseName.lowercased().hasSuffix(".m3u8")
            ? (baseName as NSString).deletingPathExtension
            : baseName
        let slug = String(StableHash.sha256Hex(of: playlistURL.absoluteString).prefix(10))
        let upstreamID = "iptv-\(slug)"
        let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: upstreamID, origin: playlistURL)
        var cfg: [String: JSONValue] = ["url": .string(playlistURL.absoluteString)]
        let epgList = parsed.epgURLs.isEmpty ? (parsed.epgURL.map { [$0] } ?? []) : parsed.epgURLs
        let combinedEPG = epgList.joined(separator: ",")
        if !combinedEPG.isEmpty {
            cfg["epgURL"] = .string(combinedEPG)
            Task.detached(priority: .utility) {
                for urlStr in epgList {
                    await IPTVEPGStore.shared.loadIfNeeded(epgURLString: urlStr)
                }
            }
        }
        return SourceManifest(
            id: SourceID(rawValue: "iptv.\(slug)"),
            name: cleanName.isEmpty ? "IPTV Playlist" : cleanName,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "IPTV · M3U PLAYLIST",
                tagline: playlistURL.host ?? "Kênh trực tiếp & VOD",
                iconSymbol: "tv.fill",
                accentHex: "#10B981",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: upstreamID,
                    kind: .iptvM3U,
                    config: .object(cfg)
                )
            ],
            mirrors: [],
            home: nil,
            catalog: parsed.items
        )
    }

    static func parsePlaylistText(_ text: String, upstreamID: String, origin: URL? = nil, defaultHeaders: [String: String] = [:]) -> [CatalogItem] {
        IPTVExtendedParser.parseExtendedM3U(text, upstreamID: upstreamID, origin: origin, defaultHeaders: defaultHeaders).items
    }

    static func fetchPlaylist(upstreamID: String, config: JSONValue) async -> (items: [CatalogItem], error: String?) {
        var defaultHeaders: [String: String] = [:]
        if let hdrObj = config["headers"]?.object {
            for (k, v) in hdrObj {
                if let s = v.stringified, !s.isEmpty { defaultHeaders[k] = s }
            }
        }
        if let inlineM3U = config["m3uText"]?.string, inlineM3U.contains("#EXTINF") {
            let parsed = IPTVExtendedParser.parseExtendedM3U(inlineM3U, upstreamID: upstreamID, origin: nil, defaultHeaders: defaultHeaders)
            let epgList = !parsed.epgURLs.isEmpty
                ? parsed.epgURLs
                : ((config["epgURL"]?.string ?? parsed.epgURL)?.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty } ?? [])
            if !epgList.isEmpty {
                Task.detached(priority: .utility) {
                    for urlStr in epgList { await IPTVEPGStore.shared.loadIfNeeded(epgURLString: urlStr) }
                }
            }
            return (parsed.items, parsed.items.isEmpty ? "Nội dung M3U không chứa luồng phát hợp lệ." : nil)
        }
        guard let urlStr = config["url"]?.string ?? config["baseURL"]?.string,
              let url = URL(string: urlStr) else {
            return ([], "Thiếu URL danh sách M3U.")
        }

        let cacheKey = "\(upstreamID)|\(url.absoluteString)"
        let cachedEntry = await IPTVPlaylistETagCache.shared.cached(for: cacheKey)

        var req = URLRequest(url: url)
        req.timeoutInterval = 30
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("gzip, deflate", forHTTPHeaderField: "Accept-Encoding")
        if let etag = cachedEntry?.etag, !etag.isEmpty {
            req.setValue(etag, forHTTPHeaderField: "If-None-Match")
        }
        if let lm = cachedEntry?.lastModified, !lm.isEmpty {
            req.setValue(lm, forHTTPHeaderField: "If-Modified-Since")
        }
        for (k, v) in defaultHeaders { req.setValue(v, forHTTPHeaderField: k) }
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse else {
            if let cachedEntry, !cachedEntry.items.isEmpty {
                return (cachedEntry.items, nil)
            }
            return ([], "Không tải được danh sách phát M3U.")
        }

        // HTTP 304 Not Modified -> return cached playlist immediately with zero re-parse!
        if http.statusCode == 304, let cachedEntry, !cachedEntry.items.isEmpty {
            return (cachedEntry.items, nil)
        }

        guard (200..<300).contains(http.statusCode) else {
            if let cachedEntry, !cachedEntry.items.isEmpty {
                return (cachedEntry.items, nil)
            }
            return ([], "Không tải được danh sách phát M3U (HTTP \(http.statusCode)).")
        }

        let unzipped = IPTVExtendedParser.gunzipIfNeeded(data)
        guard let rawText = String(data: unzipped, encoding: .utf8) ?? String(data: unzipped, encoding: .isoLatin1) else {
            return ([], "Không đọc được nội dung danh sách phát M3U.")
        }
        let text = rawText.hasPrefix("\u{FEFF}") ? String(rawText.dropFirst()) : rawText
        let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: upstreamID, origin: url, defaultHeaders: defaultHeaders)

        let configEPGs = (config["epgURL"]?.string ?? "")
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        var allEPGs: [String] = []
        for u in (configEPGs + parsed.epgURLs + (parsed.epgURL.map { [$0] } ?? [])) {
            if !allEPGs.contains(u) { allEPGs.append(u) }
        }
        let combinedEPG = allEPGs.isEmpty ? nil : allEPGs.joined(separator: ",")
        if !allEPGs.isEmpty {
            Task.detached(priority: .utility) {
                for epgStr in allEPGs {
                    await IPTVEPGStore.shared.loadIfNeeded(epgURLString: epgStr)
                }
            }
        }

        if !parsed.items.isEmpty {
            let etag = http.value(forHTTPHeaderField: "ETag")
            let lastMod = http.value(forHTTPHeaderField: "Last-Modified")
            if etag != nil || lastMod != nil {
                await IPTVPlaylistETagCache.shared.store(
                    IPTVPlaylistETagCache.Entry(etag: etag, lastModified: lastMod, items: parsed.items, epgURL: combinedEPG),
                    for: cacheKey
                )
            }
        }
        return (parsed.items, parsed.items.isEmpty ? "Tệp M3U không chứa luồng phát hợp lệ." : nil)
    }
}

// MARK: - Podcast / RSS 2.0 Audio Feed Engine

enum PodcastRSSEngine {
    private static let itemRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<item\b[^>]*>(.*?)</item>"#)
    private static let enclosureRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<enclosure\b[^>]*url=["']([^"']+)["'][^>]*>"#)
    private static let itunesImgRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)<itunes:image\b[^>]*href=["']([^"']+)["']"#)
    private static let tagRegexes: [String: NSRegularExpression] = {
        var map: [String: NSRegularExpression] = [:]
        for tag in ["title", "description", "itunes:author", "author", "itunes:duration"] {
            if let rx = try? NSRegularExpression(pattern: "(?is)<\(tag)\\b[^>]*>(.*?)</\(tag)>") {
                map[tag] = rx
            }
        }
        return map
    }()

    static func parseManifestIfPodcastRSS(data: Data, feedURL: URL) -> SourceManifest? {
        guard let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              xml.contains("<rss") && xml.contains("<enclosure") else { return nil }
        let title = extractTag("title", in: xml) ?? feedURL.host ?? "Podcast RSS"
        let slug = String(StableHash.sha256Hex(of: feedURL.absoluteString).prefix(10))
        let upstreamID = "pod-\(slug)"
        let preloaded = parseFeedXML(xml, upstreamID: upstreamID, origin: feedURL)
        return SourceManifest(
            id: SourceID(rawValue: "podcast.\(slug)"),
            name: title,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "PODCAST · RSS AUDIO",
                tagline: feedURL.host ?? "Kênh âm thanh & sách nói",
                iconSymbol: "waveform.badge.mic",
                accentHex: "#EC4899",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: upstreamID,
                    kind: .podcastRSS,
                    config: .object(["url": .string(feedURL.absoluteString)])
                )
            ],
            mirrors: [],
            home: nil,
            catalog: preloaded
        )
    }

    static func parseFeedXML(_ xml: String, upstreamID: String, origin: URL? = nil) -> [CatalogItem] {
        guard let itemRegex, let enclosureRegex else { return [] }
        let channelCover: String? = {
            guard let itunesImgRegex else { return nil }
            let ns = xml as NSString
            guard let m = itunesImgRegex.firstMatch(in: xml, range: NSRange(location: 0, length: min(ns.length, 6000))), m.numberOfRanges >= 2 else { return nil }
            return DynamicAPIMapper.resolveAssetURL(ns.substring(with: m.range(at: 1)), baseURL: nil, fallbackOrigin: origin)
        }()
        let channelTitle = extractTag("title", in: String(xml.prefix(4000))) ?? "Podcast"
        let channelAuthor = extractTag("itunes:author", in: String(xml.prefix(4000)))

        let ns = xml as NSString
        var items: [CatalogItem] = []
        for (idx, m) in itemRegex.matches(in: xml, range: NSRange(location: 0, length: ns.length)).enumerated() where m.numberOfRanges >= 2 {
            let chunk = ns.substring(with: m.range(at: 1))
            let cns = chunk as NSString
            guard let em = enclosureRegex.firstMatch(in: chunk, range: NSRange(location: 0, length: cns.length)), em.numberOfRanges >= 2 else { continue }
            let rawAudio = MediaFolderGrouper.decodeHTMLEntities(cns.substring(with: em.range(at: 1)))
            guard let streamURL = DynamicAPIMapper.resolveAssetURL(rawAudio, baseURL: nil, fallbackOrigin: origin) else { continue }
            let title = extractTag("title", in: chunk) ?? "Tập \(idx + 1)"
            let author = extractTag("itunes:author", in: chunk) ?? extractTag("author", in: chunk) ?? channelAuthor ?? channelTitle
            let desc = extractTag("description", in: chunk)
            let dur = DynamicAPIMapper.parseDurationSeconds(extractTag("itunes:duration", in: chunk).map { .string($0) })
            let epCover: String? = {
                if let itunesImgRegex, let im = itunesImgRegex.firstMatch(in: chunk, range: NSRange(location: 0, length: cns.length)), im.numberOfRanges >= 2 {
                    return DynamicAPIMapper.resolveAssetURL(cns.substring(with: im.range(at: 1)), baseURL: nil, fallbackOrigin: origin)
                }
                return channelCover
            }()
            let hash = String(StableHash.sha256Hex(of: streamURL).prefix(10))
            items.append(CatalogItem(
                id: "\(upstreamID)-pod-\(hash)-\(idx)",
                title: title,
                subtitle: author,
                kind: .music,
                symbol: MediaKind.music.symbol,
                streamURL: streamURL,
                coverURL: epCover,
                synopsis: desc,
                genres: ["Podcast", "Audio"],
                badge: "RSS",
                tags: ["Podcast", channelTitle],
                duration: dur,
                artist: author,
                album: channelTitle,
                episode: idx + 1
            ))
            if items.count >= 120 { break }
        }
        return items
    }

    static func fetchFeed(upstreamID: String, config: JSONValue) async -> (items: [CatalogItem], error: String?) {
        guard let urlStr = config["url"]?.string ?? config["baseURL"]?.string,
              let url = URL(string: urlStr) else {
            return ([], "Thiếu URL Podcast RSS.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let xml = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return ([], "Không tải được nguồn Podcast RSS.")
        }
        let items = parseFeedXML(xml, upstreamID: upstreamID, origin: url)
        return (items, items.isEmpty ? "Nguồn RSS không có tệp âm thanh." : nil)
    }

    private static func extractTag(_ tag: String, in xml: String) -> String? {
        guard let rx = tagRegexes[tag] else { return nil }
        let ns = xml as NSString
        guard let m = rx.firstMatch(in: xml, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        let raw = ns.substring(with: m.range(at: 1))
            .replacingOccurrences(of: "<![CDATA[", with: "")
            .replacingOccurrences(of: "]]>", with: "")
        return DynamicAPIMapper.cleanHTMLText(raw)
    }
}

// MARK: - Suwayomi / Tachimanga Server Connector (Runs 100% of Mihon Extensions via REST API)

enum SuwayomiEngine {
    static func buildManifest(serverURL: String, sourceID: String, sourceName: String, lang: String) -> SourceManifest {
        let cleanBase = serverURL.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let slug = String(StableHash.sha256Hex(of: "\(cleanBase)|\(sourceID)").prefix(10))
        return SourceManifest(
            id: SourceID(rawValue: "suwayomi.\(slug)"),
            name: "\(sourceName) (\(lang.uppercased()))",
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "SUWAYOMI SERVER · \(lang.uppercased())",
                tagline: cleanBase,
                iconSymbol: "server.rack",
                accentHex: "#3B82F6",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "suw-\(slug)",
                    kind: .suwayomi,
                    config: .object([
                        "baseURL": .string(cleanBase),
                        "sourceID": .string(sourceID),
                        "sourceName": .string(sourceName)
                    ])
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    static func fetchCatalogPage(upstreamID: String, config: JSONValue, sort: SourceBrowseSort, page: Int, genre: SourceGenre? = nil) async -> CatalogPageResult {
        guard let base = config["baseURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
              let sid = config["sourceID"]?.string, !sid.isEmpty else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Thiếu baseURL hoặc sourceID Suwayomi.")
        }
        let safePage = max(1, page)

        // Genre filter via Suwayomi GraphQL `FILTER` mutation if genre selected
        if let genre, !genre.name.isEmpty {
            let filters = await fetchSourceFilters(base: base, sourceID: sid)
            if let matchedFilter = filters.first(where: { GenreSlugHelper.matches($0.genre, selected: genre) }),
               let gqlRes = await fetchGraphQLMangaList(
                base: base,
                sourceID: sid,
                type: "FILTER",
                queryText: nil,
                filtersPayload: matchedFilter.filterInput,
                upstreamID: upstreamID,
                page: safePage
               ) {
                return gqlRes
            }
            // Fallback: fetch multiple pages from POPULAR and filter strictly by item.genres
            var collected: [CatalogItem] = []
            var anyNext = false
            for subPage in ((safePage - 1) * 2 + 1)...((safePage - 1) * 2 + 2) {
                if let pageRes = await fetchGraphQLMangaList(base: base, sourceID: sid, type: "POPULAR", queryText: nil, upstreamID: upstreamID, page: subPage) {
                    if pageRes.hasNextPage { anyNext = true }
                    collected.append(contentsOf: pageRes.items.filter { item in
                        (item.genres + item.tags).contains { GenreSlugHelper.matches($0, query: genre.name) }
                    })
                }
            }
            return CatalogPageResult(items: collected, hasNextPage: anyNext, nextPage: safePage + 1, error: nil)
        }

        // 1) Try modern Suwayomi GraphQL (`/api/graphql`) first
        let gqlType = sort == .popular ? "POPULAR" : "LATEST"
        if let gqlRes = await fetchGraphQLMangaList(
            base: base,
            sourceID: sid,
            type: gqlType,
            queryText: nil,
            upstreamID: upstreamID,
            page: safePage
        ) {
            return gqlRes
        }
        // 2) Legacy `/api/v1` REST fallback
        let endpoint = sort == .popular
            ? "\(base)/api/v1/source/\(sid)/popular/\(safePage)"
            : "\(base)/api/v1/source/\(sid)/latest/\(safePage)"
        return await fetchMangaList(urlStr: endpoint, base: base, upstreamID: upstreamID, page: safePage)
    }

    static func fetchGenres(config: JSONValue) async -> [SourceGenre] {
        guard let base = config["baseURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
              let sid = config["sourceID"]?.string, !sid.isEmpty else { return [] }
        let filters = await fetchSourceFilters(base: base, sourceID: sid)
        return filters.map(\.genre)
    }

    private static func fetchSourceFilters(base: String, sourceID: String) async -> [(genre: SourceGenre, filterInput: [[String: Any]])] {
        let query = """
        query GetSourceFilters($id: LongString!) {
          source(id: $id) {
            filters {
              ... on CheckBoxFilter { name default }
              ... on TriStateFilter { name default }
              ... on SelectFilter { name default options }
              ... on GroupFilter {
                name
                filters {
                  ... on CheckBoxFilter { name default }
                  ... on TriStateFilter { name default }
                }
              }
            }
          }
        }
        """
        guard let dataNode = await postGraphQL(base: base, query: query, variables: ["id": sourceID]),
              let rawFilters = dataNode["source"]?["filters"]?.array else {
            return []
        }
        var results: [(SourceGenre, [[String: Any]])] = []
        for (pos, filter) in rawFilters.enumerated() {
            if let options = filter["options"]?.array?.compactMap(\.string), !options.isEmpty {
                for (optIdx, label) in options.enumerated() {
                    let clean = label.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !clean.isEmpty, clean.lowercased() != "all", clean.lowercased() != "tất cả" else { continue }
                    let g = SourceGenre(id: "suw|\(pos)|sel|\(optIdx)", name: clean, slug: GenreSlugHelper.slugify(clean))
                    results.append((g, [["position": pos, "selectState": optIdx]]))
                }
            } else if let children = filter["filters"]?.array, !children.isEmpty {
                for (subPos, child) in children.enumerated() {
                    guard let name = child["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
                    let isTriState = child["default"]?.int != nil
                    let changeKey = isTriState ? "triState" : "checkBoxState"
                    let changeVal: Any = isTriState ? 1 : true
                    let g = SourceGenre(id: "suw|\(pos)|grp|\(subPos)", name: name, slug: GenreSlugHelper.slugify(name))
                    results.append((g, [["position": pos, "groupChange": ["position": subPos, changeKey: changeVal]]]))
                }
            }
        }
        return results
    }

    static func search(upstreamID: String, config: JSONValue, query: String, page: Int) async -> (items: [CatalogItem], error: String?) {
        guard let base = config["baseURL"]?.string?.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")),
              let sid = config["sourceID"]?.string, !sid.isEmpty,
              let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return ([], nil) }
        let safePage = max(1, page)
        if let gqlRes = await fetchGraphQLMangaList(
            base: base,
            sourceID: sid,
            type: "SEARCH",
            queryText: query,
            upstreamID: "\(upstreamID)-s",
            page: safePage
        ) {
            return (gqlRes.items, gqlRes.error)
        }
        let res = await fetchMangaList(urlStr: "\(base)/api/v1/source/\(sid)/search?searchTerm=\(enc)&pageNum=\(safePage)", base: base, upstreamID: "\(upstreamID)-s", page: safePage)
        return (res.items, res.error)
    }

    private static func postGraphQL(base: String, query: String, variables: [String: Any]) async -> JSONValue? {
        guard let url = URL(string: "\(base)/api/graphql") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 14
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        let payload: [String: Any] = ["query": query, "variables": variables]
        req.httpBody = try? JSONSerialization.data(withJSONObject: payload)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              json["data"] != nil else { return nil }
        return json["data"]
    }

    /// Pure parser for Suwayomi GraphQL `fetchSourceManga` response payload (directly unit-testable!).
    static func parseGraphQLMangaList(dataNode: JSONValue, base: String, upstreamID: String, page: Int) -> CatalogPageResult? {
        guard let node = dataNode["fetchSourceManga"],
              let list = node["mangas"]?.array else { return nil }
        let fallbackOrigin = URL(string: base)
        let items: [CatalogItem] = list.compactMap { row in
            guard let mid = row["id"]?.stringified, let title = row["title"]?.string, !title.isEmpty else { return nil }
            let thumb = row["thumbnailUrl"]?.string.flatMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: base, fallbackOrigin: fallbackOrigin) }
            return CatalogItem(
                id: "\(upstreamID)-suw-\(mid)",
                title: title,
                subtitle: row["author"]?.string ?? "Suwayomi",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: thumb,
                synopsis: row["description"]?.string,
                status: row["status"]?.string,
                author: row["author"]?.string,
                genres: row["genre"]?.array?.compactMap(\.string) ?? [],
                badge: "SUW",
                tags: ["Manga", "Suwayomi"],
                seriesID: "suw-\(mid)",
                seriesTitle: title,
                detailURL: "suwayomi://manga|\(base)|\(mid)"
            )
        }
        let hasNext = node["hasNextPage"]?.bool ?? (items.count >= 16)
        return CatalogPageResult(items: items, hasNextPage: hasNext, nextPage: page + 1, error: nil)
    }

    private static func fetchGraphQLMangaList(
        base: String,
        sourceID: String,
        type: String,
        queryText: String?,
        filtersPayload: [[String: Any]]? = nil,
        upstreamID: String,
        page: Int
    ) async -> CatalogPageResult? {
        let mutation = """
        mutation FetchSourceManga($input: FetchSourceMangaInput!) {
          fetchSourceManga(input: $input) {
            hasNextPage
            mangas { id title thumbnailUrl author description status genre }
          }
        }
        """
        var inputObj: [String: Any] = [
            "source": sourceID,
            "type": type,
            "page": page
        ]
        if let queryText, !queryText.isEmpty { inputObj["query"] = queryText }
        if let filtersPayload, !filtersPayload.isEmpty { inputObj["filters"] = filtersPayload }
        guard let dataNode = await postGraphQL(base: base, query: mutation, variables: ["input": inputObj]) else { return nil }
        return parseGraphQLMangaList(dataNode: dataNode, base: base, upstreamID: upstreamID, page: page)
    }

    private static func fetchMangaList(urlStr: String, base: String, upstreamID: String, page: Int) async -> CatalogPageResult {
        guard let url = URL(string: urlStr) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "URL Suwayomi không hợp lệ.")
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = JSONValue.decodeFast(from: data),
              let list = json["mangaList"]?.array else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không thể kết nối máy chủ Suwayomi.")
        }
        let items: [CatalogItem] = list.compactMap { row in
            guard let mid = row["id"]?.stringified, let title = row["title"]?.string, !title.isEmpty else { return nil }
            let thumb = row["thumbnailUrl"]?.string.flatMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: base, fallbackOrigin: url) }
            return CatalogItem(
                id: "\(upstreamID)-suw-\(mid)",
                title: title,
                subtitle: row["author"]?.string ?? "Suwayomi",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: thumb,
                synopsis: row["description"]?.string,
                status: row["status"]?.string,
                author: row["author"]?.string,
                genres: row["genre"]?.array?.compactMap(\.string) ?? [],
                badge: "SUW",
                tags: ["Manga", "Suwayomi"],
                seriesID: "suw-\(mid)",
                seriesTitle: title,
                detailURL: "suwayomi://manga|\(base)|\(mid)"
            )
        }
        let hasNext = json["hasNextPage"]?.bool ?? (items.count >= 16)
        return CatalogPageResult(items: items, hasNextPage: hasNext, nextPage: page + 1, error: nil)
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, forceOnline: Bool = false) async -> CatalogWork? {
        let rest = String(detailSchemeURL.dropFirst("suwayomi://manga|".count))
        let parts = rest.split(separator: "|", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return nil }
        let base = parts[0]
        let midStr = parts[1]

        // 1) Modern Suwayomi GraphQL chapters (`fetchChapters` / `chapters(condition: { mangaId: $id })`)
        if let midInt = Int(midStr) {
            let gqlQuery: String
            if forceOnline {
                gqlQuery = """
                mutation FetchChapters($id: Int!) {
                  fetchChapters(input: { mangaId: $id }) {
                    chapters { id sourceOrder name chapterNumber pageCount }
                  }
                }
                """
            } else {
                gqlQuery = """
                query GetChapters($id: Int!) {
                  chapters(condition: { mangaId: $id }, orderBy: SOURCE_ORDER, orderByType: ASC) {
                    nodes { id sourceOrder name chapterNumber pageCount }
                  }
                }
                """
            }
            if let dataNode = await postGraphQL(base: base, query: gqlQuery, variables: ["id": midInt]) {
                var nodes = (forceOnline
                    ? dataNode["fetchChapters"]?["chapters"]?.array
                    : (dataNode["chapters"]?["nodes"]?.array ?? dataNode["manga"]?["chapters"]?["nodes"]?.array)) ?? []
                if nodes.isEmpty && !forceOnline {
                    let fetchMut = """
                    mutation FetchChapters($id: Int!) {
                      fetchChapters(input: { mangaId: $id }) {
                        chapters { id sourceOrder name chapterNumber pageCount }
                      }
                    }
                    """
                    if let onlineNode = await postGraphQL(base: base, query: fetchMut, variables: ["id": midInt]) {
                        nodes = onlineNode["fetchChapters"]?["chapters"]?.array ?? []
                    }
                }
                if !nodes.isEmpty {
                    var updated = work
                    let sortedNodes = nodes.sorted {
                        ($0["sourceOrder"]?.int ?? Int.max) < ($1["sourceOrder"]?.int ?? Int.max)
                    }
                    let chapters: [CatalogItem] = sortedNodes.enumerated().compactMap { idx, row in
                        guard let chID = row["id"]?.int else { return nil }
                        let chOrd = row["sourceOrder"]?.int ?? (idx + 1)
                        let name = row["name"]?.string ?? "Chương \(chOrd)"
                        let pageCount = row["pageCount"]?.int ?? 0
                        return CatalogItem(
                            id: "suw-\(midStr)-gql-\(chID)",
                            title: name,
                            subtitle: pageCount > 0 ? "\(pageCount) trang · Suwayomi" : "Suwayomi",
                            kind: .manga,
                            symbol: MediaKind.manga.symbol,
                            coverURL: updated.coverURL,
                            badge: "Ch.\(chOrd)",
                            tags: ["Manga"],
                            seriesID: updated.id,
                            seriesTitle: updated.title,
                            episode: idx + 1,
                            episodeTotal: sortedNodes.count,
                            detailURL: "suwayomi://gql-chapter|\(base)|\(chID)|\(pageCount)"
                        )
                    }
                    if !chapters.isEmpty {
                        updated.episodes = chapters
                        return updated
                    }
                }
            }
        }

        // 2) Legacy `/api/v1` REST fallback
        func fetchRows(online: Bool) async -> [JSONValue]? {
            guard let url = URL(string: "\(base)/api/v1/manga/\(midStr)/chapters?onlineFetch=\(online ? "true" : "false")") else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = online ? 14 : 6
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let json = JSONValue.decodeFast(from: data),
                  let rows = json.array else { return nil }
            return rows
        }

        let rows: [JSONValue]
        if !forceOnline, let cachedRows = await fetchRows(online: false), !cachedRows.isEmpty {
            rows = cachedRows
        } else if let onlineRows = await fetchRows(online: true), !onlineRows.isEmpty {
            rows = onlineRows
        } else {
            return nil
        }
        var updated = work
        let chapters: [CatalogItem] = rows.reversed().enumerated().compactMap { idx, row in
            guard let chIdx = row["index"]?.int else { return nil }
            let name = row["name"]?.string ?? "Chương \(chIdx)"
            let pageCount = row["pageCount"]?.int ?? 0
            return CatalogItem(
                id: "suw-\(midStr)-ch-\(chIdx)",
                title: name,
                subtitle: pageCount > 0 ? "\(pageCount) trang · Suwayomi" : "Suwayomi",
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                coverURL: updated.coverURL,
                badge: "Ch.\(chIdx)",
                tags: ["Manga"],
                seriesID: updated.id,
                seriesTitle: updated.title,
                episode: idx + 1,
                episodeTotal: rows.count,
                detailURL: "suwayomi://chapter|\(base)|\(midStr)|\(chIdx)|\(pageCount)"
            )
        }
        guard !chapters.isEmpty else { return nil }
        updated.episodes = chapters
        return updated
    }

    static func resolveChapterPages(detailSchemeURL: String) async -> [String] {
        // Modern GraphQL chapter pages (`suwayomi://gql-chapter|<base>|<chapterId>|<pageCount>`)
        if detailSchemeURL.hasPrefix("suwayomi://gql-chapter|") {
            let rest = String(detailSchemeURL.dropFirst("suwayomi://gql-chapter|".count))
            let parts = rest.split(separator: "|", maxSplits: 2).map(String.init)
            guard parts.count >= 2, let chID = Int(parts[1]) else { return [] }
            let base = parts[0]
            let mutation = """
            mutation FetchChapterPages($id: Int!) {
              fetchChapterPages(input: { chapterId: $id }) { pages }
            }
            """
            if let dataNode = await postGraphQL(base: base, query: mutation, variables: ["id": chID]),
               let rawPages = dataNode["fetchChapterPages"]?["pages"]?.array?.compactMap(\.string),
               !rawPages.isEmpty {
                let origin = URL(string: base)
                return rawPages.compactMap { DynamicAPIMapper.resolveAssetURL($0, baseURL: base, fallbackOrigin: origin) }
            }
            return []
        }

        let rest = String(detailSchemeURL.dropFirst("suwayomi://chapter|".count))
        let parts = rest.split(separator: "|", maxSplits: 3).map(String.init)
        guard parts.count >= 3 else { return [] }
        let (base, mid, chIdx) = (parts[0], parts[1], parts[2])
        var pageCount = parts.count == 4 ? (Int(parts[3]) ?? 0) : 0
        if pageCount <= 0, let url = URL(string: "\(base)/api/v1/manga/\(mid)/chapter/\(chIdx)") {
            var req = URLRequest(url: url)
            req.timeoutInterval = 12
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let json = JSONValue.decodeFast(from: data) {
                pageCount = json["pageCount"]?.int ?? 0
            }
        }
        guard pageCount > 0 else { return [] }
        return (0..<pageCount).map { "\(base)/api/v1/manga/\(mid)/chapter/\(chIdx)/page/\($0)" }
    }
}

// MARK: - Empirically Live-Verified 5-Category Starter Sources (Phim · Phim ngắn · Truyện tranh · Truyện chữ · Nhạc)

enum MeineStarterSources {
    /// 1) Phim lẻ, Phim bộ, Hoạt hình HLS live từ KKPhim (`phimapi.com` — HTTP 200 verified).
    static func kkPhimLive() -> SourceManifest {
        SourceManifest(
            id: SourceID(rawValue: "meine.live.kkphim"),
            name: "KKPhim (Phim · Bộ · Anime)",
            version: "5.13",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "LIVE HLS CINEMA API",
                tagline: "Phim mới cập nhật · Phim bộ · Hoạt hình Vietsub/Thuyết minh",
                iconSymbol: "film.stack.fill",
                accentHex: "#EF4444",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "kkphim-main",
                    kind: .rest,
                    config: .object([
                        "name": .string("KKPhim (Phim · Bộ · Anime)"),
                        "category": .string("Phim"),
                        "listURL": .string("https://phimapi.com/v1/api/danh-sach/phim-moi-cap-nhat?page={page}"),
                        "popularURL": .string("https://phimapi.com/v1/api/danh-sach/phim-bo?page={page}&limit=24"),
                        "latestURL": .string("https://phimapi.com/v1/api/danh-sach/phim-moi-cap-nhat?page={page}"),
                        "searchURL": .string("https://phimapi.com/v1/api/tim-kiem?keyword={query}&page={page}&limit=24"),
                        "genresURL": .string("https://phimapi.com/the-loai"),
                        "genreURL": .string("https://phimapi.com/v1/api/the-loai/{genreSlug}?page={page}&limit=24"),
                        "detailURL": .string("https://phimapi.com/phim/{slug}"),
                        "coverBaseURL": .string("https://phimimg.com"),
                        "webURL": .string("https://phimapi.com"),
                        "defaultKind": .string("cinema"),
                        "itemsPath": .string("data.items|items"),
                        "searchItemsPath": .string("data.items"),
                        "mapping": .object([
                            "id": .string("slug|_id"),
                            "slug": .string("slug"),
                            "title": .string("name"),
                            "subtitle": .string("origin_name"),
                            "coverURL": .string("poster_url|thumb_url"),
                            "backdropURL": .string("thumb_url|poster_url"),
                            "year": .string("year"),
                            "badge": .string("episode_current|quality|lang"),
                            "genres": .string("category.*.name")
                        ])
                    ]),
                    name: "KKPhim (Phim · Bộ · Anime)",
                    category: "Phim"
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    /// 2) Keiyoushi Truyện Tranh mặc định v5.19 — ưu tiên 4 kho Web Việt trực tiếp hoạt động 100% (Dưa Leo Truyện · Nhật Truyện · NetTruyen · TruyệnQQ), tạm tắt các API bị chặn/lỗi (MangaDex VI/EN · Cứu Truyện) nhưng vẫn giữ để người dùng bật lại khi cần.
    static func keiyoushiDefaultManga() -> SourceManifest {
        let upstreams: [UpstreamDescriptor] = [
            UpstreamDescriptor(
                id: "keiyoushi-dualeotruyen-web",
                kind: .wpManga,
                config: .object([
                    "baseURL": .string("https://dualeotruyenxm.com"),
                    "mirrors": .array([
                        .string("https://dualeotruyentj.com")
                    ]),
                    "lang": .string("vi"),
                    "name": .string("Dưa Leo Truyện (Web VI)"),
                    "sourceName": .string("Dưa Leo Truyện (Web VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "Dưa Leo Truyện (Web VI)",
                category: "Truyện tranh",
                enabled: true
            ),
            UpstreamDescriptor(
                id: "keiyoushi-nhattruyen-web",
                kind: .wpManga,
                config: .object([
                    "baseURL": .string("https://nhattruyenqq.com"),
                    "lang": .string("vi"),
                    "name": .string("Nhật Truyện (Web VI)"),
                    "sourceName": .string("Nhật Truyện (Web VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "Nhật Truyện (Web VI)",
                category: "Truyện tranh",
                enabled: true
            ),
            UpstreamDescriptor(
                id: "keiyoushi-nettruyen-web",
                kind: .wpManga,
                config: .object([
                    "baseURL": .string("https://nettruyenviet10.com"),
                    "mirrors": .array([
                        .string("https://nettruyenviet11.com"),
                        .string("https://nettruyenar.com")
                    ]),
                    "lang": .string("vi"),
                    "name": .string("NetTruyen (Web VI)"),
                    "sourceName": .string("NetTruyen (Web VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "NetTruyen (Web VI)",
                category: "Truyện tranh",
                enabled: true
            ),
            UpstreamDescriptor(
                id: "keiyoushi-truyenqq-web",
                kind: .wpManga,
                config: .object([
                    "baseURL": .string("https://truyenqqko.com"),
                    "mirrors": .array([
                        .string("https://truyenqqgo.com")
                    ]),
                    "lang": .string("vi"),
                    "name": .string("TruyệnQQ (Web VI)"),
                    "sourceName": .string("TruyệnQQ (Web VI)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "TruyệnQQ (Web VI)",
                category: "Truyện tranh",
                enabled: true
            ),
            UpstreamDescriptor(
                id: "keiyoushi-mangadex-vi",
                kind: .mangadex,
                config: .object([
                    "baseURL": .string("https://api.mangadex.org"),
                    "lang": .string("vi"),
                    "name": .string("MangaDex (API VI · Tạm tắt)"),
                    "sourceName": .string("MangaDex (API VI · Tạm tắt)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "MangaDex (API VI · Tạm tắt)",
                category: "Truyện tranh",
                enabled: false
            ),
            UpstreamDescriptor(
                id: "keiyoushi-cuutruyen-vi",
                kind: .cuutruyen,
                config: .object([
                    "baseURL": .string("https://cuutruyen.net/api/v2"),
                    "mirrors": .array([
                        .string("https://hetcuutruyen.net/api/v2")
                    ]),
                    "lang": .string("vi"),
                    "name": .string("Cứu Truyện (API VI · Tạm tắt)"),
                    "sourceName": .string("Cứu Truyện (API VI · Tạm tắt)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "Cứu Truyện (API VI · Tạm tắt)",
                category: "Truyện tranh",
                enabled: false
            ),
            UpstreamDescriptor(
                id: "keiyoushi-mangadex-en",
                kind: .mangadex,
                config: .object([
                    "baseURL": .string("https://api.mangadex.org"),
                    "lang": .string("en"),
                    "name": .string("MangaDex (API EN · Tạm tắt)"),
                    "sourceName": .string("MangaDex (API EN · Tạm tắt)"),
                    "category": .string("Truyện tranh")
                ]),
                name: "MangaDex (API EN · Tạm tắt)",
                category: "Truyện tranh",
                enabled: false
            )
        ]

        return SourceManifest(
            id: SourceID(rawValue: "meine.manga.verified-bundle"),
            name: "Keiyoushi (Truyện Tranh)",
            version: "5.19",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "KEIYOUSHI MANGA · WEB TRỰC TIẾP",
                tagline: "Dưa Leo Truyện · Nhật Truyện · NetTruyen · TruyệnQQ (Web trực tiếp)",
                iconSymbol: "books.vertical.fill",
                accentHex: "#FF6740",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    /// Mặc định khởi tạo sạch khi cài mới: KKPhim (Phim) + Keiyoushi (Truyện tranh).
    static func defaultSources() -> [SourceManifest] {
        [
            kkPhimLive(),
            keiyoushiDefaultManga()
        ]
    }

    /// Gói tương thích ngược gọi từ Keiyoushi default manga.
    static func mangaVerifiedBundle() -> SourceManifest {
        keiyoushiDefaultManga()
    }

    /// 3) Truyện chữ & Sách mở 79.000+ đầu sách live từ Gutendex (`gutendex.com/books/` — HTTP 200 verified).
    static func gutendexBooksLive() -> SourceManifest {
        SourceManifest(
            id: SourceID(rawValue: "meine.live.gutendex"),
            name: "Thư Viện Sách Mở (Gutendex)",
            version: "5.5",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "79.000+ SÁCH & TRUYỆN CHỮ",
                tagline: "Đọc ngay trực tuyến · EPUB & Văn bản cuộn liên tục",
                iconSymbol: "book.closed.fill",
                accentHex: "#D97706",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "gutendex-books",
                    kind: .rest,
                    config: .object([
                        "listURL": .string("https://gutendex.com/books/?page={page}"),
                        "popularURL": .string("https://gutendex.com/books/?sort=popular&page={page}"),
                        "latestURL": .string("https://gutendex.com/books/?sort=descending&page={page}"),
                        "searchURL": .string("https://gutendex.com/books/?search={query}&page={page}"),
                        "genreURL": .string("https://gutendex.com/books/?topic={genre}&page={page}"),
                        "webURL": .string("https://www.gutenberg.org"),
                        "defaultKind": .string("novel"),
                        "itemsPath": .string("results"),
                        "mapping": .object([
                            "id": .string("id"),
                            "title": .string("title"),
                            "subtitle": .string("authors.0.name"),
                            "author": .string("authors.0.name"),
                            "synopsis": .string("summaries.0"),
                            "coverURL": .string("formats['image/jpeg']"),
                            "streamURL": .string("formats['text/plain; charset=utf-8']|formats['text/plain; charset=us-ascii']|formats['application/epub+zip']|formats['text/html']"),
                            "genres": .string("bookshelves|subjects"),
                            "badge": .string("languages.0")
                        ])
                    ])
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    /// 4) Nhạc miễn phí chất lượng cao live từ Audius (`discoveryprovider.audius.co` — Full MP3 + Artwork HTTP 200 verified).
    static func audiusMusicLive() -> SourceManifest {
        SourceManifest(
            id: SourceID(rawValue: "meine.live.audius"),
            name: "Audius Nhạc Miễn Phí (Live)",
            version: "5.5",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "LIVE STREAMING MUSIC",
                tagline: "Nhạc thịnh hành toàn cầu · Full MP3 + Ảnh bìa HD",
                iconSymbol: "music.note.list",
                accentHex: "#EC4899",
                fontStyle: "editorialSerif",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "audius-music",
                    kind: .rest,
                    config: .object([
                        "listURL": .string("https://discoveryprovider.audius.co/v1/tracks/trending?app_name=Meine&limit=30"),
                        "popularURL": .string("https://discoveryprovider.audius.co/v1/tracks/trending?app_name=Meine&time=week&limit=30"),
                        "latestURL": .string("https://discoveryprovider.audius.co/v1/tracks/trending?app_name=Meine&time=allTime&limit=30"),
                        "searchURL": .string("https://discoveryprovider.audius.co/v1/tracks/search?query={query}&app_name=Meine"),
                        "genreURL": .string("https://discoveryprovider.audius.co/v1/tracks/trending?genre={genre}&app_name=Meine&limit=30"),
                        "streamBaseURL": .string("https://discoveryprovider.audius.co/v1/tracks/{id}/stream?app_name=Meine"),
                        "lyricsURL": .string("https://lrclib.net/api/get?track_name={title}&artist_name={artist}"),
                        "webURL": .string("https://audius.co"),
                        "defaultKind": .string("music"),
                        "itemsPath": .string("data"),
                        "mapping": .object([
                            "id": .string("id"),
                            "title": .string("title"),
                            "subtitle": .string("user.name"),
                            "artist": .string("user.name"),
                            "coverURL": .string("artwork.480x480|artwork.1000x1000|artwork.150x150"),
                            "backdropURL": .string("artwork.1000x1000|artwork.480x480"),
                            "duration": .string("duration"),
                            "genres": .string("genre"),
                            "badge": .string("genre"),
                            "synopsis": .string("description")
                        ])
                    ])
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    /// 5) Gói nguồn sống 5 thể loại tổng hợp (Phim · Phim ngắn · Truyện tranh · Truyện chữ · Nhạc) — đầy đủ nội dung thật để trải nghiệm ngay.
    static func allVerifiedStarterSources() -> [SourceManifest] {
        [
            kkPhimLive(),
            keiyoushiDefaultManga(),
            gutendexBooksLive(),
            audiusMusicLive()
        ]
    }
}

enum SourceNetworkAvailability {
    private actor ResumeOnce {
        private var done = false
        func consume() -> Bool {
            if done { return false }
            done = true
            return true
        }
    }

    static func isOnline(timeoutMs: UInt64 = 180) async -> Bool {
        let monitor = NWPathMonitor()
        let once = ResumeOnce()
        return await withCheckedContinuation { cont in
            let queue = DispatchQueue(label: "app.meine.netcheck")
            monitor.pathUpdateHandler = { path in
                monitor.cancel()
                Task {
                    if await once.consume() {
                        cont.resume(returning: path.status != .unsatisfied)
                    }
                }
            }
            monitor.start(queue: queue)
            Task {
                try? await Task.sleep(nanoseconds: timeoutMs * 1_000_000)
                if await once.consume() {
                    monitor.cancel()
                    cont.resume(returning: true)
                }
            }
        }
    }
}

// MARK: - NuvioMobile Plugin Repository Parser (`manifest.json` -> Categorized Multi-Upstream SourceManifest)

enum NuvioPluginRepoParser {
    /// Parses a NuvioMobile plugin repository `manifest.json` (containing `scrapers: [...]`) into a unified multi-upstream
    /// `SourceManifest` with per-scraper `name`, `category`, `isNSFW`, and `enabled` flags ready for selective installation.
    static func parseManifestIfNuvioRepo(data: Data, manifestURL: URL? = nil) -> SourceManifest? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let scrapers = root["scrapers"] as? [[String: Any]],
              !scrapers.isEmpty else {
            return nil
        }

        let repoName = ((root["name"] as? String) ?? manifestURL?.host ?? "Nuvio Plugin Repo")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let repoVersion = (root["version"] as? String) ?? "1.0"
        let baseDir = manifestURL?.deletingLastPathComponent()

        var upstreams: [UpstreamDescriptor] = []
        for (idx, item) in scrapers.enumerated() {
            let sid = ((item["id"] as? String) ?? "scraper-\(idx)").trimmingCharacters(in: .whitespacesAndNewlines)
            let sname = ((item["name"] as? String) ?? sid).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawURL = ((item["url"] as? String) ?? (item["filename"] as? String) ?? (item["scriptUrl"] as? String) ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawURL.isEmpty else { continue }

            let resolvedURL: String = {
                if rawURL.lowercased().hasPrefix("http://") || rawURL.lowercased().hasPrefix("https://") {
                    return rawURL
                }
                if let baseDir, let abs = URL(string: rawURL, relativeTo: baseDir)?.absoluteURL {
                    return abs.absoluteString
                }
                return rawURL
            }()

            let supportedTypes = (item["supportedTypes"] as? [String]) ?? []
            let catLabel: String = {
                if let explicit = (item["category"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !explicit.isEmpty {
                    return explicit
                }
                if supportedTypes.isEmpty { return "Nuvio Plugins" }
                return supportedTypes.map { t in
                    switch t.lowercased() {
                    case "movie": return "Phim lẻ"
                    case "series", "tv": return "Phim bộ"
                    case "anime": return "Anime"
                    default: return t.capitalized
                    }
                }.joined(separator: " · ")
            }()

            let isAdult = (item["adult"] as? Bool) ?? (item["nsfw"] as? Bool) ?? (item["isNSFW"] as? Bool) ?? false
            let isEnabled = (item["enabled"] as? Bool) ?? true

            let lowerURL = resolvedURL.lowercased()
            let kind: UpstreamKind = lowerURL.contains("manifest.json") ? .stremioAddon : ((lowerURL.hasSuffix(".zip") || lowerURL.hasSuffix(".js")) ? .vbookJS : .rest)
            var cfg: [String: JSONValue] = [
                "url": .string(resolvedURL),
                "baseURL": .string(resolvedURL),
                "sourceURL": .string(resolvedURL),
                "defaultKind": .string("cinema")
            ]
            if lowerURL.hasSuffix(".zip") {
                cfg["pluginZipURL"] = .string(resolvedURL)
            } else if lowerURL.hasSuffix(".js") {
                cfg["nuvioScript"] = .bool(true)
                cfg["scriptURL"] = .string(resolvedURL)
            }

            upstreams.append(
                UpstreamDescriptor(
                    id: "nuvio-\(sid)",
                    kind: kind,
                    config: .object(cfg),
                    name: sname,
                    category: isAdult ? "18+ (NSFW)" : catLabel,
                    isNSFW: isAdult,
                    enabled: isEnabled
                )
            )
        }

        guard !upstreams.isEmpty else { return nil }
        let slug = String(StableHash.sha256Hex(of: manifestURL?.absoluteString ?? repoName).prefix(10))
        return SourceManifest(
            id: SourceID(rawValue: "nuvio.\(slug)"),
            name: repoName.isEmpty ? "Nuvio Plugins" : repoName,
            version: repoVersion,
            updateURL: manifestURL,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "NUVIO PLUGIN REPO",
                tagline: "\(upstreams.count) plugin nguồn phim",
                iconSymbol: "puzzlepiece.extension.fill",
                accentHex: "#6366F1",
                fontStyle: "modernSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: upstreams,
            mirrors: [],
            home: nil,
            catalog: []
        )
    }
}


