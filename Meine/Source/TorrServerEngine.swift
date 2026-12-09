import Foundation

/// Global or per-source connection settings for a TorrServer MatriX instance (`http://IP:8090`).
struct TorrServerConfig: Codable, Equatable, Sendable {
    var baseURL: String = ""
    var username: String = ""
    var autoPreload: Bool = true
    var preferVLC: Bool = true

    static let passwordKeychainAccount = "meine.torrserver.password"

    var normalizedBaseURL: String {
        var trimmed = baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        if !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("http://"), !trimmed.lowercased().hasPrefix("https://") {
            trimmed = "http://\(trimmed)"
        }
        return trimmed
    }

    var isConfigured: Bool {
        !normalizedBaseURL.isEmpty && URL(string: normalizedBaseURL)?.host != nil
    }

    init(baseURL: String = "", username: String = "", autoPreload: Bool = true, preferVLC: Bool = true) {
        self.baseURL = baseURL
        self.username = username
        self.autoPreload = autoPreload
        self.preferVLC = preferVLC
    }

    private enum CodingKeys: String, CodingKey {
        case baseURL, username, autoPreload, preferVLC
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = try c.decodeIfPresent(String.self, forKey: .baseURL) ?? ""
        username = try c.decodeIfPresent(String.self, forKey: .username) ?? ""
        autoPreload = try c.decodeIfPresent(Bool.self, forKey: .autoPreload) ?? true
        preferVLC = try c.decodeIfPresent(Bool.self, forKey: .preferVLC) ?? true
    }

    static func authHeaders(username: String, password: String?) -> [String: String] {
        let u = username.trimmingCharacters(in: .whitespacesAndNewlines)
        let p = password ?? ""
        guard !u.isEmpty || !p.isEmpty else { return [:] }
        let raw = "\(u):\(p)"
        let encoded = Data(raw.utf8).base64EncodedString()
        return ["Authorization": "Basic \(encoded)"]
    }

    func authHeaders(password: String? = nil) -> [String: String] {
        let resolvedPassword = password ?? TorrServerEngine.loadSavedPassword()
        return Self.authHeaders(username: username, password: resolvedPassword)
    }
}

struct TorrServerFileStat: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: Int
    var path: String
    var length: Int64

    var fileName: String {
        (path as NSString).lastPathComponent
    }

    var isVideoFile: Bool {
        let ext = (path as NSString).pathExtension.lowercased()
        return ["mp4", "mkv", "mov", "m4v", "webm", "avi", "ts", "mts", "m2ts", "flv", "wmv"].contains(ext)
    }
}

struct TorrServerTorrent: Codable, Equatable, Hashable, Sendable, Identifiable {
    var id: String { hash }
    var hash: String
    var title: String
    var poster: String?
    var category: String?
    var torrentSize: Int64
    var timestamp: Int64?
    var fileStats: [TorrServerFileStat]

    enum CodingKeys: String, CodingKey {
        case hash, title, name, poster, category
        case torrentSize = "torrent_size"
        case timestamp
        case fileStats = "file_stats"
    }

    init(
        hash: String,
        title: String,
        poster: String? = nil,
        category: String? = nil,
        torrentSize: Int64 = 0,
        timestamp: Int64? = nil,
        fileStats: [TorrServerFileStat] = []
    ) {
        self.hash = hash
        self.title = title
        self.poster = poster
        self.category = category
        self.torrentSize = torrentSize
        self.timestamp = timestamp
        self.fileStats = fileStats
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        hash = (try? c.decodeIfPresent(String.self, forKey: .hash)) ?? ""
        let t = try? c.decodeIfPresent(String.self, forKey: .title)
        let n = try? c.decodeIfPresent(String.self, forKey: .name)
        title = (t?.isEmpty == false ? t : n) ?? hash
        poster = try? c.decodeIfPresent(String.self, forKey: .poster)
        category = try? c.decodeIfPresent(String.self, forKey: .category)
        torrentSize = (try? c.decodeIfPresent(Int64.self, forKey: .torrentSize)) ?? 0
        timestamp = try? c.decodeIfPresent(Int64.self, forKey: .timestamp)
        fileStats = (try? c.decodeIfPresent([TorrServerFileStat].self, forKey: .fileStats)) ?? []
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(hash, forKey: .hash)
        try c.encode(title, forKey: .title)
        try c.encodeIfPresent(poster, forKey: .poster)
        try c.encodeIfPresent(category, forKey: .category)
        try c.encode(torrentSize, forKey: .torrentSize)
        try c.encodeIfPresent(timestamp, forKey: .timestamp)
        try c.encode(fileStats, forKey: .fileStats)
    }
}

struct TorrServerCacheStat: Codable, Equatable, Sendable {
    var hash: String
    var activePeers: Int
    var totalPeers: Int
    var connectedSeeders: Int
    var downloadSpeed: Double
    var preloadSize: Int64
    var preloadedBytes: Int64
    var filledBytes: Int64

    var speedMBPerSecond: Double {
        downloadSpeed / (1024.0 * 1024.0)
    }

    var summaryLabel: String {
        if speedMBPerSecond >= 0.1 {
            return String(format: "TorrServer · %d peers · %.1f MB/s", max(activePeers, totalPeers), speedMBPerSecond)
        }
        return "TorrServer · \(max(activePeers, totalPeers)) peers"
    }
}

enum TorrServerError: LocalizedError, Sendable {
    case notConfigured
    case invalidResponse
    case serverError(Int, String)

    var errorDescription: String? {
        switch self {
        case .notConfigured:
            return "Chưa cấu hình địa chỉ TorrServer (vào Cài đặt → Nguồn hoặc Trình phát)."
        case .invalidResponse:
            return "TorrServer phản hồi không hợp lệ."
        case .serverError(let code, let msg):
            return msg.isEmpty ? "TorrServer trả về HTTP \(code)." : "TorrServer (HTTP \(code)): \(msg)"
        }
    }
}

/// Complete client for TorrServer MatriX REST & HTTP streaming API, plus Stremio/Nuvio P2P torrent bridging.
enum TorrServerEngine {
    static let syntheticSchemePrefix = "torrserver://stream|"

    static func savePassword(_ password: String) {
        let trimmed = password
        if trimmed.isEmpty {
            KeychainStore.remove(account: TorrServerConfig.passwordKeychainAccount)
        } else if let data = trimmed.data(using: .utf8) {
            KeychainStore.set(data, account: TorrServerConfig.passwordKeychainAccount)
        }
    }

    static func loadSavedPassword() -> String? {
        guard let data = KeychainStore.get(account: TorrServerConfig.passwordKeychainAccount) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // MARK: - URL & Magnet Builders (Pure / Testable)

    static func streamURL(
        config: TorrServerConfig,
        hash: String,
        fileIndex: Int,
        fileName: String = "video.mkv",
        preload: Bool = false
    ) -> URL? {
        let base = config.normalizedBaseURL
        let cleanHash = hash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !base.isEmpty, !cleanHash.isEmpty else { return nil }
        let safeFile = fileName.isEmpty ? "video.mkv" : (fileName as NSString).lastPathComponent
        let encodedName = safeFile.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "video.mkv"
        var comps = URLComponents(string: "\(base)/stream/\(encodedName)")
        var queryItems = [
            URLQueryItem(name: "link", value: cleanHash),
            URLQueryItem(name: "index", value: String(max(1, fileIndex)))
        ]
        queryItems.append(URLQueryItem(name: preload ? "preload" : "play", value: nil))
        comps?.queryItems = queryItems
        return comps?.url
    }

    static func magnetURI(infoHash: String, title: String?, trackers: [String] = []) -> String {
        let cleanHash = infoHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var parts = ["magnet:?xt=urn:btih:\(cleanHash)"]
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
           let enc = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
            parts.append("dn=\(enc)")
        }
        for rawTr in trackers.prefix(12) {
            let tr = rawTr.trimmingCharacters(in: .whitespacesAndNewlines)
            if tr.lowercased().hasPrefix("tracker:") {
                let clean = String(tr.dropFirst("tracker:".count))
                if let enc = clean.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                    parts.append("tr=\(enc)")
                }
            } else if tr.contains("://"),
                      let enc = tr.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) {
                parts.append("tr=\(enc)")
            }
        }
        return parts.joined(separator: "&")
    }

    static func buildSyntheticEpisodeURL(
        infoHash: String,
        fileIdx: Int?,
        title: String,
        trackers: [String] = []
    ) -> String {
        let cleanHash = infoHash.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let idxPart = fileIdx.map(String.init) ?? ""
        let b64Title = Data(title.utf8).base64EncodedString()
        let b64Trackers = Data(trackers.joined(separator: "\n").utf8).base64EncodedString()
        return "\(syntheticSchemePrefix)\(cleanHash)|\(idxPart)|\(b64Title)|\(b64Trackers)"
    }

    static func parseSyntheticEpisodeURL(
        _ raw: String
    ) -> (infoHash: String, fileIdx: Int?, title: String, trackers: [String])? {
        guard raw.hasPrefix(syntheticSchemePrefix) else { return nil }
        let rest = String(raw.dropFirst(syntheticSchemePrefix.count))
        let parts = rest.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard !parts.isEmpty else { return nil }
        let hash = parts[0].trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !hash.isEmpty else { return nil }
        let fileIdx = parts.count > 1 ? Int(parts[1]) : nil
        let title: String = {
            if parts.count > 2, let d = Data(base64Encoded: parts[2]), let s = String(data: d, encoding: .utf8), !s.isEmpty {
                return s
            }
            return hash
        }()
        let trackers: [String] = {
            if parts.count > 3, let d = Data(base64Encoded: parts[3]), let s = String(data: d, encoding: .utf8), !s.isEmpty {
                return s.split(separator: "\n").map(String.init)
            }
            return []
        }()
        return (hash, fileIdx, title, trackers)
    }

    // MARK: - HTTP MatriX API

    private static func makeRequest(
        url: URL,
        method: String = "GET",
        bodyJSON: [String: Any]? = nil,
        config: TorrServerConfig,
        password: String?,
        timeout: TimeInterval = 10
    ) throws -> URLRequest {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        for (k, v) in config.authHeaders(password: password) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if let bodyJSON {
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try JSONSerialization.data(withJSONObject: bodyJSON)
        }
        return req
    }

    static func ping(config: TorrServerConfig, password: String? = nil) async throws -> String {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/echo") else {
            throw TorrServerError.notConfigured
        }
        let req = try makeRequest(url: url, method: "GET", config: config, password: password, timeout: 6)
        let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw TorrServerError.serverError(code, msg)
        }
        let ver = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return ver.isEmpty ? "TorrServer MatriX" : ver
    }

    static func listTorrents(config: TorrServerConfig, password: String? = nil) async throws -> [TorrServerTorrent] {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/torrents") else {
            throw TorrServerError.notConfigured
        }
        let req = try makeRequest(
            url: url,
            method: "POST",
            bodyJSON: ["action": "list"],
            config: config,
            password: password,
            timeout: 12
        )
        let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw TorrServerError.serverError(code, msg)
        }
        if let decoded = try? JSONDecoder().decode([TorrServerTorrent].self, from: data) {
            return decoded
        }
        return []
    }

    static func addTorrent(
        link: String,
        title: String? = nil,
        poster: String? = nil,
        saveToDB: Bool = true,
        config: TorrServerConfig,
        password: String? = nil
    ) async throws -> TorrServerTorrent {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/torrents") else {
            throw TorrServerError.notConfigured
        }
        var body: [String: Any] = [
            "action": "add",
            "link": link.trimmingCharacters(in: .whitespacesAndNewlines),
            "save_to_db": saveToDB
        ]
        if let title, !title.isEmpty { body["title"] = title }
        if let poster, !poster.isEmpty { body["poster"] = poster }
        let req = try makeRequest(url: url, method: "POST", bodyJSON: body, config: config, password: password, timeout: 15)
        let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = String(data: data, encoding: .utf8) ?? ""
            throw TorrServerError.serverError(code, msg)
        }
        if let torrent = try? JSONDecoder().decode(TorrServerTorrent.self, from: data), !torrent.hash.isEmpty {
            return torrent
        }
        throw TorrServerError.invalidResponse
    }

    static func getTorrent(hash: String, config: TorrServerConfig, password: String? = nil) async throws -> TorrServerTorrent? {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/torrents") else {
            throw TorrServerError.notConfigured
        }
        let req = try makeRequest(
            url: url,
            method: "POST",
            bodyJSON: ["action": "get", "hash": hash],
            config: config,
            password: password,
            timeout: 10
        )
        let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { return nil }
        return try? JSONDecoder().decode(TorrServerTorrent.self, from: data)
    }

    static func removeTorrent(hash: String, config: TorrServerConfig, password: String? = nil) async throws {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/torrents") else {
            throw TorrServerError.notConfigured
        }
        let req = try makeRequest(
            url: url,
            method: "POST",
            bodyJSON: ["action": "rem", "hash": hash],
            config: config,
            password: password,
            timeout: 8
        )
        _ = try await MeineNetwork.apiSession.data(for: req)
    }

    static func cacheStats(hash: String, config: TorrServerConfig, password: String? = nil) async -> TorrServerCacheStat? {
        guard config.isConfigured, let url = URL(string: "\(config.normalizedBaseURL)/cache") else { return nil }
        guard let req = try? makeRequest(
            url: url,
            method: "POST",
            bodyJSON: ["action": "get", "hash": hash],
            config: config,
            password: password,
            timeout: 4
        ),
              let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let torrentDict = obj["Torrent"] as? [String: Any] ?? obj["torrent"] as? [String: Any] ?? [:]
        return TorrServerCacheStat(
            hash: (obj["Hash"] as? String) ?? (torrentDict["hash"] as? String) ?? hash,
            activePeers: (torrentDict["active_peers"] as? Int) ?? (obj["ActivePeers"] as? Int) ?? 0,
            totalPeers: (torrentDict["total_peers"] as? Int) ?? (obj["TotalPeers"] as? Int) ?? 0,
            connectedSeeders: (torrentDict["connected_seeders"] as? Int) ?? (obj["ConnectedSeeders"] as? Int) ?? 0,
            downloadSpeed: (torrentDict["download_speed"] as? Double) ?? (obj["DownloadSpeed"] as? Double) ?? 0,
            preloadSize: (obj["PreloadSize"] as? NSNumber)?.int64Value ?? 0,
            preloadedBytes: (obj["PreloadedBytes"] as? NSNumber)?.int64Value ?? 0,
            filledBytes: (obj["Filled"] as? NSNumber)?.int64Value ?? 0
        )
    }

    /// Resolves a `torrserver://stream|...` Stremio P2P link into a direct HTTP MatriX stream URL, adding & preloading automatically.
    static func resolvePlayableURL(
        syntheticURL: String,
        config: TorrServerConfig,
        password: String? = nil
    ) async throws -> (url: URL, headers: [String: String], hash: String) {
        guard config.isConfigured else { throw TorrServerError.notConfigured }
        guard let parsed = parseSyntheticEpisodeURL(syntheticURL) else {
            throw TorrServerError.invalidResponse
        }
        let magnet = magnetURI(infoHash: parsed.infoHash, title: parsed.title, trackers: parsed.trackers)
        let resolvedPassword = password ?? loadSavedPassword()
        var torrent = try await addTorrent(
            link: magnet,
            title: parsed.title,
            saveToDB: false,
            config: config,
            password: resolvedPassword
        )

        // Wait briefly for metadata/fileStats when Stremio did not specify exact 0-based fileIdx
        if torrent.fileStats.isEmpty && parsed.fileIdx == nil {
            for _ in 0..<8 {
                try? await Task.sleep(nanoseconds: 450_000_000)
                if let fetched = try? await getTorrent(hash: torrent.hash, config: config, password: resolvedPassword),
                   !fetched.fileStats.isEmpty {
                    torrent = fetched
                    break
                }
            }
        }

        // Stremio `fileIdx` is 0-based; TorrServer MatriX `?index=` is 1-based matching `file_stats.id`
        let chosenStat: TorrServerFileStat? = {
            if let zeroBased = parsed.fileIdx {
                let oneBased = zeroBased + 1
                if let exact = torrent.fileStats.first(where: { $0.id == oneBased || $0.id == zeroBased }) {
                    return exact
                }
            }
            let videos = torrent.fileStats.filter(\.isVideoFile)
            return videos.max(by: { $0.length < $1.length }) ?? torrent.fileStats.max(by: { $0.length < $1.length })
        }()

        let fileIndex = chosenStat?.id ?? ((parsed.fileIdx ?? 0) + 1)
        let fileName = chosenStat?.fileName ?? "video.mkv"
        let headers = config.authHeaders(password: resolvedPassword)
        if !headers.isEmpty, let host = URL(string: config.normalizedBaseURL)?.host?.lowercased() {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: headers)
        }

        if config.autoPreload,
           let preloadURL = streamURL(config: config, hash: torrent.hash, fileIndex: fileIndex, fileName: fileName, preload: true) {
            Task.detached(priority: .utility) {
                if let req = try? makeRequest(url: preloadURL, method: "GET", config: config, password: resolvedPassword, timeout: 6) {
                    _ = try? await MeineNetwork.apiSession.data(for: req)
                }
            }
        }

        guard let playURL = streamURL(config: config, hash: torrent.hash, fileIndex: fileIndex, fileName: fileName, preload: false) else {
            throw TorrServerError.invalidResponse
        }
        return (playURL, headers, torrent.hash)
    }

    // MARK: - Source Catalog Hydration & Manifest Factory

    static func hydrateCatalog(
        upstreamID: String,
        configJSON: JSONValue,
        sourceIDKey: String = "",
        globalFallback: TorrServerConfig? = nil
    ) async -> (items: [CatalogItem], error: String?) {
        let baseURL = (configJSON["torrServerURL"]?.string ?? configJSON["serverURL"]?.string ?? configJSON["url"]?.string ?? globalFallback?.baseURL ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let scopedKey = (!sourceIDKey.isEmpty && !upstreamID.isEmpty) ? "\(sourceIDKey)::\(upstreamID)" : ""
        let creds = (!scopedKey.isEmpty ? CloudHTTPAuthRegistry.loadCredentials(forKey: scopedKey) : nil)
            ?? (!sourceIDKey.isEmpty ? CloudHTTPAuthRegistry.loadCredentials(forKey: sourceIDKey) : nil)
        let username = ((configJSON["username"]?.string?.isEmpty == false ? configJSON["username"]?.string : nil)
            ?? creds?.username
            ?? globalFallback?.username
            ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let autoPreload = configJSON["autoPreload"]?.bool ?? globalFallback?.autoPreload ?? true
        let cfg = TorrServerConfig(baseURL: baseURL, username: username, autoPreload: autoPreload)
        guard cfg.isConfigured else {
            return ([], "Thiếu địa chỉ TorrServer (ví dụ http://192.168.1.10:8090).")
        }
        let password = (configJSON["password"]?.string?.isEmpty == false ? configJSON["password"]?.string : nil)
            ?? creds?.password
            ?? loadSavedPassword()
        let headers = cfg.authHeaders(password: password)
        if !headers.isEmpty, let host = URL(string: cfg.normalizedBaseURL)?.host?.lowercased() {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: headers)
        }

        do {
            let torrents = try await listTorrents(config: cfg, password: password)
            var items: [CatalogItem] = []
            for t in torrents {
                let videoFiles = t.fileStats
                    .filter(\.isVideoFile)
                    .sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
                let chosen = videoFiles.isEmpty ? t.fileStats : videoFiles
                let seriesKey = "torrserver::\(t.hash)"
                if chosen.isEmpty {
                    if let sURL = streamURL(config: cfg, hash: t.hash, fileIndex: 1, fileName: "video.mkv", preload: false) {
                        items.append(CatalogItem(
                            id: "\(upstreamID)-\(t.hash)-1",
                            title: t.title,
                            subtitle: formatSize(t.torrentSize) ?? "TorrServer",
                            kind: .cinema,
                            symbol: MediaKind.cinema.symbol,
                            streamURL: sURL.absoluteString,
                            coverURL: t.poster,
                            badge: "TorrServer",
                            seriesID: seriesKey,
                            seriesTitle: t.title
                        ))
                    }
                } else {
                    for (idx, file) in chosen.enumerated() {
                        guard let sURL = streamURL(config: cfg, hash: t.hash, fileIndex: file.id, fileName: file.fileName, preload: false) else { continue }
                        let epLabel = chosen.count > 1 ? file.fileName : t.title
                        items.append(CatalogItem(
                            id: "\(upstreamID)-\(t.hash)-\(file.id)",
                            title: epLabel,
                            subtitle: formatSize(file.length) ?? t.title,
                            kind: .cinema,
                            symbol: MediaKind.cinema.symbol,
                            streamURL: sURL.absoluteString,
                            coverURL: t.poster,
                            badge: "TorrServer",
                            seriesID: seriesKey,
                            seriesTitle: t.title,
                            episode: idx + 1,
                            episodeTotal: chosen.count
                        ))
                    }
                }
            }
            return (items, items.isEmpty ? "TorrServer chưa có torrent nào — hãy thêm Magnet Link." : nil)
        } catch {
            return ([], error.localizedDescription)
        }
    }

    static func makeManifest(name: String, baseURL: String, username: String?) -> SourceManifest {
        let cfg = TorrServerConfig(baseURL: baseURL, username: username ?? "")
        let slug = String(StableHash.sha256Hex(of: cfg.normalizedBaseURL).prefix(10))
        var dict: [String: JSONValue] = [
            "torrServerURL": .string(cfg.normalizedBaseURL),
            "url": .string(cfg.normalizedBaseURL),
            "autoPreload": .bool(true)
        ]
        if let u = username?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
            dict["username"] = .string(u)
        }
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return SourceManifest(
            id: SourceID(rawValue: "torrserver.\(slug)"),
            name: cleanName.isEmpty ? "TorrServer (\(URL(string: cfg.normalizedBaseURL)?.host ?? "LAN"))" : cleanName,
            version: "1.0",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: "TORRSERVER MATRIX",
                tagline: cfg.normalizedBaseURL,
                iconSymbol: "externaldrive.connected.to.line.below",
                accentHex: "#EA580C",
                fontStyle: "modernSans",
                cardStyle: "glass",
                defaultLayout: "auto"
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "torrserver-\(slug)",
                    kind: .torrServer,
                    config: .object(dict),
                    name: cleanName.isEmpty ? "TorrServer" : cleanName,
                    category: "TorrServer P2P",
                    isNSFW: false,
                    enabled: true
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    private static func formatSize(_ bytes: Int64) -> String? {
        guard bytes > 0 else { return nil }
        let gb = Double(bytes) / (1024 * 1024 * 1024)
        if gb >= 1.0 {
            return String(format: "%.2f GB", gb)
        }
        let mb = Double(bytes) / (1024 * 1024)
        return String(format: "%.0f MB", max(1, mb))
    }
}
