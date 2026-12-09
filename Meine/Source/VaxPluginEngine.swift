import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore
import UIKit
import WebKit

// MARK: - VaxPlayer Ecosystem Bridge (4 Paste-Link Repositories: Novel, Movie, Anime, Short)

enum VaxRepoCategory: String, Codable, Sendable, CaseIterable {
    case novel
    case movie
    case anime
    case short

    var displayTitle: String {
        switch self {
        case .novel: return "Vax Tiểu thuyết"
        case .movie: return "Vax Phim"
        case .anime: return "Vax Anime"
        case .short: return "Vax Short"
        }
    }

    var eyebrow: String {
        switch self {
        case .novel: return "VAX · TIỂU THUYẾT"
        case .movie: return "VAX · PHIM LẺ & BỘ"
        case .anime: return "VAX · ANIME & DONGHUA"
        case .short: return "VAX · PHIM NGẮN LƯỚT DỌC"
        }
    }

    var accentHex: String {
        switch self {
        case .novel: return "#D97706"
        case .movie: return "#2563EB"
        case .anime: return "#7C3AED"
        case .short: return "#E11D48"
        }
    }

    var symbol: String {
        switch self {
        case .novel: return "book.closed.fill"
        case .movie: return "film.stack.fill"
        case .anime: return "sparkles.tv.fill"
        case .short: return "play.rectangle.on.rectangle.fill"
        }
    }

    /// All video/anime/short JS plugins live in `sources/vax/movie/` so zero JS duplication is needed.
    var defaultRawBaseURL: String {
        switch self {
        case .novel:
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/novel"
        case .movie, .anime, .short:
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie"
        }
    }

    var scriptSubfolderName: String {
        self == .novel ? "novel" : "movie"
    }
}

struct VaxPluginEntry: Codable, Identifiable, Hashable, Sendable {
    var key: String
    var id: String
    var name: String
    var version: String
    var type: String        // NOVEL | MOVIE | ANIME | SHORTFILM | VIDEO | IPTV
    var file: String        // e.g. "truyenfull_plugin.js" or "kkphim_plugin.js"
    var baseUrl: String?
    var iconUrl: String?
    var author: String?
    var description: String?
    var isNSFW: Bool?

    var effectiveNSFW: Bool {
        if let explicit = isNSFW, explicit { return true }
        let hay = "\(key) \(name) \(description ?? "")".lowercased()
        return hay.contains("4kav")
            || hay.contains("18+")
            || hay.contains("hentai")
            || hay.contains("truyện sex")
            || hay.contains("truyen sex")
            || hay.contains("người lớn")
    }

    func resolvedMediaKind(category: VaxRepoCategory) -> MediaKind {
        if category == .novel { return .novel }
        if category == .short { return .shorts }
        switch type.uppercased() {
        case "SHORTFILM", "SHORT":
            return .shorts
        case "NOVEL":
            return .novel
        default:
            return .cinema
        }
    }

    var categoryLabel: String {
        switch type.uppercased() {
        case "NOVEL": return "Tiểu thuyết"
        case "ANIME": return "Anime"
        case "SHORTFILM", "SHORT": return "Phim ngắn"
        case "IPTV", "VIDEO": return "Video / TV"
        default: return "Phim"
        }
    }

    var badgeText: String {
        switch type.uppercased() {
        case "NOVEL": return "NOVEL"
        case "ANIME": return "ANIME"
        case "SHORTFILM", "SHORT": return "SHORT"
        case "IPTV": return "LIVE"
        default: return "MOVIE"
        }
    }

    func scriptURL(rawBase: String, category: VaxRepoCategory) -> String {
        if file.hasPrefix("http://") || file.hasPrefix("https://") {
            return file
        }
        let base = rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let effectiveBase = base.isEmpty ? category.defaultRawBaseURL : base
        return "\(effectiveBase)/\(file)"
    }

    func makeUpstreamDescriptor(rawBase: String, category: VaxRepoCategory) -> UpstreamDescriptor {
        let sURL = scriptURL(rawBase: rawBase, category: category)
        let resolvedKind = resolvedMediaKind(category: category)
        var cfg: [String: JSONValue] = [
            "key": .string(key),
            "pluginID": .string(id),
            "name": .string(name),
            "category": .string(category.rawValue),
            "type": .string(type),
            "file": .string(file),
            "scriptURL": .string(sURL),
            "repoRawBase": .string(rawBase),
            "version": .string(version),
            "nsfw": .bool(effectiveNSFW),
            "defaultKind": .string(resolvedKind.rawValue)
        ]
        if let baseUrl, !baseUrl.isEmpty {
            cfg["baseURL"] = .string(baseUrl)
            cfg["sourceURL"] = .string(baseUrl)
        }
        if let description, !description.isEmpty {
            cfg["description"] = .string(description)
        }
        if let iconUrl, !iconUrl.isEmpty {
            cfg["iconURL"] = .string(iconUrl)
        }
        return UpstreamDescriptor(
            id: "vax.\(category.rawValue).\(key)",
            kind: .vaxJS,
            config: .object(cfg),
            name: name,
            category: categoryLabel,
            isNSFW: effectiveNSFW,
            enabled: true
        )
    }
}

struct VaxRepoIndex: Identifiable, Hashable, Sendable {
    var id: String { "\(category.rawValue)|\(repoURL)" }
    var schema: String
    var category: VaxRepoCategory
    var name: String
    var description: String
    var repoURL: String
    var rawBaseURL: String
    var plugins: [VaxPluginEntry]
}

// MARK: - Vax Repository Parser (Supports 4 Split Repos: Novel, Movie, Anime, Short + Worker Dir Listings)

enum VaxRepoParser {
    static let defaultNovelRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/novel.json"
    static let defaultMovieRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie.json"
    static let defaultAnimeRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/anime.json"
    static let defaultShortRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/short.json"

    static func isVaxRepoURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if lower.hasPrefix("meine-vax://") { return true }
        if lower.contains("/sources/vax/novel.json")
            || lower.contains("/sources/vax/movie.json")
            || lower.contains("/sources/vax/anime.json")
            || lower.contains("/sources/vax/short.json") {
            return true
        }
        if lower.contains("vaxplugin.alokillgtv.workers.dev") || lower.contains("vaxplugins.alokillgtv.workers.dev") {
            return lower.contains("/tv/novel") || lower.contains("/plugins/movie")
        }
        return false
    }

    static func normalizedIndexURL(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower == "meine-vax://novel" || lower.hasPrefix("meine-vax://novel/") {
            return defaultNovelRepoURL
        }
        if lower == "meine-vax://movie" || lower.hasPrefix("meine-vax://movie/") {
            return defaultMovieRepoURL
        }
        if lower == "meine-vax://anime" || lower.hasPrefix("meine-vax://anime/") {
            return defaultAnimeRepoURL
        }
        if lower == "meine-vax://short" || lower.hasPrefix("meine-vax://short/") {
            return defaultShortRepoURL
        }
        if lower.contains("github.com/") && lower.contains("/blob/") {
            return trimmed
                .replacingOccurrences(of: "github.com/", with: "raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/")
        }
        return trimmed
    }

    static func parseRepoIndex(data: Data, repoURL: String) -> VaxRepoIndex? {
        guard let root = JSONValue.decodeFast(from: data) else { return nil }

        // Format A: `meine.vax.repo.v1` manifest JSON (Novel / Movie / Anime / Short)
        if let obj = root.object,
           let pluginsArr = obj["plugins"]?.array,
           !pluginsArr.isEmpty {
            let schema = obj["schema"]?.string ?? ""
            let catRaw = (obj["category"]?.string ?? "").lowercased()
            let lowerURL = repoURL.lowercased()
            let inferredCat: VaxRepoCategory = {
                if let exact = VaxRepoCategory(rawValue: catRaw) { return exact }
                if lowerURL.contains("novel") { return .novel }
                if lowerURL.contains("anime") { return .anime }
                if lowerURL.contains("short") { return .short }
                return .movie
            }()
            let looksLikeVax = schema.lowercased().hasPrefix("meine.vax")
                || pluginsArr.contains(where: { $0["file"]?.string?.hasSuffix(".js") == true && $0["key"]?.string != nil })
            guard looksLikeVax else { return nil }

            let rawBase = (obj["rawBaseURL"]?.string ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            let fallbackBase: String = {
                if let u = URL(string: repoURL) {
                    let parent = u.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    return "\(parent)/\(inferredCat.scriptSubfolderName)"
                }
                return inferredCat.defaultRawBaseURL
            }()
            let effectiveBase = rawBase.isEmpty ? fallbackBase : rawBase

            let defaultPluginType: String = {
                switch inferredCat {
                case .novel: return "NOVEL"
                case .anime: return "ANIME"
                case .short: return "SHORTFILM"
                case .movie: return "MOVIE"
                }
            }()

            var entries: [VaxPluginEntry] = []
            entries.reserveCapacity(pluginsArr.count)
            for row in pluginsArr {
                guard let key = row["key"]?.string, !key.isEmpty,
                      let file = row["file"]?.string, !file.isEmpty else { continue }
                let id = row["id"]?.string ?? key
                let name = row["name"]?.string ?? key
                let version = row["version"]?.string ?? "1.0"
                let type = row["type"]?.string ?? defaultPluginType
                entries.append(VaxPluginEntry(
                    key: key,
                    id: id,
                    name: name,
                    version: version,
                    type: type,
                    file: file,
                    baseUrl: row["baseUrl"]?.string,
                    iconUrl: row["iconUrl"]?.string,
                    author: row["author"]?.string,
                    description: row["description"]?.string,
                    isNSFW: row["isNSFW"]?.bool
                ))
            }
            guard !entries.isEmpty else { return nil }
            return VaxRepoIndex(
                schema: schema.isEmpty ? "meine.vax.repo.v1" : schema,
                category: inferredCat,
                name: obj["name"]?.string ?? inferredCat.displayTitle,
                description: obj["description"]?.string ?? "",
                repoURL: repoURL,
                rawBaseURL: effectiveBase,
                plugins: entries
            )
        }

        // Format B: Direct Cloudflare Worker / GitHub directory array listing (only when URL is workers.dev Vax repo)
        let lowerURL = repoURL.lowercased()
        if (lowerURL.contains("vaxplugin") || lowerURL.contains("vaxplugins")),
           let dirItems = root.array,
           !dirItems.isEmpty {
            let inferredCat: VaxRepoCategory = lowerURL.contains("novel") ? .novel : .movie
            let dlHost = "https://vaxplugins.alokillgtv.workers.dev"
            let baseDir = inferredCat == .novel
                ? "https://vaxplugin.alokillgtv.workers.dev/tv/novel/plugin"
                : "\(dlHost)/Plugins/movie"
            var entries: [VaxPluginEntry] = []
            for row in dirItems {
                guard row["type"]?.string == "file",
                      let fname = row["name"]?.string,
                      fname.hasSuffix(".js") else { continue }
                let lowFn = fname.lowercased()
                if lowFn.contains("backup") || lowFn.contains(".bak")
                    || lowFn == "base_plugin.js" || lowFn.hasPrefix("truyenlocal")
                    || lowFn == "yt_resolver.js" || lowFn == "vaxgame_plugin.js" {
                    continue
                }
                let key = fname.replacingOccurrences(of: "_plugin.js", with: "").replacingOccurrences(of: ".js", with: "")
                let title = key.replacingOccurrences(of: "_", with: " ").capitalized
                entries.append(VaxPluginEntry(
                    key: key,
                    id: key,
                    name: title,
                    version: "1.0",
                    type: inferredCat == .novel ? "NOVEL" : "MOVIE",
                    file: fname,
                    baseUrl: nil,
                    iconUrl: nil,
                    author: "VaxPlayer",
                    description: nil,
                    isNSFW: nil
                ))
            }
            guard !entries.isEmpty else { return nil }
            return VaxRepoIndex(
                schema: "meine.vax.worker.v1",
                category: inferredCat,
                name: inferredCat.displayTitle,
                description: "Danh sách plugin từ VaxPlayer CDN",
                repoURL: repoURL,
                rawBaseURL: baseDir,
                plugins: entries
            )
        }

        return nil
    }

    static func fetchRepoIndex(from rawURL: String) async throws -> VaxRepoIndex {
        let resolvedURLStr = normalizedIndexURL(from: rawURL)
        guard let url = URL(string: resolvedURLStr) else {
            throw URLError(.badURL)
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        if (url.host ?? "").lowercased().contains("vaxplugin") {
            req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
        } else {
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        }
        req.setValue("application/json, */*", forHTTPHeaderField: "Accept")
        let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let parsed = parseRepoIndex(data: data, repoURL: resolvedURLStr) else {
            throw URLError(.cannotParseResponse)
        }
        return parsed
    }
}

// MARK: - JavaScriptCore Full VaxPlayer Runtime Bridge (LRU Context Pool, `_$` MiniJQ, `BASE64`, `AesDecrypt`, Pipe Headers)

struct VaxHTTPReqSpec: Sendable {
    let url: String
    let method: String
    let headers: [String: String]
    let body: String?
    let timeout: TimeInterval

    /// Splits VaxPlayer pipe-header syntax (`https://cdn.example/x.m3u8|Referer=https%3A%2F%2Fsite.com&User-Agent=Mozilla%2F5.0`)
    /// into clean URL + decoded headers, treating `|` as header delimiter ONLY when suffix contains `Key=Value`.
    static func parsePipeHeaders(_ raw: String) -> (url: String, headers: [String: String]) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pipeIdx = trimmed.firstIndex(of: "|") else {
            return (trimmed, [:])
        }
        let baseURL = String(trimmed[..<pipeIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = String(trimmed[trimmed.index(after: pipeIdx)...]).trimmingCharacters(in: .whitespacesAndNewlines)
        guard !baseURL.isEmpty, suffix.contains("=") else {
            return (trimmed, [:])
        }
        var extracted: [String: String] = [:]
        for pair in suffix.split(separator: "&") {
            guard let eq = pair.firstIndex(of: "=") else { continue }
            let rawKey = String(pair[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawVal = String(pair[pair.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawKey.isEmpty,
                  rawKey.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                continue
            }
            let decodedVal = rawVal.removingPercentEncoding ?? rawVal
            if !decodedVal.isEmpty {
                extracted[rawKey] = decodedVal
            }
        }
        if extracted.isEmpty {
            return (trimmed, [:])
        }
        return (baseURL, extracted)
    }

    init(url: String, options: [String: Any]?) {
        let pipeParsed = Self.parsePipeHeaders(url)
        self.url = pipeParsed.url
        self.method = ((options?["method"] as? String) ?? "GET").uppercased()
        var parsedHeaders: [String: String] = pipeParsed.headers
        if let referer = options?["referer"] as? String, !referer.isEmpty, parsedHeaders["Referer"] == nil {
            parsedHeaders["Referer"] = referer
        }
        if let rawHdrs = options?["headers"] as? [String: Any] {
            for (k, v) in rawHdrs {
                if let s = v as? String {
                    parsedHeaders[k] = s
                } else {
                    parsedHeaders[k] = String(describing: v)
                }
            }
        }
        self.headers = parsedHeaders
        if let s = options?["body"] as? String {
            self.body = s
        } else if let d = options?["data"] as? String {
            self.body = d
        } else if let obj = options?["body"], JSONSerialization.isValidJSONObject(obj),
                  let encoded = try? JSONSerialization.data(withJSONObject: obj),
                  let s = String(data: encoded, encoding: .utf8) {
            self.body = s
        } else {
            self.body = nil
        }
        if let tNum = options?["timeout"] as? NSNumber {
            let v = tNum.doubleValue
            let sec = v > 120 ? (v / 1000.0) : v
            self.timeout = min(max(3.0, sec), 20.0)
        } else {
            self.timeout = 14.0
        }
    }
}

struct VaxHTTPResData: Sendable {
    let isSuccessful: Bool
    let statusCode: Int
    let body: String
    let headers: [String: String]
    let finalURL: String

    static let empty = VaxHTTPResData(isSuccessful: false, statusCode: 0, body: "", headers: [:], finalURL: "")

    var jsDictionary: [String: Any] {
        [
            "isSuccessful": isSuccessful,
            "isSuccess": isSuccessful,
            "ok": isSuccessful,
            "statusCode": statusCode,
            "status": statusCode,
            "code": statusCode,
            "body": body,
            "text": body,
            "headers": headers,
            "responseHeaders": headers,
            "finalUrl": finalURL,
            "url": finalURL
        ]
    }
}

private final class VaxHTTPResponseBox: @unchecked Sendable {
    var statusCode: Int = 0
    var body: String = ""
    var headers: [String: String] = [:]
    var finalURL: String = ""
    var ok: Bool = false
}

/// Per-context handle registry cleared via `defer` after EVERY JS invocation so pooled contexts NEVER leak `HTMLNode` RAM!
private final class VaxDOMRegistry: @unchecked Sendable {
    private var nextID: Int = 1
    private var nodes: [Int: HTMLNode] = [:]

    func register(_ node: HTMLNode) -> Int {
        let id = nextID
        nextID &+= 1
        nodes[id] = node
        return id
    }

    func node(for id: Int) -> HTMLNode? {
        nodes[id]
    }

    func clear() {
        nodes.removeAll(keepingCapacity: false)
        nextID = 1
    }
}

final class VaxJSRuntime: @unchecked Sendable {
    static let shared = VaxJSRuntime()

    /// Dedicated pool entry owning its own `JSVirtualMachine` + serial `DispatchQueue` + per-call-cleared `VaxDOMRegistry`.
    private final class PooledContextEntry: @unchecked Sendable {
        let key: String
        let queue: DispatchQueue
        let vm: JSVirtualMachine
        let context: JSContext
        let domRegistry: VaxDOMRegistry
        var lastUsedAt: Date

        init(key: String, queue: DispatchQueue, vm: JSVirtualMachine, context: JSContext, domRegistry: VaxDOMRegistry) {
            self.key = key
            self.queue = queue
            self.vm = vm
            self.context = context
            self.domRegistry = domRegistry
            self.lastUsedAt = Date()
        }
    }

    private let httpBatchQueue = DispatchQueue(label: "app.meine.vax.http.batch", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var scriptCache: [String: String] = [:]
    private var smallHTTPGETCache: [String: (body: String, headers: [String: String], fetchedAt: Date)] = [:]
    private var contextPool: [String: PooledContextEntry] = [:]
    private var persistentKV: [String: [String: String]] = [:]
    private let diskDir: URL
    private let maxPooledContexts = 6

    private static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        diskDir = caches.appendingPathComponent("Meine/VaxPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.evictAllPooledContexts()
        }
    }

    func evictAllPooledContexts() {
        lock.withLock {
            contextPool.removeAll()
        }
    }

    private func diskPath(for scriptURL: String) -> URL {
        let hex = StableHash.sha256Hex(of: scriptURL).prefix(20)
        return diskDir.appendingPathComponent("\(hex).js")
    }

    func loadScript(from rawURL: String) async -> String? {
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        if let hit = lock.withLock({ scriptCache[clean] }) {
            return hit
        }
        let localFile = diskPath(for: clean)
        if FileManager.default.fileExists(atPath: localFile.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: localFile.path),
           let mdate = attrs[.modificationDate] as? Date,
           Date().timeIntervalSince(mdate) < 86_400,
           let cachedStr = try? String(contentsOf: localFile, encoding: .utf8),
           !cachedStr.isEmpty {
            lock.withLock { scriptCache[clean] = cachedStr }
            return cachedStr
        }

        guard let url = URL(string: clean) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 18
        if (url.host ?? "").lowercased().contains("vaxplugin") {
            req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
        } else {
            req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
        }
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let codeStr = String(data: data, encoding: .utf8),
              !codeStr.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            if let stale = try? String(contentsOf: localFile, encoding: .utf8), !stale.isEmpty {
                lock.withLock { scriptCache[clean] = stale }
                return stale
            }
            return nil
        }
        try? codeStr.write(to: localFile, atomically: true, encoding: .utf8)
        lock.withLock { scriptCache[clean] = codeStr }
        return codeStr
    }

    /// Canonicalizes cache keys for hot CDN config JSONs (strips `?time=Date.now()` cache-busters).
    private static func cacheableCDNMetadataKey(for urlStr: String) -> String? {
        let lower = urlStr.lowercased()
        if lower.contains("/jsonstore/domain.json") || lower.contains("/config.json") {
            if let qIdx = urlStr.firstIndex(of: "?") {
                return String(urlStr[..<qIdx])
            }
            return urlStr
        }
        if lower.contains("cartoon_catalog.json") || lower.contains("/cartoon_eps/") {
            return urlStr
        }
        return nil
    }

    /// Synchronous HTTP request invoked strictly from a JS plugin's dedicated non-cooperative serial queue.
    nonisolated func performSyncHTTP(spec: VaxHTTPReqSpec) -> VaxHTTPResData {
        let resolvedStr = spec.url
        guard !resolvedStr.isEmpty else { return .empty }

        let cacheKey = Self.cacheableCDNMetadataKey(for: resolvedStr)
        if let cacheKey, spec.method == "GET" {
            let hit: (body: String, headers: [String: String], fetchedAt: Date)? = lock.withLock {
                smallHTTPGETCache[cacheKey]
            }
            if let hit, Date().timeIntervalSince(hit.fetchedAt) < 1800 {
                return VaxHTTPResData(
                    isSuccessful: true,
                    statusCode: 200,
                    body: hit.body,
                    headers: hit.headers,
                    finalURL: resolvedStr
                )
            }
        }

        var candidateURLs: [String] = [resolvedStr]
        if let range = resolvedStr.range(of: "/Plugins/movie/", options: [.caseInsensitive]),
           resolvedStr.lowercased().contains("workers.dev") {
            let suffix = String(resolvedStr[range.upperBound...])
            candidateURLs.append("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie/\(suffix)")
        }

        for candidate in candidateURLs {
            guard let url = URL(string: candidate) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = spec.method
            req.timeoutInterval = spec.timeout
            for (k, v) in spec.headers {
                req.setValue(v, forHTTPHeaderField: k)
            }
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                let host = (url.host ?? "").lowercased()
                if host.contains("vaxplugin") {
                    req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
                } else {
                    req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
                }
            }
            if req.value(forHTTPHeaderField: "Accept") == nil {
                req.setValue("*/*", forHTTPHeaderField: "Accept")
            }
            if let bodyStr = spec.body, !bodyStr.isEmpty, spec.method != "GET", spec.method != "HEAD" {
                req.httpBody = Data(bodyStr.utf8)
                if req.value(forHTTPHeaderField: "Content-Type") == nil {
                    let trimmed = bodyStr.trimmingCharacters(in: .whitespacesAndNewlines)
                    req.setValue(
                        trimmed.hasPrefix("{") || trimmed.hasPrefix("[") ? "application/json" : "application/x-www-form-urlencoded",
                        forHTTPHeaderField: "Content-Type"
                    )
                }
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)

            let box = VaxHTTPResponseBox()
            let sem = DispatchSemaphore(value: 0)
            let task = MeineNetwork.apiSession.dataTask(with: req) { data, resp, _ in
                if let http = resp as? HTTPURLResponse {
                    box.statusCode = http.statusCode
                    box.finalURL = http.url?.absoluteString ?? candidate
                    var hdrMap: [String: String] = [:]
                    for (k, v) in http.allHeaderFields {
                        hdrMap[String(describing: k).lowercased()] = String(describing: v)
                    }
                    box.headers = hdrMap
                    box.ok = (200..<300).contains(http.statusCode)
                }
                if let data {
                    box.body = TextEncodingDecoder.decode(data)
                        ?? String(data: data, encoding: .utf8)
                        ?? String(data: data, encoding: .isoLatin1)
                        ?? ""
                }
                sem.signal()
            }
            task.resume()
            _ = sem.wait(timeout: .now() + spec.timeout + 1.5)

            if box.ok && !box.body.isEmpty {
                if let cacheKey, spec.method == "GET" {
                    lock.withLock {
                        smallHTTPGETCache[cacheKey] = (box.body, box.headers, Date())
                    }
                }
                return VaxHTTPResData(
                    isSuccessful: true,
                    statusCode: box.statusCode,
                    body: box.body,
                    headers: box.headers,
                    finalURL: box.finalURL
                )
            } else if candidate == candidateURLs.last {
                return VaxHTTPResData(
                    isSuccessful: box.ok,
                    statusCode: box.statusCode,
                    body: box.body,
                    headers: box.headers,
                    finalURL: box.finalURL
                )
            }
        }
        return .empty
    }

    nonisolated func performSyncHTTPBatch(specs: [VaxHTTPReqSpec]) -> [VaxHTTPResData] {
        let bounded = Array(specs.prefix(20))
        guard !bounded.isEmpty else { return [] }
        let slots = LockProtectedSlots(count: bounded.count)
        let group = DispatchGroup()
        for (idx, reqSpec) in bounded.enumerated() {
            group.enter()
            httpBatchQueue.async {
                let res = self.performSyncHTTP(spec: reqSpec)
                slots.set(idx, value: res)
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + 22)
        return slots.snapshot()
    }

    private final class LockProtectedSlots: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [VaxHTTPResData]
        init(count: Int) {
            self.items = Array(repeating: .empty, count: count)
        }
        func set(_ index: Int, value: VaxHTTPResData) {
            lock.lock()
            if items.indices.contains(index) { items[index] = value }
            lock.unlock()
        }
        func snapshot() -> [VaxHTTPResData] {
            lock.lock()
            defer { lock.unlock() }
            return items
        }
    }

    // MARK: - Pooled Isolated `JSContext` Dispatch (Dedicated Serial Queue + Per-Call `domRegistry.clear()`)

    private func acquireOrCreatePoolEntry(script: String) -> PooledContextEntry? {
        let key = String(StableHash.sha256Hex(of: script).prefix(24))
        if let existing = lock.withLock({ () -> PooledContextEntry? in
            guard let entry = contextPool[key] else { return nil }
            entry.lastUsedAt = Date()
            return entry
        }) {
            return existing
        }

        // Create VM + Context + DOMRegistry outside lock (script eval may perform top-level config HTTP GET!)
        let queue = DispatchQueue(label: "app.meine.vax.ctx.\(key.prefix(8))", qos: .userInitiated)
        guard let vm = JSVirtualMachine() else { return nil }
        let domRegistry = VaxDOMRegistry()
        guard let ctx = makePreparedContext(script: script, scriptKey: key, vm: vm, domRegistry: domRegistry) else {
            return nil
        }
        // Clear any DOM nodes touched during top-level script evaluation
        domRegistry.clear()
        let created = PooledContextEntry(key: key, queue: queue, vm: vm, context: ctx, domRegistry: domRegistry)

        return lock.withLock {
            if let raced = contextPool[key] {
                raced.lastUsedAt = Date()
                return raced
            }
            if contextPool.count >= maxPooledContexts {
                if let oldestKey = contextPool.min(by: { $0.value.lastUsedAt < $1.value.lastUsedAt })?.key {
                    contextPool.removeValue(forKey: oldestKey)
                }
            }
            contextPool[key] = created
            return created
        }
    }

    /// Evaluates a Vax JS plugin inside its dedicated pooled serial `JSContext` queue and invokes `fn(args...)`.
    func invoke(script: String, fn: String, args: [String] = []) async -> String? {
        await withCheckedContinuation { cont in
            httpBatchQueue.async {
                guard let entry = self.acquireOrCreatePoolEntry(script: script) else {
                    cont.resume(returning: nil)
                    return
                }
                entry.queue.async {
                    defer { entry.domRegistry.clear() }
                    let res = self.callFunction(in: entry.context, name: fn, args: args)
                    cont.resume(returning: res)
                }
            }
        }
    }

    /// Invokes multiple calls sequentially inside the plugin's pooled serial `JSContext` instance.
    func invokeSequence(script: String, steps: [(fn: String, args: [String])]) async -> [String?] {
        await withCheckedContinuation { cont in
            httpBatchQueue.async {
                guard let entry = self.acquireOrCreatePoolEntry(script: script) else {
                    cont.resume(returning: Array(repeating: nil, count: steps.count))
                    return
                }
                entry.queue.async {
                    defer { entry.domRegistry.clear() }
                    let out = steps.map { step in
                        self.callFunction(in: entry.context, name: step.fn, args: step.args)
                    }
                    cont.resume(returning: out)
                }
            }
        }
    }

    /// Synchronous helper primarily for fast deterministic unit testing in `MeineTests`.
    nonisolated func evaluateSync(script: String, fn: String, args: [String] = []) -> String? {
        guard let vm = JSVirtualMachine() else { return nil }
        let domRegistry = VaxDOMRegistry()
        let key = String(StableHash.sha256Hex(of: script).prefix(24))
        guard let ctx = makePreparedContext(script: script, scriptKey: key, vm: vm, domRegistry: domRegistry) else { return nil }
        defer { domRegistry.clear() }
        return callFunction(in: ctx, name: fn, args: args)
    }

    // MARK: - Native Crypto & Encoding Helpers (CommonCrypto AES-CBC + Latin-1/UTF-8 Base64)

    private static func jsOptionalString(_ val: JSValue?) -> String? {
        guard let val, !val.isUndefined, !val.isNull else { return nil }
        return val.toString()
    }

    private static func decodeHex(_ hex: String) -> Data? {
        let clean = hex.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 2, clean.count % 2 == 0 else { return nil }
        var out = Data(capacity: clean.count / 2)
        var idx = clean.startIndex
        while idx < clean.endIndex {
            let next = clean.index(idx, offsetBy: 2)
            guard let byte = UInt8(clean[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        return out
    }

    private static func decodeBase64Flexible(_ raw: String) -> Data? {
        var norm = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = norm.count % 4
        if rem != 0 { norm += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: norm, options: [.ignoreUnknownCharacters])
    }

    /// Supports BOTH 2-arg `AesDecrypt(keyHex, combinedB64)` (leading 16-byte IV + ciphertext)
    /// AND 3-arg `AesDecrypt(keyHex, cipherB64, ivB64)` using CommonCrypto AES-CBC PKCS7.
    static func aesCBCDecrypt(keyHex: String, cipherB64: String, ivB64: String?) -> String {
        let keyData: Data
        if let hexKey = decodeHex(keyHex), [16, 24, 32].contains(hexKey.count) {
            keyData = hexKey
        } else {
            let utf8Key = Data(keyHex.utf8)
            guard [16, 24, 32].contains(utf8Key.count) else { return "" }
            keyData = utf8Key
        }
        guard let rawInput = decodeBase64Flexible(cipherB64), !rawInput.isEmpty else { return "" }

        let ivData: Data
        let ciphertext: Data
        if let ivStr = ivB64, !ivStr.isEmpty {
            if let decodedIV = decodeBase64Flexible(ivStr), decodedIV.count == kCCBlockSizeAES128 {
                ivData = decodedIV
            } else if let hexIV = decodeHex(ivStr), hexIV.count == kCCBlockSizeAES128 {
                ivData = hexIV
            } else {
                let utf8IV = Data(ivStr.utf8)
                guard utf8IV.count == kCCBlockSizeAES128 else { return "" }
                ivData = utf8IV
            }
            ciphertext = rawInput
        } else {
            guard rawInput.count > kCCBlockSizeAES128 else { return "" }
            ivData = rawInput.prefix(kCCBlockSizeAES128)
            ciphertext = rawInput.dropFirst(kCCBlockSizeAES128)
        }

        let outCapacity = ciphertext.count + kCCBlockSizeAES128
        var outBytes = [UInt8](repeating: 0, count: outCapacity)
        var numBytesDecrypted: size_t = 0
        let status: CCCryptorStatus = keyData.withUnsafeBytes { keyPtr in
            ivData.withUnsafeBytes { ivPtr in
                ciphertext.withUnsafeBytes { cipherPtr in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyPtr.baseAddress,
                        keyData.count,
                        ivPtr.baseAddress,
                        cipherPtr.baseAddress,
                        ciphertext.count,
                        &outBytes,
                        outCapacity,
                        &numBytesDecrypted
                    )
                }
            }
        }
        guard status == kCCSuccess else { return "" }
        let outData = Data(bytes: outBytes, count: numBytesDecrypted)
        return String(data: outData, encoding: .utf8) ?? String(data: outData, encoding: .isoLatin1) ?? ""
    }

    private func makePreparedContext(
        script: String,
        scriptKey: String,
        vm: JSVirtualMachine,
        domRegistry: VaxDOMRegistry
    ) -> JSContext? {
        guard let ctx = JSContext(virtualMachine: vm) else { return nil }
        ctx.exceptionHandler = { _, _ in }

        let nativeLog: @convention(block) (JSValue?) -> Void = { _ in }
        ctx.setObject(nativeLog, forKeyedSubscript: "nativeLog" as NSString)

        let httpReqBlock: @convention(block) (JSValue?, JSValue?) -> [String: Any] = { [weak self] urlVal, optsVal in
            guard let self, let urlStr = Self.jsOptionalString(urlVal), !urlStr.isEmpty else {
                return VaxHTTPResData.empty.jsDictionary
            }
            let opts = (optsVal != nil && !optsVal!.isUndefined && !optsVal!.isNull)
                ? (optsVal!.toDictionary() as? [String: Any])
                : nil
            return self.performSyncHTTP(spec: VaxHTTPReqSpec(url: urlStr, options: opts)).jsDictionary
        }
        ctx.setObject(httpReqBlock, forKeyedSubscript: "httpRequest" as NSString)

        let fetchAllBlock: @convention(block) (JSValue?) -> [[String: Any]] = { [weak self] arrVal in
            guard let self, let arrVal, !arrVal.isUndefined, !arrVal.isNull,
                  let arr = arrVal.toArray() as? [[String: Any]] else { return [] }
            let specs = arr.map { dict in
                VaxHTTPReqSpec(url: (dict["url"] as? String) ?? "", options: dict)
            }
            return self.performSyncHTTPBatch(specs: specs).map(\.jsDictionary)
        }
        ctx.setObject(fetchAllBlock, forKeyedSubscript: "fetchAll" as NSString)

        // Latin-1 byte-preserving `atob`/`btoa` (matches browser spec & `btoa(unescape(encodeURIComponent(s)))`!)
        let atobBlock: @convention(block) (JSValue?) -> String = { rawVal in
            guard let raw = Self.jsOptionalString(rawVal),
                  let data = Self.decodeBase64Flexible(raw) else { return "" }
            return String(data: data, encoding: .isoLatin1) ?? String(data: data, encoding: .utf8) ?? ""
        }
        ctx.setObject(atobBlock, forKeyedSubscript: "atob" as NSString)

        let btoaBlock: @convention(block) (JSValue?) -> String = { rawVal in
            guard let raw = Self.jsOptionalString(rawVal) else { return "" }
            if let latin1 = raw.data(using: .isoLatin1) {
                return latin1.base64EncodedString()
            }
            return Data(raw.utf8).base64EncodedString()
        }
        ctx.setObject(btoaBlock, forKeyedSubscript: "btoa" as NSString)

        // UTF-8 safe `BASE64.encode` / `BASE64.decode` / `encodeBase64` / `decodeBase64`
        let utf8B64Encode: @convention(block) (JSValue?) -> String = { rawVal in
            guard let raw = Self.jsOptionalString(rawVal) else { return "" }
            return Data(raw.utf8).base64EncodedString()
        }
        let utf8B64Decode: @convention(block) (JSValue?) -> String = { rawVal in
            guard let raw = Self.jsOptionalString(rawVal),
                  let data = Self.decodeBase64Flexible(raw) else { return "" }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        }
        ctx.setObject(utf8B64Encode, forKeyedSubscript: "encodeBase64" as NSString)
        ctx.setObject(utf8B64Decode, forKeyedSubscript: "decodeBase64" as NSString)

        let md5Block: @convention(block) (JSValue?) -> String = { rawVal in
            let raw = Self.jsOptionalString(rawVal) ?? ""
            let digest = Insecure.MD5.hash(data: Data(raw.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        ctx.setObject(md5Block, forKeyedSubscript: "md5" as NSString)

        let sha256Block: @convention(block) (JSValue?) -> String = { rawVal in
            let raw = Self.jsOptionalString(rawVal) ?? ""
            let digest = SHA256.hash(data: Data(raw.utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        ctx.setObject(sha256Block, forKeyedSubscript: "sha256" as NSString)

        let aesDecryptBlock: @convention(block) (JSValue?, JSValue?, JSValue?) -> String = { keyVal, cipherVal, ivVal in
            guard let keyHex = Self.jsOptionalString(keyVal),
                  let cipherB64 = Self.jsOptionalString(cipherVal) else { return "" }
            let ivB64 = Self.jsOptionalString(ivVal)
            return Self.aesCBCDecrypt(keyHex: keyHex, cipherB64: cipherB64, ivB64: ivB64)
        }
        ctx.setObject(aesDecryptBlock, forKeyedSubscript: "AesDecrypt" as NSString)

        // Persistent per-plugin KV store backing `localStorage` across invocations
        let kvGet: @convention(block) (JSValue?) -> Any = { [weak self] kVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return NSNull() }
            let hit = self.lock.withLock { self.persistentKV[scriptKey]?[k] }
            return hit ?? NSNull()
        }
        let kvSet: @convention(block) (JSValue?, JSValue?) -> Void = { [weak self] kVal, vVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return }
            let v = Self.jsOptionalString(vVal) ?? ""
            self.lock.withLock {
                var bag = self.persistentKV[scriptKey] ?? [:]
                bag[k] = v
                if bag.count > 128 {
                    if let first = bag.keys.first { bag.removeValue(forKey: first) }
                }
                self.persistentKV[scriptKey] = bag
            }
        }
        let kvRemove: @convention(block) (JSValue?) -> Void = { [weak self] kVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return }
            self.lock.withLock { _ = self.persistentKV[scriptKey]?.removeValue(forKey: k) }
        }
        let kvClear: @convention(block) () -> Void = { [weak self] in
            guard let self else { return }
            self.lock.withLock { self.persistentKV[scriptKey] = [:] }
        }
        let kvKeys: @convention(block) () -> [String] = { [weak self] in
            guard let self else { return [] }
            return self.lock.withLock { Array((self.persistentKV[scriptKey] ?? [:]).keys) }
        }
        ctx.setObject(kvGet, forKeyedSubscript: "__vaxKVGet" as NSString)
        ctx.setObject(kvSet, forKeyedSubscript: "__vaxKVSet" as NSString)
        ctx.setObject(kvRemove, forKeyedSubscript: "__vaxKVRemove" as NSString)
        ctx.setObject(kvClear, forKeyedSubscript: "__vaxKVClear" as NSString)
        ctx.setObject(kvKeys, forKeyedSubscript: "__vaxKVKeys" as NSString)

        // Native HTMLParser bridge backing `_$(html)` MiniJQ AND thin `DOMParser` (handle registry cleared after every invoke!)
        let domParse: @convention(block) (JSValue?) -> Int = { htmlVal in
            let html = Self.jsOptionalString(htmlVal) ?? ""
            return domRegistry.register(HTMLParser.parse(html, baseURL: nil))
        }
        let domSelect: @convention(block) (Int, JSValue?) -> [Int] = { nodeID, selVal in
            guard let node = domRegistry.node(for: nodeID),
                  let sel = Self.jsOptionalString(selVal), !sel.isEmpty else { return [] }
            return node.select(sel).map { domRegistry.register($0) }
        }
        let domMatches: @convention(block) (Int, JSValue?) -> Bool = { nodeID, selVal in
            guard let node = domRegistry.node(for: nodeID),
                  let sel = Self.jsOptionalString(selVal), !sel.isEmpty else { return false }
            let root = node.parent ?? node
            return root.select(sel).contains(where: { $0 === node })
        }
        let domText: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.text() ?? ""
        }
        let domInner: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.innerHTML() ?? ""
        }
        let domOuter: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.outerHTML() ?? ""
        }
        let domAttr: @convention(block) (Int, JSValue?) -> String = { nodeID, keyVal in
            guard let key = Self.jsOptionalString(keyVal), !key.isEmpty else { return "" }
            return domRegistry.node(for: nodeID)?.attr(key) ?? ""
        }
        let domRemove: @convention(block) (Int) -> Void = { nodeID in
            domRegistry.node(for: nodeID)?.remove()
        }
        let domParent: @convention(block) (Int) -> Int = { nodeID in
            guard let p = domRegistry.node(for: nodeID)?.parent, p.isElement else { return 0 }
            return domRegistry.register(p)
        }
        let domChildren: @convention(block) (Int) -> [Int] = { nodeID in
            guard let node = domRegistry.node(for: nodeID) else { return [] }
            return node.elementChildren.map { domRegistry.register($0) }
        }
        let domNext: @convention(block) (Int) -> Int = { nodeID in
            guard let node = domRegistry.node(for: nodeID),
                  let sibs = node.parent?.elementChildren,
                  let idx = sibs.firstIndex(where: { $0 === node }),
                  idx + 1 < sibs.count else { return 0 }
            return domRegistry.register(sibs[idx + 1])
        }
        let domPrev: @convention(block) (Int) -> Int = { nodeID in
            guard let node = domRegistry.node(for: nodeID),
                  let sibs = node.parent?.elementChildren,
                  let idx = sibs.firstIndex(where: { $0 === node }),
                  idx > 0 else { return 0 }
            return domRegistry.register(sibs[idx - 1])
        }
        let domTagName: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.tagName ?? ""
        }
        ctx.setObject(domParse, forKeyedSubscript: "__domParse" as NSString)
        ctx.setObject(domSelect, forKeyedSubscript: "__domSelect" as NSString)
        ctx.setObject(domMatches, forKeyedSubscript: "__domMatches" as NSString)
        ctx.setObject(domText, forKeyedSubscript: "__domText" as NSString)
        ctx.setObject(domInner, forKeyedSubscript: "__domInner" as NSString)
        ctx.setObject(domOuter, forKeyedSubscript: "__domOuter" as NSString)
        ctx.setObject(domAttr, forKeyedSubscript: "__domAttr" as NSString)
        ctx.setObject(domRemove, forKeyedSubscript: "__domRemove" as NSString)
        ctx.setObject(domParent, forKeyedSubscript: "__domParent" as NSString)
        ctx.setObject(domChildren, forKeyedSubscript: "__domChildren" as NSString)
        ctx.setObject(domNext, forKeyedSubscript: "__domNext" as NSString)
        ctx.setObject(domPrev, forKeyedSubscript: "__domPrev" as NSString)
        ctx.setObject(domTagName, forKeyedSubscript: "__domTagName" as NSString)

        let prelude = """
        var window = this;
        var self = this;
        var global = this;
        var FALSE = false;
        var TRUE = true;
        function log() { nativeLog([].slice.call(arguments).join(" ")); }
        var console = {
          log: log,
          warn: log,
          error: log,
          info: log,
          debug: log
        };
        var BASE64 = {
          encode: function(s) { return encodeBase64(s == null ? "" : String(s)); },
          decode: function(s) { return decodeBase64(s == null ? "" : String(s)); }
        };
        var Base64 = BASE64;
        function setTimeout() { return 0; }
        function clearTimeout() {}
        function setInterval() { return 0; }
        function clearInterval() {}
        var localStorage = {
          getItem: function(k) { var v = __vaxKVGet(String(k)); return v === null ? null : String(v); },
          setItem: function(k, v) { __vaxKVSet(String(k), String(v)); },
          removeItem: function(k) { __vaxKVRemove(String(k)); },
          clear: function() { __vaxKVClear(); },
          key: function(i) { var ks = __vaxKVKeys(); return ks[i] || null; },
          get length() { return __vaxKVKeys().length; }
        };
        var __vaxCookies = {};
        function getCookie(k) { return __vaxCookies[String(k)] || ""; }
        function setCookie(k, v) { __vaxCookies[String(k)] = String(v || ""); }
        function fetch(url, opts) {
          var r = httpRequest(String(url || ""), opts || {});
          var bodyStr = (r && typeof r.body === "string") ? r.body : "";
          var statusNum = r ? (r.statusCode || 0) : 0;
          var okBool = !!(r && r.isSuccessful);
          var hdrs = (r && r.headers) ? r.headers : {};
          return {
            ok: okBool,
            isSuccessful: okBool,
            isSuccess: okBool,
            status: statusNum,
            statusCode: statusNum,
            url: (r && r.finalUrl) ? r.finalUrl : String(url || ""),
            finalUrl: (r && r.finalUrl) ? r.finalUrl : String(url || ""),
            body: bodyStr,
            headers: {
              get: function(k) { return hdrs[String(k || "").toLowerCase()] || hdrs[k] || null; },
              raw: hdrs
            },
            text: function() { return bodyStr; },
            json: function() { return JSON.parse(bodyStr); }
          };
        }
        function XMLHttpRequest() {
          this.headers = {};
          this.status = 0;
          this.responseText = "";
          this.readyState = 0;
        }
        XMLHttpRequest.prototype.open = function(m, u) { this._m = m || "GET"; this._u = u || ""; };
        XMLHttpRequest.prototype.setRequestHeader = function(k, v) { this.headers[k] = String(v); };
        XMLHttpRequest.prototype.send = function(body) {
          var r = httpRequest(this._u, { method: this._m, headers: this.headers, body: body || undefined });
          this.status = r ? (r.statusCode || 0) : 0;
          this.responseText = r ? (r.body || "") : "";
          this.readyState = 4;
          if (typeof this.onload === "function") { try { this.onload(); } catch (e) {} }
        };
        function TextEncoder() {}
        TextEncoder.prototype.encode = function(str) {
          var s = unescape(encodeURIComponent(String(str || "")));
          var out = new Uint8Array(s.length);
          for (var i = 0; i < s.length; i++) out[i] = s.charCodeAt(i);
          return out;
        };
        function TextDecoder() {}
        TextDecoder.prototype.decode = function(buf) {
          if (!buf) return "";
          var arr = buf instanceof Uint8Array ? buf : new Uint8Array(buf.buffer || buf);
          var s = "";
          for (var i = 0; i < arr.length; i++) s += String.fromCharCode(arr[i]);
          try { return decodeURIComponent(escape(s)); } catch (e) { return s; }
        };
        function URL(raw, base) {
          var s = String(raw || "").trim();
          if (base && !/^[a-zA-Z][a-zA-Z0-9+.-]*:/.test(s)) {
            var b = new URL(String(base));
            if (s.indexOf("//") === 0) s = b.protocol + s;
            else if (s.indexOf("/") === 0) s = b.origin + s;
            else {
              var dir = b.pathname.replace(/\\/[^\\/]*$/, "/");
              s = b.origin + dir + s;
            }
          }
          var m = s.match(/^([a-zA-Z][a-zA-Z0-9+.-]*:)\\/\\/([^\\/?#]+)([^?#]*)(\\?[^#]*)?(#.*)?$/);
          if (!m) {
            this.href = s; this.protocol = ""; this.host = ""; this.hostname = ""; this.port = "";
            this.origin = ""; this.pathname = s; this.search = ""; this.hash = "";
          } else {
            this.protocol = m[1];
            this.host = m[2];
            var hp = m[2].split(":");
            this.hostname = hp[0] || "";
            this.port = hp[1] || "";
            this.origin = m[1] + "//" + m[2];
            this.pathname = m[3] || "/";
            this.search = m[4] || "";
            this.hash = m[5] || "";
            this.href = s;
          }
          var params = {};
          if (this.search.length > 1) {
            var pairs = this.search.slice(1).split("&");
            for (var i = 0; i < pairs.length; i++) {
              var eq = pairs[i].indexOf("=");
              if (eq < 0) continue;
              var pk = decodeURIComponent(pairs[i].slice(0, eq).replace(/\\+/g, " "));
              var pv = decodeURIComponent(pairs[i].slice(eq + 1).replace(/\\+/g, " "));
              if (!(pk in params)) params[pk] = pv;
            }
          }
          this.searchParams = {
            get: function(k) { return (k in params) ? params[k] : null; },
            has: function(k) { return (k in params); },
            toString: function() { return Object.keys(params).map(function(k){ return encodeURIComponent(k) + "=" + encodeURIComponent(params[k]); }).join("&"); }
          };
          this.toString = function() { return this.href; };
        }
        function __VaxJQ(ids) {
          this._ids = Array.isArray(ids) ? ids.filter(function(x){ return x > 0; }) : [];
          this.length = this._ids.length;
        }
        __VaxJQ.prototype.find = function(sel) {
          var out = [];
          var seen = {};
          for (var i = 0; i < this._ids.length; i++) {
            var hits = __domSelect(this._ids[i], String(sel || ""));
            for (var j = 0; j < hits.length; j++) {
              if (!seen[hits[j]]) { seen[hits[j]] = 1; out.push(hits[j]); }
            }
          }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.each = function(fn) {
          if (typeof fn !== "function") return this;
          for (var i = 0; i < this._ids.length; i++) {
            var w = new __VaxJQ([this._ids[i]]);
            if (fn.call(w, i, w) === false) break;
          }
          return this;
        };
        __VaxJQ.prototype.map = function(fn) {
          var out = [];
          if (typeof fn !== "function") return out;
          for (var i = 0; i < this._ids.length; i++) {
            var w = new __VaxJQ([this._ids[i]]);
            var r = fn.call(w, i, w);
            if (r !== null && r !== undefined) out.push(r);
          }
          return out;
        };
        __VaxJQ.prototype.first = function() { return new __VaxJQ(this._ids.length ? [this._ids[0]] : []); };
        __VaxJQ.prototype.last = function() { return new __VaxJQ(this._ids.length ? [this._ids[this._ids.length - 1]] : []); };
        __VaxJQ.prototype.eq = function(idx) {
          var i = idx < 0 ? this._ids.length + idx : idx;
          return new __VaxJQ((i >= 0 && i < this._ids.length) ? [this._ids[i]] : []);
        };
        __VaxJQ.prototype.slice = function(a, b) { return new __VaxJQ(this._ids.slice(a, b)); };
        __VaxJQ.prototype.get = function(i) {
          if (i === undefined) return this._ids.map(function(id){ return new __VaxJQ([id]); });
          return this.eq(i);
        };
        __VaxJQ.prototype.attr = function(k) {
          if (!this._ids.length) return "";
          return __domAttr(this._ids[0], String(k || "")) || "";
        };
        __VaxJQ.prototype.data = function(k) { return this.attr("data-" + String(k || "")); };
        __VaxJQ.prototype.val = function() { return this.attr("value"); };
        __VaxJQ.prototype.text = function() {
          if (!this._ids.length) return "";
          return __domText(this._ids[0]) || "";
        };
        __VaxJQ.prototype.textAll = function() {
          return this._ids.map(function(id){ return __domText(id) || ""; }).join(" ");
        };
        __VaxJQ.prototype.html = function() {
          if (!this._ids.length) return "";
          return __domInner(this._ids[0]) || "";
        };
        __VaxJQ.prototype.outerHtml = function() {
          if (!this._ids.length) return "";
          return __domOuter(this._ids[0]) || "";
        };
        __VaxJQ.prototype.remove = function() {
          for (var i = 0; i < this._ids.length; i++) __domRemove(this._ids[i]);
          return this;
        };
        __VaxJQ.prototype.parent = function() {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) { var p = __domParent(this._ids[i]); if (p > 0) out.push(p); }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.children = function(sel) {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) {
            var ch = __domChildren(this._ids[i]);
            for (var j = 0; j < ch.length; j++) {
              if (!sel || __domMatches(ch[j], String(sel))) out.push(ch[j]);
            }
          }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.next = function() {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) { var n = __domNext(this._ids[i]); if (n > 0) out.push(n); }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.prev = function() {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) { var p = __domPrev(this._ids[i]); if (p > 0) out.push(p); }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.filter = function(sel) {
          if (typeof sel === "function") {
            var keep = [];
            for (var i = 0; i < this._ids.length; i++) {
              var w = new __VaxJQ([this._ids[i]]);
              if (sel.call(w, i, w)) keep.push(this._ids[i]);
            }
            return new __VaxJQ(keep);
          }
          var s = String(sel || "");
          return new __VaxJQ(this._ids.filter(function(id){ return __domMatches(id, s); }));
        };
        __VaxJQ.prototype.closest = function(sel) {
          var s = String(sel || "");
          var out = [];
          for (var i = 0; i < this._ids.length; i++) {
            var cur = this._ids[i];
            var depth = 0;
            while (cur > 0 && depth < 24) {
              if (__domMatches(cur, s)) { out.push(cur); break; }
              cur = __domParent(cur);
              depth++;
            }
          }
          return new __VaxJQ(out);
        };
        __VaxJQ.prototype.hasClass = function(cls) {
          var c = " " + this.attr("class") + " ";
          return c.indexOf(" " + String(cls || "") + " ") >= 0;
        };
        __VaxJQ.prototype.is = function(sel) {
          if (!this._ids.length) return false;
          return __domMatches(this._ids[0], String(sel || ""));
        };
        function _$(input) {
          if (input instanceof __VaxJQ) return input;
          if (typeof input === "number") return new __VaxJQ(input > 0 ? [input] : []);
          if (typeof input === "string") {
            var rootId = __domParse(input);
            return new __VaxJQ(rootId > 0 ? [rootId] : []);
          }
          return new __VaxJQ([]);
        }
        function __VaxDOMEl(id) { this._id = id; }
        __VaxDOMEl.prototype.querySelector = function(sel) {
          var hits = __domSelect(this._id, String(sel || ""));
          return hits.length ? new __VaxDOMEl(hits[0]) : null;
        };
        __VaxDOMEl.prototype.querySelectorAll = function(sel) {
          return __domSelect(this._id, String(sel || "")).map(function(id){ return new __VaxDOMEl(id); });
        };
        __VaxDOMEl.prototype.getAttribute = function(k) {
          var v = __domAttr(this._id, String(k || ""));
          return v === "" ? null : v;
        };
        __VaxDOMEl.prototype.remove = function() { __domRemove(this._id); };
        Object.defineProperty(__VaxDOMEl.prototype, "textContent", { get: function() { return __domText(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "innerText", { get: function() { return __domText(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "innerHTML", { get: function() { return __domInner(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "outerHTML", { get: function() { return __domOuter(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "tagName", { get: function() { return (__domTagName(this._id) || "").toUpperCase(); } });
        Object.defineProperty(__VaxDOMEl.prototype, "children", { get: function() { return __domChildren(this._id).map(function(id){ return new __VaxDOMEl(id); }); } });
        function DOMParser() {}
        DOMParser.prototype.parseFromString = function(html) {
          var rootId = __domParse(String(html || ""));
          var doc = new __VaxDOMEl(rootId);
          doc.body = doc.querySelector("body") || doc;
          doc.documentElement = doc;
          return doc;
        };
        var __vaxPromiseDone = false;
        var __vaxPromiseVal = null;
        function __vaxSerialize(val) {
          if (val === null || val === undefined) return null;
          if (typeof val === "string") return val;
          try { return JSON.stringify(val); } catch (e) { return String(val); }
        }
        function __vaxInvoke(fnName, argList) {
          __vaxPromiseDone = false;
          __vaxPromiseVal = null;
          var fn = this[fnName];
          if (typeof fn !== "function") return null;
          var res = fn.apply(this, argList || []);
          if (res && typeof res.then === "function") {
            res.then(function(v) {
              __vaxPromiseVal = __vaxSerialize(v);
              __vaxPromiseDone = true;
            }, function() {
              __vaxPromiseVal = null;
              __vaxPromiseDone = true;
            });
            return "__VAX_PROMISE_PENDING__";
          }
          return __vaxSerialize(res);
        }
        function __vaxReadPromise() {
          if (!__vaxPromiseDone) return null;
          var out = __vaxPromiseVal;
          __vaxPromiseVal = null;
          __vaxPromiseDone = false;
          return out;
        }
        """
        ctx.evaluateScript(prelude)
        ctx.evaluateScript(script)
        return ctx
    }

    private func callFunction(in ctx: JSContext, name: String, args: [String]) -> String? {
        guard let invoker = ctx.objectForKeyedSubscript("__vaxInvoke"),
              !invoker.isUndefined, !invoker.isNull,
              let result = invoker.call(withArguments: [name, args]),
              !result.isUndefined, !result.isNull else {
            return nil
        }
        let str = result.toString()
        if str == "__VAX_PROMISE_PENDING__" {
            // JSC drains synchronous microtasks when `call(withArguments:)` finishes; check settled value without blocking!
            guard let reader = ctx.objectForKeyedSubscript("__vaxReadPromise"),
                  !reader.isUndefined, !reader.isNull,
                  let settled = reader.call(withArguments: []),
                  !settled.isUndefined, !settled.isNull else {
                return nil
            }
            return settled.toString()
        }
        return str
    }
}

// MARK: - Dedicated Muted Ephemeral WKWebView Media Sniffer (Last-Resort Embed Fallback Only)

private final class VaxWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

@MainActor
private final class VaxWebViewMediaSniffer: NSObject, WKScriptMessageHandler {
    static let shared = VaxWebViewMediaSniffer()

    private var activeWebView: WKWebView?
    private var continuation: CheckedContinuation<(streamURL: String, headers: [String: String])?, Never>?
    private var activeReferer: String?

    private override init() { super.init() }

    private func finish(with result: (streamURL: String, headers: [String: String])?) {
        if let wv = activeWebView {
            wv.stopLoading()
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vaxMediaHit")
            wv.loadHTMLString("", baseURL: nil)
            activeWebView = nil
        }
        activeReferer = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }

    func sniff(embedURL: URL, headers: [String: String], timeoutSeconds: Double = 8.0) async -> (streamURL: String, headers: [String: String])? {
        // Cancel any previous in-flight sniff cleanly so strictly 1 ephemeral WebView runs at a time
        finish(with: nil)

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []

        let hookJS = """
        (function(){
          var sent = false;
          function check(u) {
            if (sent || !u || typeof u !== 'string') return;
            var s = u.trim();
            if (s.indexOf('//') === 0) s = 'https:' + s;
            if (!/^https?:\\/\\//i.test(s)) return;
            var low = s.toLowerCase();
            if (low.indexOf('blankvd.mp4') >= 0 || low.indexOf('doubleclick') >= 0 || low.indexOf('googlesyndication') >= 0) return;
            if (/\\.(m3u8|mp4|mkv)(\\?|#|$)/i.test(low) || low.indexOf('/master.m3u8') >= 0 || low.indexOf('playlist.m3u8') >= 0) {
              sent = true;
              try { window.webkit.messageHandlers.vaxMediaHit.postMessage(s); } catch(e) {}
            }
          }
          function muteAll() {
            try {
              var els = document.querySelectorAll('video, audio');
              for (var i = 0; i < els.length; i++) {
                els[i].muted = true; els[i].volume = 0;
                if (els[i].currentSrc) check(els[i].currentSrc);
                if (els[i].src) check(els[i].src);
              }
            } catch(e) {}
          }
          try {
            var origFetch = window.fetch;
            window.fetch = function(input) {
              try { check(typeof input === 'string' ? input : (input && input.url)); } catch(e) {}
              return origFetch.apply(this, arguments);
            };
          } catch(e) {}
          try {
            var origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(m, u) {
              try { check(u); } catch(e) {}
              return origOpen.apply(this, arguments);
            };
          } catch(e) {}
          try {
            var desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
            if (desc && desc.set) {
              Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                get: desc.get,
                set: function(v) {
                  try { this.muted = true; this.volume = 0; check(v); } catch(e) {}
                  return desc.set.call(this, v);
                },
                configurable: true
              });
            }
          } catch(e) {}
          setInterval(function() {
            muteAll();
            try {
              var res = performance.getEntriesByType('resource') || [];
              for (var i = 0; i < res.length; i++) check(res[i].name);
            } catch(e) {}
          }, 450);
        })();
        """
        cfg.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        cfg.userContentController.add(VaxWeakScriptMessageHandler(target: self), name: "vaxMediaHit")

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 640), configuration: cfg)
        wv.customUserAgent = headers["User-Agent"] ?? LiveMangaSourceEngine.browserUA
        self.activeWebView = wv
        self.activeReferer = headers["Referer"] ?? embedURL.absoluteString

        var req = URLRequest(url: embedURL)
        req.timeoutInterval = timeoutSeconds
        for (k, v) in headers where !k.isEmpty && !v.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                self.continuation = cont
                wv.load(req)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(2.0, timeoutSeconds) * 1_000_000_000))
                    guard let self, self.activeWebView === wv else { return }
                    self.finish(with: nil)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(with: nil)
            }
        }
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard message.name == "vaxMediaHit",
              let found = message.body as? String,
              !found.isEmpty else { return }
        var hdrs: [String: String] = ["User-Agent": LiveMangaSourceEngine.browserUA]
        if let ref = activeReferer, !ref.isEmpty {
            hdrs["Referer"] = ref
            if let refURL = URL(string: ref), let scheme = refURL.scheme, let host = refURL.host {
                hdrs["Origin"] = "\(scheme)://\(host)"
            }
        }
        finish(with: (found, hdrs))
    }
}

// MARK: - Vax Upstream Engine (Novel, Movie, Anime & Short Execution + Stream/Chapter Adapters)

enum VaxUpstreamEngine {
    static let detailPrefix = "vax://detail|"
    static let novelPrefix = "vax://novel|"
    static let videoPrefix = "vax://video|"

    private static let browserUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private static func b64Encode(_ raw: String) -> String {
        Data(raw.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func b64Decode(_ raw: String) -> String? {
        var norm = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = norm.count % 4
        if rem > 0 { norm += String(repeating: "=", count: 4 - rem) }
        guard let d = Data(base64Encoded: norm) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private static func capDatasend(_ raw: String) -> String {
        guard raw.utf8.count > 8192 else { return raw }
        return ""
    }

    static func makeDetailScheme(
        category: VaxRepoCategory,
        key: String,
        itemID: String,
        scriptURL: String,
        datasend: String = ""
    ) -> String {
        "\(detailPrefix)\(category.rawValue)|\(key)|\(b64Encode(itemID))|\(b64Encode(scriptURL))|\(b64Encode(capDatasend(datasend)))"
    }

    static func makeNovelScheme(key: String, chapterURL: String, scriptURL: String, datasend: String = "") -> String {
        "\(novelPrefix)\(key)|\(b64Encode(chapterURL))|\(b64Encode(scriptURL))|\(b64Encode(capDatasend(datasend)))"
    }

    static func makeVideoScheme(key: String, episodeURL: String, scriptURL: String, datasend: String = "") -> String {
        "\(videoPrefix)\(key)|\(b64Encode(episodeURL))|\(b64Encode(scriptURL))|\(b64Encode(capDatasend(datasend)))"
    }

    static func parseDetailScheme(_ raw: String) -> (category: VaxRepoCategory, key: String, itemID: String, scriptURL: String, datasend: String)? {
        guard raw.hasPrefix(detailPrefix) else { return nil }
        let parts = String(raw.dropFirst(detailPrefix.count)).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 4,
              let cat = VaxRepoCategory(rawValue: parts[0]),
              let itemID = b64Decode(parts[2]),
              let scriptURL = b64Decode(parts[3]) else { return nil }
        let datasend = parts.count >= 5 ? (b64Decode(parts[4]) ?? "") : ""
        return (cat, parts[1], itemID, scriptURL, datasend)
    }

    static func parseMediaScheme(_ raw: String) -> (kind: String, key: String, urlOrID: String, scriptURL: String, datasend: String)? {
        let prefix: String
        let kind: String
        if raw.hasPrefix(novelPrefix) {
            prefix = novelPrefix; kind = "novel"
        } else if raw.hasPrefix(videoPrefix) {
            prefix = videoPrefix; kind = "video"
        } else {
            return nil
        }
        let parts = String(raw.dropFirst(prefix.count)).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3,
              let target = b64Decode(parts[1]),
              let scriptURL = b64Decode(parts[2]) else { return nil }
        let datasend = parts.count >= 4 ? (b64Decode(parts[3]) ?? "") : ""
        return (kind, parts[0], target, scriptURL, datasend)
    }

    static func webURL(forUpstream upstream: UpstreamDescriptor) -> URL? {
        let raw = upstream.config["sourceURL"]?.string ?? upstream.config["baseURL"]?.string
        return raw.flatMap(URL.init(string:))
    }

    private static func resolveConfig(for config: JSONValue) -> (category: VaxRepoCategory, key: String, siteName: String, scriptURL: String, mediaKind: MediaKind) {
        let catRaw = (config["category"]?.string ?? "movie").lowercased()
        let typeStr = (config["type"]?.string ?? (catRaw == "novel" ? "NOVEL" : "MOVIE")).uppercased()
        let cat: VaxRepoCategory = {
            if let exact = VaxRepoCategory(rawValue: catRaw) { return exact }
            if typeStr == "NOVEL" { return .novel }
            if typeStr == "ANIME" { return .anime }
            if typeStr == "SHORTFILM" || typeStr == "SHORT" { return .short }
            return .movie
        }()
        let key = config["key"]?.string ?? config["pluginID"]?.string ?? ""
        let siteName = config["name"]?.string ?? key
        let file = config["file"]?.string ?? "\(key)_plugin.js"
        let rawBase = config["repoRawBase"]?.string ?? cat.defaultRawBaseURL
        let scriptURL = config["scriptURL"]?.string ?? "\(rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(file)"
        let kind: MediaKind = {
            if cat == .novel || typeStr == "NOVEL" { return .novel }
            if cat == .short || typeStr == "SHORTFILM" || typeStr == "SHORT" { return .shorts }
            return .cinema
        }()
        return (cat, key, siteName, scriptURL, kind)
    }

    /// True non-blocking async HTTP fetch (zero cooperative thread-pool `DispatchSemaphore` deadlock!),
    /// supporting Vax pipe headers (`url|Referer=...`), Worker->GitHub mirror fallback, and CF WebView fallback.
    private static func fetchHTTPText(_ urlStr: String, referer: String? = nil, headers extra: [String: String] = [:]) async -> String? {
        let pipeParsed = VaxHTTPReqSpec.parsePipeHeaders(urlStr)
        let cleanURLStr = pipeParsed.url
        guard cleanURLStr.lowercased().hasPrefix("http://") || cleanURLStr.lowercased().hasPrefix("https://") else {
            return nil
        }

        var candidateURLs: [String] = [cleanURLStr]
        if let range = cleanURLStr.range(of: "/Plugins/movie/", options: [.caseInsensitive]),
           cleanURLStr.lowercased().contains("workers.dev") {
            let suffix = String(cleanURLStr[range.upperBound...])
            candidateURLs.append("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie/\(suffix)")
        }

        var mergedHeaders: [String: String] = pipeParsed.headers
        if let referer, !referer.isEmpty, mergedHeaders["Referer"] == nil {
            mergedHeaders["Referer"] = referer
        }
        for (k, v) in extra where !k.isEmpty && !v.isEmpty {
            mergedHeaders[k] = v
        }

        for candidate in candidateURLs {
            guard let url = URL(string: candidate) else { continue }
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 14
            for (k, v) in mergedHeaders {
                req.setValue(v, forHTTPHeaderField: k)
            }
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                let host = (url.host ?? "").lowercased()
                req.setValue(host.contains("vaxplugin") ? "VaxPlayer" : browserUA, forHTTPHeaderField: "User-Agent")
            }
            if req.value(forHTTPHeaderField: "Accept") == nil {
                req.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)

            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                let text = TextEncodingDecoder.decode(data)
                    ?? String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1)
                    ?? ""
                let looksCF = (http.statusCode == 403 || http.statusCode == 503)
                    || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: text, title: "")
                if (200..<300).contains(http.statusCode), !text.isEmpty, !looksCF {
                    return text
                }
                // Escalate Cloudflare JS-challenge HTML pages to HeadlessWebViewFetcher
                if looksCF, candidate == candidateURLs.first {
                    let rendered = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                        url: url,
                        referer: mergedHeaders["Referer"],
                        timeout: 10.0
                    )
                    if case .html(let html, _) = rendered, !html.isEmpty {
                        return html
                    }
                }
            }
        }
        return nil
    }

    private static func decodeJSONObjectOrArray(_ raw: String?) -> JSONValue? {
        guard let raw, let d = raw.data(using: .utf8) else { return nil }
        return JSONValue.decodeFast(from: d)
    }

    private static func sanitizePosterURL(_ raw: String?, baseOrigin: String?) -> String? {
        guard var clean = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !clean.isEmpty else { return nil }
        if clean.hasPrefix("data:image/svg") { return nil }
        if clean.hasPrefix("//") { clean = "https:\(clean)" }
        if let base = baseOrigin, let baseURL = URL(string: base) {
            return DynamicAPIMapper.resolveAssetURL(clean, baseURL: nil, fallbackOrigin: baseURL) ?? clean
        }
        return clean
    }

    private static func humanizedFallbackTitle(from itemID: String) -> String {
        let trimmed = itemID.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let lastSeg = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        let stripped = lastSeg.replacingOccurrences(of: ".html", with: "")
            .replacingOccurrences(of: "-", with: " ")
            .replacingOccurrences(of: "_", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped.isEmpty ? trimmed : stripped.capitalized
    }

    // MARK: - Catalog Browse & Search

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre? = nil
    ) async -> CatalogPageResult {
        let info = resolveConfig(for: config)
        guard !info.key.isEmpty,
              let script = await VaxJSRuntime.shared.loadScript(from: info.scriptURL) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được mã plugin \(info.siteName).")
        }

        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: [
            ("getManifest", []),
            ("getHomeSections", []),
            ("getPrimaryCategories", [])
        ])
        let manifestJSON = decodeJSONObjectOrArray(seq[0])
        let pluginOrigin = manifestJSON?["baseUrl"]?.string ?? config["baseURL"]?.string
        let sections = decodeJSONObjectOrArray(seq[1])?.array ?? []
        let cats = decodeJSONObjectOrArray(seq[2])?.array ?? []

        let targetSlug: String = {
            if let g = genre {
                let gLow = g.name.lowercased()
                let gSlugLow = g.slug.lowercased()
                if let match = cats.first(where: {
                    ($0["slug"]?.string?.lowercased() == gSlugLow) || ($0["name"]?.string?.lowercased() == gLow)
                }), let s = match["slug"]?.string {
                    return s
                }
                if let match = sections.first(where: {
                    ($0["slug"]?.string?.lowercased() == gSlugLow) || ($0["title"]?.string?.lowercased() == gLow)
                }), let s = match["slug"]?.string {
                    return s
                }
                return g.slug
            }
            if sort == .latest, let gridSec = sections.last(where: { ($0["slug"]?.string?.isEmpty == false) }), let s = gridSec["slug"]?.string {
                return s
            }
            if let firstSec = sections.first(where: { ($0["slug"]?.string?.isEmpty == false) }), let s = firstSec["slug"]?.string {
                return s
            }
            if let firstCat = cats.first(where: { ($0["slug"]?.string?.isEmpty == false) }), let s = firstCat["slug"]?.string {
                return s
            }
            return ""
        }()

        let filtersJSON = "{\"page\":\(max(1, page))}"
        guard let listURLRaw = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlList", args: [targetSlug, filtersJSON]),
              !listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Nguồn \(info.siteName) chưa trả về URL danh sách.")
        }

        let listRawPayload: String
        let effectiveListURL: String
        let trimmedListURL = listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedListURL.hasPrefix("{") || trimmedListURL.hasPrefix("[") {
            listRawPayload = trimmedListURL
            effectiveListURL = pluginOrigin ?? ""
        } else {
            effectiveListURL = VaxHTTPReqSpec.parsePipeHeaders(trimmedListURL).url
            guard let downloaded = await fetchHTTPText(trimmedListURL, referer: pluginOrigin) else {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được danh sách từ \(info.siteName).")
            }
            listRawPayload = downloaded
        }

        guard let parsedStr = await VaxJSRuntime.shared.invoke(script: script, fn: "parseListResponse", args: [listRawPayload, effectiveListURL]),
              let parsedJSON = decodeJSONObjectOrArray(parsedStr) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không phân tích được danh sách \(info.siteName).")
        }

        let mapped = mapListJSON(
            parsedJSON,
            category: info.category,
            key: info.key,
            siteName: info.siteName,
            scriptURL: info.scriptURL,
            upstreamID: upstreamID,
            defaultKind: info.mediaKind,
            pluginOrigin: pluginOrigin
        )
        let currentPage = parsedJSON["pagination"]?["currentPage"]?.int ?? page
        let totalPages = parsedJSON["pagination"]?["totalPages"]?.int ?? (mapped.count >= 10 ? currentPage + 1 : currentPage)
        let hasMore = currentPage < totalPages
        return CatalogPageResult(items: mapped, hasNextPage: hasMore, nextPage: page + 1, error: nil)
    }

    static func search(
        upstreamID: String,
        config: JSONValue,
        query: String,
        page: Int = 1
    ) async -> (items: [CatalogItem], error: String?) {
        let info = resolveConfig(for: config)
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !info.key.isEmpty, !q.isEmpty,
              let script = await VaxJSRuntime.shared.loadScript(from: info.scriptURL) else {
            return ([], nil)
        }
        let filtersJSON = "{\"page\":\(max(1, page))}"
        let manifestStr = await VaxJSRuntime.shared.invoke(script: script, fn: "getManifest", args: [])
        let pluginOrigin = decodeJSONObjectOrArray(manifestStr)?["baseUrl"]?.string ?? config["baseURL"]?.string

        guard let searchURLRaw = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlSearch", args: [q, filtersJSON]),
              !searchURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ([], nil)
        }
        let rawPayload: String
        let effectiveURL: String
        let trimmed = searchURLRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            rawPayload = trimmed
            effectiveURL = pluginOrigin ?? ""
        } else {
            effectiveURL = VaxHTTPReqSpec.parsePipeHeaders(trimmed).url
            guard let downloaded = await fetchHTTPText(trimmed, referer: pluginOrigin) else {
                return ([], "Không tìm kiếm được trên \(info.siteName).")
            }
            rawPayload = downloaded
        }

        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: [
            ("parseSearchResponse", [rawPayload, effectiveURL]),
            ("parseListResponse", [rawPayload, effectiveURL])
        ])
        let parsedJSON = decodeJSONObjectOrArray(seq[0]) ?? decodeJSONObjectOrArray(seq[1])
        guard let parsedJSON else { return ([], nil) }
        let items = mapListJSON(
            parsedJSON,
            category: info.category,
            key: info.key,
            siteName: info.siteName,
            scriptURL: info.scriptURL,
            upstreamID: upstreamID,
            defaultKind: info.mediaKind,
            pluginOrigin: pluginOrigin
        )
        return (items, nil)
    }

    static func fetchGenres(config: JSONValue) async -> [SourceGenre] {
        let info = resolveConfig(for: config)
        guard !info.key.isEmpty,
              let script = await VaxJSRuntime.shared.loadScript(from: info.scriptURL) else {
            return []
        }
        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: [
            ("getPrimaryCategories", []),
            ("getHomeSections", [])
        ])
        var seen = Set<String>()
        var out: [SourceGenre] = []
        if let cats = decodeJSONObjectOrArray(seq[0])?.array {
            for c in cats {
                guard let name = c["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { continue }
                let slug = c["slug"]?.string ?? name
                if seen.insert(slug.lowercased()).inserted {
                    out.append(SourceGenre(id: "vax-\(slug)", name: name, slug: slug))
                }
            }
        }
        if out.isEmpty, let secs = decodeJSONObjectOrArray(seq[1])?.array {
            for s in secs {
                guard let name = (s["title"]?.string ?? s["name"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                      let slug = s["slug"]?.string, !slug.isEmpty else { continue }
                if seen.insert(slug.lowercased()).inserted {
                    out.append(SourceGenre(id: "vax-\(slug)", name: name, slug: slug))
                }
            }
        }
        return out
    }

    private static func mapListJSON(
        _ parsed: JSONValue,
        category: VaxRepoCategory,
        key: String,
        siteName: String,
        scriptURL: String,
        upstreamID: String,
        defaultKind: MediaKind,
        pluginOrigin: String?
    ) -> [CatalogItem] {
        let rawItems = parsed["items"]?.array
            ?? parsed["movies"]?.array
            ?? parsed["stories"]?.array
            ?? parsed.array
            ?? []
        var items: [CatalogItem] = []
        items.reserveCapacity(rawItems.count)
        let badg: String = {
            switch category {
            case .novel: return "NOVEL"
            case .anime: return "ANIME"
            case .short: return "SHORT"
            case .movie: return defaultKind == .shorts ? "SHORT" : "VAX"
            }
        }()

        for row in rawItems {
            let itemID = row["id"]?.string
                ?? row["slug"]?.string
                ?? row["id"]?.int.map(String.init)
                ?? ""
            guard !itemID.isEmpty else { continue }
            let rawTitle = (row["title"]?.string ?? row["name"]?.string ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            // Some novel plugins (`doctruyen14`, `lmvn`) put title inside an SVG cover & leave `title: ""` — humanize slug!
            let title = rawTitle.isEmpty ? humanizedFallbackTitle(from: itemID) : rawTitle
            guard !title.isEmpty else { continue }

            let poster = sanitizePosterURL(
                row["posterUrl"]?.string ?? row["poster_url"]?.string ?? row["cover"]?.string ?? row["thumbUrl"]?.string,
                baseOrigin: pluginOrigin
            )
            let backdrop = sanitizePosterURL(
                row["backdropUrl"]?.string ?? row["thumb_url"]?.string ?? poster,
                baseOrigin: pluginOrigin
            )
            let epBadge = row["episode_current"]?.string ?? row["quality"]?.string ?? badg
            let sub = [siteName, row["year"]?.string ?? row["year"]?.int.map(String.init), epBadge]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " · ")

            let datasend: String = {
                if let explicit = row["datasend"]?.string, !explicit.isEmpty { return capDatasend(explicit) }
                if let enc = try? JSONEncoder().encode(row), let str = String(data: enc, encoding: .utf8) {
                    return capDatasend(str)
                }
                return ""
            }()

            let detailURL = makeDetailScheme(
                category: category,
                key: key,
                itemID: itemID,
                scriptURL: scriptURL,
                datasend: datasend
            )

            let slugHash = String(StableHash.sha256Hex(of: "\(key)|\(itemID)").prefix(12))
            items.append(CatalogItem(
                id: "vax-\(key)-\(slugHash)",
                title: title,
                subtitle: sub,
                kind: defaultKind,
                symbol: defaultKind.symbol,
                coverURL: poster,
                backdropURL: backdrop,
                synopsis: row["description"]?.string ?? row["originName"]?.string,
                year: row["year"]?.string ?? row["year"]?.int.map(String.init),
                badge: epBadge.isEmpty ? badg : epBadge,
                tags: upstreamID.isEmpty ? [] : ["up:\(upstreamID)"],
                seriesID: "vax-\(key)-\(slugHash)",
                seriesTitle: title,
                detailURL: detailURL
            ))
        }
        return items
    }

    // MARK: - Detail Hydration (Novel Chapters + 2-Step `extra` Movie/Anime/Short Servers & Episodes)

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        guard let parsed = parseDetailScheme(detailSchemeURL),
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            return nil
        }

        let seqManifest = await VaxJSRuntime.shared.invoke(script: script, fn: "getManifest", args: [])
        let pluginOrigin = decodeJSONObjectOrArray(seqManifest)?["baseUrl"]?.string
        let siteName = source.upstreams.first(where: { $0.config["key"]?.string == parsed.key })?.name ?? parsed.key

        guard let detailTarget = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlDetail", args: [parsed.itemID, parsed.datasend]),
              !detailTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }

        let trimmedTarget = detailTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawDetailBody: String
        let effectiveDetailURL: String
        if trimmedTarget.hasPrefix("{") || trimmedTarget.hasPrefix("[") {
            rawDetailBody = trimmedTarget
            effectiveDetailURL = parsed.itemID
        } else {
            effectiveDetailURL = VaxHTTPReqSpec.parsePipeHeaders(trimmedTarget).url
            rawDetailBody = await fetchHTTPText(trimmedTarget, referer: pluginOrigin) ?? ""
        }

        let detailJSONStr = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "parseMovieDetail",
            args: [rawDetailBody, effectiveDetailURL, parsed.datasend]
        )
        guard let primaryDetail = decodeJSONObjectOrArray(detailJSONStr),
              primaryDetail.object != nil else {
            return nil
        }

        // Two-step `extra` episode fetch (required by `anime47`, `animevietsubvip`, `cinejoy`, `phimbom`, `phimchill`!):
        // Merge Pass 2's non-empty `servers` into Pass 1's rich metadata (strictly 1 hop max).
        var mergedServers: [JSONValue] = primaryDetail["servers"]?.array ?? []
        var secondaryDetail: JSONValue? = nil
        if let extraRaw = primaryDetail["extra"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
           !extraRaw.isEmpty,
           extraRaw != effectiveDetailURL,
           (mergedServers.isEmpty || mergedServers.allSatisfy({ ($0["episodes"]?.array ?? []).isEmpty })) {
            let extraCleanURL = VaxHTTPReqSpec.parsePipeHeaders(extraRaw).url
            let extraBody: String
            if extraRaw.hasPrefix("{") || extraRaw.hasPrefix("[") {
                extraBody = extraRaw
            } else {
                extraBody = await fetchHTTPText(extraRaw, referer: effectiveDetailURL.isEmpty ? pluginOrigin : effectiveDetailURL) ?? ""
            }
            if !extraBody.isEmpty,
               let extraJSONStr = await VaxJSRuntime.shared.invoke(
                   script: script,
                   fn: "parseMovieDetail",
                   args: [extraBody, extraCleanURL, parsed.datasend]
               ),
               let extraParsed = decodeJSONObjectOrArray(extraJSONStr) {
                secondaryDetail = extraParsed
                if let extraServers = extraParsed["servers"]?.array, !extraServers.isEmpty {
                    mergedServers = extraServers
                }
            }
        }

        func pickString(_ key: String) -> String? {
            if let s = primaryDetail[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
            if let s = secondaryDetail?[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
            return nil
        }

        let title = pickString("title") ?? work.title
        let cover = sanitizePosterURL(pickString("posterUrl"), baseOrigin: pluginOrigin) ?? work.coverURL
        let backdrop = sanitizePosterURL(pickString("backdropUrl"), baseOrigin: pluginOrigin) ?? work.backdropURL ?? cover
        let synopsis = pickString("description") ?? work.synopsis
        let author = pickString("casts") ?? pickString("author") ?? pickString("director") ?? work.author
        let director = pickString("director") ?? work.director
        let status = pickString("status") ?? work.status
        let rating = primaryDetail["rating"]?.double ?? secondaryDetail?["rating"]?.double ?? work.rating
        let year = pickString("year") ?? primaryDetail["year"]?.int.map(String.init) ?? work.year

        let genres: [String] = {
            if let catStr = pickString("category"), !catStr.isEmpty {
                let parts = catStr.split(separator: ",").map { piece -> String in
                    let p = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                    if p.hasPrefix("["), let close = p.firstIndex(of: "]") {
                        return String(p[p.index(after: p.startIndex)..<close])
                    }
                    return p
                }
                .filter { !$0.isEmpty }
                if !parts.isEmpty { return parts }
            }
            return work.genres
        }()

        var episodes: [CatalogItem] = []

        if parsed.category == .novel {
            let meta = primaryDetail["chapterMeta"] ?? secondaryDetail?["chapterMeta"]
            var rawEps: [JSONValue] = []
            for srv in mergedServers {
                if let list = srv["episodes"]?.array, !list.isEmpty {
                    rawEps = list
                    break
                }
            }
            if rawEps.isEmpty, let fp = meta?["firstPageChapters"]?.array {
                rawEps = fp
            }

            let mode = (meta?["mode"]?.string ?? "").lowercased()
            let totalChapters = meta?["totalChapters"]?.int ?? rawEps.count
            let pattern = meta?["chapterUrlPattern"]?.string ?? ""
            let slugPath = meta?["slug"]?.string ?? parsed.itemID

            if mode == "pattern", !pattern.isEmpty, totalChapters > rawEps.count {
                let cap = min(totalChapters, 2000)
                for n in 1...cap {
                    let chapURL = pattern
                        .replacingOccurrences(of: "{slug}", with: slugPath)
                        .replacingOccurrences(of: "{N}", with: String(n))
                    let schemeURL = makeNovelScheme(key: parsed.key, chapterURL: chapURL, scriptURL: parsed.scriptURL)
                    episodes.append(CatalogItem(
                        id: "\(work.id)::ch::\(n)",
                        title: "Chương \(n)",
                        subtitle: siteName,
                        kind: .novel,
                        symbol: MediaKind.novel.symbol,
                        coverURL: cover,
                        backdropURL: backdrop,
                        synopsis: synopsis,
                        author: author,
                        genres: genres,
                        badge: "Ch. \(n)",
                        tags: work.tags,
                        seriesID: work.id,
                        seriesTitle: title,
                        episode: n,
                        episodeTotal: cap,
                        detailURL: schemeURL
                    ))
                }
            } else {
                var seenEpIDs = Set<String>()
                func appendChapterRow(_ ep: JSONValue, indexHint: Int) {
                    let chURL = ep["id"]?.string ?? ep["url"]?.string ?? ep["slug"]?.string ?? ""
                    guard !chURL.isEmpty, seenEpIDs.insert(chURL).inserted else { return }
                    let chName = ep["name"]?.string ?? ep["title"]?.string ?? "Chương \(indexHint)"
                    let epDS = ep["datasend"]?.string ?? ""
                    let schemeURL = makeNovelScheme(key: parsed.key, chapterURL: chURL, scriptURL: parsed.scriptURL, datasend: epDS)
                    episodes.append(CatalogItem(
                        id: "\(work.id)::ch::\(episodes.count + 1)",
                        title: chName,
                        subtitle: siteName,
                        kind: .novel,
                        symbol: MediaKind.novel.symbol,
                        coverURL: cover,
                        backdropURL: backdrop,
                        synopsis: synopsis,
                        author: author,
                        genres: genres,
                        badge: "Ch. \(episodes.count + 1)",
                        tags: work.tags,
                        seriesID: work.id,
                        seriesTitle: title,
                        episode: episodes.count + 1,
                        episodeTotal: nil,
                        detailURL: schemeURL
                    ))
                }
                for (i, ep) in rawEps.enumerated() { appendChapterRow(ep, indexHint: i + 1) }

                let totalPages = min(meta?["totalPages"]?.int ?? 1, 6)
                let pagePattern = meta?["pageUrlPattern"]?.string ?? ""
                if mode == "server", totalPages >= 2, !pagePattern.isEmpty {
                    for p in 2...totalPages {
                        let pageURL = pagePattern
                            .replacingOccurrences(of: "{slug}", with: slugPath)
                            .replacingOccurrences(of: "{page}", with: String(p))
                        guard let html = await fetchHTTPText(pageURL, referer: pluginOrigin),
                              let extraStr = await VaxJSRuntime.shared.invoke(script: script, fn: "parseChapterPageResponse", args: [html, pageURL]),
                              let extraArr = decodeJSONObjectOrArray(extraStr)?.array else {
                            break
                        }
                        for ep in extraArr {
                            appendChapterRow(ep, indexHint: episodes.count + 1)
                        }
                    }
                }
            }
        } else {
            let effectiveKind: MediaKind = parsed.category == .short ? .shorts : work.kind
            for (sIdx, srv) in mergedServers.enumerated() {
                let serverName = (srv["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? srv["name"]!.string!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "Server \(sIdx + 1)"
                let srvEps = srv["episodes"]?.array ?? []
                for (eIdx, ep) in srvEps.enumerated() {
                    let rawEpRef = ep["id"]?.string
                        ?? ep["link_embed"]?.string
                        ?? ep["link_m3u8"]?.string
                        ?? ep["url"]?.string
                        ?? ep["slug"]?.string
                        ?? ""
                    guard !rawEpRef.isEmpty else { continue }
                    let epName = ep["name"]?.string ?? ep["title"]?.string ?? "Tập \(eIdx + 1)"
                    let epDatasend = ep["datasend"]?.string ?? ""
                    let schemeURL = makeVideoScheme(
                        key: parsed.key,
                        episodeURL: rawEpRef,
                        scriptURL: parsed.scriptURL,
                        datasend: epDatasend
                    )
                    episodes.append(CatalogItem(
                        id: "\(work.id)::s\(sIdx)e\(eIdx)",
                        title: epName,
                        subtitle: "\(title) · \(serverName)",
                        kind: effectiveKind,
                        symbol: effectiveKind.symbol,
                        coverURL: cover,
                        backdropURL: backdrop,
                        synopsis: synopsis,
                        year: year,
                        director: director,
                        genres: genres,
                        badge: pickString("quality") ?? work.primaryItem.badge,
                        tags: work.tags,
                        seriesID: work.id,
                        seriesTitle: title,
                        edition: serverName,
                        episode: eIdx + 1,
                        episodeTotal: srvEps.count,
                        detailURL: schemeURL
                    ))
                }
            }
        }

        if episodes.isEmpty {
            episodes = work.episodes
        }

        return CatalogWork(
            id: work.id,
            sourceID: work.sourceID,
            title: title,
            subtitle: work.subtitle,
            kind: parsed.category == .short ? .shorts : work.kind,
            coverURL: cover,
            backdropURL: backdrop,
            synopsis: synopsis,
            year: year,
            status: status,
            rating: rating,
            director: director,
            author: author,
            cast: work.cast,
            genres: genres,
            tags: work.tags,
            episodes: episodes,
            detailURL: work.detailURL
        )
    }

    // MARK: - Novel Chapter Body Resolution

    static func fetchNovelText(novelSchemeURL: String) async -> String? {
        guard let parsed = parseMediaScheme(novelSchemeURL), parsed.kind == "novel",
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            return nil
        }
        let targetURL = parsed.urlOrID
        let cleanTarget = VaxHTTPReqSpec.parsePipeHeaders(targetURL).url
        let rawBody: String
        if cleanTarget.lowercased().hasPrefix("http://") || cleanTarget.lowercased().hasPrefix("https://") {
            guard let downloaded = await fetchHTTPText(targetURL) else { return nil }
            rawBody = downloaded
        } else {
            rawBody = targetURL
        }

        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: [
            ("parseDetailResponse", [rawBody, cleanTarget, parsed.datasend]),
            ("getChapterContent", [rawBody, cleanTarget, parsed.datasend])
        ])
        let respJSON = decodeJSONObjectOrArray(seq[0]) ?? decodeJSONObjectOrArray(seq[1])
        let contentHTML: String = {
            if let obj = respJSON?.object, let c = obj["content"]?.string, !c.isEmpty {
                return c
            }
            if let s = respJSON?.string, !s.isEmpty { return s }
            return seq[0] ?? seq[1] ?? ""
        }()
        let cleaned = htmlChapterToPlainText(contentHTML)
        return cleaned.isEmpty ? nil : cleaned
    }

    private static func htmlChapterToPlainText(_ html: String) -> String {
        guard !html.isEmpty else { return "" }
        var s = html
            .replacingOccurrences(of: #"(?is)<script\b[^>]*>[\s\S]*?</script>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<style\b[^>]*>[\s\S]*?</style>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</(p|div|h[1-6]|li|blockquote)>"#, with: "\n\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?is)<[^>]+>"#, with: "", options: .regularExpression)
        s = MediaFolderGrouper.decodeHTMLEntities(s)
        let lines = s
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        return lines.joined(separator: "\n\n")
    }

    // MARK: - Movie / Anime / Short Stream & Embed Resolution

    /// Decodes `data:text/html;base64,...` (returned by 20+ Vax `iframe64` plugins) to extract embedded player/media URL.
    private static func extractURLFromBase64DataHTML(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("data:text/html"),
              let comma = trimmed.firstIndex(of: ",") else { return nil }
        let payload = String(trimmed[trimmed.index(after: comma)...])
        let html: String
        if trimmed[..<comma].lowercased().contains(";base64") {
            var norm = payload.trimmingCharacters(in: .whitespacesAndNewlines)
            let rem = norm.count % 4
            if rem > 0 { norm += String(repeating: "=", count: 4 - rem) }
            guard let d = Data(base64Encoded: norm, options: [.ignoreUnknownCharacters]),
                  let decoded = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) else {
                return nil
            }
            html = decoded
        } else {
            html = payload.removingPercentEncoding ?? payload
        }
        // Prefer direct .m3u8 / .mp4 first, then <iframe src="...">
        let directPatterns = [
            #"(https?://[^"'<>\s]+\.m3u8[^"'<>\s]*)"#,
            #"(https?://[^"'<>\s]+\.mp4[^"'<>\s]*)"#,
            #"(?i)<iframe[^>]+src\s*=\s*["']([^"']+)["']"#,
            #"(?i)<source[^>]+src\s*=\s*["']([^"']+)["']"#,
            #"(?i)<video[^>]+src\s*=\s*["']([^"']+)["']"#
        ]
        for pat in directPatterns {
            if let rx = try? NSRegularExpression(pattern: pat),
               let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
               let r = Range(m.range(at: 1), in: html) {
                var u = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
                if u.hasPrefix("//") { u = "https:\(u)" }
                if u.lowercased().hasPrefix("http://") || u.lowercased().hasPrefix("https://") {
                    return u
                }
            }
        }
        return nil
    }

    static func resolveVideoStream(videoSchemeURL: String) async -> (streamURL: String, headers: [String: String])? {
        guard let parsed = parseMediaScheme(videoSchemeURL), parsed.kind == "video",
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            return nil
        }

        let rawEpRef = parsed.urlOrID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawEpRef.isEmpty else { return nil }

        let epPipe = VaxHTTPReqSpec.parsePipeHeaders(rawEpRef)
        let epRef = epPipe.url
        let lowerRef = epRef.lowercased()

        // Direct media URL shortcut ONLY when it's a clean media path with no query wrapper/pipe needing JS decode
        if (lowerRef.hasPrefix("http://") || lowerRef.hasPrefix("https://")),
           let u = URL(string: epRef),
           ["m3u8", "mp4", "mkv", "mov"].contains(u.pathExtension.lowercased()),
           !epRef.contains("stream="),
           !epRef.contains("url="),
           parsed.datasend.isEmpty {
            var hdrs = epPipe.headers
            if hdrs["User-Agent"] == nil { hdrs["User-Agent"] = browserUA }
            return (epRef, hdrs)
        }

        // Resolve non-HTTP episode IDs via `getStreamLink` or `getUrlDetail` if plugin supports it
        var effectiveEpURL = epRef
        var effectiveEpPipeRaw = rawEpRef
        if !(lowerRef.hasPrefix("http://") || lowerRef.hasPrefix("https://")) {
            if let directFromGetStream = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "getStreamLink",
                args: [rawEpRef, parsed.datasend]
            ), !directFromGetStream.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                if let obj = decodeJSONObjectOrArray(directFromGetStream),
                   let found = obj["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                   !found.isEmpty {
                    var hdrs = epPipe.headers
                    if hdrs["User-Agent"] == nil { hdrs["User-Agent"] = browserUA }
                    return (found, hdrs)
                }
                let trimmed = directFromGetStream.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
                    effectiveEpPipeRaw = trimmed
                    effectiveEpURL = VaxHTTPReqSpec.parsePipeHeaders(trimmed).url
                }
            }
        }

        // Fetch HTML only if `effectiveEpURL` is an HTTP(S) page (not already a JSON/custom ID)
        let effLower = effectiveEpURL.lowercased()
        let rawInputForDetail: String
        if (effLower.hasPrefix("http://") || effLower.hasPrefix("https://"))
            && !effectiveEpURL.contains("stream=")
            && !effLower.contains("api/v1/movie")
            && !effLower.contains("phimapi.com") {
            rawInputForDetail = await fetchHTTPText(effectiveEpPipeRaw, headers: epPipe.headers) ?? effectiveEpURL
        } else {
            rawInputForDetail = effectiveEpURL
        }

        var detailOut = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "parseDetailResponse",
            args: [rawInputForDetail, effectiveEpURL, parsed.datasend]
        )
        if decodeJSONObjectOrArray(detailOut) == nil {
            detailOut = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "getStreamLink",
                args: [rawEpRef, parsed.datasend]
            )
        }
        guard let detailObj = decodeJSONObjectOrArray(detailOut) else { return nil }

        var streamURL = detailObj["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var isEmbed = detailObj["isEmbed"]?.bool ?? false
        var cleanHeaders: [String: String] = epPipe.headers
        var wantsSniff = false

        if let rawHdrs = detailObj["headers"]?.object {
            for (k, v) in rawHdrs {
                let lk = k.lowercased()
                if lk == "sniffer" {
                    if v.bool == true || v.string?.lowercased() == "true" { wantsSniff = true }
                    continue
                }
                if lk == "custom-js" { continue }
                if let s = v.stringified, !s.isEmpty {
                    cleanHeaders[k] = s
                }
            }
        }
        if cleanHeaders["User-Agent"] == nil {
            cleanHeaders["User-Agent"] = browserUA
        }

        // Unwrap inline pipe headers on returned `streamURL`
        if !streamURL.isEmpty {
            let streamPipe = VaxHTTPReqSpec.parsePipeHeaders(streamURL)
            streamURL = streamPipe.url
            for (k, v) in streamPipe.headers where !v.isEmpty {
                cleanHeaders[k] = v
            }
        }

        // Handle inline M3U8 payload via `LocalHLSProxyServer` (HTTP loopback, rewritten relative URIs, segment-host headers!)
        if let m3u8Content = detailObj["m3u8Content"]?.string,
           m3u8Content.contains("#EXTM3U") {
            let baseCandidate = (detailObj["baseUrl"]?.string ?? streamURL).trimmingCharacters(in: .whitespacesAndNewlines)
            let baseURL = URL(string: baseCandidate) ?? URL(string: effectiveEpURL)
            if let proxied = await LocalHLSProxyServer.shared.registerInlinePlaylist(
                m3u8Content,
                baseURL: baseURL,
                headers: cleanHeaders
            ) {
                return (proxied.absoluteString, cleanHeaders)
            }
        }

        // Unwrap `data:text/html;base64,...` (`iframe64`) into its real embedded URL
        if streamURL.lowercased().hasPrefix("data:text/html"),
           let unwrapped = extractURLFromBase64DataHTML(streamURL) {
            streamURL = unwrapped
        }

        guard !streamURL.isEmpty, !streamURL.contains("blankvd.mp4") else { return nil }

        // If returned URL is an intermediate HTML player page, try `parseEmbedResponse(html, streamURL)`
        let lowStream = streamURL.lowercased()
        let looksMedia = lowStream.contains(".m3u8") || lowStream.contains(".mp4") || lowStream.contains(".mkv")
        if !looksMedia && !wantsSniff {
            if let embedHTML = await fetchHTTPText(streamURL, headers: cleanHeaders),
               let embedOut = await VaxJSRuntime.shared.invoke(script: script, fn: "parseEmbedResponse", args: [embedHTML, streamURL]),
               let embedJSON = decodeJSONObjectOrArray(embedOut),
               let nextRaw = embedJSON["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !nextRaw.isEmpty {
                let nextPipe = VaxHTTPReqSpec.parsePipeHeaders(nextRaw)
                streamURL = nextPipe.url
                for (k, v) in nextPipe.headers where !v.isEmpty { cleanHeaders[k] = v }
                isEmbed = embedJSON["isEmbed"]?.bool ?? false
                if let eh = embedJSON["headers"]?.object {
                    for (k, v) in eh where k.lowercased() != "sniffer" && k.lowercased() != "custom-js" {
                        if let s = v.stringified, !s.isEmpty { cleanHeaders[k] = s }
                    }
                }
                if let m3u8 = embedJSON["m3u8Content"]?.string, m3u8.contains("#EXTM3U") {
                    let baseU = URL(string: embedJSON["baseUrl"]?.string ?? streamURL)
                    if let proxied = await LocalHLSProxyServer.shared.registerInlinePlaylist(m3u8, baseURL: baseU, headers: cleanHeaders) {
                        return (proxied.absoluteString, cleanHeaders)
                    }
                }
                if streamURL.lowercased().hasPrefix("data:text/html"),
                   let unwrapped = extractURLFromBase64DataHTML(streamURL) {
                    streamURL = unwrapped
                }
            }
        }

        // Register extracted headers (Referer / Origin / User-Agent) immediately before playback
        if let u = URL(string: streamURL), let host = u.host, !cleanHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: cleanHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL, headers: cleanHeaders)
        }

        // Static HTML/iframe extraction first; dedicated muted ephemeral WKWebView sniffer strictly as last resort!
        let finalLow = streamURL.lowercased()
        let isStillEmbed = isEmbed || wantsSniff || (!finalLow.contains(".m3u8") && !finalLow.contains(".mp4") && !finalLow.contains(".mkv"))
        if isStillEmbed {
            if let sniffed = await LiveMangaSourceEngine.resolveAnimeEpisodeStream(detailSchemeURL: streamURL) {
                var mergedHdrs = cleanHeaders
                for (k, v) in sniffed.headers where !v.isEmpty { mergedHdrs[k] = v }
                if let u = URL(string: sniffed.streamURL), let h = u.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: mergedHdrs, allowHTTP: u.scheme?.lowercased() == "http")
                }
                return (sniffed.streamURL, mergedHdrs)
            }
            if (isEmbed || wantsSniff), let embedURL = URL(string: streamURL) {
                if let webSniffed = await VaxWebViewMediaSniffer.shared.sniff(embedURL: embedURL, headers: cleanHeaders, timeoutSeconds: 8.0) {
                    var mergedHdrs = cleanHeaders
                    for (k, v) in webSniffed.headers where !v.isEmpty { mergedHdrs[k] = v }
                    if let u = URL(string: webSniffed.streamURL), let h = u.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: mergedHdrs, allowHTTP: u.scheme?.lowercased() == "http")
                    }
                    return (webSniffed.streamURL, mergedHdrs)
                }
            }
        }

        return (streamURL, cleanHeaders)
    }
}
