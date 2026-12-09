import CryptoKit
import Foundation
import JavaScriptCore

// MARK: - VaxPlayer Ecosystem Bridge (2 Separate Paste-Link Repositories: Novel & Movie)

enum VaxRepoCategory: String, Codable, Sendable, CaseIterable {
    case novel
    case movie

    var displayTitle: String {
        switch self {
        case .novel: return "Vax Tiểu thuyết"
        case .movie: return "Vax Phim"
        }
    }

    var eyebrow: String {
        switch self {
        case .novel: return "VAX · TIỂU THUYẾT"
        case .movie: return "VAX · PHIM & ANIME"
        }
    }

    var accentHex: String {
        switch self {
        case .novel: return "#D97706"
        case .movie: return "#2563EB"
        }
    }

    var symbol: String {
        switch self {
        case .novel: return "book.closed.fill"
        case .movie: return "film.stack.fill"
        }
    }

    var defaultRawBaseURL: String {
        switch self {
        case .novel: return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/novel"
        case .movie: return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie"
        }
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
        return hay.contains("4kav") || hay.contains("18+") || hay.contains("hentai")
    }

    func resolvedMediaKind(category: VaxRepoCategory) -> MediaKind {
        if category == .novel { return .novel }
        switch type.uppercased() {
        case "SHORTFILM", "SHORT":
            return .shortFilm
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
            "defaultKind": .string(resolvedMediaKind(category: category).rawValue)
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

// MARK: - Vax Repository Parser (Supports Both `meine.vax.repo.v1` JSON & Worker Dir Listings)

enum VaxRepoParser {
    static let defaultNovelRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/novel.json"
    static let defaultMovieRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/vax/movie.json"

    static func isVaxRepoURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if lower.hasPrefix("meine-vax://") { return true }
        if lower.contains("/sources/vax/novel.json") || lower.contains("/sources/vax/movie.json") {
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
        if lower.contains("github.com/") && lower.contains("/blob/") {
            return trimmed
                .replacingOccurrences(of: "github.com/", with: "raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/")
        }
        return trimmed
    }

    static func parseRepoIndex(data: Data, repoURL: String) -> VaxRepoIndex? {
        guard let root = JSONValue.decodeFast(from: data) else { return nil }

        // Format A: `meine.vax.repo.v1` manifest JSON (separate Novel vs Movie bundles)
        if let obj = root.object,
           let pluginsArr = obj["plugins"]?.array,
           !pluginsArr.isEmpty {
            let schema = obj["schema"]?.string ?? ""
            let catRaw = (obj["category"]?.string ?? "").lowercased()
            let inferredCat: VaxRepoCategory = {
                if catRaw == "novel" { return .novel }
                if catRaw == "movie" { return .movie }
                if repoURL.lowercased().contains("novel") { return .novel }
                return .movie
            }()
            // Require either explicit `meine.vax` schema or valid Vax `file` + `key` fields so vBook/Mihon JSONs never collide
            let looksLikeVax = schema.lowercased().hasPrefix("meine.vax")
                || pluginsArr.contains(where: { $0["file"]?.string?.hasSuffix(".js") == true && $0["key"]?.string != nil })
            guard looksLikeVax else { return nil }

            let rawBase = (obj["rawBaseURL"]?.string ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            let fallbackBase: String = {
                if let u = URL(string: repoURL) {
                    let parent = u.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    return "\(parent)/\(inferredCat.rawValue)"
                }
                return inferredCat.defaultRawBaseURL
            }()
            let effectiveBase = rawBase.isEmpty ? fallbackBase : rawBase

            var entries: [VaxPluginEntry] = []
            entries.reserveCapacity(pluginsArr.count)
            for row in pluginsArr {
                guard let key = row["key"]?.string, !key.isEmpty,
                      let file = row["file"]?.string, !file.isEmpty else { continue }
                let id = row["id"]?.string ?? key
                let name = row["name"]?.string ?? key
                let version = row["version"]?.string ?? "1.0"
                let type = row["type"]?.string ?? (inferredCat == .novel ? "NOVEL" : "MOVIE")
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

// MARK: - JavaScriptCore ES5 Runtime Bridge (Synchronous `httpRequest` / `fetchAll` / CryptoKit)

private struct VaxHTTPReqSpec: Sendable {
    let url: String
    let method: String
    let headers: [String: String]
    let body: String?

    init(url: String, options: [String: Any]?) {
        self.url = url.trimmingCharacters(in: .whitespacesAndNewlines)
        self.method = ((options?["method"] as? String) ?? "GET").uppercased()
        var parsedHeaders: [String: String] = [:]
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
            "statusCode": statusCode,
            "body": body,
            "headers": headers,
            "finalUrl": finalURL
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

final class VaxJSRuntime: @unchecked Sendable {
    static let shared = VaxJSRuntime()

    private let workQueue = DispatchQueue(label: "app.meine.vax.js.runtime", qos: .userInitiated, attributes: .concurrent)
    private let lock = NSLock()
    private var scriptCache: [String: String] = [:]
    private var smallHTTPGETCache: [String: (body: String, headers: [String: String], fetchedAt: Date)] = [:]
    private let diskDir: URL

    private static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        diskDir = caches.appendingPathComponent("Meine/VaxPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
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
            // Fall back to stale disk cache if network is flaky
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

    /// Synchronous HTTP request executed on a background thread (handles VaxPlayer CDN mirrors + static JSON caching).
    nonisolated func performSyncHTTP(spec: VaxHTTPReqSpec) -> VaxHTTPResData {
        let resolvedStr = spec.url
        guard !resolvedStr.isEmpty else { return .empty }

        // Fast memory cache for hot CDN metadata (`domain.json` & `cartoon_catalog.json`)
        let isCacheableCDNJSON = resolvedStr.contains("/jsonStore/domain.json")
            || resolvedStr.contains("cartoon_catalog.json")
            || resolvedStr.contains("/cartoon_eps/")
        if isCacheableCDNJSON {
            let hit: (body: String, headers: [String: String], fetchedAt: Date)? = lock.withLock {
                smallHTTPGETCache[resolvedStr]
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

        // Build candidate URLs (mirror GitHub raw static movie JSONs if Cloudflare Worker fails)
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
            req.timeoutInterval = 14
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
                    req.setValue(trimmed.hasPrefix("{") || trimmed.hasPrefix("[") ? "application/json" : "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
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
            _ = sem.wait(timeout: .now() + 15)

            if box.ok && !box.body.isEmpty {
                if isCacheableCDNJSON {
                    lock.withLock {
                        smallHTTPGETCache[resolvedStr] = (box.body, box.headers, Date())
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
            workQueue.async {
                let res = self.performSyncHTTP(spec: reqSpec)
                slots.set(idx, value: res)
                group.leave()
            }
        }
        _ = group.wait(timeout: .now() + 25)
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

    /// Evaluates a Vax JS plugin inside an isolated `JSContext` on a background queue and invokes `fn(args...)`.
    func invoke(script: String, fn: String, args: [String] = []) async -> String? {
        await withCheckedContinuation { cont in
            workQueue.async {
                let res = self.evaluateSync(script: script, fn: fn, args: args)
                cont.resume(returning: res)
            }
        }
    }

    /// Invokes multiple calls sequentially inside ONE shared `JSContext` instance (critical for plugins with RAM caches or module globals!).
    func invokeSequence(script: String, steps: [(fn: String, args: [String])]) async -> [String?] {
        await withCheckedContinuation { cont in
            workQueue.async {
                guard let ctx = self.makePreparedContext(script: script) else {
                    cont.resume(returning: Array(repeating: nil, count: steps.count))
                    return
                }
                let out = steps.map { step in
                    self.callFunction(in: ctx, name: step.fn, args: step.args)
                }
                cont.resume(returning: out)
            }
        }
    }

    /// Synchronous helper primarily for fast deterministic unit testing in `MeineTests`.
    nonisolated func evaluateSync(script: String, fn: String, args: [String] = []) -> String? {
        guard let ctx = makePreparedContext(script: script) else { return nil }
        return callFunction(in: ctx, name: fn, args: args)
    }

    private func makePreparedContext(script: String) -> JSContext? {
        guard let ctx = JSContext() else { return nil }
        ctx.exceptionHandler = { _, _ in }

        let nativeLog: @convention(block) (String?) -> Void = { _ in }
        ctx.setObject(nativeLog, forKeyedSubscript: "nativeLog" as NSString)

        let httpReqBlock: @convention(block) (String?, JSValue?) -> [String: Any] = { [weak self] urlStr, optsVal in
            guard let self, let urlStr else { return VaxHTTPResData.empty.jsDictionary }
            let opts = optsVal?.toDictionary() as? [String: Any]
            return self.performSyncHTTP(spec: VaxHTTPReqSpec(url: urlStr, options: opts)).jsDictionary
        }
        ctx.setObject(httpReqBlock, forKeyedSubscript: "httpRequest" as NSString)

        let fetchAllBlock: @convention(block) (JSValue?) -> [[String: Any]] = { [weak self] arrVal in
            guard let self, let arr = arrVal?.toArray() as? [[String: Any]] else { return [] }
            let specs = arr.map { dict in
                VaxHTTPReqSpec(url: (dict["url"] as? String) ?? "", options: dict)
            }
            return self.performSyncHTTPBatch(specs: specs).map(\.jsDictionary)
        }
        ctx.setObject(fetchAllBlock, forKeyedSubscript: "fetchAll" as NSString)

        let atobBlock: @convention(block) (String?) -> String = { raw in
            guard let raw else { return "" }
            var norm = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "-", with: "+")
                .replacingOccurrences(of: "_", with: "/")
            let rem = norm.count % 4
            if rem != 0 { norm += String(repeating: "=", count: 4 - rem) }
            guard let data = Data(base64Encoded: norm) else { return "" }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
        }
        ctx.setObject(atobBlock, forKeyedSubscript: "atob" as NSString)
        ctx.setObject(atobBlock, forKeyedSubscript: "decodeBase64" as NSString)

        let btoaBlock: @convention(block) (String?) -> String = { raw in
            guard let raw else { return "" }
            return Data(raw.utf8).base64EncodedString()
        }
        ctx.setObject(btoaBlock, forKeyedSubscript: "btoa" as NSString)
        ctx.setObject(btoaBlock, forKeyedSubscript: "encodeBase64" as NSString)

        let md5Block: @convention(block) (String?) -> String = { raw in
            let digest = Insecure.MD5.hash(data: Data((raw ?? "").utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        ctx.setObject(md5Block, forKeyedSubscript: "md5" as NSString)

        let sha256Block: @convention(block) (String?) -> String = { raw in
            let digest = SHA256.hash(data: Data((raw ?? "").utf8))
            return digest.map { String(format: "%02x", $0) }.joined()
        }
        ctx.setObject(sha256Block, forKeyedSubscript: "sha256" as NSString)

        let prelude = """
        var window = this;
        var self = this;
        var global = this;
        var FALSE = false;
        var TRUE = true;
        var console = {
          log: function() { nativeLog([].slice.call(arguments).join(" ")); },
          warn: function() { nativeLog([].slice.call(arguments).join(" ")); },
          error: function() { nativeLog([].slice.call(arguments).join(" ")); }
        };
        function setTimeout() { return 0; }
        function clearTimeout() {}
        function setInterval() { return 0; }
        function clearInterval() {}
        var __vaxStore = {};
        var localStorage = {
          getItem: function(k) { return Object.prototype.hasOwnProperty.call(__vaxStore, k) ? __vaxStore[k] : null; },
          setItem: function(k, v) { __vaxStore[String(k)] = String(v); },
          removeItem: function(k) { delete __vaxStore[String(k)]; },
          clear: function() { __vaxStore = {}; },
          key: function(i) { var keys = Object.keys(__vaxStore); return keys[i] || null; },
          get length() { return Object.keys(__vaxStore).length; }
        };
        var __vaxCookies = {};
        function getCookie(k) { return __vaxCookies[String(k)] || ""; }
        function setCookie(k, v) { __vaxCookies[String(k)] = String(v || ""); }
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
        function __vaxInvoke(fnName, argList) {
          var fn = this[fnName];
          if (typeof fn !== "function") return null;
          var res = fn.apply(this, argList || []);
          if (res === null || res === undefined) return null;
          if (typeof res === "string") return res;
          try { return JSON.stringify(res); } catch (e) { return String(res); }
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
        return result.toString()
    }
}

// MARK: - Vax Upstream Engine (Novel & Movie Execution + Stream/Chapter Adapters)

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

    static func makeDetailScheme(
        category: VaxRepoCategory,
        key: String,
        itemID: String,
        scriptURL: String,
        datasend: String = ""
    ) -> String {
        "\(detailPrefix)\(category.rawValue)|\(key)|\(b64Encode(itemID))|\(b64Encode(scriptURL))|\(b64Encode(datasend))"
    }

    static func makeNovelScheme(key: String, chapterURL: String, scriptURL: String, datasend: String = "") -> String {
        "\(novelPrefix)\(key)|\(b64Encode(chapterURL))|\(b64Encode(scriptURL))|\(b64Encode(datasend))"
    }

    static func makeVideoScheme(key: String, episodeURL: String, scriptURL: String, datasend: String = "") -> String {
        "\(videoPrefix)\(key)|\(b64Encode(episodeURL))|\(b64Encode(scriptURL))|\(b64Encode(datasend))"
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
        let cat: VaxRepoCategory = (catRaw == "novel") ? .novel : .movie
        let key = config["key"]?.string ?? config["pluginID"]?.string ?? ""
        let siteName = config["name"]?.string ?? key
        let file = config["file"]?.string ?? "\(key)_plugin.js"
        let rawBase = config["repoRawBase"]?.string ?? cat.defaultRawBaseURL
        let scriptURL = config["scriptURL"]?.string ?? "\(rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(file)"
        let typeStr = (config["type"]?.string ?? (cat == .novel ? "NOVEL" : "MOVIE")).uppercased()
        let kind: MediaKind = (cat == .novel) ? .novel : ((typeStr == "SHORTFILM" || typeStr == "SHORT") ? .shortFilm : .cinema)
        return (cat, key, siteName, scriptURL, kind)
    }

    private static func fetchHTTPText(_ urlStr: String, referer: String? = nil, headers extra: [String: String] = [:]) async -> String? {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://"),
              let url = URL(string: trimmed) else { return nil }
        var optsHdrs: [String: String] = ["User-Agent": browserUA]
        if let referer, !referer.isEmpty { optsHdrs["Referer"] = referer }
        for (k, v) in extra where !k.isEmpty && !v.isEmpty { optsHdrs[k] = v }
        let spec = VaxHTTPReqSpec(url: url.absoluteString, options: ["method": "GET", "headers": optsHdrs])
        return await Task.detached(priority: .userInitiated) {
            let res = VaxJSRuntime.shared.performSyncHTTP(spec: spec)
            return res.body.isEmpty ? nil : res.body
        }.value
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

        // Pick slug based on requested genre or sort mode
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
        if listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{")
            || listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("[") {
            listRawPayload = listURLRaw
            effectiveListURL = pluginOrigin ?? ""
        } else {
            effectiveListURL = listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard let downloaded = await fetchHTTPText(effectiveListURL, referer: pluginOrigin) else {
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
            effectiveURL = trimmed
            guard let downloaded = await fetchHTTPText(effectiveURL, referer: pluginOrigin) else {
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
        let badg = category == .novel ? "NOVEL" : (defaultKind == .shortFilm ? "SHORT" : "VAX")

        for row in rawItems {
            let itemID = row["id"]?.string
                ?? row["slug"]?.string
                ?? row["id"]?.int.map(String.init)
                ?? ""
            let title = (row["title"]?.string ?? row["name"]?.string ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !itemID.isEmpty, !title.isEmpty else { continue }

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

            // Encode original item JSON or `datasend` string so plugins relying on datasend (truyenfull, rophim, cartoon) work!
            let datasend: String = {
                if let explicit = row["datasend"]?.string, !explicit.isEmpty { return explicit }
                if let enc = try? JSONEncoder().encode(row), let str = String(data: enc, encoding: .utf8) {
                    return str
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
                seriesID: "vax-\(key)-\(slugHash)",
                seriesTitle: title,
                detailURL: detailURL
            ))
        }
        return items
    }

    // MARK: - Detail Hydration (Novel Chapters & Movie Servers/Episodes)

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
            effectiveDetailURL = trimmedTarget
            rawDetailBody = await fetchHTTPText(trimmedTarget, referer: pluginOrigin) ?? ""
        }

        let detailJSONStr = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "parseMovieDetail",
            args: [rawDetailBody, effectiveDetailURL, parsed.datasend]
        )
        guard let detail = decodeJSONObjectOrArray(detailJSONStr),
              detail.object != nil else {
            return nil
        }

        let title = (detail["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? detail["title"]!.string!.trimmingCharacters(in: .whitespacesAndNewlines)
            : work.title
        let cover = sanitizePosterURL(detail["posterUrl"]?.string, baseOrigin: pluginOrigin) ?? work.coverURL
        let backdrop = sanitizePosterURL(detail["backdropUrl"]?.string, baseOrigin: pluginOrigin) ?? work.backdropURL ?? cover
        let synopsis = detail["description"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? work.synopsis
        let author = detail["casts"]?.string ?? detail["author"]?.string ?? detail["director"]?.string ?? work.author
        let director = detail["director"]?.string ?? work.director
        let status = detail["status"]?.string ?? work.status
        let rating = detail["rating"]?.double ?? work.rating
        let year = detail["year"]?.string ?? detail["year"]?.int.map(String.init) ?? work.year

        let genres: [String] = {
            if let catStr = detail["category"]?.string, !catStr.isEmpty {
                // Parse markdown `[Ngôn Tình](/the-loai/ngon-tinh/)` or comma-separated genres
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
            let meta = detail["chapterMeta"]
            let rawServers = detail["servers"]?.array ?? []
            var rawEps: [JSONValue] = []
            for srv in rawServers {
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

            // Pattern mode: build clean episode references up to 2000 chapters in O(N) string formatting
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
                        seriesID: work.id,
                        seriesTitle: title,
                        episode: n,
                        episodeTotal: cap,
                        detailURL: schemeURL
                    ))
                }
            } else {
                // Server / explicit list mode + optional paginated extra pages (`totalPages` up to 8 pages fetched lazily)
                var seenEpIDs = Set<String>()
                func appendChapterRow(_ ep: JSONValue, indexHint: Int) {
                    let chURL = ep["id"]?.string ?? ep["url"]?.string ?? ep["slug"]?.string ?? ""
                    guard !chURL.isEmpty, seenEpIDs.insert(chURL).inserted else { return }
                    let chName = ep["name"]?.string ?? ep["title"]?.string ?? "Chương \(indexHint)"
                    let schemeURL = makeNovelScheme(key: parsed.key, chapterURL: chURL, scriptURL: parsed.scriptURL)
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
            // Movie / Anime / ShortFilm servers -> episodes with `edition` selector
            let rawServers = detail["servers"]?.array ?? []
            for (sIdx, srv) in rawServers.enumerated() {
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
                    let schemeURL = makeVideoScheme(key: parsed.key, episodeURL: rawEpRef, scriptURL: parsed.scriptURL)
                    episodes.append(CatalogItem(
                        id: "\(work.id)::s\(sIdx)e\(eIdx)",
                        title: epName,
                        subtitle: "\(title) · \(serverName)",
                        kind: work.kind,
                        symbol: work.kind.symbol,
                        coverURL: cover,
                        backdropURL: backdrop,
                        synopsis: synopsis,
                        year: year,
                        director: director,
                        genres: genres,
                        badge: detail["quality"]?.string ?? work.primaryItem.badge,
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
            kind: work.kind,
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
        let rawBody: String
        if targetURL.lowercased().hasPrefix("http://") || targetURL.lowercased().hasPrefix("https://") {
            guard let downloaded = await fetchHTTPText(targetURL) else { return nil }
            rawBody = downloaded
        } else {
            rawBody = targetURL
        }

        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: [
            ("parseDetailResponse", [rawBody, targetURL]),
            ("getChapterContent", [rawBody, targetURL])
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

    // MARK: - Movie Stream / Embed Resolution

    static func resolveVideoStream(videoSchemeURL: String) async -> (streamURL: String, headers: [String: String])? {
        guard let parsed = parseMediaScheme(videoSchemeURL), parsed.kind == "video",
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            return nil
        }

        let epRef = parsed.urlOrID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !epRef.isEmpty else { return nil }

        // Direct media URL shortcut
        let lowerRef = epRef.lowercased()
        if (lowerRef.hasPrefix("http://") || lowerRef.hasPrefix("https://")),
           (lowerRef.contains(".m3u8") || lowerRef.contains(".mp4") || lowerRef.contains(".mkv")),
           !epRef.contains("stream=") {
            return (epRef, ["User-Agent": browserUA])
        }

        // First call `parseDetailResponse(rawBodyOrUrl, epRef)` inside JS plugin
        let rawInputForDetail: String
        if (lowerRef.hasPrefix("http://") || lowerRef.hasPrefix("https://"))
            && !epRef.contains("stream=")
            && !lowerRef.contains("api/v1/movie")
            && !lowerRef.contains("phimapi.com") {
            rawInputForDetail = await fetchHTTPText(epRef) ?? epRef
        } else {
            rawInputForDetail = epRef
        }

        let detailOut = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "parseDetailResponse",
            args: [rawInputForDetail, epRef]
        )
        guard let detailObj = decodeJSONObjectOrArray(detailOut) else { return nil }

        var streamURL = detailObj["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        var isEmbed = detailObj["isEmbed"]?.bool ?? false
        var cleanHeaders: [String: String] = [:]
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

        // Handle inline M3U8 payload (e.g., `nguoncnew_plugin.js` returning `m3u8Content`)
        if let m3u8Content = detailObj["m3u8Content"]?.string,
           m3u8Content.contains("#EXTM3U") {
            let fileURL = FileManager.default.temporaryDirectory
                .appendingPathComponent("vax_inline_\(StableHash.sha256Hex(of: epRef).prefix(12)).m3u8")
            if (try? m3u8Content.write(to: fileURL, atomically: true, encoding: .utf8)) != nil {
                return (fileURL.absoluteString, cleanHeaders)
            }
        }

        guard !streamURL.isEmpty, !streamURL.contains("blankvd.mp4") else { return nil }

        // If returned URL is an intermediate HTML player page (like `motchill`), check `parseEmbedResponse(html, streamURL)`
        let lowStream = streamURL.lowercased()
        let looksMedia = lowStream.contains(".m3u8") || lowStream.contains(".mp4") || lowStream.contains(".mkv")
        if !looksMedia && !isEmbed && !wantsSniff {
            if let embedHTML = await fetchHTTPText(streamURL, headers: cleanHeaders),
               let embedOut = await VaxJSRuntime.shared.invoke(script: script, fn: "parseEmbedResponse", args: [embedHTML, streamURL]),
               let embedJSON = decodeJSONObjectOrArray(embedOut),
               let nextURL = embedJSON["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !nextURL.isEmpty {
                streamURL = nextURL
                isEmbed = embedJSON["isEmbed"]?.bool ?? false
                if let eh = embedJSON["headers"]?.object {
                    for (k, v) in eh where k.lowercased() != "sniffer" && k.lowercased() != "custom-js" {
                        if let s = v.stringified, !s.isEmpty { cleanHeaders[k] = s }
                    }
                }
            }
        }

        // Register extracted headers (Referer / Origin / User-Agent) immediately before playback
        if let u = URL(string: streamURL), let host = u.host, !cleanHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: cleanHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL, headers: cleanHeaders)
        }

        // If plugin requests embed / WebView sniffing, delegate to Meine's native embed sniffer (`WKWebView` + HTML)
        let finalLow = streamURL.lowercased()
        if isEmbed || wantsSniff || (!finalLow.contains(".m3u8") && !finalLow.contains(".mp4") && !finalLow.contains(".mkv")) {
            if let sniffed = await LiveMangaSourceEngine.resolveAnimeEpisodeStream(detailSchemeURL: streamURL) {
                var mergedHdrs = cleanHeaders
                for (k, v) in sniffed.headers where !v.isEmpty { mergedHdrs[k] = v }
                return (sniffed.streamURL, mergedHdrs)
            }
        }

        return (streamURL, cleanHeaders)
    }
}
