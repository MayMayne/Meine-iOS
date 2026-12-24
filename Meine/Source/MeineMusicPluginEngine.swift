import Foundation
import JavaScriptCore
import CryptoKit
import CommonCrypto
import Compression
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Meine Music & Lyrics Plugin Models (v5.27)

enum MeineMusicEngineKind: String, Codable, Hashable, Sendable, CaseIterable {
    case native
    case musicfree
    case lx
}

enum MeineMusicRole: String, Codable, Hashable, Sendable, CaseIterable {
    case audio
    case hybrid
    case resolver
    case lyrics

    var displayLabel: String {
        switch self {
        case .audio: return "Nhạc"
        case .hybrid: return "Nhạc + Lời"
        case .resolver: return "Giải mã LX"
        case .lyrics: return "Lời bài hát"
        }
    }

    var canBrowseOrSearchAudio: Bool {
        self == .audio || self == .hybrid
    }
}

enum MeineMusicTab: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case recommended
    case international
    case lossless
    case radio
    case lyrics

    var id: String { rawValue }

    static func fromRaw(_ raw: String?) -> MeineMusicTab {
        switch (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
        case "recommended", "featured", "hot": return .recommended
        case "international", "global": return .international
        case "lossless", "cn", "hifi": return .lossless
        case "radio", "radio_dj", "radio-dj", "dj", "podcast", "fm": return .radio
        case "lyrics", "lyric", "lrc": return .lyrics
        default: return .international
        }
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? "international"
        self = Self.fromRaw(raw)
    }

    var title: String {
        switch self {
        case .recommended: return "Đề xuất"
        case .international: return "Quốc tế"
        case .lossless: return "Lossless · CN"
        case .radio: return "Radio · DJ"
        case .lyrics: return "Lời bài hát"
        }
    }

    var symbol: String {
        switch self {
        case .recommended: return "sparkles"
        case .international: return "globe"
        case .lossless: return "waveform.circle.fill"
        case .radio: return "radio.fill"
        case .lyrics: return "quote.bubble.fill"
        }
    }
}

enum MeineMusicQuality: String, Codable, Hashable, Sendable, CaseIterable, Identifiable {
    case standard128 = "standard"
    case high320 = "high"
    case losslessFLAC = "super"
    case hiRes = "hires"

    var id: String { rawValue }

    var badge: String {
        switch self {
        case .standard128: return "128k"
        case .high320: return "320k"
        case .losslessFLAC: return "FLAC"
        case .hiRes: return "Hi-Res"
        }
    }

    var title: String {
        switch self {
        case .standard128: return "Tiêu chuẩn (128k)"
        case .high320: return "Chất lượng cao (320k)"
        case .losslessFLAC: return "Lossless (FLAC)"
        case .hiRes: return "Hi-Res (24-bit)"
        }
    }

    /// MusicFree `getMediaSource(musicItem, quality)` fallback order.
    var musicFreeFallbackChain: [String] {
        switch self {
        case .hiRes: return ["super", "high", "standard", "low"]
        case .losslessFLAC: return ["super", "high", "standard", "low"]
        case .high320: return ["high", "standard", "super", "low"]
        case .standard128: return ["standard", "low", "high"]
        }
    }

    /// LX Music `musicUrl` quality fallback order.
    var lxFallbackChain: [String] {
        switch self {
        case .hiRes: return ["flac24bit", "flac", "320k", "128k"]
        case .losslessFLAC: return ["flac", "320k", "128k"]
        case .high320: return ["320k", "128k", "flac"]
        case .standard128: return ["128k", "320k"]
        }
    }

    static func fromBadgeOrLX(_ raw: String?) -> MeineMusicQuality {
        let low = (raw ?? "").lowercased()
        if low.contains("24bit") || low.contains("hires") || low.contains("hi-res") { return .hiRes }
        if low.contains("flac") || low.contains("super") || low.contains("lossless") || low.contains("sq") { return .losslessFLAC }
        if low.contains("320") || low.contains("high") || low.contains("hq") { return .high320 }
        return .standard128
    }
}

struct MeineMusicPluginEntry: Identifiable, Hashable, Sendable {
    var id: String { "\(engine.rawValue).\(key)" }
    var key: String
    var name: String
    var engine: MeineMusicEngineKind
    var role: MeineMusicRole
    var tab: MeineMusicTab
    var recommended: Bool
    var origin: String
    var version: String
    var file: String?
    var directScriptURL: String?
    var platforms: [String]
    var badges: [String]
    var description: String
    var homepage: String? = nil

    func resolvedScriptURL(repoRawBase: String) -> String? {
        if let direct = directScriptURL, !direct.isEmpty { return direct }
        guard let file, !file.isEmpty else { return nil }
        if file.hasPrefix("http://") || file.hasPrefix("https://") { return file }
        let base = repoRawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !base.isEmpty else { return nil }
        return "\(base)/\(file)"
    }

    func makeUpstream(repoRawBase: String) -> UpstreamDescriptor {
        var cfg: [String: JSONValue] = [
            "key": .string(key),
            "name": .string(name),
            "engine": .string(engine.rawValue),
            "role": .string(role.rawValue),
            "tab": .string(tab.rawValue),
            "origin": .string(origin),
            "version": .string(version),
            "defaultKind": .string(MediaKind.music.rawValue),
            "repoRawBase": .string(repoRawBase)
        ]
        if let file, !file.isEmpty {
            cfg["file"] = .string(file)
        }
        if let sURL = resolvedScriptURL(repoRawBase: repoRawBase) {
            cfg["scriptURL"] = .string(sURL)
        }
        if let homepage, !homepage.isEmpty {
            cfg["homepage"] = .string(homepage)
        }
        if !platforms.isEmpty {
            cfg["platforms"] = .array(platforms.map { .string($0) })
        }
        if !badges.isEmpty {
            cfg["badges"] = .array(badges.map { .string($0) })
        }
        if !description.isEmpty {
            cfg["description"] = .string(description)
        }
        return UpstreamDescriptor(
            id: "meine.music.\(key)",
            kind: .meineMusic,
            config: .object(cfg),
            name: name,
            category: role.displayLabel,
            isNSFW: false,
            enabled: true
        )
    }
}

struct MeineMusicRepoIndex: Identifiable, Hashable, Sendable {
    var id: String { repoURL }
    var schema: String
    var name: String
    var description: String
    var repoURL: String
    var rawBaseURL: String
    var plugins: [MeineMusicPluginEntry]

    static let defaultRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music.json"
    static let defaultRawBaseURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/music"

    var recommendedPlugins: [MeineMusicPluginEntry] {
        plugins.filter(\.recommended)
    }

    func plugins(for tab: MeineMusicTab) -> [MeineMusicPluginEntry] {
        switch tab {
        case .recommended:
            return recommendedPlugins
        default:
            return plugins.filter { $0.tab == tab }
        }
    }
}

struct MeineResolvedAudioStream: Sendable {
    var streamURL: String
    var headers: [String: String]
    var actualQuality: MeineMusicQuality
    var mimeHint: String?
    var lyrics: String?
    var isPreview: Bool = false
    var providerName: String? = nil
}

struct MeineResolvedLyricCandidate: Identifiable, Hashable, Sendable {
    var id: String
    var provider: String
    var label: String
    var formatRaw: String
    var text: String
    var isWordSynced: Bool
    var hasTranslation: Bool
    var priority: Int
    var matchScore: Double = 95.0
    var durationDiff: Double? = nil
}

// MARK: - Meine Music Repo Parser (Meine Repo, MusicFree plugins.json, NuclearPlayer, Raw .js)

enum MeineMusicRepoParser {
    static let defaultRepoURL = MeineMusicRepoIndex.defaultRepoURL

    static func isMusicRepoURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.contains("/sources/catalog/") || lower.contains("keiyoushi-meine.json") {
            return false
        }
        if lower.hasPrefix("meine-music://") || lower == "meine://music" || lower.hasPrefix("meine://music/") {
            return true
        }
        if lower.contains("/sources/meine/music.json")
            || lower.hasSuffix("/music.json")
            || lower.contains("/sources/meine/lyrics.json")
            || lower.hasSuffix("/lyrics.json") {
            return true
        }
        if lower.contains("musicfree") || lower.contains("lx-music") || lower.contains("nuclearplayer")
            || lower.contains("hebijunge") || lower.contains("zongzimusic") || lower.contains("musicfreepluginshub") {
            return true
        }
        if lower.hasSuffix(".js") && (lower.contains("music") || lower.contains("lyric") || lower.contains("lrc") || lower.contains("lx")) {
            return true
        }
        return false
    }

    static func normalizedIndexURL(from raw: String) -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if lower.hasPrefix("meine-music://") || lower == "meine://music" || lower.hasPrefix("meine://music/") {
            return defaultRepoURL
        }
        // Rewrite GitHub blob URLs to raw.githubusercontent.com
        if trimmed.contains("github.com/") && trimmed.contains("/blob/") {
            trimmed = trimmed
                .replacingOccurrences(of: "https://github.com/", with: "https://raw.githubusercontent.com/")
                .replacingOccurrences(of: "http://github.com/", with: "https://raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/")
        }
        if trimmed.contains("gitee.com/") && trimmed.contains("/blob/") {
            trimmed = trimmed.replacingOccurrences(of: "/blob/", with: "/raw/")
        }
        return trimmed
    }

    static func parseRepoIndex(data: Data, repoURL: String) -> MeineMusicRepoIndex? {
        let textTrimmed = (String(data: data, encoding: .utf8) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !textTrimmed.isEmpty else { return nil }

        // Format D: Direct raw `.js` file (MusicFree or LX Music source)
        if !textTrimmed.hasPrefix("{") && !textTrimmed.hasPrefix("[") {
            return parseRawJSPlugin(script: textTrimmed, scriptURL: repoURL)
        }

        guard let root = JSONValue.decodeFast(from: data), let obj = root.object else { return nil }
        let schema = (obj["schema"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerSchema = schema.lowercased()

        // Format A: Native Meine Music / Lyrics Repo (`meine.music.repo.v1` / `meine.lyrics.repo.v1`)
        if (lowerSchema.hasPrefix("meine.music") || lowerSchema.hasPrefix("meine.lyrics")),
           let pluginsArr = obj["plugins"]?.array {
            let defaultRoleRaw = lowerSchema.hasPrefix("meine.lyrics") ? "lyrics" : "audio"
            let rawBase = (obj["rawBaseURL"]?.string ?? MeineMusicRepoIndex.defaultRawBaseURL)
                .trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
            var entries: [MeineMusicPluginEntry] = []
            entries.reserveCapacity(pluginsArr.count)
            for row in pluginsArr {
                guard let key = row["key"]?.string, !key.isEmpty,
                      let name = row["name"]?.string, !name.isEmpty else { continue }
                let engine = MeineMusicEngineKind(rawValue: (row["engine"]?.string ?? "musicfree").lowercased()) ?? .musicfree
                let role = MeineMusicRole(rawValue: (row["role"]?.string ?? defaultRoleRaw).lowercased()) ?? (lowerSchema.hasPrefix("meine.lyrics") ? .lyrics : .audio)
                let tab = MeineMusicTab.fromRaw(row["tab"]?.string)
                let platforms = row["platforms"]?.array?.compactMap(\.string) ?? []
                let badges = row["badges"]?.array?.compactMap(\.string) ?? []
                entries.append(MeineMusicPluginEntry(
                    key: key,
                    name: name,
                    engine: engine,
                    role: role,
                    tab: tab,
                    recommended: row["recommended"]?.bool ?? false,
                    origin: row["origin"]?.string ?? "Meine Nhạc",
                    version: row["version"]?.string ?? "1.0",
                    file: row["file"]?.string,
                    directScriptURL: row["url"]?.string ?? row["scriptURL"]?.string,
                    platforms: platforms,
                    badges: badges,
                    description: row["description"]?.string ?? "",
                    homepage: row["homepage"]?.string
                ))
            }
            guard !entries.isEmpty else { return nil }
            return MeineMusicRepoIndex(
                schema: schema,
                name: obj["name"]?.string ?? "Meine Nhạc",
                description: obj["description"]?.string ?? "Kho nguồn Nhạc & Lời bài hát tổng hợp",
                repoURL: repoURL,
                rawBaseURL: rawBase,
                plugins: entries
            )
        }

        // Format B / C: Third-party MusicFree `plugins.json` or NuclearPlayer `plugins.json`
        if let pluginsArr = obj["plugins"]?.array, !pluginsArr.isEmpty {
            let isNuclear = repoURL.lowercased().contains("nuclearplayer")
                || pluginsArr.contains(where: { $0["downloadUrl"]?.string != nil && $0["type"]?.string != nil })
            if isNuclear {
                return buildNuclearNativeIndex(repoURL: repoURL)
            }
            var entries: [MeineMusicPluginEntry] = []
            var seenURLs: Set<String> = []
            for row in pluginsArr {
                guard let rawPluginURL = row["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawPluginURL.isEmpty,
                      seenURLs.insert(rawPluginURL).inserted else { continue }
                let name = (row["name"]?.string ?? URL(string: rawPluginURL)?.deletingPathExtension().lastPathComponent ?? "MusicFree Plugin")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                let key = sanitizeKey(name) + "_" + String(StableHash.sha256Hex(of: rawPluginURL).prefix(6))
                let lowName = name.lowercased()
                let isLyricsOnly = lowName.contains("lyric") || lowName.contains("lrc") || lowName.contains("歌词")
                    || lowName.contains("词") || lowName.contains("lrclib")
                let isRadio = lowName.contains("radio") || lowName.contains("dj") || lowName.contains("podcast")
                    || lowName.contains("fm") || lowName.contains("电台") || lowName.contains("播客") || lowName.contains("猫耳")
                let role: MeineMusicRole = isLyricsOnly ? .lyrics : .audio
                let tab: MeineMusicTab = isLyricsOnly ? .lyrics : (isRadio ? .radio : .lossless)
                entries.append(MeineMusicPluginEntry(
                    key: key,
                    name: name,
                    engine: .musicfree,
                    role: role,
                    tab: tab,
                    recommended: false,
                    origin: URL(string: repoURL)?.host ?? "MusicFree",
                    version: row["version"]?.string ?? "1.0",
                    file: nil,
                    directScriptURL: normalizedIndexURL(from: rawPluginURL),
                    platforms: [],
                    badges: isLyricsOnly ? ["Lời bài hát", "MusicFree"] : ["MusicFree"],
                    description: row["desc"]?.string ?? row["description"]?.string ?? "Plugin MusicFree nhập trực tiếp",
                    homepage: row["homepage"]?.string
                ))
            }
            guard !entries.isEmpty else { return nil }
            return MeineMusicRepoIndex(
                schema: "musicfree.plugins.v1",
                name: obj["name"]?.string ?? "MusicFree Plugins",
                description: obj["desc"]?.string ?? "Danh sách plugin MusicFree bên thứ ba",
                repoURL: repoURL,
                rawBaseURL: "",
                plugins: entries
            )
        }

        return nil
    }

    private static func parseRawJSPlugin(script: String, scriptURL: String) -> MeineMusicRepoIndex? {
        let lower = script.lowercased()
        let isLX = script.contains("globalThis.lx") || (script.contains("@name") && script.contains("EVENT_NAMES"))
        let isMusicFree = script.contains("module.exports") && (script.contains("getMediaSource") || script.contains("getLyric") || script.contains("search"))
        guard isLX || isMusicFree else { return nil }

        let filename = URL(string: scriptURL)?.deletingPathExtension().lastPathComponent ?? "custom_music"
        var pluginName = filename
        if let nameMatch = firstCapture(in: script, regex: Self.pluginNameCommentRegex)
            ?? firstCapture(in: script, regex: Self.pluginPlatformFieldRegex) {
            pluginName = nameMatch.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let version = firstCapture(in: script, regex: Self.pluginVersionCommentRegex)
            ?? firstCapture(in: script, regex: Self.pluginVersionFieldRegex)
            ?? "1.0"
        let desc = firstCapture(in: script, regex: Self.pluginDescriptionCommentRegex)
            ?? (isLX ? "Nguồn giải mã âm thanh LX Music" : "Plugin nguồn nhạc MusicFree")

        let key = sanitizeKey(pluginName) + "_" + String(StableHash.sha256Hex(of: scriptURL).prefix(6))
        let role: MeineMusicRole
        let tab: MeineMusicTab
        if isLX {
            role = .resolver
            tab = .lossless
        } else {
            let hasAudio = script.contains("getMediaSource")
            let hasLyric = script.contains("getLyric") || lower.contains("lyric")
            if hasAudio && hasLyric {
                role = .hybrid
                tab = .lossless
            } else if hasLyric && !hasAudio {
                role = .lyrics
                tab = .lyrics
            } else {
                role = .audio
                tab = .lossless
            }
        }
        let entry = MeineMusicPluginEntry(
            key: key,
            name: pluginName,
            engine: isLX ? .lx : .musicfree,
            role: role,
            tab: tab,
            recommended: true,
            origin: URL(string: scriptURL)?.host ?? (isLX ? "LX Music" : "MusicFree"),
            version: version,
            file: nil,
            directScriptURL: scriptURL,
            platforms: isLX ? ["wy", "tx", "kw", "mg"] : [],
            badges: [isLX ? "LX Resolver" : "MusicFree", role.displayLabel],
            description: desc
        )
        return MeineMusicRepoIndex(
            schema: isLX ? "lx.plugin.v1" : "musicfree.single.v1",
            name: pluginName,
            description: desc,
            repoURL: scriptURL,
            rawBaseURL: "",
            plugins: [entry]
        )
    }

    private static func buildNuclearNativeIndex(repoURL: String) -> MeineMusicRepoIndex {
        let plugins: [MeineMusicPluginEntry] = [
            MeineMusicPluginEntry(key: "soundcloud", name: "SoundCloud", engine: .native, role: .audio, tab: .international, recommended: true, origin: "NuclearPlayer", version: "1.0", file: nil, directScriptURL: nil, platforms: [], badges: ["HLS", "Quốc tế"], description: "Tìm kiếm & phát nhạc SoundCloud"),
            MeineMusicPluginEntry(key: "deezer", name: "Deezer Charts", engine: .native, role: .audio, tab: .international, recommended: true, origin: "NuclearPlayer", version: "1.0", file: nil, directScriptURL: nil, platforms: [], badges: ["Charts", "Cross-Match"], description: "Bảng xếp hạng Deezer toàn cầu + phát full track"),
            MeineMusicPluginEntry(key: "netease-native", name: "NetEase Cloud Music (Nhạc + YRC)", engine: .native, role: .hybrid, tab: .lossless, recommended: true, origin: "NuclearPlayer", version: "1.0", file: nil, directScriptURL: nil, platforms: ["wy"], badges: ["320k", "YRC"], description: "Nhạc NetEase + lời bài hát YRC song ngữ")
        ]
        return MeineMusicRepoIndex(
            schema: "meine.music.nuclear.v1",
            name: "NuclearPlayer Plugins",
            description: "Các nguồn nhạc NuclearPlayer (lời bài hát tự động đồng bộ qua API)",
            repoURL: repoURL,
            rawBaseURL: MeineMusicRepoIndex.defaultRawBaseURL,
            plugins: plugins
        )
    }

    static func fetchRepoIndex(from rawURL: String) async throws -> MeineMusicRepoIndex {
        let resolved = normalizedIndexURL(from: rawURL)
        let candidates = MeineFastCDN.edgeAcceleratedURLs(for: resolved, preferOrigin: false)
        guard !candidates.isEmpty else { throw URLError(.badURL) }
        var lastError: Error = URLError(.cannotParseResponse)
        for cand in candidates {
            guard let url = URL(string: cand) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 14
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json, text/javascript, text/plain, */*", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if (200..<300).contains(code),
                   let parsed = parseRepoIndex(data: data, repoURL: resolved) {
                    return parsed
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private static let underscoreCollapseRegex: NSRegularExpression? = try? NSRegularExpression(pattern: "_+", options: [])
    private static let pluginNameCommentRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"@name\s+([^\r\n]+)"#, options: [])
    private static let pluginPlatformFieldRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"platform\s*:\s*['"]([^'"]+)['"]"#, options: [])
    private static let pluginVersionCommentRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"@version\s+([^\r\n]+)"#, options: [])
    private static let pluginVersionFieldRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"version\s*:\s*['"]([^'"]+)['"]"#, options: [])
    private static let pluginDescriptionCommentRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"@description\s+([^\r\n]+)"#, options: [])

    static func sanitizeKey(_ raw: String) -> String {
        let lowered = raw.lowercased()
        let mapped = String(lowered.unicodeScalars.map { CharacterSet.alphanumerics.contains($0) ? Character($0) : "_" })
        let collapsed: String
        if let rx = underscoreCollapseRegex {
            collapsed = rx.stringByReplacingMatches(in: mapped, range: NSRange(location: 0, length: (mapped as NSString).length), withTemplate: "_")
                .trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        } else {
            collapsed = mapped.trimmingCharacters(in: CharacterSet(charactersIn: "_"))
        }
        return collapsed.isEmpty ? "plugin" : String(collapsed.prefix(36))
    }

    private static func firstCapture(in text: String, regex: NSRegularExpression?) -> String? {
        guard let rx = regex else { return nil }
        let ns = text as NSString
        guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 4096))),
              m.numberOfRanges >= 2, m.range(at: 1).location != NSNotFound else { return nil }
        return ns.substring(with: m.range(at: 1))
    }
}

// MARK: - Ephemeral Redirect-Blocking & Cookie-Isolated HTTP Bridge

private final class MusicNoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
    static let shared = MusicNoRedirectDelegate()

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        completionHandler(nil)
    }
}

private final class MusicHTTPResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _data: Data?
    private var _response: HTTPURLResponse?
    private var _error: String?
    private var _completed = false

    func finish(data: Data?, response: HTTPURLResponse?, error: String?) {
        lock.lock()
        _data = data
        _response = response
        _error = error
        _completed = true
        lock.unlock()
    }

    func snapshot() -> (data: Data?, response: HTTPURLResponse?, error: String?, completed: Bool) {
        lock.lock()
        defer { lock.unlock() }
        return (_data, _response, _error, _completed)
    }
}

private enum MusicPluginHTTPBridge {
    private static let sessionLock = NSLock()
    private static var _defaultSession: URLSession?
    private static var _noRedirectSession: URLSession?
    private static let routingRegistered: Void = {
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler {
            rebuildSessions()
        }
    }()

    private static func makeSession(delegate: URLSessionDelegate) -> URLSession {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.httpShouldSetCookies = false
        cfg.httpCookieStorage = nil
        cfg.urlCache = nil
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 16
        MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
    }

    static func rebuildSessions() {
        let retired: [URLSession] = sessionLock.withLock {
            let old = [_defaultSession, _noRedirectSession].compactMap { $0 }
            _defaultSession = nil
            _noRedirectSession = nil
            return old
        }
        for s in retired {
            MeineNetwork.retireSessionGracefully(s)
        }
    }

    static var defaultSession: URLSession {
        _ = routingRegistered
        return sessionLock.withLock {
            if let existing = _defaultSession { return existing }
            let created = makeSession(delegate: SafeRedirectDelegate.shared)
            _defaultSession = created
            return created
        }
    }

    static var noRedirectSession: URLSession {
        _ = routingRegistered
        return sessionLock.withLock {
            if let existing = _noRedirectSession { return existing }
            let created = makeSession(delegate: MusicNoRedirectDelegate.shared)
            _noRedirectSession = created
            return created
        }
    }

    /// Synchronous HTTP request executed strictly on background plugin serial queues (NEVER on Swift cooperative pool or MainActor).
    static func performSync(
        urlString: String,
        method: String,
        headers: [String: String],
        bodyData: Data?,
        timeout: TimeInterval,
        followRedirects: Bool,
        asArrayBuffer: Bool
    ) -> [String: Any] {
        guard let url = URL(string: urlString),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return ["status": 0, "error": "Invalid URL", "headers": [:], "text": "", "base64": ""]
        }

        var req = URLRequest(url: url)
        req.httpMethod = method.uppercased()
        req.timeoutInterval = min(max(timeout, 2.0), 14.0)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        var hasUA = false
        for (k, v) in headers {
            if k.lowercased() == "user-agent" { hasUA = true }
            req.setValue(v, forHTTPHeaderField: k)
        }
        if !hasUA {
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1", forHTTPHeaderField: "User-Agent")
        }
        if let bodyData, !bodyData.isEmpty, req.httpMethod != "GET", req.httpMethod != "HEAD" {
            req.httpBody = bodyData
        }
        MeineFastCDN.applyFastTransport(to: &req)

        let session = followRedirects ? defaultSession : noRedirectSession
        let box = MusicHTTPResponseBox()
        let sem = DispatchSemaphore(value: 0)
        let task = session.dataTask(with: req) { data, resp, err in
            box.finish(data: data, response: resp as? HTTPURLResponse, error: err?.localizedDescription)
            sem.signal()
        }
        task.resume()
        let waitResult = sem.wait(timeout: .now() + req.timeoutInterval + 0.6)
        if waitResult == .timedOut {
            task.cancel()
            return ["status": 0, "error": "Request timed out", "headers": [:], "text": "", "base64": ""]
        }

        let snap = box.snapshot()
        let status = snap.response?.statusCode ?? 0
        var respHeaders: [String: Any] = [:]
        if let httpResp = snap.response {
            var strFields: [String: String] = [:]
            for (k, v) in httpResp.allHeaderFields {
                let keyStr = String(describing: k)
                let keyLower = keyStr.lowercased()
                let valStr = String(describing: v)
                strFields[keyStr] = valStr
                if keyLower != "set-cookie" {
                    respHeaders[keyLower] = valStr
                }
            }
            let parsedCookies = HTTPCookie.cookies(withResponseHeaderFields: strFields, for: httpResp.url ?? url)
            if !parsedCookies.isEmpty {
                respHeaders["set-cookie"] = parsedCookies.map { "\($0.name)=\($0.value)" }
            } else if let rawSC = strFields.first(where: { $0.key.lowercased() == "set-cookie" })?.value {
                respHeaders["set-cookie"] = [rawSC]
            }
        }
        let data = snap.data ?? Data()
        let finalURL = snap.response?.url?.absoluteString ?? urlString
        if asArrayBuffer {
            return [
                "status": status,
                "url": finalURL,
                "headers": respHeaders,
                "text": "",
                "base64": data.base64EncodedString(),
                "error": snap.error ?? ""
            ]
        }
        let decodedText = TextEncodingDecoder.decode(data)
            ?? String(data: data, encoding: .utf8)
            ?? String(data: data, encoding: .isoLatin1)
            ?? ""
        return [
            "status": status,
            "url": finalURL,
            "headers": respHeaders,
            "text": decodedText,
            "base64": "",
            "error": snap.error ?? ""
        ]
    }
}

// MARK: - Native Crypto Helpers for MusicFree (`crypto-js`) & LX (`lx.utils.crypto`)

enum MusicCryptoBridge {
    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha1Hex(_ data: Data) -> String {
        Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha512Hex(_ data: Data) -> String {
        SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA1Hex(key: Data, data: Data) -> String {
        let mac = HMAC<Insecure.SHA1>.authenticationCode(for: data, using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA256Hex(key: Data, data: Data) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: data, using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    static func hmacSHA512Hex(key: Data, data: Data) -> String {
        let mac = HMAC<SHA512>.authenticationCode(for: data, using: SymmetricKey(data: key))
        return mac.map { String(format: "%02x", $0) }.joined()
    }

    static func aesCrypt(
        encrypt: Bool,
        input: Data,
        key: Data,
        iv: Data?,
        mode: String,
        padding: String
    ) -> Data? {
        var keyBytes = [UInt8](key)
        // Pad/normalize AES key length to 16/24/32 bytes
        if keyBytes.count < 16 {
            keyBytes.append(contentsOf: repeatElement(0, count: 16 - keyBytes.count))
        } else if keyBytes.count > 16 && keyBytes.count < 24 {
            keyBytes.append(contentsOf: repeatElement(0, count: 24 - keyBytes.count))
        } else if keyBytes.count > 24 && keyBytes.count < 32 {
            keyBytes.append(contentsOf: repeatElement(0, count: 32 - keyBytes.count))
        } else if keyBytes.count > 32 {
            keyBytes = Array(keyBytes.prefix(32))
        }

        let isECB = mode.lowercased() == "ecb"
        let padLow = padding.lowercased()
        let isNoPad = padLow == "nopadding" || padLow == "none"
        let isZeroPad = padLow == "zeropadding" || padLow == "zero"

        var processedInput = input
        if encrypt && isZeroPad {
            let rem = processedInput.count % kCCBlockSizeAES128
            if rem != 0 {
                processedInput.append(Data(repeating: 0, count: kCCBlockSizeAES128 - rem))
            }
        }

        var options: CCOptions = 0
        if isECB { options |= CCOptions(kCCOptionECBMode) }
        if !isNoPad && !isZeroPad { options |= CCOptions(kCCOptionPKCS7Padding) }

        var ivBytes: [UInt8] = [UInt8](repeating: 0, count: kCCBlockSizeAES128)
        if let iv, !iv.isEmpty {
            for i in 0..<min(iv.count, kCCBlockSizeAES128) { ivBytes[i] = iv[i] }
        }

        let outCapacity = processedInput.count + kCCBlockSizeAES128 * 2
        var outBuf = [UInt8](repeating: 0, count: outCapacity)
        var outLen: size_t = 0

        let status: CCCryptorStatus = processedInput.withUnsafeBytes { inPtr in
            keyBytes.withUnsafeBytes { keyPtr in
                ivBytes.withUnsafeBytes { ivPtr in
                    CCCrypt(
                        encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        options,
                        keyPtr.baseAddress,
                        keyBytes.count,
                        isECB ? nil : ivPtr.baseAddress,
                        inPtr.baseAddress,
                        processedInput.count,
                        &outBuf,
                        outCapacity,
                        &outLen
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var result = Data(bytes: outBuf, count: outLen)
        if !encrypt && isZeroPad {
            while result.last == 0 { result.removeLast() }
        }
        return result
    }

    static func desCrypt(
        encrypt: Bool,
        input: Data,
        key: Data,
        iv: Data?,
        mode: String,
        padding: String
    ) -> Data? {
        var keyBytes = [UInt8](repeating: 0, count: kCCKeySizeDES)
        for i in 0..<min(key.count, kCCKeySizeDES) {
            keyBytes[i] = key[key.index(key.startIndex, offsetBy: i)]
        }

        let isECB = mode.lowercased() == "ecb"
        let padLow = padding.lowercased()
        let isNoPad = padLow == "nopadding" || padLow == "none"
        let isZeroPad = padLow == "zeropadding" || padLow == "zero"

        var processedInput = input
        if encrypt && isZeroPad {
            let rem = processedInput.count % kCCBlockSizeDES
            if rem != 0 {
                processedInput.append(Data(repeating: 0, count: kCCBlockSizeDES - rem))
            }
        }

        var options: CCOptions = 0
        if isECB { options |= CCOptions(kCCOptionECBMode) }
        if !isNoPad && !isZeroPad { options |= CCOptions(kCCOptionPKCS7Padding) }

        var ivBytes = [UInt8](repeating: 0, count: kCCBlockSizeDES)
        if let iv, !iv.isEmpty {
            for i in 0..<min(iv.count, kCCBlockSizeDES) {
                ivBytes[i] = iv[iv.index(iv.startIndex, offsetBy: i)]
            }
        }

        let outCapacity = processedInput.count + kCCBlockSizeDES * 2
        var outBuf = [UInt8](repeating: 0, count: outCapacity)
        var outLen: size_t = 0

        let status: CCCryptorStatus = processedInput.withUnsafeBytes { inPtr in
            keyBytes.withUnsafeBytes { keyPtr in
                ivBytes.withUnsafeBytes { ivPtr in
                    CCCrypt(
                        encrypt ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmDES),
                        options,
                        keyPtr.baseAddress,
                        kCCKeySizeDES,
                        isECB ? nil : ivPtr.baseAddress,
                        inPtr.baseAddress,
                        processedInput.count,
                        &outBuf,
                        outCapacity,
                        &outLen
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        var result = Data(bytes: outBuf, count: outLen)
        if !encrypt && isZeroPad {
            while result.last == 0 { result.removeLast() }
        }
        return result
    }

    static func htmlDecode(_ raw: String) -> String {
        MediaFolderGrouper.decodeHTMLEntities(raw)
    }
}

// MARK: - MusicFree JS Runtime (Memory-Weighted LRU Pool, Bounded Timer Pump, All 7 Required Modules)

final class MusicFreeJSRuntime: @unchecked Sendable {
    static let shared = MusicFreeJSRuntime()

    private final class PooledContext: @unchecked Sendable {
        let key: String
        let scriptHash: String
        let weight: Int
        let queue: DispatchQueue
        var vm: JSVirtualMachine?
        var ctx: JSContext?
        let domStore: CheerioDOMStore
        var lastUsed: Date
        var callCount: Int = 0

        init(key: String, scriptHash: String, weight: Int, queue: DispatchQueue, vm: JSVirtualMachine, ctx: JSContext, domStore: CheerioDOMStore) {
            self.key = key
            self.scriptHash = scriptHash
            self.weight = weight
            self.queue = queue
            self.vm = vm
            self.ctx = ctx
            self.domStore = domStore
            self.lastUsed = Date()
        }

        func teardownOnQueue() {
            queue.async { [self] in
                if let jsRef = self.ctx?.jsGlobalContextRef {
                    JSGarbageCollect(jsRef)
                }
                self.ctx = nil
                self.vm = nil
            }
        }
    }

    private final class CheerioDOMStore: @unchecked Sendable {
        var docs: [Int: HTMLNode] = [:]
        var nodes: [Int: HTMLNode] = [:]
        var nextID: Int = 1

        func resetIfLarge() {
            if nodes.count > 12000 || docs.count > 24 {
                docs.removeAll(keepingCapacity: false)
                nodes.removeAll(keepingCapacity: false)
                nextID = 1
            }
        }

        func registerDoc(_ root: HTMLNode) -> Int {
            resetIfLarge()
            let id = nextID
            nextID += 1
            docs[id] = root
            nodes[id] = root
            return id
        }

        func registerNode(_ node: HTMLNode) -> Int {
            let id = nextID
            nextID += 1
            nodes[id] = node
            return id
        }
    }

    private static let cheerioEqRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #":eq\((\d+)\)\s*$"#)

    private let lock = NSLock()
    private let maxPoolWeight = 28
    private var pool: [String: PooledContext] = [:]
    private var scriptCache: [String: (script: String, sha256Hash: String, fetchedAt: Date)] = [:]
    private let initQueue = DispatchQueue(label: "meine.musicfree.init", qos: .userInitiated)
    private var lifecycleObservers: [NSObjectProtocol] = []

    private init() {
        #if canImport(UIKit)
        let nc = NotificationCenter.default
        let memObs = nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in
            self?.evictAllContexts()
        }
        let bgObs = nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            self?.evictAllContexts()
        }
        lifecycleObservers = [memObs, bgObs]
        #endif
    }

    private func retireContexts(_ entries: [PooledContext]) {
        for entry in entries {
            entry.teardownOnQueue()
        }
    }

    func evictAllContexts() {
        lock.lock()
        let evicted = Array(pool.values)
        pool.removeAll(keepingCapacity: false)
        lock.unlock()
        retireContexts(evicted)
    }

    private static var musicScriptDiskDir: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("Meine/MusicPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func diskPath(for normalizedURL: String) -> URL {
        let hex = StableHash.sha256Hex(of: "v534|\(normalizedURL)").prefix(20)
        return Self.musicScriptDiskDir.appendingPathComponent("\(hex).js")
    }

    func clearScriptCache(for rawURL: String? = nil) {
        lock.lock()
        if let rawURL {
            let normalized = MeineMusicRepoParser.normalizedIndexURL(from: rawURL)
            scriptCache.removeValue(forKey: normalized)
            lock.unlock()
            try? FileManager.default.removeItem(at: diskPath(for: normalized))
            return
        }
        scriptCache.removeAll(keepingCapacity: false)
        let evicted = Array(pool.values)
        pool.removeAll(keepingCapacity: false)
        lock.unlock()
        retireContexts(evicted)
        if let files = try? FileManager.default.contentsOfDirectory(at: Self.musicScriptDiskDir, includingPropertiesForKeys: nil) {
            for f in files where f.pathExtension.lowercased() == "js" {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    private func fetchScriptFromNetwork(normalized: String, preferOrigin: Bool) async -> (script: String, sha256Hash: String)? {
        let candidates = MeineFastCDN.edgeAcceleratedURLs(for: normalized, preferOrigin: preferOrigin)
        for cand in candidates {
            guard let url = URL(string: cand) else { continue }
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 14)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let script = String(data: data, encoding: .utf8),
               !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hash = StableHash.sha256Hex(of: script)
                try? script.write(to: diskPath(for: normalized), atomically: true, encoding: .utf8)
                lock.lock()
                if scriptCache.count > 48 { scriptCache.removeAll(keepingCapacity: true) }
                scriptCache[normalized] = (script, hash, Date())
                lock.unlock()
                return (script, hash)
            }
        }
        return nil
    }

    func loadScriptWithHash(from rawURL: String, forceRefresh: Bool = false) async -> (script: String, sha256Hash: String)? {
        let normalized = MeineMusicRepoParser.normalizedIndexURL(from: rawURL)
        guard !normalized.isEmpty else { return nil }
        let now = Date()
        let freshTTL: TimeInterval = 600
        let staleTTL: TimeInterval = 86_400

        if !forceRefresh {
            lock.lock()
            let memHit = scriptCache[normalized]
            lock.unlock()
            if let memHit {
                let age = now.timeIntervalSince(memHit.fetchedAt)
                if age < freshTTL {
                    return (memHit.script, memHit.sha256Hash)
                }
                if age < staleTTL {
                    Task.detached(priority: .utility) { [weak self] in
                        _ = await self?.fetchScriptFromNetwork(normalized: normalized, preferOrigin: false)
                    }
                    return (memHit.script, memHit.sha256Hash)
                }
            }

            let localFile = diskPath(for: normalized)
            if FileManager.default.fileExists(atPath: localFile.path),
               let attrs = try? FileManager.default.attributesOfItem(atPath: localFile.path),
               let mdate = attrs[.modificationDate] as? Date,
               let cachedStr = try? String(contentsOf: localFile, encoding: .utf8),
               !cachedStr.isEmpty {
                let age = now.timeIntervalSince(mdate)
                let hash = StableHash.sha256Hex(of: cachedStr)
                lock.lock()
                if scriptCache.count > 48 { scriptCache.removeAll(keepingCapacity: true) }
                scriptCache[normalized] = (cachedStr, hash, mdate)
                lock.unlock()
                if age < freshTTL {
                    return (cachedStr, hash)
                }
                if age < staleTTL {
                    Task.detached(priority: .utility) { [weak self] in
                        _ = await self?.fetchScriptFromNetwork(normalized: normalized, preferOrigin: false)
                    }
                    return (cachedStr, hash)
                }
            }
        }

        if let fresh = await fetchScriptFromNetwork(normalized: normalized, preferOrigin: forceRefresh) {
            return fresh
        }
        if let stale = try? String(contentsOf: diskPath(for: normalized), encoding: .utf8), !stale.isEmpty {
            let hash = StableHash.sha256Hex(of: stale)
            lock.lock()
            if scriptCache.count > 48 { scriptCache.removeAll(keepingCapacity: true) }
            scriptCache[normalized] = (stale, hash, Date.distantPast)
            lock.unlock()
            return (stale, hash)
        }
        return nil
    }

    func loadScript(from rawURL: String, forceRefresh: Bool = false) async -> String? {
        await loadScriptWithHash(from: rawURL, forceRefresh: forceRefresh)?.script
    }

    func invoke(
        pluginKey: String,
        script: String,
        scriptHash: String? = nil,
        method: String,
        args: [JSONValue],
        budgetSeconds: TimeInterval = 9.0
    ) async -> JSONValue? {
        await withCheckedContinuation { continuation in
            initQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                guard let entry = self.acquireContext(pluginKey: pluginKey, script: script, scriptHash: scriptHash) else {
                    continuation.resume(returning: nil)
                    return
                }
                entry.queue.async {
                    let result = self.executeMethodSync(
                        entry: entry,
                        method: method,
                        args: args,
                        budgetSeconds: budgetSeconds
                    )
                    entry.callCount &+= 1
                    if entry.callCount % 16 == 0, let jsRef = entry.ctx?.jsGlobalContextRef {
                        JSGarbageCollect(jsRef)
                    }
                    continuation.resume(returning: result)
                }
            }
        }
    }

    /// Evaluates arbitrary CommonJS bootstrap snippet for unit tests.
    func evaluateForTesting(_ snippet: String) async -> JSONValue? {
        await withCheckedContinuation { continuation in
            initQueue.async { [weak self] in
                guard let self else {
                    continuation.resume(returning: nil)
                    return
                }
                let q = DispatchQueue(label: "meine.musicfree.test", qos: .userInitiated)
                q.async {
                    guard let vm = JSVirtualMachine(),
                          let ctx = JSContext(virtualMachine: vm) else {
                        continuation.resume(returning: nil)
                        return
                    }
                    let dom = CheerioDOMStore()
                    self.installSandbox(into: ctx, domStore: dom)
                    let wrapped = """
                    (function(){
                        try {
                            var __res = (function(){ \(snippet) })();
                            return JSON.stringify({ ok: true, value: __res });
                        } catch (e) {
                            return JSON.stringify({ ok: false, error: String(e && e.message ? e.message : e) });
                        }
                    })();
                    """
                    let raw = ctx.evaluateScript(wrapped)?.toString() ?? ""
                    let parsed = raw.data(using: .utf8).flatMap(JSONValue.decodeFast(from:))
                    continuation.resume(returning: parsed)
                }
            }
        }
    }

    private func cachedHashLocked(forScript script: String) -> String? {
        let byteLen = script.utf8.count
        for entry in scriptCache.values where entry.script.utf8.count == byteLen {
            if entry.script == script {
                return entry.sha256Hash
            }
        }
        return nil
    }

    private func acquireContext(pluginKey: String, script: String, scriptHash: String? = nil) -> PooledContext? {
        let weight = script.utf8.count > 200_000 ? 2 : 1

        lock.lock()
        let resolvedHash = scriptHash ?? cachedHashLocked(forScript: script)
        if let hash = resolvedHash, let existing = pool[pluginKey], existing.scriptHash == hash {
            existing.lastUsed = Date()
            lock.unlock()
            return existing
        }
        lock.unlock()

        let hash = resolvedHash ?? StableHash.sha256Hex(of: script)

        var evicted: [PooledContext] = []
        lock.lock()
        if let existing = pool[pluginKey], existing.scriptHash == hash {
            existing.lastUsed = Date()
            lock.unlock()
            return existing
        }
        // Evict oldest contexts until total weight + weight <= maxPoolWeight
        var totalWeight = pool.values.reduce(0) { $0 + $1.weight }
        while totalWeight + weight > maxPoolWeight,
              let oldest = pool.values.min(by: { $0.lastUsed < $1.lastUsed }) {
            if let removed = pool.removeValue(forKey: oldest.key) {
                evicted.append(removed)
            }
            totalWeight -= oldest.weight
        }
        lock.unlock()
        retireContexts(evicted)

        guard let vm = JSVirtualMachine(), let ctx = JSContext(virtualMachine: vm) else { return nil }
        let dom = CheerioDOMStore()
        installSandbox(into: ctx, domStore: dom)

        // Load CommonJS module
        let moduleWrapper = """
        (function(){
            var module = { exports: {} };
            var exports = module.exports;
            try {
                (function(exports, require, module, __filename, __dirname) {
                    \(script)
                })(exports, globalThis.require, module, "plugin.js", "/");
                globalThis.__MF_PLUGIN = module.exports && module.exports.default ? module.exports.default : module.exports;
                return "ok";
            } catch (e) {
                globalThis.__MF_LOAD_ERR = String(e && e.stack ? e.stack : e);
                return "err";
            }
        })();
        """
        let status = ctx.evaluateScript(moduleWrapper)?.toString() ?? "err"
        guard status == "ok" else { return nil }

        let q = DispatchQueue(label: "meine.musicfree.ctx.\(pluginKey)", qos: .userInitiated)
        let entry = PooledContext(key: pluginKey, scriptHash: hash, weight: weight, queue: q, vm: vm, ctx: ctx, domStore: dom)
        lock.lock()
        let replaced = pool.updateValue(entry, forKey: pluginKey)
        lock.unlock()
        if let replaced {
            replaced.teardownOnQueue()
        }
        return entry
    }

    private func executeMethodSync(
        entry: PooledContext,
        method: String,
        args: [JSONValue],
        budgetSeconds: TimeInterval
    ) -> JSONValue? {
        guard let ctx = entry.ctx else { return nil }
        let deadline = Date().addingTimeInterval(budgetSeconds)
        let foundationArgs: [Any] = args.map { $0.toSwiftFoundationObject() ?? NSNull() }
        ctx.setObject(foundationArgs, forKeyedSubscript: "__mf_call_args" as NSString)
        ctx.setObject(method, forKeyedSubscript: "__mf_call_method" as NSString)

        let kickScript = """
        (function(){
            globalThis.__mf_done = false;
            globalThis.__mf_result_json = "";
            globalThis.__mf_error = "";
            try {
                var p = globalThis.__MF_PLUGIN;
                if (!p || typeof p[__mf_call_method] !== 'function') {
                    globalThis.__mf_done = true;
                    return;
                }
                var out = p[__mf_call_method].apply(p, __mf_call_args || []);
                if (out && typeof out.then === 'function') {
                    out.then(function(val){
                        try { globalThis.__mf_result_json = JSON.stringify(val === undefined ? null : val); } catch(e) { globalThis.__mf_result_json = "null"; }
                        globalThis.__mf_done = true;
                    }, function(err){
                        globalThis.__mf_error = String(err && err.message ? err.message : err);
                        globalThis.__mf_done = true;
                    });
                } else {
                    try { globalThis.__mf_result_json = JSON.stringify(out === undefined ? null : out); } catch(e) { globalThis.__mf_result_json = "null"; }
                    globalThis.__mf_done = true;
                }
            } catch (e) {
                globalThis.__mf_error = String(e && e.message ? e.message : e);
                globalThis.__mf_done = true;
            }
        })();
        """
        ctx.evaluateScript(kickScript)

        // Bounded macrotask timer pump (max 16 ticks, <= 250ms per tick, hard wall-clock budget)
        var ticks = 0
        while ticks < 16 {
            let done = ctx.objectForKeyedSubscript("__mf_done")?.toBool() ?? true
            if done { break }
            if Date() >= deadline { break }
            let nextDelayMs = ctx.evaluateScript("globalThis.__mf_pumpTimers ? globalThis.__mf_pumpTimers() : -1")?.toInt32() ?? -1
            let doneAfter = ctx.objectForKeyedSubscript("__mf_done")?.toBool() ?? true
            if doneAfter { break }
            if nextDelayMs < 0 { break }
            let sleepMs = min(max(Int(nextDelayMs), 10), 250)
            let remainingMs = Int(deadline.timeIntervalSinceNow * 1000)
            if remainingMs <= 0 { break }
            Thread.sleep(forTimeInterval: Double(min(sleepMs, remainingMs)) / 1000.0)
            ticks += 1
        }

        let jsonStr = ctx.objectForKeyedSubscript("__mf_result_json")?.toString() ?? ""
        // Cleanup transient globals
        ctx.evaluateScript("globalThis.__mf_call_args = null; globalThis.__mf_result_json = '';")
        guard !jsonStr.isEmpty, jsonStr != "null", let data = jsonStr.data(using: .utf8) else { return nil }
        return JSONValue.decodeFast(from: data)
    }

    private func installSandbox(into ctx: JSContext, domStore: CheerioDOMStore) {
        // 1) Native HTTP bridge
        let httpBlock: @convention(block) (String, String, [String: Any]?, String?, Bool, Double, Bool, Bool) -> [String: Any] = { url, method, headersDict, bodyStr, bodyIsBase64, timeout, followRedirects, asArrayBuffer in
            var hdrs: [String: String] = [:]
            if let headersDict {
                for (k, v) in headersDict {
                    let s = String(describing: v)
                    if !s.isEmpty && s != "<null>" && s != "undefined" { hdrs[k] = s }
                }
            }
            let bodyData: Data?
            if let bodyStr, !bodyStr.isEmpty {
                bodyData = bodyIsBase64 ? Data(base64Encoded: bodyStr) : bodyStr.data(using: .utf8)
            } else {
                bodyData = nil
            }
            return MusicPluginHTTPBridge.performSync(
                urlString: url,
                method: method,
                headers: hdrs,
                bodyData: bodyData,
                timeout: timeout,
                followRedirects: followRedirects,
                asArrayBuffer: asArrayBuffer
            )
        }
        ctx.setObject(httpBlock, forKeyedSubscript: "__nativeHTTP" as NSString)

        // 2) Native Crypto bridges
        let hashBlock: @convention(block) (String, String, String?) -> String = { algo, inputB64, keyB64 in
            let data = Data(base64Encoded: inputB64) ?? Data(inputB64.utf8)
            switch algo.lowercased() {
            case "md5": return MusicCryptoBridge.md5Hex(data)
            case "sha1": return MusicCryptoBridge.sha1Hex(data)
            case "sha256": return MusicCryptoBridge.sha256Hex(data)
            case "sha512": return MusicCryptoBridge.sha512Hex(data)
            case "hmacsha1":
                let key = keyB64.flatMap { Data(base64Encoded: $0) } ?? Data()
                return MusicCryptoBridge.hmacSHA1Hex(key: key, data: data)
            case "hmacsha256":
                let key = keyB64.flatMap { Data(base64Encoded: $0) } ?? Data()
                return MusicCryptoBridge.hmacSHA256Hex(key: key, data: data)
            case "hmacsha512":
                let key = keyB64.flatMap { Data(base64Encoded: $0) } ?? Data()
                return MusicCryptoBridge.hmacSHA512Hex(key: key, data: data)
            default:
                return ""
            }
        }
        ctx.setObject(hashBlock, forKeyedSubscript: "__nativeHash" as NSString)

        let aesBlock: @convention(block) (Bool, String, String, String?, String, String) -> String = { encrypt, inputB64, keyB64, ivB64, mode, padding in
            guard let inData = Data(base64Encoded: inputB64),
                  let keyData = Data(base64Encoded: keyB64) else { return "" }
            let ivData = ivB64.flatMap { Data(base64Encoded: $0) }
            guard let out = MusicCryptoBridge.aesCrypt(encrypt: encrypt, input: inData, key: keyData, iv: ivData, mode: mode, padding: padding) else {
                return ""
            }
            return out.base64EncodedString()
        }
        ctx.setObject(aesBlock, forKeyedSubscript: "__nativeAES" as NSString)

        let desBlock: @convention(block) (Bool, String, String, String?, String, String) -> String = { encrypt, inputB64, keyB64, ivB64, mode, padding in
            guard let inData = Data(base64Encoded: inputB64),
                  let keyData = Data(base64Encoded: keyB64) else { return "" }
            let ivData = ivB64.flatMap { Data(base64Encoded: $0) }
            guard let out = MusicCryptoBridge.desCrypt(encrypt: encrypt, input: inData, key: keyData, iv: ivData, mode: mode, padding: padding) else {
                return ""
            }
            return out.base64EncodedString()
        }
        ctx.setObject(desBlock, forKeyedSubscript: "__nativeDES" as NSString)

        let htmlDecodeBlock: @convention(block) (String) -> String = { raw in
            MusicCryptoBridge.htmlDecode(raw)
        }
        ctx.setObject(htmlDecodeBlock, forKeyedSubscript: "__nativeHTMLDecode" as NSString)

        let b64EncodeBlock: @convention(block) (String) -> String = { raw in
            Data(raw.utf8).base64EncodedString()
        }
        ctx.setObject(b64EncodeBlock, forKeyedSubscript: "__nativeUTF8ToB64" as NSString)

        let b64DecodeBlock: @convention(block) (String) -> String = { b64 in
            guard let d = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return "" }
            return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        }
        ctx.setObject(b64DecodeBlock, forKeyedSubscript: "__nativeB64ToUTF8" as NSString)

        // 3) Native Cheerio DOM bridges backed by HTMLParser & CSSSelectorEngine (with rawDataText()!)
        let cheerioLoad: @convention(block) (String) -> Int = { html in
            let doc = HTMLParser.parse(html)
            return domStore.registerDoc(doc)
        }
        ctx.setObject(cheerioLoad, forKeyedSubscript: "__mfCheerioLoad" as NSString)

        let cheerioSelect: @convention(block) (Int, String) -> [Int] = { rootID, selector in
            guard let root = domStore.nodes[rootID] else { return [] }
            // Support `:eq(N)` suffix on selector
            var cleanSel = selector.trimmingCharacters(in: .whitespacesAndNewlines)
            var eqIndex: Int?
            if let rx = Self.cheerioEqRegex,
               let m = rx.firstMatch(in: cleanSel, range: NSRange(cleanSel.startIndex..., in: cleanSel)),
               let fullR = Range(m.range, in: cleanSel),
               let idxR = Range(m.range(at: 1), in: cleanSel) {
                eqIndex = Int(cleanSel[idxR])
                cleanSel.removeSubrange(fullR)
                cleanSel = cleanSel.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            let matched = CSSSelectorEngine.select(cleanSel, in: root)
            if let idx = eqIndex {
                guard matched.indices.contains(idx) else { return [] }
                return [domStore.registerNode(matched[idx])]
            }
            return matched.map { domStore.registerNode($0) }
        }
        ctx.setObject(cheerioSelect, forKeyedSubscript: "__mfCheerioSelect" as NSString)

        let cheerioText: @convention(block) (Int) -> String = { nodeID in
            guard let node = domStore.nodes[nodeID] else { return "" }
            return node.rawDataText()
        }
        ctx.setObject(cheerioText, forKeyedSubscript: "__mfCheerioText" as NSString)

        let cheerioInnerHTML: @convention(block) (Int) -> String = { nodeID in
            guard let node = domStore.nodes[nodeID] else { return "" }
            return node.innerHTML()
        }
        ctx.setObject(cheerioInnerHTML, forKeyedSubscript: "__mfCheerioInnerHTML" as NSString)

        let cheerioAttr: @convention(block) (Int, String) -> String? = { nodeID, name in
            guard let node = domStore.nodes[nodeID] else { return nil }
            let low = name.lowercased()
            if let exact = node.attributes[low] { return exact }
            return node.attributes.first(where: { $0.key.lowercased() == low })?.value
        }
        ctx.setObject(cheerioAttr, forKeyedSubscript: "__mfCheerioAttr" as NSString)

        let cheerioChildren: @convention(block) (Int, String) -> [Int] = { nodeID, selector in
            guard let node = domStore.nodes[nodeID] else { return [] }
            let elems = node.children.filter { !$0.tagName.isEmpty && $0.tagName != "#text" }
            if selector.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return elems.map { domStore.registerNode($0) }
            }
            let matched = CSSSelectorEngine.select(selector, in: node)
            let directIDs = Set(elems.map { ObjectIdentifier($0) })
            return matched.filter { directIDs.contains(ObjectIdentifier($0)) }.map { domStore.registerNode($0) }
        }
        ctx.setObject(cheerioChildren, forKeyedSubscript: "__mfCheerioChildren" as NSString)

        let cheerioParent: @convention(block) (Int) -> Int = { nodeID in
            guard let node = domStore.nodes[nodeID], let p = node.parent else { return 0 }
            return domStore.registerNode(p)
        }
        ctx.setObject(cheerioParent, forKeyedSubscript: "__mfCheerioParent" as NSString)

        let cheerioSibling: @convention(block) (Int, Int) -> Int = { nodeID, delta in
            guard let node = domStore.nodes[nodeID], let p = node.parent else { return 0 }
            let elems = p.children.filter { !$0.tagName.isEmpty && $0.tagName != "#text" }
            guard let idx = elems.firstIndex(where: { $0 === node }) else { return 0 }
            let target = idx + delta
            guard elems.indices.contains(target) else { return 0 }
            return domStore.registerNode(elems[target])
        }
        ctx.setObject(cheerioSibling, forKeyedSubscript: "__mfCheerioSibling" as NSString)

        // 4) Install JS shims for all 7 CommonJS modules + Buffer/URL/Timers/fetch
        ctx.evaluateScript(Self.bootstrapJS)
    }

    private static let bootstrapJS: String = #"""
    (function(){
        var g = typeof globalThis !== 'undefined' ? globalThis : this;
        g.global = g;
        g.window = g;
        g.self = g;
        g.process = g.process || { env: {}, version: 'v18.0.0', versions: { node: '18.0.0' }, nextTick: function(fn){ Promise.resolve().then(fn); } };
        g.console = g.console || { log: function(){}, warn: function(){}, error: function(){}, info: function(){}, debug: function(){} };

        // --- Bounded Macrotask Timers ---
        var __timerSeq = 1;
        var __timers = [];
        g.setTimeout = function(fn, ms) {
            var id = __timerSeq++;
            var args = Array.prototype.slice.call(arguments, 2);
            var delay = Math.max(0, Number(ms) || 0);
            __timers.push({ id: id, fn: fn, args: args, due: Date.now() + delay });
            return id;
        };
        g.clearTimeout = function(id) {
            for (var i = __timers.length - 1; i >= 0; i--) {
                if (__timers[i].id === id) __timers.splice(i, 1);
            }
        };
        g.setInterval = g.setTimeout;
        g.clearInterval = g.clearTimeout;
        g.__mf_pumpTimers = function() {
            if (!__timers.length) return -1;
            __timers.sort(function(a, b){ return a.due - b.due; });
            var now = Date.now();
            var ran = false;
            while (__timers.length && __timers[0].due <= now) {
                var item = __timers.shift();
                ran = true;
                try { if (typeof item.fn === 'function') item.fn.apply(null, item.args); } catch(e) {}
            }
            if (!__timers.length) return ran ? 0 : -1;
            return Math.max(0, __timers[0].due - Date.now());
        };

        // --- Base64 & Byte Helpers ---
        var B64_CHARS = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        var B64_LUT = new Uint8Array(256);
        for (var i = 0; i < B64_CHARS.length; i++) B64_LUT[B64_CHARS.charCodeAt(i)] = i;

        function bytesToB64(bytes) {
            var out = "";
            var len = bytes.length;
            for (var i = 0; i < len; i += 3) {
                var a = bytes[i];
                var b = i + 1 < len ? bytes[i + 1] : 0;
                var c = i + 2 < len ? bytes[i + 2] : 0;
                var t = (a << 16) | (b << 8) | c;
                out += B64_CHARS[(t >> 18) & 63];
                out += B64_CHARS[(t >> 12) & 63];
                out += (i + 1 < len) ? B64_CHARS[(t >> 6) & 63] : "=";
                out += (i + 2 < len) ? B64_CHARS[t & 63] : "=";
            }
            return out;
        }
        function b64ToBytes(b64) {
            var clean = String(b64 || "").replace(/[^A-Za-z0-9+/=]/g, "");
            if (!clean.length) return new Uint8Array(0);
            var pad = clean.endsWith("==") ? 2 : (clean.endsWith("=") ? 1 : 0);
            var outLen = ((clean.length * 3) >> 2) - pad;
            var out = new Uint8Array(Math.max(0, outLen));
            var p = 0;
            for (var i = 0; i < clean.length; i += 4) {
                var n = (B64_LUT[clean.charCodeAt(i)] << 18)
                      | (B64_LUT[clean.charCodeAt(i + 1)] << 12)
                      | (B64_LUT[clean.charCodeAt(i + 2)] << 6)
                      | B64_LUT[clean.charCodeAt(i + 3)];
                if (p < out.length) out[p++] = (n >> 16) & 255;
                if (p < out.length) out[p++] = (n >> 8) & 255;
                if (p < out.length) out[p++] = n & 255;
            }
            return out;
        }
        function utf8ToBytes(str) {
            var s = String(str || "");
            var b64 = __nativeUTF8ToB64(s);
            return b64ToBytes(b64);
        }
        function bytesToUtf8(bytes) {
            return __nativeB64ToUTF8(bytesToB64(bytes));
        }
        function hexToBytes(hex) {
            var clean = String(hex || "").replace(/[^0-9a-fA-F]/g, "");
            var out = new Uint8Array(clean.length >> 1);
            for (var i = 0; i < out.length; i++) out[i] = parseInt(clean.substr(i * 2, 2), 16);
            return out;
        }
        function bytesToHex(bytes) {
            var hex = "";
            for (var i = 0; i < bytes.length; i++) {
                var h = bytes[i].toString(16);
                hex += h.length === 1 ? ("0" + h) : h;
            }
            return hex;
        }
        function latin1ToBytes(str) {
            var s = String(str || "");
            var out = new Uint8Array(s.length);
            for (var i = 0; i < s.length; i++) out[i] = s.charCodeAt(i) & 255;
            return out;
        }
        function bytesToLatin1(bytes) {
            var s = "";
            for (var i = 0; i < bytes.length; i++) s += String.fromCharCode(bytes[i]);
            return s;
        }

        g.btoa = function(s) { return bytesToB64(latin1ToBytes(s)); };
        g.atob = function(s) { return bytesToLatin1(b64ToBytes(s)); };

        // --- Node Buffer polyfill ---
        function BufferPoly(input, encoding) {
            var u8;
            if (input instanceof Uint8Array) u8 = new Uint8Array(input);
            else if (input instanceof ArrayBuffer) u8 = new Uint8Array(input);
            else if (Array.isArray(input)) u8 = new Uint8Array(input);
            else if (typeof input === 'number') u8 = new Uint8Array(input);
            else {
                var enc = String(encoding || 'utf8').toLowerCase();
                if (enc === 'base64') u8 = b64ToBytes(input);
                else if (enc === 'hex') u8 = hexToBytes(input);
                else if (enc === 'latin1' || enc === 'binary') u8 = latin1ToBytes(input);
                else u8 = utf8ToBytes(input);
            }
            u8.__isBuffer = true;
            u8.toString = function(enc) {
                var e = String(enc || 'utf8').toLowerCase();
                if (e === 'base64') return bytesToB64(this);
                if (e === 'hex') return bytesToHex(this);
                if (e === 'latin1' || e === 'binary') return bytesToLatin1(this);
                return bytesToUtf8(this);
            };
            return u8;
        }
        BufferPoly.from = function(input, encoding) { return BufferPoly(input, encoding); };
        BufferPoly.alloc = function(n, fill) {
            var b = BufferPoly(Number(n) || 0);
            if (fill !== undefined) b.fill(typeof fill === 'string' ? fill.charCodeAt(0) : Number(fill));
            return b;
        };
        BufferPoly.isBuffer = function(obj) { return !!(obj && (obj.__isBuffer || obj instanceof Uint8Array)); };
        BufferPoly.concat = function(list) {
            var total = 0;
            for (var i = 0; i < list.length; i++) total += list[i].length;
            var out = BufferPoly(total);
            var off = 0;
            for (var j = 0; j < list.length; j++) { out.set(list[j], off); off += list[j].length; }
            return out;
        };
        g.Buffer = BufferPoly;

        // --- TextEncoder / TextDecoder ---
        if (typeof g.TextEncoder === 'undefined') {
            g.TextEncoder = function() {};
            g.TextEncoder.prototype.encode = function(s) { return utf8ToBytes(s); };
        }
        if (typeof g.TextDecoder === 'undefined') {
            g.TextDecoder = function() {};
            g.TextDecoder.prototype.decode = function(buf) {
                var u8 = buf instanceof Uint8Array ? buf : new Uint8Array(buf);
                return bytesToUtf8(u8);
            };
        }

        // --- URLSearchParams & URL ---
        if (typeof g.URLSearchParams === 'undefined') {
            function USP(init) {
                this._pairs = [];
                if (typeof init === 'string') {
                    var s = init.replace(/^\?/, '');
                    if (s) s.split('&').forEach(function(p){
                        var eq = p.indexOf('=');
                        if (eq >= 0) this._pairs.push([decodeURIComponent(p.slice(0, eq).replace(/\+/g, ' ')), decodeURIComponent(p.slice(eq + 1).replace(/\+/g, ' '))]);
                        else if (p) this._pairs.push([decodeURIComponent(p), '']);
                    }.bind(this));
                } else if (init && typeof init === 'object') {
                    Object.keys(init).forEach(function(k){ if (init[k] !== undefined && init[k] !== null) this._pairs.push([k, String(init[k])]); }.bind(this));
                }
            }
            USP.prototype.append = function(k, v){ this._pairs.push([String(k), String(v)]); };
            USP.prototype.set = function(k, v){ this.delete(k); this.append(k, v); };
            USP.prototype.delete = function(k){ this._pairs = this._pairs.filter(function(p){ return p[0] !== k; }); };
            USP.prototype.get = function(k){ for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === k) return this._pairs[i][1]; return null; };
            USP.prototype.toString = function(){ return this._pairs.map(function(p){ return encodeURIComponent(p[0]) + '=' + encodeURIComponent(p[1]); }).join('&'); };
            g.URLSearchParams = USP;
        }
        if (typeof g.URL === 'undefined') {
            g.URL = function(url, base) {
                var full = String(url || '');
                if (base && !/^https?:\/\//i.test(full)) {
                    var b = String(base).replace(/\/+$/, '');
                    full = full.startsWith('/') ? b.replace(/^(https?:\/\/[^\/]+).*$/, '$1') + full : b + '/' + full;
                }
                var m = full.match(/^([a-z][a-z0-9+.-]*:)\/\/([^\/?#]+)([^?#]*)(\?[^#]*)?(#.*)?$/i);
                this.href = full;
                this.protocol = m ? m[1].toLowerCase() : 'https:';
                this.host = m ? m[2] : '';
                this.hostname = this.host.split(':')[0];
                this.origin = this.protocol + '//' + this.host;
                this.pathname = (m && m[3]) || '/';
                this.search = (m && m[4]) || '';
                this.hash = (m && m[5]) || '';
                this.searchParams = new g.URLSearchParams(this.search);
            };
            g.URL.prototype.toString = function(){
                var q = this.searchParams ? this.searchParams.toString() : '';
                return this.origin + this.pathname + (q ? '?' + q : '') + (this.hash || '');
            };
        }

        // --- 1) qs module ---
        function qsStringify(obj, opts) {
            if (!obj || typeof obj !== 'object') return '';
            var encode = !(opts && opts.encode === false);
            var parts = [];
            function walk(prefix, val) {
                if (val === undefined || val === null) return;
                if (Array.isArray(val)) {
                    val.forEach(function(item, idx){
                        var key = (opts && opts.arrayFormat === 'repeat') ? prefix : (prefix + '[' + idx + ']');
                        walk(key, item);
                    });
                } else if (typeof val === 'object') {
                    Object.keys(val).forEach(function(k){
                        walk(prefix ? (prefix + '[' + k + ']') : k, val[k]);
                    });
                } else {
                    var ek = encode ? encodeURIComponent(prefix) : prefix;
                    var ev = encode ? encodeURIComponent(String(val)) : String(val);
                    parts.push(ek + '=' + ev);
                }
            }
            Object.keys(obj).forEach(function(k){ walk(k, obj[k]); });
            return parts.join('&');
        }
        function qsParse(str) {
            var out = {};
            String(str || '').replace(/^\?/, '').split('&').forEach(function(pair){
                if (!pair) return;
                var eq = pair.indexOf('=');
                var k = decodeURIComponent((eq >= 0 ? pair.slice(0, eq) : pair).replace(/\+/g, ' '));
                var v = eq >= 0 ? decodeURIComponent(pair.slice(eq + 1).replace(/\+/g, ' ')) : '';
                if (out[k] !== undefined) {
                    if (!Array.isArray(out[k])) out[k] = [out[k]];
                    out[k].push(v);
                } else out[k] = v;
            });
            return out;
        }
        var qsModule = { stringify: qsStringify, parse: qsParse };

        // --- 2) he module ---
        var heModule = {
            decode: function(s) { return __nativeHTMLDecode(String(s || '')); },
            unescape: function(s) { return __nativeHTMLDecode(String(s || '')); },
            encode: function(s) {
                return String(s || '').replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;').replace(/'/g, '&#39;');
            }
        };

        // --- 3) dayjs module ---
        function pad2(n) { return n < 10 ? ('0' + n) : String(n); }
        function makeDayjs(input) {
            var d;
            if (input instanceof Date) d = new Date(input.getTime());
            else if (input && input.$d instanceof Date) d = new Date(input.$d.getTime());
            else if (typeof input === 'number') d = new Date(input < 1e11 ? input * 1000 : input);
            else if (typeof input === 'string' && input.length) d = new Date(input);
            else d = new Date();
            var obj = {
                $d: d,
                valueOf: function() { return d.getTime(); },
                unix: function() { return Math.floor(d.getTime() / 1000); },
                year: function() { return d.getFullYear(); },
                month: function() { return d.getMonth(); },
                date: function() { return d.getDate(); },
                hour: function() { return d.getHours(); },
                minute: function() { return d.getMinutes(); },
                second: function() { return d.getSeconds(); },
                toISOString: function() { return d.toISOString(); },
                add: function(n, unit) {
                    var ms = d.getTime();
                    var u = String(unit || 'ms').toLowerCase();
                    if (u.startsWith('s')) ms += n * 1000;
                    else if (u.startsWith('m')) ms += n * 60000;
                    else if (u.startsWith('h')) ms += n * 3600000;
                    else if (u.startsWith('d')) ms += n * 86400000;
                    return makeDayjs(new Date(ms));
                },
                subtract: function(n, unit) { return obj.add(-n, unit); },
                format: function(fmt) {
                    var f = fmt || 'YYYY-MM-DDTHH:mm:ssZ';
                    return f
                        .replace(/YYYY/g, String(d.getFullYear()))
                        .replace(/MM/g, pad2(d.getMonth() + 1))
                        .replace(/DD/g, pad2(d.getDate()))
                        .replace(/HH/g, pad2(d.getHours()))
                        .replace(/mm/g, pad2(d.getMinutes()))
                        .replace(/ss/g, pad2(d.getSeconds()));
                }
            };
            return obj;
        }
        makeDayjs.unix = function(sec) { return makeDayjs(new Date(Number(sec) * 1000)); };
        makeDayjs.extend = function() {};

        // --- 4) big-integer module (ES2020 BigInt + fast binary square-and-multiply modPow) ---
        function parseBigIntRadix(val, radix) {
            if (typeof val === 'bigint') return val;
            if (val && typeof val._v === 'bigint') return val._v;
            if (typeof val === 'number') return BigInt(Math.trunc(val));
            var s = String(val || '0').trim();
            var r = radix || 10;
            if (r === 16) return BigInt(s.startsWith('0x') || s.startsWith('0X') ? s : ('0x' + s));
            if (r === 10) return BigInt(s || '0');
            var base = BigInt(r);
            var neg = s.startsWith('-');
            if (neg) s = s.slice(1);
            var acc = 0n;
            for (var i = 0; i < s.length; i++) {
                var digit = parseInt(s[i], r);
                if (!isNaN(digit)) acc = acc * base + BigInt(digit);
            }
            return neg ? -acc : acc;
        }
        function fastModPow(base, exp, mod) {
            if (mod === 1n) return 0n;
            var res = 1n;
            var b = ((base % mod) + mod) % mod;
            var e = exp;
            while (e > 0n) {
                if ((e & 1n) === 1n) res = (res * b) % mod;
                e = e >> 1n;
                b = (b * b) % mod;
            }
            return res;
        }
        function BigIntBox(v, radix) {
            if (!(this instanceof BigIntBox)) return new BigIntBox(v, radix);
            this._v = parseBigIntRadix(v, radix);
        }
        BigIntBox.prototype.modPow = function(exp, mod) { return new BigIntBox(fastModPow(this._v, parseBigIntRadix(exp), parseBigIntRadix(mod))); };
        BigIntBox.prototype.add = function(o) { return new BigIntBox(this._v + parseBigIntRadix(o)); };
        BigIntBox.prototype.subtract = function(o) { return new BigIntBox(this._v - parseBigIntRadix(o)); };
        BigIntBox.prototype.multiply = function(o) { return new BigIntBox(this._v * parseBigIntRadix(o)); };
        BigIntBox.prototype.divide = function(o) { return new BigIntBox(this._v / parseBigIntRadix(o)); };
        BigIntBox.prototype.mod = function(o) { return new BigIntBox(this._v % parseBigIntRadix(o)); };
        BigIntBox.prototype.toString = function(radix) { return this._v.toString(radix || 10); };
        BigIntBox.prototype.toJSNumber = function() { return Number(this._v); };
        BigIntBox.zero = new BigIntBox(0n);
        BigIntBox.one = new BigIntBox(1n);

        // --- 5) crypto-js module (Real WordArray + ECB/CBC AES + CryptoKit hashes) ---
        function WordArray(bytes) {
            this._bytes = bytes instanceof Uint8Array ? bytes : new Uint8Array(bytes || 0);
            this.sigBytes = this._bytes.length;
            this.words = [];
            for (var i = 0; i < this._bytes.length; i += 4) {
                this.words.push(
                    ((this._bytes[i] || 0) << 24) |
                    ((this._bytes[i + 1] || 0) << 16) |
                    ((this._bytes[i + 2] || 0) << 8) |
                    (this._bytes[i + 3] || 0)
                );
            }
        }
        WordArray.prototype.toString = function(encoder) {
            if (encoder && typeof encoder.stringify === 'function') return encoder.stringify(this);
            return bytesToHex(this._bytes);
        };
        function toWordArray(val) {
            if (val instanceof WordArray) return val;
            if (val instanceof Uint8Array) return new WordArray(val);
            if (val && Array.isArray(val.words)) {
                var len = typeof val.sigBytes === 'number' ? val.sigBytes : val.words.length * 4;
                var out = new Uint8Array(len);
                for (var i = 0; i < len; i++) out[i] = (val.words[i >>> 2] >>> (24 - (i % 4) * 8)) & 255;
                return new WordArray(out);
            }
            return new WordArray(utf8ToBytes(String(val || '')));
        }
        var enc = {
            Utf8: {
                parse: function(s) { return new WordArray(utf8ToBytes(s)); },
                stringify: function(wa) { return bytesToUtf8(toWordArray(wa)._bytes); }
            },
            Base64: {
                parse: function(s) { return new WordArray(b64ToBytes(s)); },
                stringify: function(wa) { return bytesToB64(toWordArray(wa)._bytes); }
            },
            Hex: {
                parse: function(s) { return new WordArray(hexToBytes(s)); },
                stringify: function(wa) { return bytesToHex(toWordArray(wa)._bytes); }
            },
            Latin1: {
                parse: function(s) { return new WordArray(latin1ToBytes(s)); },
                stringify: function(wa) { return bytesToLatin1(toWordArray(wa)._bytes); }
            }
        };
        var CryptoJS = {
            enc: enc,
            lib: {
                WordArray: {
                    create: function(words, sigBytes) {
                        if (words instanceof Uint8Array) return new WordArray(words);
                        return toWordArray({ words: words || [], sigBytes: sigBytes });
                    },
                    random: function(n) {
                        var b = new Uint8Array(n);
                        for (var i = 0; i < n; i++) b[i] = Math.floor(Math.random() * 256);
                        return new WordArray(b);
                    }
                }
            },
            mode: { CBC: { _name: 'cbc' }, ECB: { _name: 'ecb' } },
            pad: { Pkcs7: { _name: 'pkcs7' }, NoPadding: { _name: 'nopadding' }, ZeroPadding: { _name: 'zeropadding' } },
            MD5: function(v) { return new WordArray(hexToBytes(__nativeHash('md5', bytesToB64(toWordArray(v)._bytes), null))); },
            SHA1: function(v) { return new WordArray(hexToBytes(__nativeHash('sha1', bytesToB64(toWordArray(v)._bytes), null))); },
            SHA256: function(v) { return new WordArray(hexToBytes(__nativeHash('sha256', bytesToB64(toWordArray(v)._bytes), null))); },
            SHA512: function(v) { return new WordArray(hexToBytes(__nativeHash('sha512', bytesToB64(toWordArray(v)._bytes), null))); },
            HmacSHA1: function(v, k) { return new WordArray(hexToBytes(__nativeHash('hmacsha1', bytesToB64(toWordArray(v)._bytes), bytesToB64(toWordArray(k)._bytes)))); },
            HmacSHA256: function(v, k) { return new WordArray(hexToBytes(__nativeHash('hmacsha256', bytesToB64(toWordArray(v)._bytes), bytesToB64(toWordArray(k)._bytes)))); },
            HmacSHA512: function(v, k) { return new WordArray(hexToBytes(__nativeHash('hmacsha512', bytesToB64(toWordArray(v)._bytes), bytesToB64(toWordArray(k)._bytes)))); },
            AES: {
                encrypt: function(message, key, cfg) {
                    cfg = cfg || {};
                    var inWA = toWordArray(message);
                    var keyWA = toWordArray(key);
                    var ivWA = cfg.iv ? toWordArray(cfg.iv) : null;
                    var mode = (cfg.mode && cfg.mode._name) || 'cbc';
                    var pad = (cfg.padding && cfg.padding._name) || 'pkcs7';
                    var b64 = __nativeAES(true, bytesToB64(inWA._bytes), bytesToB64(keyWA._bytes), ivWA ? bytesToB64(ivWA._bytes) : null, mode, pad);
                    var ct = new WordArray(b64ToBytes(b64));
                    return {
                        ciphertext: ct,
                        toString: function(fmt) {
                            if (fmt && fmt.stringify) return fmt.stringify(ct);
                            return bytesToB64(ct._bytes);
                        }
                    };
                },
                decrypt: function(cipherParams, key, cfg) {
                    cfg = cfg || {};
                    var inBytes;
                    if (typeof cipherParams === 'string') inBytes = b64ToBytes(cipherParams);
                    else if (cipherParams && cipherParams.ciphertext) inBytes = toWordArray(cipherParams.ciphertext)._bytes;
                    else inBytes = toWordArray(cipherParams)._bytes;
                    var keyWA = toWordArray(key);
                    var ivWA = cfg.iv ? toWordArray(cfg.iv) : null;
                    var mode = (cfg.mode && cfg.mode._name) || 'cbc';
                    var pad = (cfg.padding && cfg.padding._name) || 'pkcs7';
                    var b64 = __nativeAES(false, bytesToB64(inBytes), bytesToB64(keyWA._bytes), ivWA ? bytesToB64(ivWA._bytes) : null, mode, pad);
                    return new WordArray(b64ToBytes(b64));
                }
            },
            DES: {
                encrypt: function(message, key, cfg) {
                    cfg = cfg || {};
                    var inWA = toWordArray(message);
                    var keyWA = toWordArray(key);
                    var ivWA = cfg.iv ? toWordArray(cfg.iv) : null;
                    var mode = (cfg.mode && cfg.mode._name) || 'cbc';
                    var pad = (cfg.padding && cfg.padding._name) || 'pkcs7';
                    var b64 = __nativeDES(true, bytesToB64(inWA._bytes), bytesToB64(keyWA._bytes), ivWA ? bytesToB64(ivWA._bytes) : null, mode, pad);
                    var ct = new WordArray(b64ToBytes(b64));
                    return {
                        ciphertext: ct,
                        toString: function(fmt) {
                            if (fmt && fmt.stringify) return fmt.stringify(ct);
                            return bytesToB64(ct._bytes);
                        }
                    };
                },
                decrypt: function(cipherParams, key, cfg) {
                    cfg = cfg || {};
                    var inBytes;
                    if (typeof cipherParams === 'string') inBytes = b64ToBytes(cipherParams);
                    else if (cipherParams && cipherParams.ciphertext) inBytes = toWordArray(cipherParams.ciphertext)._bytes;
                    else inBytes = toWordArray(cipherParams)._bytes;
                    var keyWA = toWordArray(key);
                    var ivWA = cfg.iv ? toWordArray(cfg.iv) : null;
                    var mode = (cfg.mode && cfg.mode._name) || 'cbc';
                    var pad = (cfg.padding && cfg.padding._name) || 'pkcs7';
                    var b64 = __nativeDES(false, bytesToB64(inBytes), bytesToB64(keyWA._bytes), ivWA ? bytesToB64(ivWA._bytes) : null, mode, pad);
                    return new WordArray(b64ToBytes(b64));
                }
            }
        };

        // --- 6) cheerio module (backed by HTMLDOMEngine with rawDataText() + .map().get()) ---
        function makeCheerioCollection(docID, ids) {
            var arr = Array.isArray(ids) ? ids.slice() : [];
            var col = {
                _docID: docID,
                _ids: arr,
                length: arr.length,
                text: function() {
                    var parts = [];
                    for (var i = 0; i < arr.length; i++) parts.push(__mfCheerioText(arr[i]));
                    return parts.join('');
                },
                html: function() { return arr.length ? __mfCheerioInnerHTML(arr[0]) : ''; },
                attr: function(name) {
                    if (!arr.length || !name) return undefined;
                    var v = __mfCheerioAttr(arr[0], String(name));
                    return v === null || v === undefined ? undefined : String(v);
                },
                prop: function(name) { return this.attr(name); },
                data: function(name) { return this.attr('data-' + name); },
                val: function() { return this.attr('value') || ''; },
                hasClass: function(cls) {
                    var c = this.attr('class') || '';
                    return (' ' + c + ' ').indexOf(' ' + cls + ' ') >= 0;
                },
                eq: function(idx) {
                    var n = idx < 0 ? arr.length + idx : idx;
                    return makeCheerioCollection(docID, (n >= 0 && n < arr.length) ? [arr[n]] : []);
                },
                first: function() { return this.eq(0); },
                last: function() { return this.eq(arr.length - 1); },
                find: function(sel) {
                    var out = [];
                    for (var i = 0; i < arr.length; i++) {
                        var sub = __mfCheerioSelect(arr[i], String(sel));
                        for (var j = 0; j < sub.length; j++) out.push(sub[j]);
                    }
                    return makeCheerioCollection(docID, out);
                },
                children: function(sel) {
                    var out = [];
                    for (var i = 0; i < arr.length; i++) {
                        var sub = __mfCheerioChildren(arr[i], sel ? String(sel) : '');
                        for (var j = 0; j < sub.length; j++) out.push(sub[j]);
                    }
                    return makeCheerioCollection(docID, out);
                },
                parent: function() {
                    var out = [];
                    for (var i = 0; i < arr.length; i++) {
                        var p = __mfCheerioParent(arr[i]);
                        if (p > 0) out.push(p);
                    }
                    return makeCheerioCollection(docID, out);
                },
                next: function() {
                    var out = [];
                    for (var i = 0; i < arr.length; i++) {
                        var n = __mfCheerioSibling(arr[i], 1);
                        if (n > 0) out.push(n);
                    }
                    return makeCheerioCollection(docID, out);
                },
                prev: function() {
                    var out = [];
                    for (var i = 0; i < arr.length; i++) {
                        var p = __mfCheerioSibling(arr[i], -1);
                        if (p > 0) out.push(p);
                    }
                    return makeCheerioCollection(docID, out);
                },
                each: function(fn) {
                    for (var i = 0; i < arr.length; i++) {
                        var item = makeCheerioCollection(docID, [arr[i]]);
                        if (fn.call(item, i, item) === false) break;
                    }
                    return this;
                },
                map: function(fn) {
                    var mapped = [];
                    for (var i = 0; i < arr.length; i++) {
                        var item = makeCheerioCollection(docID, [arr[i]]);
                        var r = fn.call(item, i, item);
                        if (r !== null && r !== undefined) mapped.push(r);
                    }
                    return {
                        length: mapped.length,
                        get: function(idx) { return idx === undefined ? mapped : mapped[idx]; },
                        toArray: function() { return mapped; }
                    };
                },
                filter: function(fnOrSel) {
                    if (typeof fnOrSel === 'function') {
                        var keep = [];
                        for (var i = 0; i < arr.length; i++) {
                            var item = makeCheerioCollection(docID, [arr[i]]);
                            if (fnOrSel.call(item, i, item)) keep.push(arr[i]);
                        }
                        return makeCheerioCollection(docID, keep);
                    }
                    return this;
                },
                get: function(idx) {
                    var list = arr.map(function(id){ return makeCheerioCollection(docID, [id]); });
                    return idx === undefined ? list : list[idx];
                },
                toArray: function() { return this.get(); }
            };
            if (arr.length === 1) {
                col[0] = col;
            } else {
                for (var k = 0; k < arr.length; k++) col[k] = makeCheerioCollection(docID, [arr[k]]);
            }
            return col;
        }
        var cheerioModule = {
            load: function(html) {
                var docID = __mfCheerioLoad(String(html || ''));
                var $ = function(sel, ctx) {
                    if (sel && sel._ids) return sel;
                    if (typeof sel === 'number') return makeCheerioCollection(docID, [sel]);
                    var root = (ctx && ctx._ids && ctx._ids.length) ? ctx._ids[0] : docID;
                    var ids = __mfCheerioSelect(root, String(sel || ''));
                    return makeCheerioCollection(docID, ids);
                };
                $.html = function(node) {
                    if (node && node._ids && node._ids.length) return __mfCheerioInnerHTML(node._ids[0]);
                    return __mfCheerioInnerHTML(docID);
                };
                $.text = function() { return __mfCheerioText(docID); };
                $.root = function() { return makeCheerioCollection(docID, [docID]); };
                return $;
            }
        };

        // --- 7) axios module (interceptors, params, maxRedirects===0, arraybuffer, create) ---
        function createAxiosInstance(defaults) {
            var reqInterceptors = [];
            var resInterceptors = [];

            function buildURL(baseURL, url, params, paramsSerializer) {
                var full = String(url || '');
                if (baseURL && !/^https?:\/\//i.test(full)) {
                    full = String(baseURL).replace(/\/+$/, '') + '/' + full.replace(/^\/+/, '');
                }
                if (params && typeof params === 'object') {
                    var q = typeof paramsSerializer === 'function' ? paramsSerializer(params) : qsStringify(params);
                    if (q) full += (full.indexOf('?') >= 0 ? '&' : '?') + q;
                }
                return full;
            }

            function axiosCall(configOrUrl, maybeConfig) {
                var cfg = typeof configOrUrl === 'string'
                    ? Object.assign({ url: configOrUrl }, maybeConfig || {})
                    : Object.assign({}, configOrUrl || {});
                var baseHeaders = Object.assign({}, (defaults && defaults.headers && defaults.headers.common) || {}, (defaults && defaults.headers) || {});
                delete baseHeaders.common; delete baseHeaders.get; delete baseHeaders.post;
                cfg.headers = Object.assign(baseHeaders, cfg.headers || {});
                cfg.method = String(cfg.method || (defaults && defaults.method) || 'get').toLowerCase();
                cfg.baseURL = cfg.baseURL !== undefined ? cfg.baseURL : (defaults && defaults.baseURL);
                cfg.timeout = cfg.timeout !== undefined ? cfg.timeout : (defaults && defaults.timeout);

                var chain = Promise.resolve(cfg);
                reqInterceptors.forEach(function(h){ if (h) chain = chain.then(h.fulfilled, h.rejected); });
                chain = chain.then(function(finalCfg){
                    if (finalCfg.signal && finalCfg.signal.aborted) {
                        var cancelErr = new Error('canceled');
                        cancelErr.code = 'ERR_CANCELED';
                        throw cancelErr;
                    }
                    var url = buildURL(finalCfg.baseURL, finalCfg.url, finalCfg.params, finalCfg.paramsSerializer);
                    var bodyStr = '';
                    var bodyIsB64 = false;
                    var hdrs = {};
                    Object.keys(finalCfg.headers || {}).forEach(function(k){
                        var v = finalCfg.headers[k];
                        if (v !== undefined && v !== null && typeof v !== 'object') hdrs[k] = String(v);
                    });
                    if (finalCfg.data !== undefined && finalCfg.data !== null) {
                        if (typeof finalCfg.data === 'string') {
                            bodyStr = finalCfg.data;
                        } else if (finalCfg.data instanceof Uint8Array) {
                            bodyStr = bytesToB64(finalCfg.data);
                            bodyIsB64 = true;
                        } else if (finalCfg.data instanceof ArrayBuffer) {
                            bodyStr = bytesToB64(new Uint8Array(finalCfg.data));
                            bodyIsB64 = true;
                        } else if (finalCfg.data instanceof g.URLSearchParams) {
                            bodyStr = finalCfg.data.toString();
                            if (!hdrs['Content-Type'] && !hdrs['content-type']) hdrs['Content-Type'] = 'application/x-www-form-urlencoded';
                        } else if (typeof finalCfg.data === 'object') {
                            var ct = (hdrs['Content-Type'] || hdrs['content-type'] || '').toLowerCase();
                            if (ct.indexOf('application/x-www-form-urlencoded') >= 0) {
                                bodyStr = qsStringify(finalCfg.data);
                            } else {
                                bodyStr = JSON.stringify(finalCfg.data);
                                if (!ct) hdrs['Content-Type'] = 'application/json';
                            }
                        }
                    }
                    var timeoutSec = finalCfg.timeout ? Math.min(Math.max(Number(finalCfg.timeout) / 1000, 2), 14) : 10;
                    var followRedirects = finalCfg.maxRedirects !== 0;
                    var asArrayBuffer = String(finalCfg.responseType || '').toLowerCase() === 'arraybuffer';
                    var raw = __nativeHTTP(url, finalCfg.method, hdrs, bodyStr, bodyIsB64, timeoutSec, followRedirects, asArrayBuffer);
                    var status = Number(raw.status || 0);
                    var respData;
                    if (asArrayBuffer) {
                        respData = b64ToBytes(raw.base64 || '').buffer;
                    } else if (String(finalCfg.responseType || '').toLowerCase() === 'text') {
                        respData = String(raw.text || '');
                    } else {
                        var t = String(raw.text || '');
                        respData = t;
                        if (t && (t[0] === '{' || t[0] === '[')) {
                            try { respData = JSON.parse(t); } catch(e) {}
                        }
                    }
                    var response = {
                        data: respData,
                        status: status,
                        statusText: String(status),
                        headers: raw.headers || {},
                        config: finalCfg,
                        request: { res: { responseUrl: raw.url || url } }
                    };
                    var validate = typeof finalCfg.validateStatus === 'function'
                        ? finalCfg.validateStatus
                        : function(s){ return s >= 200 && s < 300; };
                    if (status === 0 || !validate(status)) {
                        var err = new Error(raw.error || ('Request failed with status code ' + status));
                        err.isAxiosError = true;
                        err.response = response;
                        err.config = finalCfg;
                        throw err;
                    }
                    return response;
                });
                resInterceptors.forEach(function(h){ if (h) chain = chain.then(h.fulfilled, h.rejected); });
                return chain;
            }

            axiosCall.request = function(cfg) { return axiosCall(cfg); };
            axiosCall.get = function(url, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'get' })); };
            axiosCall.delete = function(url, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'delete' })); };
            axiosCall.head = function(url, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'head' })); };
            axiosCall.post = function(url, data, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'post', data: data })); };
            axiosCall.put = function(url, data, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'put', data: data })); };
            axiosCall.patch = function(url, data, cfg) { return axiosCall(Object.assign({}, cfg || {}, { url: url, method: 'patch', data: data })); };
            axiosCall.defaults = defaults || { headers: { common: {} } };
            axiosCall.interceptors = {
                request: { use: function(f, r){ reqInterceptors.push({ fulfilled: f, rejected: r }); return reqInterceptors.length - 1; }, eject: function(id){ reqInterceptors[id] = null; } },
                response: { use: function(f, r){ resInterceptors.push({ fulfilled: f, rejected: r }); return resInterceptors.length - 1; }, eject: function(id){ resInterceptors[id] = null; } }
            };
            axiosCall.create = function(newDefaults) { return createAxiosInstance(Object.assign({}, defaults || {}, newDefaults || {})); };
            axiosCall.isAxiosError = function(e) { return !!(e && e.isAxiosError); };
            axiosCall.CancelToken = { source: function() { return { token: {}, cancel: function(){} }; } };
            axiosCall.default = axiosCall;
            return axiosCall;
        }
        var axiosModule = createAxiosInstance({ headers: { common: {} } });

        // --- fetch polyfill ---
        g.fetch = function(url, opts) {
            opts = opts || {};
            return axiosModule({
                url: String(url),
                method: opts.method || 'GET',
                headers: opts.headers || {},
                data: opts.body,
                responseType: 'text',
                validateStatus: function() { return true; }
            }).then(function(res){
                return {
                    ok: res.status >= 200 && res.status < 300,
                    status: res.status,
                    url: (res.request && res.request.res && res.request.res.responseUrl) || String(url),
                    headers: { get: function(k){ return res.headers[String(k).toLowerCase()] || null; } },
                    text: function(){ return Promise.resolve(typeof res.data === 'string' ? res.data : JSON.stringify(res.data)); },
                    json: function(){ return Promise.resolve(typeof res.data === 'string' ? JSON.parse(res.data) : res.data); }
                };
            });
        };

        // --- CommonJS require() ---
        var moduleMap = {
            'axios': axiosModule,
            'cheerio': cheerioModule,
            'crypto-js': CryptoJS,
            'he': heModule,
            'dayjs': makeDayjs,
            'qs': qsModule,
            'big-integer': BigIntBox
        };
        g.env = { getUserVariables: function() { return {}; } };
        g.require = function(name) {
            var clean = String(name || '').replace(/^node:/, '').trim();
            if (moduleMap[clean]) return moduleMap[clean];
            if (clean === 'querystring') return qsModule;
            if (clean === 'buffer') return { Buffer: BufferPoly };
            return {};
        };
    })();
    """#
}

// MARK: - LX Music JS Runtime + Shared EWMA Failover Resolver Pool

final class LXMusicJSRuntime: @unchecked Sendable {
    static let shared = LXMusicJSRuntime()

    private final class LXContextEntry: @unchecked Sendable {
        let key: String
        let scriptHash: String
        let queue: DispatchQueue
        var vm: JSVirtualMachine?
        var ctx: JSContext?
        let supportedSources: [String: [String]] // e.g. ["wy": ["128k","320k","flac"]]
        var lastUsed: Date
        var callCount: Int = 0

        init(key: String, scriptHash: String, queue: DispatchQueue, vm: JSVirtualMachine, ctx: JSContext, supportedSources: [String: [String]]) {
            self.key = key
            self.scriptHash = scriptHash
            self.queue = queue
            self.vm = vm
            self.ctx = ctx
            self.supportedSources = supportedSources
            self.lastUsed = Date()
        }

        func teardownOnQueue() {
            queue.async { [self] in
                if let jsRef = self.ctx?.jsGlobalContextRef {
                    JSGarbageCollect(jsRef)
                }
                self.ctx = nil
                self.vm = nil
            }
        }
    }

    private let lock = NSLock()
    private var pool: [String: LXContextEntry] = [:]
    private let maxPoolCount = 4
    private let initQueue = DispatchQueue(label: "meine.lx.init", qos: .userInitiated)
    private var lifecycleObservers: [NSObjectProtocol] = []

    private init() {
        #if canImport(UIKit)
        let nc = NotificationCenter.default
        let m = nc.addObserver(forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil) { [weak self] _ in
            self?.evictAll()
        }
        let b = nc.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: nil) { [weak self] _ in
            self?.evictAll()
        }
        lifecycleObservers = [m, b]
        #endif
    }

    private func retireEntries(_ entries: [LXContextEntry]) {
        for entry in entries {
            entry.teardownOnQueue()
        }
    }

    func evictAll() {
        lock.lock()
        let evicted = Array(pool.values)
        pool.removeAll(keepingCapacity: false)
        lock.unlock()
        retireEntries(evicted)
    }

    func supportedSources(key: String, script: String, scriptHash: String? = nil) async -> [String: [String]] {
        await withCheckedContinuation { continuation in
            initQueue.async { [weak self] in
                guard let self, let entry = self.acquire(key: key, script: script, scriptHash: scriptHash) else {
                    continuation.resume(returning: [:])
                    return
                }
                continuation.resume(returning: entry.supportedSources)
            }
        }
    }

    func resolveMusicURL(
        key: String,
        script: String,
        scriptHash: String? = nil,
        source: String,
        musicInfo: [String: String],
        quality: String
    ) async -> String? {
        let boxedInfo = (try? JSONSerialization.data(withJSONObject: musicInfo)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
        return await withCheckedContinuation { continuation in
            initQueue.async { [weak self] in
                guard let self, let entry = self.acquire(key: key, script: script, scriptHash: scriptHash) else {
                    continuation.resume(returning: nil)
                    return
                }
                entry.queue.async {
                    let result = self.invokeMusicURLSync(entry: entry, source: source, musicInfoJSON: boxedInfo, quality: quality)
                    entry.callCount &+= 1
                    if entry.callCount % 16 == 0, let jsRef = entry.ctx?.jsGlobalContextRef {
                        JSGarbageCollect(jsRef)
                    }
                    continuation.resume(returning: result)
                }
            }
        }
    }

    private func acquire(key: String, script: String, scriptHash: String? = nil) -> LXContextEntry? {
        let hash = scriptHash ?? StableHash.sha256Hex(of: script)
        var evicted: [LXContextEntry] = []
        lock.lock()
        if let existing = pool[key], existing.scriptHash == hash {
            existing.lastUsed = Date()
            lock.unlock()
            return existing
        }
        while pool.count >= maxPoolCount,
              let oldest = pool.values.min(by: { $0.lastUsed < $1.lastUsed }) {
            if let removed = pool.removeValue(forKey: oldest.key) {
                evicted.append(removed)
            }
        }
        lock.unlock()
        retireEntries(evicted)

        guard let vm = JSVirtualMachine(), let ctx = JSContext(virtualMachine: vm) else { return nil }
        installLXSandbox(into: ctx)
        ctx.evaluateScript(script)

        // Read registered `inited.sources`
        var sourcesMap: [String: [String]] = [:]
        if let jsonStr = ctx.evaluateScript("JSON.stringify(globalThis.__lx_inited_sources || {})")?.toString(),
           let data = jsonStr.data(using: .utf8),
           let obj = JSONValue.decodeFast(from: data)?.object {
            for (plat, val) in obj {
                let qs = val["qualitys"]?.array?.compactMap(\.string) ?? ["128k", "320k"]
                sourcesMap[plat.lowercased()] = qs
            }
        }

        let q = DispatchQueue(label: "meine.lx.ctx.\(key)", qos: .userInitiated)
        let entry = LXContextEntry(key: key, scriptHash: hash, queue: q, vm: vm, ctx: ctx, supportedSources: sourcesMap)
        lock.lock()
        let replaced = pool.updateValue(entry, forKey: key)
        lock.unlock()
        if let replaced {
            replaced.teardownOnQueue()
        }
        return entry
    }

    private func invokeMusicURLSync(entry: LXContextEntry, source: String, musicInfoJSON: String, quality: String) -> String? {
        guard let ctx = entry.ctx else { return nil }
        ctx.setObject(source, forKeyedSubscript: "__lx_req_source" as NSString)
        ctx.setObject(musicInfoJSON, forKeyedSubscript: "__lx_req_info_json" as NSString)
        ctx.setObject(quality, forKeyedSubscript: "__lx_req_quality" as NSString)

        let callJS = """
        (function(){
            globalThis.__lx_done = false;
            globalThis.__lx_url = "";
            try {
                if (typeof globalThis.__lx_request_handler !== 'function') {
                    globalThis.__lx_done = true;
                    return;
                }
                var info = JSON.parse(globalThis.__lx_req_info_json || '{}');
                var p = globalThis.__lx_request_handler({
                    source: globalThis.__lx_req_source,
                    action: 'musicUrl',
                    info: { type: globalThis.__lx_req_quality, musicInfo: info }
                });
                if (p && typeof p.then === 'function') {
                    p.then(function(u){
                        globalThis.__lx_url = typeof u === 'string' ? u : (u && u.url ? String(u.url) : '');
                        globalThis.__lx_done = true;
                    }, function(){
                        globalThis.__lx_done = true;
                    });
                } else {
                    globalThis.__lx_url = typeof p === 'string' ? p : '';
                    globalThis.__lx_done = true;
                }
            } catch (e) {
                globalThis.__lx_done = true;
            }
        })();
        """
        ctx.evaluateScript(callJS)

        let deadline = Date().addingTimeInterval(9.5)
        var ticks = 0
        while ticks < 12 {
            if ctx.objectForKeyedSubscript("__lx_done")?.toBool() == true { break }
            if Date() >= deadline { break }
            let nextDelay = ctx.evaluateScript("globalThis.__lx_pumpTimers ? globalThis.__lx_pumpTimers() : -1")?.toInt32() ?? -1
            if ctx.objectForKeyedSubscript("__lx_done")?.toBool() == true { break }
            if nextDelay < 0 { break }
            Thread.sleep(forTimeInterval: Double(min(max(Int(nextDelay), 10), 200)) / 1000.0)
            ticks += 1
        }

        let url = (ctx.objectForKeyedSubscript("__lx_url")?.toString() ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard url.hasPrefix("http://") || url.hasPrefix("https://") else { return nil }
        return url
    }

    private func installLXSandbox(into ctx: JSContext) {
        let httpBlock: @convention(block) (String, String, [String: Any]?, String?, Double) -> [String: Any] = { url, method, headersDict, bodyStr, timeout in
            var hdrs: [String: String] = [:]
            if let headersDict {
                for (k, v) in headersDict {
                    let s = String(describing: v)
                    if !s.isEmpty && s != "<null>" && s != "undefined" { hdrs[k] = s }
                }
            }
            let bodyData = (bodyStr?.isEmpty == false) ? bodyStr?.data(using: .utf8) : nil
            return MusicPluginHTTPBridge.performSync(
                urlString: url,
                method: method,
                headers: hdrs,
                bodyData: bodyData,
                timeout: timeout,
                followRedirects: true,
                asArrayBuffer: false
            )
        }
        ctx.setObject(httpBlock, forKeyedSubscript: "__lxNativeHTTP" as NSString)

        let md5Block: @convention(block) (String) -> String = { text in
            MusicCryptoBridge.md5Hex(Data(text.utf8))
        }
        ctx.setObject(md5Block, forKeyedSubscript: "__lxMD5" as NSString)

        let b64EncBlock: @convention(block) (String) -> String = { text in
            Data(text.utf8).base64EncodedString()
        }
        ctx.setObject(b64EncBlock, forKeyedSubscript: "__lxUTF8ToB64" as NSString)

        let b64DecBlock: @convention(block) (String) -> String = { b64 in
            guard let d = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return "" }
            return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1) ?? ""
        }
        ctx.setObject(b64DecBlock, forKeyedSubscript: "__lxB64ToUTF8" as NSString)

        let randBytesBlock: @convention(block) (Int) -> String = { count in
            let n = max(0, min(count, 4096))
            guard n > 0 else { return "" }
            var buf = [UInt8](repeating: 0, count: n)
            _ = SecRandomCopyBytes(kSecRandomDefault, n, &buf)
            return Data(buf).base64EncodedString()
        }
        ctx.setObject(randBytesBlock, forKeyedSubscript: "__lxRandomBytesB64" as NSString)

        let aesBlock: @convention(block) (String, String, String, String, String, String) -> String = { op, inputB64, mode, keyStr, ivStr, pad in
            guard let inData = Data(base64Encoded: inputB64, options: .ignoreUnknownCharacters) else { return "" }
            let keyData = Data(base64Encoded: keyStr, options: .ignoreUnknownCharacters) ?? Data(keyStr.utf8)
            let ivData: Data? = ivStr.isEmpty ? nil : (Data(base64Encoded: ivStr, options: .ignoreUnknownCharacters) ?? Data(ivStr.utf8))
            let encrypt = op.lowercased() != "decrypt"
            let effMode = mode.lowercased().contains("ecb") ? "ecb" : "cbc"
            guard let out = MusicCryptoBridge.aesCrypt(encrypt: encrypt, input: inData, key: keyData, iv: ivData, mode: effMode, padding: pad) else {
                return ""
            }
            return out.base64EncodedString()
        }
        ctx.setObject(aesBlock, forKeyedSubscript: "__lxAESCryptB64" as NSString)

        let zlibInflateBlock: @convention(block) (String) -> String = { inputB64 in
            guard let inData = Data(base64Encoded: inputB64, options: .ignoreUnknownCharacters), !inData.isEmpty else { return "" }
            if let dec = try? (inData as NSData).decompressed(using: .zlib) as Data {
                return dec.base64EncodedString()
            }
            return inputB64
        }
        ctx.setObject(zlibInflateBlock, forKeyedSubscript: "__lxZlibInflateB64" as NSString)

        let zlibDeflateBlock: @convention(block) (String) -> String = { inputB64 in
            guard let inData = Data(base64Encoded: inputB64, options: .ignoreUnknownCharacters), !inData.isEmpty else { return "" }
            if let comp = try? (inData as NSData).compressed(using: .zlib) as Data {
                return comp.base64EncodedString()
            }
            return inputB64
        }
        ctx.setObject(zlibDeflateBlock, forKeyedSubscript: "__lxZlibDeflateB64" as NSString)

        ctx.evaluateScript(Self.lxBootstrapJS)
    }

    private static let lxBootstrapJS: String = #"""
    (function(){
        var g = typeof globalThis !== 'undefined' ? globalThis : this;
        g.window = g;
        g.console = g.console || { log: function(){}, warn: function(){}, error: function(){} };

        var __tSeq = 1, __timers = [];
        g.setTimeout = function(fn, ms) {
            var id = __tSeq++;
            __timers.push({ id: id, fn: fn, due: Date.now() + Math.max(0, Number(ms) || 0) });
            return id;
        };
        g.clearTimeout = function(id) {
            for (var i = __timers.length - 1; i >= 0; i--) if (__timers[i].id === id) __timers.splice(i, 1);
        };
        g.__lx_pumpTimers = function() {
            if (!__timers.length) return -1;
            __timers.sort(function(a, b){ return a.due - b.due; });
            var now = Date.now(), ran = false;
            while (__timers.length && __timers[0].due <= now) {
                var item = __timers.shift(); ran = true;
                try { if (typeof item.fn === 'function') item.fn(); } catch(e) {}
            }
            if (!__timers.length) return ran ? 0 : -1;
            return Math.max(0, __timers[0].due - Date.now());
        };

        var EVENT_NAMES = { request: 'request', inited: 'inited', updateAlert: 'updateAlert' };
        g.__lx_inited_sources = {};
        g.__lx_request_handler = null;

        function __toB64Arg(val) {
            if (val && typeof val === 'object' && typeof val._b64 === 'string') return val._b64;
            return __lxUTF8ToB64(String(val == null ? '' : val));
        }
        function __toRawStrArg(val) {
            if (val && typeof val === 'object' && typeof val._b64 === 'string') return val._b64;
            return String(val == null ? '' : val);
        }

        g.lx = {
            EVENT_NAMES: EVENT_NAMES,
            version: '2.0.0',
            env: 'mobile',
            currentScriptInfo: { name: 'MeineLX', version: '2.0.0', rawScript: '' },
            on: function(eventName, handler) {
                if (eventName === EVENT_NAMES.request) g.__lx_request_handler = handler;
            },
            send: function(eventName, data) {
                if (eventName === EVENT_NAMES.inited && data && data.sources) {
                    g.__lx_inited_sources = data.sources;
                }
                return Promise.resolve();
            },
            request: function(url, options, callback) {
                var opts = options || {};
                var cb = typeof options === 'function' ? options : callback;
                var method = String(opts.method || 'get').toUpperCase();
                var headers = Object.assign({}, opts.headers || {});
                var bodyStr = '';
                if (opts.body !== undefined && opts.body !== null) {
                    if (typeof opts.body === 'string') bodyStr = opts.body;
                    else {
                        bodyStr = JSON.stringify(opts.body);
                        if (!headers['Content-Type'] && !headers['content-type']) headers['Content-Type'] = 'application/json';
                    }
                } else if (opts.form && typeof opts.form === 'object') {
                    bodyStr = Object.keys(opts.form).map(function(k){ return encodeURIComponent(k) + '=' + encodeURIComponent(String(opts.form[k])); }).join('&');
                    if (!headers['Content-Type'] && !headers['content-type']) headers['Content-Type'] = 'application/x-www-form-urlencoded';
                }
                var timeout = opts.timeout ? Math.min(Math.max(Number(opts.timeout) / 1000, 2), 12) : 9;
                var raw = __lxNativeHTTP(String(url), method, headers, bodyStr, timeout);
                var status = Number(raw.status || 0);
                var txt = String(raw.text || '');
                var parsedBody = txt;
                if (txt && (txt[0] === '{' || txt[0] === '[')) {
                    try { parsedBody = JSON.parse(txt); } catch(e) {}
                }
                var err = status === 0 ? new Error(raw.error || 'Network error') : null;
                var resp = { statusCode: status, statusMessage: String(status), headers: raw.headers || {}, body: parsedBody, raw: txt };
                if (typeof cb === 'function') {
                    try { cb(err, resp, parsedBody); } catch(e) {}
                }
                return function cancel() {};
            },
            utils: {
                buffer: {
                    from: function(str, enc) {
                        var e = String(enc || 'utf8').toLowerCase();
                        if (e === 'base64') return { _b64: String(str) };
                        return { _b64: __lxUTF8ToB64(String(str || '')) };
                    },
                    bufToString: function(buf, enc) {
                        var b64 = (buf && buf._b64) ? buf._b64 : String(buf || '');
                        var e = String(enc || 'utf8').toLowerCase();
                        if (e === 'base64') return b64;
                        return __lxB64ToUTF8(b64);
                    }
                },
                crypto: {
                    md5: function(s) { return __lxMD5(String(s || '')); },
                    randomBytes: function(n) { return { _b64: __lxRandomBytesB64(Number(n) || 0) }; },
                    aesEncrypt: function(buf, mode, key, iv) {
                        var m = String(mode || 'aes-128-cbc'), k = key, i = iv;
                        if (typeof mode === 'string' && !/aes|cbc|ecb/i.test(mode) && arguments.length >= 3) {
                            m = 'aes-128-cbc'; k = mode; i = key;
                        }
                        return { _b64: __lxAESCryptB64('encrypt', __toB64Arg(buf), m, __toRawStrArg(k), __toRawStrArg(i || ''), 'pkcs7') };
                    },
                    aesDecrypt: function(buf, mode, key, iv) {
                        var m = String(mode || 'aes-128-cbc'), k = key, i = iv;
                        if (typeof mode === 'string' && !/aes|cbc|ecb/i.test(mode) && arguments.length >= 3) {
                            m = 'aes-128-cbc'; k = mode; i = key;
                        }
                        return { _b64: __lxAESCryptB64('decrypt', __toB64Arg(buf), m, __toRawStrArg(k), __toRawStrArg(i || ''), 'pkcs7') };
                    },
                    rsaEncrypt: function(buf) { return buf; }
                },
                zlib: {
                    inflate: function(buf) { return Promise.resolve({ _b64: __lxZlibInflateB64(__toB64Arg(buf)) }); },
                    deflate: function(buf) { return Promise.resolve({ _b64: __lxZlibDeflateB64(__toB64Arg(buf)) }); }
                }
            }
        };
    })();
    """#
}

/// Shared multi-LX audio resolver pool with EWMA latency tracking & 5-minute dead cooldown.
actor LXAudioResolverPool {
    static let shared = LXAudioResolverPool()

    struct ResolverDescriptor: Sendable {
        var key: String
        var name: String
        var scriptURL: String
        var platforms: [String]
    }

    private struct HealthRecord {
        var ewmaMs: Double = 900
        var deadUntil: Date = .distantPast
    }

    private var health: [String: HealthRecord] = [:]

    /// Default verified LX resolvers hosted under `sources/meine/music/` as automatic fallback when user only installed NetEase/Deezer!
    private static let builtInFallbackResolvers: [ResolverDescriptor] = [
        ResolverDescriptor(key: "lx_meine_hifi", name: "LX · Meine Hi-Fi (Multi-Source)", scriptURL: "\(MeineMusicRepoIndex.defaultRawBaseURL)/lx_meine_hifi.js", platforms: ["wy", "tx", "kw", "kg", "mg"]),
        ResolverDescriptor(key: "lx_xinghai", name: "LX · XingHai (KuWo/NetEase)", scriptURL: "\(MeineMusicRepoIndex.defaultRawBaseURL)/lx_xinghai.js", platforms: ["kw", "wy"])
    ]

    func resolve(
        platform: String,
        musicInfo: [String: String],
        preferredQuality: MeineMusicQuality,
        installedUpstreams: [UpstreamDescriptor]
    ) async -> MeineResolvedAudioStream? {
        let plat = platform.lowercased()

        // Gather user-installed `.lx` resolvers first, then append verified defaults without duplicating keys
        var candidates: [ResolverDescriptor] = []
        var seenKeys: Set<String> = []
        for u in installedUpstreams where u.enabled && u.kind == .meineMusic {
            let eng = (u.config["engine"]?.string ?? "").lowercased()
            guard eng == "lx" else { continue }
            let key = u.config["key"]?.string ?? u.id
            guard let sURL = u.config["scriptURL"]?.string, !sURL.isEmpty else { continue }
            let plats = u.config["platforms"]?.array?.compactMap { $0.string?.lowercased() } ?? []
            if !plats.isEmpty && !plats.contains(plat) { continue }
            if seenKeys.insert(key).inserted {
                let displayName = u.name ?? u.config["name"]?.string ?? key
                candidates.append(ResolverDescriptor(key: key, name: displayName, scriptURL: sURL, platforms: plats))
            }
        }
        for def in Self.builtInFallbackResolvers where def.platforms.contains(plat) {
            if seenKeys.insert(def.key).inserted {
                candidates.append(def)
            }
        }

        let now = Date()
        let sorted = candidates.sorted { lhs, rhs in
            let lKey = "\(lhs.key)|\(plat)"
            let rKey = "\(rhs.key)|\(plat)"
            let lRec = health[lKey] ?? HealthRecord()
            let rRec = health[rKey] ?? HealthRecord()
            let lDead = lRec.deadUntil > now
            let rDead = rRec.deadUntil > now
            if lDead != rDead { return !lDead }
            return lRec.ewmaMs < rRec.ewmaMs
        }

        for resolver in sorted.prefix(4) {
            let hKey = "\(resolver.key)|\(plat)"
            if let rec = health[hKey], rec.deadUntil > Date() { continue }
            guard let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: resolver.scriptURL) else {
                markFailed(hKey)
                continue
            }
            let supported = await LXMusicJSRuntime.shared.supportedSources(key: resolver.key, script: loaded.script, scriptHash: loaded.sha256Hash)
            if !supported.isEmpty && supported[plat] == nil {
                continue
            }
            let allowedQ = Set(supported[plat] ?? ["128k", "320k", "flac", "flac24bit"])
            let chain = preferredQuality.lxFallbackChain.filter { allowedQ.contains($0) }
            let tryQualities = chain.isEmpty ? ["320k", "128k"] : chain

            let t0 = Date()
            for q in tryQualities {
                if let urlStr = await LXMusicJSRuntime.shared.resolveMusicURL(
                    key: resolver.key,
                    script: loaded.script,
                    scriptHash: loaded.sha256Hash,
                    source: plat,
                    musicInfo: musicInfo,
                    quality: q
                ), Self.looksPlayableAudioURL(urlStr) {
                    let elapsedMs = Date().timeIntervalSince(t0) * 1000.0
                    markHealthy(hKey, ms: elapsedMs)
                    let actualQ = MeineMusicQuality.fromBadgeOrLX(q)
                    let mime = urlStr.lowercased().contains(".flac") ? "audio/flac"
                        : (urlStr.lowercased().contains(".m4a") ? "audio/mp4" : "audio/mpeg")
                    return MeineResolvedAudioStream(
                        streamURL: urlStr,
                        headers: [:],
                        actualQuality: actualQ,
                        mimeHint: mime,
                        lyrics: nil,
                        isPreview: false,
                        providerName: resolver.name
                    )
                }
            }
            markFailed(hKey)
        }
        return nil
    }

    private func markHealthy(_ key: String, ms: Double) {
        var rec = health[key] ?? HealthRecord()
        rec.ewmaMs = rec.ewmaMs * 0.65 + ms * 0.35
        rec.deadUntil = .distantPast
        health[key] = rec
    }

    private func markFailed(_ key: String) {
        var rec = health[key] ?? HealthRecord()
        rec.deadUntil = Date().addingTimeInterval(300) // 5-minute cooldown
        health[key] = rec
    }

    private static func looksPlayableAudioURL(_ raw: String) -> Bool {
        let low = raw.lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://") else { return false }
        if low.contains("trial") && low.contains("error") { return false }
        return true
    }
}

// MARK: - Native Music & Lyrics Engines (SoundCloud, Audius, Deezer, NetEase, Paxsenix, Boidu, lrc.red, KuGou KRC)

enum MeineNativeMusicEngine {
    // MARK: SoundCloud (7-day cached reverse-chunk client_id + in-flight coalescing + auto-rotate on 401/403)
    private actor SoundCloudClientIDStore {
        static let shared = SoundCloudClientIDStore()
        private let udKey = "meine.soundcloud.client_id.v1"
        private let udTimeKey = "meine.soundcloud.client_id.ts.v1"
        private static let chromeUA = "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36"
        private static let assetScriptRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"https://a-v2\.sndcdn\.com/assets/[^\s"']+\.js"#)
        private static let clientIDRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"client_id\s*[:=]\s*["']([a-zA-Z0-9]{24,40})["']"#)
        private var cachedID: String?
        private var cachedAt: Date = .distantPast
        private var inFlightTask: Task<String?, Never>?

        func getClientID(forceRefresh: Bool = false) async -> String? {
            if !forceRefresh {
                if let cachedID, Date().timeIntervalSince(cachedAt) < 7 * 86400 {
                    return cachedID
                }
                if let saved = UserDefaults.standard.string(forKey: udKey),
                   !saved.isEmpty {
                    let ts = UserDefaults.standard.double(forKey: udTimeKey)
                    if ts > 0 && Date().timeIntervalSince1970 - ts < 7 * 86400 {
                        cachedID = saved
                        cachedAt = Date(timeIntervalSince1970: ts)
                        return saved
                    }
                }
            }
            if let existing = inFlightTask {
                return await existing.value
            }
            let scrapeTask = Task<String?, Never> {
                await Self.scrapeClientIDFromWeb()
            }
            inFlightTask = scrapeTask
            let fresh = await scrapeTask.value
            inFlightTask = nil
            if let fresh, !fresh.isEmpty {
                cachedID = fresh
                cachedAt = Date()
                UserDefaults.standard.set(fresh, forKey: udKey)
                UserDefaults.standard.set(cachedAt.timeIntervalSince1970, forKey: udTimeKey)
                return fresh
            }
            return cachedID
        }

        private static func scrapeClientIDFromWeb() async -> String? {
            guard let homeURL = URL(string: "https://soundcloud.com") else { return nil }
            var req = URLRequest(url: homeURL)
            req.timeoutInterval = 10
            req.setValue(chromeUA, forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            guard let (htmlData, _) = try? await MeineNetwork.apiSession.data(for: req),
                  let html = String(data: htmlData, encoding: .utf8) else { return nil }

            let matches = Self.assetScriptRegex?.matches(in: html, range: NSRange(html.startIndex..., in: html)) ?? []
            let scriptURLs = matches.compactMap { m -> String? in
                Range(m.range, in: html).map { String(html[$0]) }
            }
            let candidates = Array(scriptURLs.reversed().prefix(10))
            guard !candidates.isEmpty else { return nil }

            return await withTaskGroup(of: String?.self) { group in
                for jsURLStr in candidates {
                    group.addTask {
                        guard let u = URL(string: jsURLStr) else { return nil }
                        var jReq = URLRequest(url: u)
                        jReq.timeoutInterval = 8
                        jReq.setValue(Self.chromeUA, forHTTPHeaderField: "User-Agent")
                        MeineFastCDN.applyFastTransport(to: &jReq)
                        guard let (jData, _) = try? await MeineNetwork.apiSession.data(for: jReq),
                              !Task.isCancelled,
                              let js = String(data: jData, encoding: .utf8) else { return nil }
                        if let m = Self.clientIDRegex?.firstMatch(in: js, range: NSRange(js.startIndex..., in: js)),
                           m.numberOfRanges >= 2,
                           let r = Range(m.range(at: 1), in: js) {
                            return String(js[r])
                        }
                        return nil
                    }
                }
                while let hit = await group.next() {
                    if let cid = hit, !cid.isEmpty {
                        group.cancelAll()
                        return cid
                    }
                }
                return nil
            }
        }
    }

    static func mapSoundCloudTrackObject(_ trackObj: JSONValue) -> CatalogItem? {
        guard let idNum = trackObj["id"]?.stringified, !idNum.isEmpty,
              let title = trackObj["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return nil }
        // Strict Full-Track filter: reject SoundCloud Go+ 30s preview snips
        let policy = (trackObj["policy"]?.string ?? "").uppercased()
        let monetization = (trackObj["monetization_model"]?.string ?? "").uppercased()
        if policy == "SNIP" || policy == "BLOCK" || monetization == "SUB_HIGH_TIER" {
            return nil
        }
        if trackObj["streamable"]?.bool == false {
            return nil
        }
        let durationMs = trackObj["duration"]?.double ?? 0
        let fullDurationMs = trackObj["full_duration"]?.double ?? durationMs
        if fullDurationMs > 0 && durationMs > 0 && fullDurationMs > durationMs + 15_000 {
            return nil
        }
        let artist = trackObj["user"]?["username"]?.string ?? "SoundCloud"
        let rawArt = trackObj["artwork_url"]?.string ?? trackObj["user"]?["avatar_url"]?.string
        let art = rawArt?.replacingOccurrences(of: "-large.", with: "-t500x500.")
        let durSec = durationMs / 1000.0
        let transcodings = trackObj["media"]?["transcodings"]?.array ?? []
        var progressiveMP3: String?
        var hlsAACorMP3: String?
        for t in transcodings {
            if t["snipped"]?.bool == true { continue }
            let proto = (t["format"]?["protocol"]?.string ?? "").lowercased()
            let mime = (t["format"]?["mime_type"]?.string ?? "").lowercased()
            let u = t["url"]?.string ?? ""
            guard !u.isEmpty else { continue }
            if u.lowercased().contains("/preview/") { continue }
            // iOS AVPlayer cannot decode Ogg/Opus streams — filter out `audio/ogg` / `opus` transcodings!
            if mime.contains("ogg") || mime.contains("opus") { continue }
            if proto == "progressive" && progressiveMP3 == nil {
                progressiveMP3 = u
            } else if proto == "hls" && hlsAACorMP3 == nil {
                hlsAACorMP3 = u
            }
        }
        let transcodeTarget = progressiveMP3 ?? hlsAACorMP3 ?? ""
        guard !transcodeTarget.isEmpty else { return nil }
        let payload = MeineMusicTrackPayload(
            engine: .native,
            pluginKey: "soundcloud",
            scriptURL: nil,
            trackID: idNum,
            platform: "sc",
            title: title,
            artist: artist,
            album: nil,
            duration: durSec > 0 ? durSec : nil,
            artwork: art,
            extraURL: transcodeTarget,
            rawItemJSON: nil
        )
        let streamScheme = MeineMusicUpstreamEngine.buildTrackURL(payload)
        return CatalogItem(
            id: "sc_\(idNum)",
            title: title,
            subtitle: artist,
            kind: .music,
            symbol: "music.note",
            streamURL: streamScheme,
            coverURL: art,
            badge: progressiveMP3 != nil ? "SoundCloud · MP3" : "SoundCloud · HLS",
            duration: durSec > 0 ? durSec : nil,
            artist: artist,
            album: "SoundCloud",
            detailURL: streamScheme
        )
    }

    static func fetchSoundCloudCatalog(page: Int, query: String?) async -> [CatalogItem] {
        guard let cid = await SoundCloudClientIDStore.shared.getClientID() else { return [] }
        let limit = 25
        let offset = max(0, (page - 1) * limit)
        let trimmedQuery = query?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        // Direct search path (or page > 1 browse fallback)
        if !trimmedQuery.isEmpty {
            var comps = URLComponents(string: "https://api-v2.soundcloud.com/search/tracks")
            comps?.queryItems = [
                URLQueryItem(name: "q", value: trimmedQuery),
                URLQueryItem(name: "client_id", value: cid),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            guard let urlStr = comps?.url?.absoluteString,
                  let data = await fetchWithSoundCloudRetry(urlStr: urlStr),
                  let root = JSONValue.decodeFast(from: data) else { return [] }
            let rows = root["collection"]?.array ?? []
            return rows.compactMap { mapSoundCloudTrackObject($0["track"] ?? $0) }
        }

        // Home browse: SoundCloud retired `/charts` (404) — use `/mixed-selections` + hydrate stub track IDs via `/tracks?ids=`
        if page <= 1 {
            var comps = URLComponents(string: "https://api-v2.soundcloud.com/mixed-selections")
            comps?.queryItems = [
                URLQueryItem(name: "client_id", value: cid),
                URLQueryItem(name: "limit", value: "12")
            ]
            if let urlStr = comps?.url?.absoluteString,
               let data = await fetchWithSoundCloudRetry(urlStr: urlStr),
               let root = JSONValue.decodeFast(from: data) {
                var hydrated: [CatalogItem] = []
                var seenIDs: Set<String> = []
                var stubIDs: [String] = []
                for selection in root["collection"]?.array ?? [] {
                    for playlist in selection["items"]?["collection"]?.array ?? [] {
                        for track in playlist["tracks"]?.array ?? [] {
                            guard let tid = track["id"]?.stringified, !tid.isEmpty, seenIDs.insert(tid).inserted else { continue }
                            if let item = mapSoundCloudTrackObject(track) {
                                hydrated.append(item)
                            } else if stubIDs.count < 35 {
                                stubIDs.append(tid)
                            }
                            if hydrated.count >= limit { break }
                        }
                        if hydrated.count >= limit { break }
                    }
                    if hydrated.count >= limit { break }
                }
                if hydrated.count < limit && !stubIDs.isEmpty {
                    let batch = stubIDs.prefix(30).joined(separator: ",")
                    var hydComps = URLComponents(string: "https://api-v2.soundcloud.com/tracks")
                    hydComps?.queryItems = [
                        URLQueryItem(name: "ids", value: batch),
                        URLQueryItem(name: "client_id", value: cid)
                    ]
                    if let hydURL = hydComps?.url?.absoluteString,
                       let hydData = await fetchWithSoundCloudRetry(urlStr: hydURL),
                       let arr = JSONValue.decodeFast(from: hydData)?.array {
                        for row in arr {
                            if let item = mapSoundCloudTrackObject(row) {
                                hydrated.append(item)
                                if hydrated.count >= limit { break }
                            }
                        }
                    }
                }
                if !hydrated.isEmpty {
                    return hydrated
                }
            }
        }

        // Page 2+ or fallback if mixed-selections returns empty: curated trending search query
        let fallbackTerms = ["trending hits", "chill lofi beats", "electronic pop", "vietnam remix"]
        let term = fallbackTerms[max(0, page - 1) % fallbackTerms.count]
        var fbComps = URLComponents(string: "https://api-v2.soundcloud.com/search/tracks")
        fbComps?.queryItems = [
            URLQueryItem(name: "q", value: term),
            URLQueryItem(name: "client_id", value: cid),
            URLQueryItem(name: "limit", value: String(limit)),
            URLQueryItem(name: "offset", value: String(offset))
        ]
        guard let fbURL = fbComps?.url?.absoluteString,
              let fbData = await fetchWithSoundCloudRetry(urlStr: fbURL),
              let fbRoot = JSONValue.decodeFast(from: fbData) else { return [] }
        return (fbRoot["collection"]?.array ?? []).compactMap { mapSoundCloudTrackObject($0["track"] ?? $0) }
    }

    static func resolveSoundCloudStream(transcodeURL: String) async -> MeineResolvedAudioStream? {
        guard !transcodeURL.isEmpty,
              !transcodeURL.lowercased().contains("/preview/"),
              let cid = await SoundCloudClientIDStore.shared.getClientID() else { return nil }
        let sep = transcodeURL.contains("?") ? "&" : "?"
        let full = "\(transcodeURL)\(sep)client_id=\(cid)"
        guard let data = await fetchWithSoundCloudRetry(urlStr: full),
              let url = JSONValue.decodeFast(from: data)?["url"]?.string,
              url.hasPrefix("http"),
              !url.lowercased().contains("/preview/") else { return nil }
        let isHLS = url.lowercased().contains(".m3u8")
        return MeineResolvedAudioStream(
            streamURL: url,
            headers: [:],
            actualQuality: .high320,
            mimeHint: isHLS ? nil : "audio/mpeg",
            lyrics: nil,
            isPreview: false,
            providerName: "SoundCloud"
        )
    }

    private static func fetchWithSoundCloudRetry(urlStr: String) async -> Data? {
        guard let url = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) else { return nil }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(code) { return data }
        if code == 401 || code == 403, let newCID = await SoundCloudClientIDStore.shared.getClientID(forceRefresh: true) {
            if var comps = URLComponents(string: urlStr) {
                var items = (comps.queryItems ?? []).filter { $0.name != "client_id" }
                items.append(URLQueryItem(name: "client_id", value: newCID))
                comps.queryItems = items
                if let retryURL = comps.url {
                    var r2 = URLRequest(url: retryURL)
                    r2.timeoutInterval = 12
                    r2.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    if let (d2, resp2) = try? await MeineNetwork.apiSession.data(for: r2),
                       (200..<300).contains((resp2 as? HTTPURLResponse)?.statusCode ?? 0) {
                        return d2
                    }
                }
            }
        }
        return nil
    }

    // MARK: Audius Hi-Fi (320kbps MP3 direct streaming)
    private actor AudiusHostCache {
        static let shared = AudiusHostCache()
        private var host: String?
        private var fetchedAt: Date = .distantPast

        func discoveryHost() async -> String {
            if let host, Date().timeIntervalSince(fetchedAt) < 1800 { return host }
            if let url = URL(string: "https://api.audius.co"),
               let (data, _) = try? await MeineNetwork.apiSession.data(from: url),
               let arr = JSONValue.decodeFast(from: data)?["data"]?.array,
               let first = arr.first?.string, first.hasPrefix("http") {
                host = first.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                fetchedAt = Date()
                return host!
            }
            return "https://discoveryprovider.audius.co"
        }
    }

    static func fetchAudiusCatalog(page: Int, query: String?) async -> [CatalogItem] {
        let host = await AudiusHostCache.shared.discoveryHost()
        let limit = 25
        let offset = max(0, (page - 1) * limit)
        let targetURL: URL?
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var comps = URLComponents(string: "\(host)/v1/tracks/search")
            comps?.queryItems = [
                URLQueryItem(name: "query", value: query.trimmingCharacters(in: .whitespacesAndNewlines)),
                URLQueryItem(name: "app_name", value: "Meine"),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            targetURL = comps?.url
        } else {
            var comps = URLComponents(string: "\(host)/v1/tracks/trending")
            comps?.queryItems = [
                URLQueryItem(name: "app_name", value: "Meine"),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "offset", value: String(offset))
            ]
            targetURL = comps?.url
        }
        guard let url = targetURL,
              let (data, resp) = try? await MeineNetwork.apiSession.data(from: url),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let rows = JSONValue.decodeFast(from: data)?["data"]?.array else { return [] }

        return rows.compactMap { row -> CatalogItem? in
            guard let id = row["id"]?.string, !id.isEmpty,
                  let title = row["title"]?.string, !title.isEmpty else { return nil }
            let artist = row["user"]?["name"]?.string ?? row["user"]?["handle"]?.string ?? "Audius"
            let art = row["artwork"]?["480x480"]?.string ?? row["artwork"]?["150x150"]?.string
            let dur = row["duration"]?.double
            let streamDirect = "\(host)/v1/tracks/\(id)/stream?app_name=Meine"
            let payload = MeineMusicTrackPayload(
                engine: .native,
                pluginKey: "audius",
                scriptURL: nil,
                trackID: id,
                platform: "audius",
                title: title,
                artist: artist,
                album: nil,
                duration: dur,
                artwork: art,
                extraURL: streamDirect,
                rawItemJSON: nil
            )
            let scheme = MeineMusicUpstreamEngine.buildTrackURL(payload)
            return CatalogItem(
                id: "audius_\(id)",
                title: title,
                subtitle: artist,
                kind: .music,
                symbol: "music.note",
                streamURL: scheme,
                coverURL: art,
                badge: "Audius · 320k",
                duration: dur,
                artist: artist,
                album: "Audius",
                detailURL: scheme
            )
        }
    }

    // MARK: Deezer Charts & Search (Cross-Matched Full Track -> Fresh 30s Preview fallback)
    static func fetchDeezerCatalog(page: Int, query: String?) async -> [CatalogItem] {
        let limit = 25
        let index = max(0, (page - 1) * limit)
        let targetURL: URL?
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            var comps = URLComponents(string: "https://api.deezer.com/search")
            comps?.queryItems = [
                URLQueryItem(name: "q", value: query.trimmingCharacters(in: .whitespacesAndNewlines)),
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "index", value: String(index))
            ]
            targetURL = comps?.url
        } else {
            var comps = URLComponents(string: "https://api.deezer.com/chart/0/tracks")
            comps?.queryItems = [
                URLQueryItem(name: "limit", value: String(limit)),
                URLQueryItem(name: "index", value: String(index))
            ]
            targetURL = comps?.url
        }
        guard let url = targetURL,
              let (data, resp) = try? await MeineNetwork.apiSession.data(from: url),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let rows = JSONValue.decodeFast(from: data)?["data"]?.array else { return [] }

        return rows.compactMap { row -> CatalogItem? in
            guard let id = row["id"]?.stringified, !id.isEmpty,
                  let title = row["title"]?.string, !title.isEmpty else { return nil }
            let artist = row["artist"]?["name"]?.string ?? "Deezer"
            let album = row["album"]?["title"]?.string
            let art = row["album"]?["cover_big"]?.string ?? row["album"]?["cover_medium"]?.string
            let dur = row["duration"]?.double
            let preview = row["preview"]?.string
            let payload = MeineMusicTrackPayload(
                engine: .native,
                pluginKey: "deezer",
                scriptURL: nil,
                trackID: id,
                platform: "deezer",
                title: title,
                artist: artist,
                album: album,
                duration: dur,
                artwork: art,
                extraURL: preview,
                rawItemJSON: nil
            )
            let scheme = MeineMusicUpstreamEngine.buildTrackURL(payload)
            return CatalogItem(
                id: "deezer_\(id)",
                title: title,
                subtitle: artist,
                kind: .music,
                symbol: "music.note",
                streamURL: scheme,
                coverURL: art,
                badge: "Deezer",
                duration: dur,
                artist: artist,
                album: album,
                detailURL: scheme
            )
        }
    }

    static func resolveDeezerFullTrack(
        payload: MeineMusicTrackPayload,
        preferredQuality: MeineMusicQuality,
        installedUpstreams: [UpstreamDescriptor]
    ) async -> MeineResolvedAudioStream? {
        let q = "\(payload.title) \(payload.artist)".trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanQ = q.trimmingCharacters(in: .whitespacesAndNewlines)

        return await withTaskGroup(of: (priority: Int, stream: MeineResolvedAudioStream?).self) { group in
            // 1) Cross-match via NetEase + LX Resolver (highest hit-rate & lossless/320k fidelity with duration check ±6s)
            group.addTask {
                let neCandidates = await searchNetEaseRaw(query: q, limit: 6)
                guard !Task.isCancelled,
                      let matched = bestDurationMatch(
                          candidates: neCandidates.map { ($0.title, $0.artist, $0.duration, $0) },
                          targetTitle: payload.title,
                          targetArtist: payload.artist,
                          targetDuration: payload.duration
                      ) else { return (100, nil) }
                let resolved = await LXAudioResolverPool.shared.resolve(
                    platform: "wy",
                    musicInfo: ["songmid": matched.id, "id": matched.id, "name": matched.title, "singer": matched.artist],
                    preferredQuality: preferredQuality,
                    installedUpstreams: installedUpstreams
                )
                return (100, resolved)
            }

            // 1b) Cross-match via QQ Music / KuGou LX metadata search in parallel
            var remainingHighPriority = 1
            if !cleanQ.isEmpty {
                remainingHighPriority += 2
                for (lxPlat, prio) in [("tx", 90), ("kg", 85)] {
                    group.addTask {
                        let resolved = await LXAudioResolverPool.shared.resolve(
                            platform: lxPlat,
                            musicInfo: ["songmid": cleanQ, "id": cleanQ, "name": payload.title, "singer": payload.artist],
                            preferredQuality: preferredQuality,
                            installedUpstreams: installedUpstreams
                        )
                        return (prio, resolved)
                    }
                }
            }

            // 2) Cross-match via Audius 320k
            group.addTask {
                let audiusTracks = await fetchAudiusCatalog(page: 1, query: q)
                guard !Task.isCancelled,
                      let hit = bestDurationMatch(
                          candidates: audiusTracks.map { ($0.title, $0.artist ?? "", $0.duration, $0) },
                          targetTitle: payload.title,
                          targetArtist: payload.artist,
                          targetDuration: payload.duration
                      ),
                      let parsed = MeineMusicUpstreamEngine.parseTrackURL(hit.streamURL ?? ""),
                      let direct = parsed.extraURL, !direct.isEmpty else { return (70, nil) }
                return (70, MeineResolvedAudioStream(
                    streamURL: direct,
                    headers: [:],
                    actualQuality: .high320,
                    mimeHint: "audio/mpeg",
                    lyrics: nil,
                    isPreview: false,
                    providerName: "Audius Cross-Match"
                ))
            }

            // 3) Cross-match via SoundCloud (strict full-track only, never 30s previews)
            group.addTask {
                let scTracks = await fetchSoundCloudCatalog(page: 1, query: q)
                guard !Task.isCancelled,
                      let hit = bestDurationMatch(
                          candidates: scTracks.map { ($0.title, $0.artist ?? "", $0.duration, $0) },
                          targetTitle: payload.title,
                          targetArtist: payload.artist,
                          targetDuration: payload.duration
                      ),
                      let parsed = MeineMusicUpstreamEngine.parseTrackURL(hit.streamURL ?? ""),
                      let transcode = parsed.extraURL,
                      let scStream = await resolveSoundCloudStream(transcodeURL: transcode) else { return (60, nil) }
                return (60, scStream)
            }

            var best: (priority: Int, stream: MeineResolvedAudioStream)? = nil
            while let result = await group.next() {
                if result.priority >= 85 {
                    remainingHighPriority -= 1
                }
                if let stream = result.stream {
                    if best == nil || result.priority > best!.priority {
                        best = (result.priority, stream)
                    }
                    // NetEase + LX win immediately; otherwise return as soon as all high-priority LX legs have settled
                    if result.priority == 100 || remainingHighPriority <= 0 {
                        group.cancelAll()
                        return best?.stream
                    }
                } else if remainingHighPriority <= 0, let existingBest = best {
                    group.cancelAll()
                    return existingBest.stream
                }
            }
            // Never fall back to 30s Deezer preview clips — only full-length tracks are allowed.
            return best?.stream
        }
    }

    // MARK: NetEase Native (Search + Hot Chart + LX 320k/FLAC + Bilingual YRC+tlyric TTML)
    struct NetEaseRawSong: Sendable {
        var id: String
        var title: String
        var artist: String
        var album: String?
        var artwork: String?
        var duration: Double?
    }

    private static let formURLEncodeAllowed: CharacterSet = {
        var cs = CharacterSet.alphanumerics
        cs.insert(charactersIn: "-._~")
        return cs
    }()

    static func formURLEncoded(_ raw: String) -> String {
        raw.addingPercentEncoding(withAllowedCharacters: formURLEncodeAllowed) ?? raw
    }

    private static let topicSuffixRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\s*-\s*topic\s*$"#,
        options: [.caseInsensitive]
    )

    static func cleanArtistForLyrics(_ artist: String?) -> String {
        let trimmed = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let rx = topicSuffixRegex else { return trimmed }
        let range = NSRange(trimmed.startIndex..., in: trimmed)
        return rx.stringByReplacingMatches(in: trimmed, range: range, withTemplate: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func foldVietnameseDiacritics(_ text: String) -> String {
        text.folding(options: .diacriticInsensitive, locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "D")
    }

    static func primaryArtistForLyrics(_ artist: String?) -> String {
        let cleaned = cleanArtistForLyrics(artist)
        guard !cleaned.isEmpty else { return "" }
        if cleaned.count <= 4 { return cleaned }
        let replaced = cleaned.replacingOccurrences(of: " / ", with: ",")
        let first = replaced
            .components(separatedBy: CharacterSet(charactersIn: "&,×、;"))
            .first?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? cleaned
        return first.isEmpty ? cleaned : first
    }

    static func searchNetEaseRaw(query: String, limit: Int = 25, offset: Int = 0) async -> [NetEaseRawSong] {
        guard let url = URL(string: "https://music.163.com/api/cloudsearch/pc") else { return [] }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 10
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        let encoded = formURLEncoded(query)
        req.httpBody = "s=\(encoded)&type=1&offset=\(offset)&limit=\(limit)".data(using: .utf8)
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let songs = JSONValue.decodeFast(from: data)?["result"]?["songs"]?.array else { return [] }
        return songs.compactMap { row -> NetEaseRawSong? in
            guard let id = row["id"]?.stringified, !id.isEmpty,
                  let title = row["name"]?.string, !title.isEmpty else { return nil }
            let artistArr = row["ar"]?.array ?? row["artists"]?.array ?? []
            let artists = artistArr.compactMap { $0["name"]?.string }.joined(separator: ", ")
            let albumObj = row["al"] ?? row["album"]
            let album = albumObj?["name"]?.string
            let pic = albumObj?["picUrl"]?.string?.replacingOccurrences(of: "http://", with: "https://")
            let rawDur = row["dt"]?.double ?? row["duration"]?.double ?? 0
            let dur = rawDur / 1000.0
            return NetEaseRawSong(id: id, title: title, artist: artists.isEmpty ? "NetEase" : artists, album: album, artwork: pic, duration: dur > 0 ? dur : nil)
        }
    }

    static func fetchNetEaseCatalog(page: Int, query: String?) async -> [CatalogItem] {
        let songs: [NetEaseRawSong]
        if let query, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            songs = await searchNetEaseRaw(query: query, limit: 25, offset: max(0, (page - 1) * 25))
        } else {
            // NetEase Hot Chart (playlist id 3778678)
            guard let url = URL(string: "https://music.163.com/api/playlist/detail?id=3778678") else { return [] }
            var req = URLRequest(url: url)
            req.timeoutInterval = 10
            req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            if let (data, _) = try? await MeineNetwork.fetchLyricsData(for: req),
               let tracks = JSONValue.decodeFast(from: data)?["result"]?["tracks"]?.array {
                let start = max(0, (page - 1) * 25)
                let slice = tracks.dropFirst(start).prefix(25)
                songs = slice.compactMap { row -> NetEaseRawSong? in
                    guard let id = row["id"]?.stringified, !id.isEmpty,
                          let title = row["name"]?.string, !title.isEmpty else { return nil }
                    let artists = (row["artists"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
                    let album = row["album"]?["name"]?.string
                    let pic = row["album"]?["picUrl"]?.string?.replacingOccurrences(of: "http://", with: "https://")
                    let dur = (row["duration"]?.double ?? 0) / 1000.0
                    return NetEaseRawSong(id: id, title: title, artist: artists.isEmpty ? "NetEase" : artists, album: album, artwork: pic, duration: dur > 0 ? dur : nil)
                }
            } else {
                songs = []
            }
        }
        return songs.map { s in
            let payload = MeineMusicTrackPayload(
                engine: .native,
                pluginKey: "netease-native",
                scriptURL: nil,
                trackID: s.id,
                platform: "wy",
                title: s.title,
                artist: s.artist,
                album: s.album,
                duration: s.duration,
                artwork: s.artwork,
                extraURL: nil,
                rawItemJSON: nil
            )
            let scheme = MeineMusicUpstreamEngine.buildTrackURL(payload)
            return CatalogItem(
                id: "wy_\(s.id)",
                title: s.title,
                subtitle: s.artist,
                kind: .music,
                symbol: "music.note",
                streamURL: scheme,
                coverURL: s.artwork,
                badge: "NetEase · YRC",
                duration: s.duration,
                artist: s.artist,
                album: s.album,
                detailURL: scheme
            )
        }
    }

    // MARK: Fast Circuit Breaker for Lyrics APIs (0ms skip on 401/403/410/5xx or repeated timeouts; 404 = clean miss)
    final class LyricsEndpointCircuitBreaker: @unchecked Sendable {
        static let shared = LyricsEndpointCircuitBreaker()
        private struct State {
            var consecutiveFailures: Int = 0
            var openUntil: Date = .distantPast
        }
        private let lock = NSLock()
        private var states: [String: State] = [:]
        private let immediateHardStatusCodes: Set<Int> = [401, 402, 410]
        private let wafStatusCodes: Set<Int> = [403, 451]
        private let softCooldownSeconds: TimeInterval = 45
        private let hardCooldownSeconds: TimeInterval = 600

        func shouldAllow(_ key: String, now: Date = Date()) -> Bool {
            lock.lock()
            defer { lock.unlock() }
            guard let st = states[key] else { return true }
            return now >= st.openUntil
        }

        func recordHTTPStatus(_ statusCode: Int, for key: String, now: Date = Date()) {
            guard statusCode != 404 else { return }
            lock.lock()
            defer { lock.unlock() }
            if (200..<300).contains(statusCode) {
                states[key] = State(consecutiveFailures: 0, openUntil: .distantPast)
                return
            }
            var st = states[key] ?? State()
            st.consecutiveFailures += 1
            if immediateHardStatusCodes.contains(statusCode) {
                st.openUntil = now.addingTimeInterval(hardCooldownSeconds)
            } else if wafStatusCodes.contains(statusCode) {
                if st.consecutiveFailures >= 2 {
                    st.openUntil = now.addingTimeInterval(hardCooldownSeconds)
                }
            } else if statusCode >= 500 || statusCode == 429 {
                if st.consecutiveFailures >= 3 {
                    st.openUntil = now.addingTimeInterval(softCooldownSeconds)
                }
            }
            states[key] = st
        }

        func recordTransportFailure(for key: String, now: Date = Date()) {
            lock.lock()
            defer { lock.unlock() }
            var st = states[key] ?? State()
            st.consecutiveFailures += 1
            if st.consecutiveFailures >= 3 {
                st.openUntil = now.addingTimeInterval(softCooldownSeconds)
            }
            states[key] = st
        }

        func reset(for key: String) {
            lock.lock()
            states.removeValue(forKey: key)
            lock.unlock()
        }

        func resetAll() {
            lock.lock()
            states.removeAll()
            lock.unlock()
        }
    }

    /// Serializes requests to SimpMusic Lyrics API (max 1 concurrent call, min 350ms gap, 15s local backoff on HTTP 429).
    actor SimpMusicThrottle {
        static let shared = SimpMusicThrottle()
        private let minGap: TimeInterval = 0.35
        private let rateLimitBackoff: TimeInterval = 15.0
        private var isBusy: Bool = false
        private var waiters: [CheckedContinuation<Void, Never>] = []
        private var lastRequestEnd: Date = .distantPast
        private var backoffUntil: Date = .distantPast

        func acquire(now: Date = Date()) async -> Bool {
            if now < backoffUntil { return false }
            while isBusy {
                await withCheckedContinuation { cont in
                    waiters.append(cont)
                }
            }
            if Date() < backoffUntil {
                if !waiters.isEmpty {
                    let next = waiters.removeFirst()
                    next.resume()
                }
                return false
            }
            isBusy = true
            let elapsed = Date().timeIntervalSince(lastRequestEnd)
            if elapsed < minGap {
                let waitNs = UInt64((minGap - elapsed) * 1_000_000_000)
                try? await Task.sleep(nanoseconds: waitNs)
            }
            if Date() < backoffUntil || Task.isCancelled {
                release(hitRateLimit: false)
                return false
            }
            return true
        }

        func release(hitRateLimit: Bool) {
            let now = Date()
            lastRequestEnd = now
            if hitRateLimit {
                backoffUntil = now.addingTimeInterval(rateLimitBackoff)
            }
            isBusy = false
            if !waiters.isEmpty {
                let next = waiters.removeFirst()
                next.resume()
            }
        }
    }

    // MARK: LrcApi (`api.lrc.cx`) Official Apple Music Word-Synced Syllable TTML + Synced LRC Engine (Up to 4 Distinct Matches)
    static func fetchLrcCxAppleTTMLAndLRC(title: String, artist: String?, durationSec: Double? = nil) async -> MeineResolvedLyricCandidate? {
        await fetchLrcCxCandidates(title: title, artist: artist, durationSec: durationSec, maxResults: 1).first
    }

    static func fetchLrcCxCandidates(title: String, artist: String?, durationSec: Double? = nil, maxResults: Int = 4) async -> [MeineResolvedLyricCandidate] {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lrccx") else { return [] }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var comps = URLComponents(string: "https://api.lrc.cx/jsonapi") else { return [] }

        var q = [URLQueryItem(name: "title", value: cleanTitle)]
        if !cleanArtist.isEmpty {
            q.append(URLQueryItem(name: "artist", value: cleanArtist))
        }
        comps.queryItems = q
        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("Meine/5.62 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lrccx")
            return []
        }
        LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "lrccx")
        guard (200..<300).contains(http.statusCode),
              let rows = JSONValue.decodeFast(from: data)?.array,
              !rows.isEmpty else { return [] }

        struct RankedRow {
            var row: [String: JSONValue]
            var matchScore: Double
            var rankScore: Double
            var title: String
            var artist: String
        }
        var ranked: [RankedRow] = []
        for item in rows {
            guard let obj = item.object else { continue }
            let rTitle = (obj["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (obj["artist"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawDur = obj["duration"]?.double ?? 0
            let rDur: Double? = rawDur > 1000 ? (rawDur / 1000.0) : (rawDur > 0 ? rawDur : nil)
            guard !rTitle.isEmpty else { continue }
            guard let sc = strictLyricsTrackMatchScore(
                targetTitle: title,
                targetArtist: cleanArtist,
                targetDuration: durationSec,
                candidateTitle: rTitle,
                candidateArtist: rArtist,
                candidateDuration: rDur
            ) else { continue }
            let bonus: Double
            if let ttml = obj["lrc_ttml"]?.string, ttml.contains("<tt") {
                bonus = 6.0
            } else if let lrc = obj["lrc"]?.string, !lrc.isEmpty {
                bonus = 2.0
            } else {
                continue
            }
            ranked.append(RankedRow(row: obj, matchScore: sc, rankScore: sc + bonus, title: rTitle, artist: rArtist))
        }
        ranked.sort { $0.rankScore > $1.rankScore }

        let cap = max(1, maxResults)
        var out: [MeineResolvedLyricCandidate] = []
        var seenHashes: Set<String> = []
        for (idx, cand) in ranked.prefix(10).enumerated() {
            if out.count >= cap { break }
            let suffix = cand.artist.isEmpty ? "" : " — \(cand.artist)"
            let rowID = cand.row["id"]?.stringified ?? "\(idx)-\(StableHash.sha256Hex(of: cand.title + cand.artist).prefix(8))"
            if let rawTTML = cand.row["lrc_ttml"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               rawTTML.contains("<tt") && rawTTML.contains("<p") {
                let h = StableHash.sha256Hex(of: rawTTML)
                if seenHashes.insert(h).inserted {
                    let parsed = LyricParser.parseWithMode(rawTTML, formatHint: .ttml)
                    if parsed.syncMode != .unsynced,
                       LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
                       isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                        let wordSync = parsed.syncMode == .wordSynced
                        let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                        let baseLabel = wordSync ? "LrcApi · Apple TTML" : "LrcApi · TTML"
                        out.append(MeineResolvedLyricCandidate(
                            id: "lrccx-ttml:\(rowID)",
                            provider: "LrcApi",
                            label: idx == 0 ? "\(baseLabel)\(suffix)" : "\(baseLabel) · \(cand.title)\(suffix)",
                            formatRaw: "ttml",
                            text: rawTTML,
                            isWordSynced: wordSync,
                            hasTranslation: hasTrans,
                            priority: (wordSync ? 99 : 70) - min(idx, 3),
                            matchScore: cand.matchScore
                        ))
                    }
                }
            }
            if out.count >= cap { break }
            if let rawLRC = cand.row["lrc"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawLRC.isEmpty {
                let h = StableHash.sha256Hex(of: rawLRC)
                if seenHashes.insert(h).inserted {
                    let parsed = LyricParser.parseWithMode(rawLRC)
                    if parsed.syncMode != .unsynced,
                       LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
                       isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                        let wordSync = parsed.syncMode == .wordSynced
                        let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                        out.append(MeineResolvedLyricCandidate(
                            id: "lrccx-lrc:\(rowID)",
                            provider: "LrcApi",
                            label: "LrcApi · \(cand.title)\(suffix)",
                            formatRaw: parsed.format.rawValue,
                            text: rawLRC,
                            isWordSynced: wordSync,
                            hasTranslation: hasTrans,
                            priority: (wordSync ? 91 : 65) - min(idx, 3),
                            matchScore: cand.matchScore
                        ))
                    }
                }
            }
        }
        return out
    }

    static func searchLrcCxCatalog(query: String, limit: Int = 6) async -> [MeineResolvedLyricCandidate] {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lrccx") else { return [] }
        let cleanQ = stripTrackNoise(query)
        guard !cleanQ.isEmpty,
              var comps = URLComponents(string: "https://api.lrc.cx/jsonapi") else { return [] }
        let dashParts = cleanQ.components(separatedBy: " - ").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if dashParts.count >= 2 {
            comps.queryItems = [
                URLQueryItem(name: "title", value: dashParts[0]),
                URLQueryItem(name: "artist", value: cleanArtistForLyrics(dashParts.dropFirst().joined(separator: " ")))
            ]
        } else {
            comps.queryItems = [URLQueryItem(name: "title", value: cleanQ)]
        }
        guard let url = comps.url else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("Meine/5.62 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lrccx")
            return []
        }
        LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "lrccx")
        guard (200..<300).contains(http.statusCode),
              let rows = JSONValue.decodeFast(from: data)?.array else { return [] }
        var out: [MeineResolvedLyricCandidate] = []
        var seenHashes: Set<String> = []
        for (idx, item) in rows.enumerated() {
            if out.count >= limit { break }
            guard let obj = item.object else { continue }
            let rTitle = (obj["title"]?.string ?? cleanQ).trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (obj["artist"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let artistTag = rArtist.isEmpty ? "" : " — \(rArtist)"
            if let ttml = obj["lrc_ttml"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               ttml.contains("<tt") && ttml.contains("<p"),
               seenHashes.insert(StableHash.sha256Hex(of: ttml)).inserted {
                let parsed = LyricParser.parseWithMode(ttml, formatHint: .ttml)
                if !parsed.lines.isEmpty {
                    let wordSync = parsed.syncMode == .wordSynced
                    out.append(MeineResolvedLyricCandidate(
                        id: "lrccx-q-ttml:\(obj["id"]?.stringified ?? "\(idx)")",
                        provider: "LrcApi",
                        label: "Apple TTML · \(rTitle)\(artistTag)",
                        formatRaw: "ttml",
                        text: ttml,
                        isWordSynced: wordSync,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: wordSync ? 99 : 70
                    ))
                    continue
                }
            }
            if let lrc = obj["lrc"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !lrc.isEmpty,
               seenHashes.insert(StableHash.sha256Hex(of: lrc)).inserted {
                let parsed = LyricParser.parseWithMode(lrc)
                if !parsed.lines.isEmpty {
                    let wordSync = parsed.syncMode == .wordSynced
                    out.append(MeineResolvedLyricCandidate(
                        id: "lrccx-q-lrc:\(obj["id"]?.stringified ?? "\(idx)")",
                        provider: "LrcApi",
                        label: "LrcApi · \(rTitle)\(artistTag)",
                        formatRaw: parsed.format.rawValue,
                        text: lrc,
                        isWordSynced: wordSync,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: wordSync ? 90 : (parsed.isSynced ? 66 : 20)
                    ))
                }
            }
        }
        return out
    }

    static func fetchLyricsOvhPlain(title: String, artist: String?) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lyricsovh") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let primaryArtist = primaryArtistForLyrics(artist)
        guard !cleanTitle.isEmpty, !primaryArtist.isEmpty else { return nil }
        let encA = primaryArtist.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? primaryArtist
        let encT = cleanTitle.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? cleanTitle
        guard let url = URL(string: "https://api.lyrics.ovh/v1/\(encA)/\(encT)") else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("Meine/5.62 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lyricsovh")
            return nil
        }
        if http.statusCode != 404 {
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "lyricsovh")
        }
        guard (200..<300).contains(http.statusCode),
              let txt = JSONValue.decodeFast(from: data)?["lyrics"]?.string?
                .replacingOccurrences(of: "\r\n", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines),
              txt.count > 20 else { return nil }
        let parsed = LyricParser.parseWithMode(txt)
        guard isLyricsLanguageCompatible(targetTitle: title, targetArtist: primaryArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
            return nil
        }
        return MeineResolvedLyricCandidate(
            id: "lyricsovh:\(StableHash.sha256Hex(of: cleanTitle + primaryArtist).prefix(10))",
            provider: "Lyrics.ovh",
            label: "Lyrics.ovh",
            formatRaw: "plain",
            text: txt,
            isWordSynced: false,
            hasTranslation: false,
            priority: 22,
            matchScore: 76.0
        )
    }

    // MARK: Paxsenix Apple Music Syllable TTML (Strict Artist+Title+Duration Gate + Parallel VN/US Storefronts)
    static func fetchPaxsenixAppleTTML(title: String, artist: String?, duration: Double?) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("paxsenix") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let term = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"

        func searchITunesStorefront(_ country: String) async -> (id: String, score: Double)? {
            guard var comps = URLComponents(string: "https://itunes.apple.com/search") else { return nil }
            comps.queryItems = [
                URLQueryItem(name: "term", value: term),
                URLQueryItem(name: "media", value: "music"),
                URLQueryItem(name: "entity", value: "song"),
                URLQueryItem(name: "country", value: country),
                URLQueryItem(name: "limit", value: "10")
            ]
            guard let searchURL = comps.url else { return nil }
            var sReq = URLRequest(url: searchURL)
            sReq.timeoutInterval = 6.2
            guard let (sData, sResp) = try? await MeineNetwork.fetchLyricsData(for: sReq),
                  (200..<300).contains((sResp as? HTTPURLResponse)?.statusCode ?? 0),
                  let results = JSONValue.decodeFast(from: sData)?["results"]?.array,
                  !results.isEmpty else { return nil }
            var best: (id: String, score: Double)? = nil
            for row in results {
                guard let tid = row["trackId"]?.stringified, !tid.isEmpty,
                      let rTitle = row["trackName"]?.string else { continue }
                let rArtist = row["artistName"]?.string ?? ""
                let rDur = (row["trackTimeMillis"]?.double ?? 0) / 1000.0
                guard let score = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: rTitle,
                    candidateArtist: rArtist,
                    candidateDuration: rDur > 0 ? rDur : nil
                ) else { continue }
                if best == nil || score > best!.score {
                    best = (tid, score)
                }
            }
            return best
        }

        async let vnMatch = searchITunesStorefront("vn")
        async let usMatch = searchITunesStorefront("us")
        let candidates = [await vnMatch, await usMatch].compactMap { $0 }
        guard let best = candidates.max(by: { $0.score < $1.score }) else { return nil }

        // Fetch Apple Music Syllable Lyrics from Paxsenix (with 1 fast retry on transient 503 "Lyrics service busy")
        guard let pURL = URL(string: "https://lyrics.paxsenix.org/apple-music/lyrics?id=\(best.id)") else { return nil }
        var pData: Data? = nil
        var pStatus: Int = 0
        for attempt in 0..<2 {
            var req = URLRequest(url: pURL)
            req.timeoutInterval = 6.2
            req.setValue("MeineiOS/5.56", forHTTPHeaderField: "User-Agent")
            guard let (d, r) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = r as? HTTPURLResponse else {
                if attempt == 1 {
                    LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "paxsenix")
                }
                continue
            }
            pData = d
            pStatus = http.statusCode
            if pStatus == 503 || pStatus == 429 {
                if attempt == 0 {
                    try? await Task.sleep(nanoseconds: 450_000_000)
                    continue
                }
                // Do not trip a 10-minute circuit-breaker ban on transient Paxsenix busy 503s
                return nil
            }
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(pStatus, for: "paxsenix")
            break
        }
        guard (200..<300).contains(pStatus),
              let validData = pData,
              let converted = convertPaxsenixJSONToTTML(validData) else { return nil }

        // Validate converted synced timeline & language compatibility against actual track before returning!
        let parsed = LyricParser.parseWithMode(converted.ttml, formatHint: converted.isSynced ? .ttml : .plain)
        guard !parsed.lines.isEmpty,
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) else { return nil }
        if converted.isSynced {
            guard LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration) else {
                return nil
            }
            let trueWordSync = parsed.syncMode == .wordSynced && converted.isWordSynced
            let trueSynced = parsed.syncMode != .unsynced
            if !trueSynced {
                let plainOnly = parsed.lines.map(\.text).joined(separator: "\n")
                return MeineResolvedLyricCandidate(
                    id: "paxsenix-plain:\(best.id)",
                    provider: "Paxsenix",
                    label: "Apple Music · Văn bản (chưa đồng bộ)",
                    formatRaw: "plain",
                    text: plainOnly,
                    isWordSynced: false,
                    hasTranslation: false,
                    priority: 15,
                    matchScore: best.score
                )
            }
            return MeineResolvedLyricCandidate(
                id: "paxsenix:\(best.id)",
                provider: "Paxsenix",
                label: trueWordSync ? "Apple Music · Từng chữ (TTML)" : "Apple Music · Theo câu (TTML)",
                formatRaw: "ttml",
                text: converted.ttml,
                isWordSynced: trueWordSync,
                hasTranslation: false,
                priority: trueWordSync ? 100 : 72,
                matchScore: best.score
            )
        }

        // Static / unsynced Apple Music lyrics (`type: "None"` / all-zero timestamps): emit clean plain text
        // with low priority (15) so synced providers ALWAYS win and activeLine NEVER jumps to the last line at 00:00!
        return MeineResolvedLyricCandidate(
            id: "paxsenix-plain:\(best.id)",
            provider: "Paxsenix",
            label: "Apple Music · Văn bản (chưa đồng bộ)",
            formatRaw: "plain",
            text: converted.ttml,
            isWordSynced: false,
            hasTranslation: false,
            priority: 15,
            matchScore: best.score
        )
    }

    /// Converts Paxsenix `Syllable`, `Line`, or `None`/`Static` JSON payload (top-level `.object` OR `.array`)
    /// into strict XML-escaped TTML (or clean plain text when `type == "None"` or timestamps are all zero!).
    static func convertPaxsenixJSONToTTML(_ data: Data) -> (ttml: String, isWordSynced: Bool, isSynced: Bool)? {
        guard let decoded = JSONValue.decodeFast(from: data) else { return nil }
        let root: [String: JSONValue]
        let directArrayContent: [JSONValue]?
        if let obj = decoded.object {
            root = obj
            directArrayContent = nil
        } else if let arr = decoded.array, !arr.isEmpty {
            if let firstObj = arr.first?.object,
               (firstObj["content"] != nil || firstObj["ttml"] != nil || firstObj["ttmlContent"] != nil) {
                root = firstObj
                directArrayContent = nil
            } else {
                root = [:]
                directArrayContent = arr
            }
        } else {
            return nil
        }

        let typeStr = (root["type"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // 1) Raw Apple Music TTML string (`ttml` or `ttmlContent`) — validate real advancing timestamps!
        for rawKey in ["ttml", "ttmlContent"] {
            if let rawTTML = root[rawKey]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               rawTTML.contains("<tt") && rawTTML.contains("<p") {
                let parsed = LyricParser.parseWithMode(rawTTML, formatHint: .ttml)
                if !parsed.lines.isEmpty {
                    let synced = parsed.syncMode != .unsynced
                    if synced {
                        return (rawTTML, parsed.syncMode == .wordSynced, true)
                    } else {
                        let plain = parsed.lines.map(\.text).joined(separator: "\n")
                        return (plain, false, false)
                    }
                }
            }
        }

        guard let contentArr = directArrayContent ?? root["content"]?.array, !contentArr.isEmpty else {
            if let plain = root["plain"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !plain.isEmpty {
                return (plain, false, false)
            }
            return nil
        }

        // 2) Inspect actual timestamps in `contentArr` — Paxsenix returns `type: "None"` with ALL `timestamp: 0, endtime: 0`
        // for songs that only have static Apple Music lyrics!
        var distinctNonZeroLineStarts = Set<Int>()
        var maxTimestampMs: Double = 0
        var multiWordTimedLines = 0
        var plainLines: [String] = []

        for row in contentArr {
            let lineTs = row["timestamp"]?.double ?? 0
            let lineEnd = row["endtime"]?.double ?? 0
            if lineTs > 50 { distinctNonZeroLineStarts.insert(Int((lineTs / 250.0).rounded())) }
            maxTimestampMs = max(maxTimestampMs, lineTs, lineEnd)

            if let syllables = row["text"]?.array, !syllables.isEmpty {
                var joined = ""
                var sylTimes = Set<Int>()
                var minSyl = Double.greatestFiniteMagnitude
                var maxSyl: Double = 0
                for (idx, syl) in syllables.enumerated() {
                    let t = (syl["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !t.isEmpty else { continue }
                    let sMs = syl["timestamp"]?.double ?? lineTs
                    let eMs = syl["endtime"]?.double ?? lineEnd
                    maxTimestampMs = max(maxTimestampMs, sMs, eMs)
                    if sMs > 50 { sylTimes.insert(Int((sMs / 60.0).rounded())) }
                    minSyl = min(minSyl, sMs)
                    maxSyl = max(maxSyl, sMs)
                    let isPart = syl["part"]?.bool ?? false
                    joined += t
                    if !isPart && idx < syllables.count - 1 { joined += " " }
                }
                let trimmedLine = joined.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedLine.isEmpty { plainLines.append(trimmedLine) }
                if syllables.count >= 2 && sylTimes.count >= 2 && maxSyl > minSyl + 50 {
                    multiWordTimedLines += 1
                }
            } else if let plainLine = row["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !plainLine.isEmpty {
                plainLines.append(plainLine)
            }
        }

        let isDeclaredUnsynced = (typeStr == "none" || typeStr == "static" || typeStr == "plain" || typeStr == "unsynced")
        let minDistinctLines = contentArr.count == 1 ? 1 : 2
        let hasValidLineTiming = !isDeclaredUnsynced
            && distinctNonZeroLineStarts.count >= minDistinctLines
            && maxTimestampMs >= 1000
        if !hasValidLineTiming {
            let fallbackPlain = root["plain"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let finalPlain = (fallbackPlain?.isEmpty == false) ? fallbackPlain! : plainLines.joined(separator: "\n")
            guard !finalPlain.isEmpty else { return nil }
            return (finalPlain, false, false)
        }

        let minWordLines = contentArr.count == 1 ? 1 : 2
        let trueWordSynced = multiWordTimedLines >= minWordLines

        var linesXML: [String] = []
        for row in contentArr {
            let lineBeginMs = row["timestamp"]?.double ?? 0
            let rawEndMs = row["endtime"]?.double ?? 0
            let lineEndMs = rawEndMs > lineBeginMs ? rawEndMs : (lineBeginMs + 3500)
            let opposite = row["oppositeTurn"]?.bool ?? false
            let agentAttr = opposite ? " ttm:agent=\"v2\"" : " ttm:agent=\"v1\""
            let beginStr = formatTTMLTime(ms: lineBeginMs)
            let endStr = formatTTMLTime(ms: max(lineEndMs, lineBeginMs + 200))

            if let syllables = row["text"]?.array, !syllables.isEmpty {
                if trueWordSynced && syllables.count >= 2 {
                    var spans = ""
                    for (idx, syl) in syllables.enumerated() {
                        let wordText = xmlEscape(syl["text"]?.string ?? "")
                        guard !wordText.isEmpty else { continue }
                        let sMs = syl["timestamp"]?.double ?? lineBeginMs
                        let rawSEnd = syl["endtime"]?.double ?? 0
                        let eMs = rawSEnd > sMs ? rawSEnd : max(sMs + 150, lineEndMs)
                        let isPart = syl["part"]?.bool ?? false
                        spans += "<span begin=\"\(formatTTMLTime(ms: sMs))\" end=\"\(formatTTMLTime(ms: eMs))\">\(wordText)</span>"
                        if !isPart && idx < syllables.count - 1 {
                            spans += " "
                        }
                    }
                    if let bgArr = row["backgroundText"]?.array, !bgArr.isEmpty {
                        var bgSpans = ""
                        for (bIdx, bg) in bgArr.enumerated() {
                            let bTxt = xmlEscape(bg["text"]?.string ?? "")
                            guard !bTxt.isEmpty else { continue }
                            let bs = bg["timestamp"]?.double ?? lineBeginMs
                            let rawBEnd = bg["endtime"]?.double ?? 0
                            let be = rawBEnd > bs ? rawBEnd : max(bs + 150, lineEndMs)
                            let bPart = bg["part"]?.bool ?? false
                            bgSpans += "<span begin=\"\(formatTTMLTime(ms: bs))\" end=\"\(formatTTMLTime(ms: be))\">\(bTxt)</span>"
                            if !bPart && bIdx < bgArr.count - 1 { bgSpans += " " }
                        }
                        if !bgSpans.isEmpty {
                            spans += " <span ttm:role=\"x-bg\">\(bgSpans)</span>"
                        }
                    }
                    if !spans.isEmpty {
                        linesXML.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\"\(agentAttr)>\(spans)</p>")
                    }
                } else {
                    // Line-synced entry wrapped in 1-element `text` array: emit clean `<p>` without fake 1-word span!
                    let combinedText = syllables.enumerated().compactMap { idx, syl -> String? in
                        let t = (syl["text"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !t.isEmpty else { return nil }
                        let isPart = syl["part"]?.bool ?? false
                        return (!isPart && idx < syllables.count - 1) ? (t + " ") : t
                    }.joined().trimmingCharacters(in: .whitespacesAndNewlines)
                    if !combinedText.isEmpty {
                        linesXML.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\"\(agentAttr)>\(xmlEscape(combinedText))</p>")
                    }
                }
            } else if let plainLine = row["text"]?.string, !plainLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                linesXML.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\"\(agentAttr)>\(xmlEscape(plainLine))</p>")
            }
        }
        guard !linesXML.isEmpty else { return nil }
        let ttml = """
        <?xml version="1.0" encoding="UTF-8"?>
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <head>
            <metadata>
              <ttm:agent type="person" xml:id="v1"/>
              <ttm:agent type="person" xml:id="v2"/>
            </metadata>
          </head>
          <body>
            <div>
        \(linesXML.joined(separator: "\n"))
            </div>
          </body>
        </tt>
        """
        return (ttml, trueWordSynced, true)
    }

    // MARK: BetterLyrics / Boidu Apple Music TTML (401/404 = Clean Uncached Miss)
    static func fetchBoiduAppleTTML(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let endpoints: [(key: String, url: String, provider: String)] = [
            ("betterlyrics", "https://api.betterlyrics.org/getLyrics", "BetterLyrics"),
            ("boidu", "https://lyrics-api.boidu.dev/getLyrics", "Boidu")
        ]
        for ep in endpoints {
            guard LyricsEndpointCircuitBreaker.shared.shouldAllow(ep.key),
                  var comps = URLComponents(string: ep.url) else { continue }
            var q = [URLQueryItem(name: "s", value: cleanTitle)]
            if !cleanArtist.isEmpty {
                q.append(URLQueryItem(name: "a", value: cleanArtist))
            }
            if let duration, duration > 10 {
                q.append(URLQueryItem(name: "d", value: "\(Int(duration.rounded()))"))
            }
            comps.queryItems = q
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6.2
            req.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: ep.key)
                continue
            }
            if http.statusCode != 401 && http.statusCode != 404 {
                LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: ep.key)
            }
            guard (200..<300).contains(http.statusCode),
                  let root = JSONValue.decodeFast(from: data)?.object else { continue }

            let echoedTitle = root["title"]?.string ?? root["trackName"]?.string ?? root["name"]?.string ?? root["metadata"]?["title"]?.string
            let echoedArtist = root["artist"]?.string ?? root["artistName"]?.string ?? root["metadata"]?["artist"]?.string
            let echoedDur = root["duration"]?.double
                ?? ((root["durationMs"]?.double ?? 0) > 0 ? (root["durationMs"]!.double! / 1000.0) : nil)
                ?? parseLyricsDurationString(root["metadata"]?["totalDuration"]?.string)
            let echoedLang = root["language"]?.string ?? root["metadata"]?["language"]?.string
            var matchScore = 72.0 // Unverified-echo cap so verified exact-match providers win!
            if let echoedTitle, !echoedTitle.isEmpty {
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: echoedTitle,
                    candidateArtist: echoedArtist ?? "",
                    candidateDuration: echoedDur
                ) else { continue }
                matchScore = sc
            }

            if let rawText = (root["ttml"]?.string ?? root["ttmlContent"]?.string ?? root["lyrics"]?.string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !rawText.isEmpty {
                let hint: LyricFormat? = (rawText.contains("<tt") || rawText.contains("<p")) ? .ttml : nil
                let parsed = LyricParser.parseWithMode(rawText, formatHint: hint)
                guard parsed.syncMode != .unsynced,
                      LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                      isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: echoedLang) else {
                    continue
                }
                let wordSynced = parsed.syncMode == .wordSynced
                let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                return MeineResolvedLyricCandidate(
                    id: "\(ep.key):\(StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10))",
                    provider: ep.provider,
                    label: "\(ep.provider) · Apple",
                    formatRaw: parsed.format.rawValue,
                    text: rawText,
                    isWordSynced: wordSynced,
                    hasTranslation: hasTrans,
                    priority: wordSynced ? 94 : 66,
                    matchScore: matchScore
                )
            }
        }
        return nil
    }

    // MARK: BetterLyrics Portato (Decrypted QQ QRC) & Legato (KuGou LRC) — 401/404 = Clean Miss
    static func fetchBetterLyricsPortatoQRC(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let urls = [
            "https://api.betterlyrics.org/qq/getLyrics",
            "https://lyrics-api.boidu.dev/qq/getLyrics"
        ]
        for baseURL in urls {
            guard LyricsEndpointCircuitBreaker.shared.shouldAllow("portato"),
                  var comps = URLComponents(string: baseURL) else { return nil }
            var q = [URLQueryItem(name: "s", value: cleanTitle)]
            if !cleanArtist.isEmpty { q.append(URLQueryItem(name: "a", value: cleanArtist)) }
            if let duration, duration > 10 { q.append(URLQueryItem(name: "d", value: "\(Int(duration.rounded()))")) }
            comps.queryItems = q
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6.2
            req.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "portato")
                continue
            }
            if http.statusCode != 401 && http.statusCode != 404 {
                LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "portato")
            }
            guard (200..<300).contains(http.statusCode),
                  let root = JSONValue.decodeFast(from: data)?.object,
                  let raw = (root["lyrics"]?.string ?? root["qrc"]?.string ?? root["ttml"]?.string ?? root["lyric"]?.string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines),
                  !raw.isEmpty else { continue }
            var matchScore = 70.0
            if let echoedTitle = root["title"]?.string ?? root["song"]?.string ?? root["trackName"]?.string, !echoedTitle.isEmpty {
                let echoedArtist = root["artist"]?.string ?? root["singer"]?.string ?? ""
                let echoedDur = root["duration"]?.double ?? parseLyricsDurationString(root["totalDuration"]?.string)
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: echoedTitle,
                    candidateArtist: echoedArtist,
                    candidateDuration: echoedDur
                ) else { continue }
                matchScore = sc
            }
            let hint: LyricFormat = raw.contains("<tt") ? .ttml : .qrc
            let parsed = LyricParser.parseWithMode(raw, formatHint: hint)
            guard parsed.syncMode != .unsynced,
                  LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                  isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: root["language"]?.string) else {
                continue
            }
            let wordSynced = parsed.syncMode == .wordSynced
            return MeineResolvedLyricCandidate(
                id: "portato-qq:\(StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10))",
                provider: "Portato QQ",
                label: "Portato · QQ Music",
                formatRaw: parsed.format.rawValue,
                text: raw,
                isWordSynced: wordSynced,
                hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                priority: wordSynced ? 95 : 64,
                matchScore: matchScore
            )
        }
        return nil
    }

    static func fetchBetterLyricsLegatoLRC(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("legato") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var comps = URLComponents(string: "https://api.betterlyrics.org/kugou/getLyrics") else { return nil }
        var q = [URLQueryItem(name: "s", value: cleanTitle)]
        if !cleanArtist.isEmpty { q.append(URLQueryItem(name: "a", value: cleanArtist)) }
        if let duration, duration > 10 { q.append(URLQueryItem(name: "d", value: "\(Int(duration.rounded()))")) }
        comps.queryItems = q
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "legato")
            return nil
        }
        if http.statusCode != 401 && http.statusCode != 404 {
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "legato")
        }
        guard (200..<300).contains(http.statusCode),
              let root = JSONValue.decodeFast(from: data)?.object,
              let raw = (root["lyrics"]?.string ?? root["krc"]?.string ?? root["lyric"]?.string)?
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        var matchScore = 70.0
        if let echoedTitle = root["title"]?.string ?? root["song"]?.string ?? root["trackName"]?.string, !echoedTitle.isEmpty {
            let echoedArtist = root["artist"]?.string ?? root["singer"]?.string ?? ""
            let echoedDur = root["duration"]?.double ?? parseLyricsDurationString(root["totalDuration"]?.string)
            guard let sc = strictLyricsTrackMatchScore(
                targetTitle: title,
                targetArtist: cleanArtist,
                targetDuration: duration,
                candidateTitle: echoedTitle,
                candidateArtist: echoedArtist,
                candidateDuration: echoedDur
            ) else { return nil }
            matchScore = sc
        }
        let parsed = LyricParser.parseWithMode(raw)
        guard parsed.syncMode != .unsynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: root["language"]?.string) else {
            return nil
        }
        return MeineResolvedLyricCandidate(
            id: "legato-kg:\(StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10))",
            provider: "Legato KuGou",
            label: "Legato · KuGou",
            formatRaw: parsed.format.rawValue,
            text: raw,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
            priority: parsed.syncMode == .wordSynced ? 88 : 62,
            matchScore: matchScore
        )
    }

    // MARK: LyricsPlus / KPoe JSON (`lyricsplus.binimum.org` — Multi-Source Apple + LyricsPlus + Musixmatch + Spotify)
    static func fetchLyricsPlusKPoe(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lyricsplus") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let primaryArtist = primaryArtistForLyrics(artist)
        var artistAttempts: [String] = [cleanArtist]
        if !primaryArtist.isEmpty && primaryArtist.caseInsensitiveCompare(cleanArtist) != .orderedSame {
            artistAttempts.append(primaryArtist)
        }

        for attemptArtist in artistAttempts {
            guard var comps = URLComponents(string: "https://lyricsplus.binimum.org/v2/lyrics/get") else { return nil }
            var q = [
                URLQueryItem(name: "title", value: cleanTitle),
                URLQueryItem(name: "source", value: "apple,lyricsplus,musixmatch,spotify,musixmatch-word")
            ]
            if !attemptArtist.isEmpty { q.append(URLQueryItem(name: "artist", value: attemptArtist)) }
            if let duration, duration > 10 { q.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))")) }
            comps.queryItems = q
            guard let url = comps.url else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6.2
            req.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lyricsplus")
                return nil
            }
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "lyricsplus")
            guard (200..<300).contains(http.statusCode),
                  let rawJSON = TextEncodingDecoder.decode(data)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  rawJSON.hasPrefix("{") else {
                continue
            }

            // CRITICAL: Validate KPoe echoed metadata (title, artist, totalDuration, language) — catches wrong songs & cross-language remakes!
            let decoded = JSONValue.decodeFast(from: data)
            let metaObj = decoded?["metadata"]?.object
            let metaTitle = metaObj?["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let metaArtist = metaObj?["artist"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let metaLang = metaObj?["language"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
            let metaDur: Double? = metaObj?["duration"]?.double
                ?? parseLyricsDurationString(metaObj?["totalDuration"]?.string)
            var matchScore = 74.0
            if !metaTitle.isEmpty {
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: metaTitle,
                    candidateArtist: metaArtist,
                    candidateDuration: metaDur
                ) else {
                    continue
                }
                matchScore = sc
            }

            let parsed = LyricParser.parseWithMode(rawJSON)
            guard parsed.syncMode != .unsynced,
                  LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                  isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: metaLang) else {
                continue
            }
            let wordSynced = parsed.syncMode == .wordSynced
            let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
            let srcTag = (metaObj?["source"]?.string)?
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let displaySource = (srcTag?.isEmpty == false) ? srcTag! : "Apple"
            let titleTag = metaTitle.isEmpty ? "" : " · \(metaTitle)"
            return MeineResolvedLyricCandidate(
                id: "lyricsplus:\(StableHash.sha256Hex(of: cleanTitle + attemptArtist).prefix(10))",
                provider: "LyricsPlus",
                label: "LyricsPlus · \(displaySource)\(titleTag)",
                formatRaw: parsed.format.rawValue,
                text: rawJSON,
                isWordSynced: wordSynced,
                hasTranslation: hasTrans,
                priority: wordSynced ? 98 : 68,
                matchScore: matchScore
            )
        }
        return nil
    }

    // MARK: SimpMusic Lyrics API (Throttled: 1 concurrent, 350ms gap, 15s backoff on 429)
    static func fetchSimpMusicCandidates(title: String, artist: String?, duration: Double? = nil) async -> [MeineResolvedLyricCandidate] {
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var comps = URLComponents(string: "https://api-lyrics.simpmusic.org/v1/search") else { return [] }
        let qStr = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
        comps.queryItems = [
            URLQueryItem(name: "q", value: qStr),
            URLQueryItem(name: "limit", value: "10")
        ]
        guard let searchURL = comps.url else { return [] }

        func throttledGET(_ url: URL) async -> Data? {
            guard await SimpMusicThrottle.shared.acquire() else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6.2
            req.setValue("SimpMusicLyrics/1.0", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                await SimpMusicThrottle.shared.release(hitRateLimit: false)
                return nil
            }
            let hit429 = http.statusCode == 429
            await SimpMusicThrottle.shared.release(hitRateLimit: hit429)
            guard (200..<300).contains(http.statusCode) else { return nil }
            return data
        }

        guard let sData = await throttledGET(searchURL),
              let rows = JSONValue.decodeFast(from: sData)?["data"]?.array,
              !rows.isEmpty else { return [] }

        var ranked: [(videoId: String, title: String, artist: String, score: Double)] = []
        var seenVideoIDs: Set<String> = []
        for row in rows {
            guard let vid = row["videoId"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !vid.isEmpty,
                  seenVideoIDs.insert(vid).inserted else { continue }
            let rTitle = (row["songTitle"]?.string ?? row["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (row["artistName"]?.string ?? row["artist"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rDur = row["durationSeconds"]?.double ?? row["duration"]?.double
            guard !rTitle.isEmpty,
                  let sc = strictLyricsTrackMatchScore(
                      targetTitle: title,
                      targetArtist: cleanArtist,
                      targetDuration: duration,
                      candidateTitle: rTitle,
                      candidateArtist: rArtist,
                      candidateDuration: rDur
                  ) else { continue }
            ranked.append((vid, rTitle, rArtist, sc))
        }
        ranked.sort { $0.score > $1.score }
        guard !ranked.isEmpty else { return [] }

        var out: [MeineResolvedLyricCandidate] = []
        var seenHashes: Set<String> = []
        for (idx, match) in ranked.prefix(2).enumerated() {
            let encVID = match.videoId.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? match.videoId
            guard let detailURL = URL(string: "https://api-lyrics.simpmusic.org/v1/\(encVID)"),
                  let dData = await throttledGET(detailURL),
                  let root = JSONValue.decodeFast(from: dData)?["data"] else { continue }
            let detailObj = root.array?.first?.object ?? root.object
            guard let obj = detailObj else { continue }
            let artistTag = match.artist.isEmpty ? "" : " — \(match.artist)"

            if let rich = obj["richSyncLyrics"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rich.isEmpty,
               seenHashes.insert(StableHash.sha256Hex(of: rich)).inserted {
                let parsed = LyricParser.parseWithMode(rich)
                if parsed.isSynced
                    && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                    && isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                    let wordSynced = parsed.syncMode == .wordSynced
                    out.append(MeineResolvedLyricCandidate(
                        id: "simpmusic-rich:\(match.videoId)",
                        provider: "SimpMusic",
                        label: "SimpMusic · \(match.title)\(artistTag)",
                        formatRaw: parsed.format.rawValue,
                        text: rich,
                        isWordSynced: wordSynced,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: (wordSynced ? 96 : 68) - idx,
                        matchScore: match.score
                    ))
                }
            }
            if let synced = obj["syncedLyrics"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !synced.isEmpty,
               seenHashes.insert(StableHash.sha256Hex(of: synced)).inserted {
                let parsed = LyricParser.parseWithMode(synced)
                if parsed.isSynced
                    && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                    && isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                    let wordSynced = parsed.syncMode == .wordSynced
                    out.append(MeineResolvedLyricCandidate(
                        id: "simpmusic-lrc:\(match.videoId)",
                        provider: "SimpMusic",
                        label: "SimpMusic · \(match.title)\(artistTag)",
                        formatRaw: parsed.format.rawValue,
                        text: synced,
                        isWordSynced: wordSynced,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: (wordSynced ? 92 : 66) - idx,
                        matchScore: match.score
                    ))
                }
            }
        }
        return out
    }

    // MARK: AMLL TTML DB (`api.amll.dev`) — Hand-Timed Word TTML + Translation
    static func fetchAMLLTTML(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("amll") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var comps = URLComponents(string: "https://api.amll.dev/v1/lyrics/search") else { return nil }
        var q = [URLQueryItem(name: "musicName", value: cleanTitle)]
        if !cleanArtist.isEmpty { q.append(URLQueryItem(name: "artistName", value: cleanArtist)) }
        comps.queryItems = q
        guard let searchURL = comps.url else { return nil }
        var sReq = URLRequest(url: searchURL)
        sReq.timeoutInterval = 6.2
        sReq.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
        sReq.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (sData, sResp) = try? await MeineNetwork.fetchLyricsData(for: sReq),
              let sHTTP = sResp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "amll")
            return nil
        }
        LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(sHTTP.statusCode, for: "amll")
        guard (200..<300).contains(sHTTP.statusCode),
              let items = JSONValue.decodeFast(from: sData)?["data"]?["items"]?.array,
              !items.isEmpty else { return nil }

        var bestItem: (id: String, score: Double)? = nil
        for it in items {
            guard let id = it["id"]?.stringified, !id.isEmpty else { continue }
            let names = (it["musicNames"]?.array ?? []).compactMap(\.string)
            let artists = (it["artistNames"]?.array ?? []).compactMap(\.string).joined(separator: ", ")
            for n in names {
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: n,
                    candidateArtist: artists,
                    candidateDuration: nil
                ) else { continue }
                if bestItem == nil || sc > bestItem!.score {
                    bestItem = (id, sc)
                }
            }
        }
        guard let best = bestItem,
              var gComps = URLComponents(string: "https://api.amll.dev/v1/lyrics/get") else { return nil }
        gComps.queryItems = [
            URLQueryItem(name: "id", value: best.id),
            URLQueryItem(name: "format", value: "ttml")
        ]
        guard let gURL = gComps.url else { return nil }
        var gReq = URLRequest(url: gURL)
        gReq.timeoutInterval = 6.2
        gReq.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
        guard let (gData, gResp) = try? await MeineNetwork.fetchLyricsData(for: gReq),
              let gHTTP = gResp as? HTTPURLResponse,
              (200..<300).contains(gHTTP.statusCode) else { return nil }
        let rawTTML: String? = {
            if let fromJSON = JSONValue.decodeFast(from: gData)?["data"]?["lyrics"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !fromJSON.isEmpty {
                return fromJSON
            }
            if let raw = TextEncodingDecoder.decode(gData)?.trimmingCharacters(in: .whitespacesAndNewlines),
               raw.hasPrefix("<") {
                return raw
            }
            return nil
        }()
        guard let ttml = rawTTML else { return nil }
        let parsed = LyricParser.parseWithMode(ttml, formatHint: .ttml)
        guard parsed.isSynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) else {
            return nil
        }
        let wordSynced = parsed.syncMode == .wordSynced
        let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
        return MeineResolvedLyricCandidate(
            id: "amll:\(best.id)",
            provider: "AMLL TTML DB",
            label: "AMLL TTML DB",
            formatRaw: parsed.format.rawValue,
            text: ttml,
            isWordSynced: wordSynced,
            hasTranslation: hasTrans,
            priority: wordSynced ? (hasTrans ? 100 : 97) : 68,
            matchScore: best.score
        )
    }

    // MARK: Unison (`unison.betterlyrics.org`) — Requires ToS Attribution ("Lyrics from Unison")
    static func fetchUnisonLyrics(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("unison") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var comps = URLComponents(string: "https://unison.betterlyrics.org/lyrics") else { return nil }
        var q = [URLQueryItem(name: "song", value: cleanTitle)]
        if !cleanArtist.isEmpty { q.append(URLQueryItem(name: "artist", value: cleanArtist)) }
        if let duration, duration > 10 { q.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))")) }
        comps.queryItems = q
        guard let url = comps.url else { return nil }
        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("Meine/6.6.12 (iOS)", forHTTPHeaderField: "User-Agent")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "unison")
            return nil
        }
        LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "unison")
        guard (200..<300).contains(http.statusCode),
              let d = JSONValue.decodeFast(from: data)?["data"]?.object else { return nil }

        var matchScore = 72.0
        if let echoedSong = d["song"]?.string ?? d["title"]?.string, !echoedSong.isEmpty {
            let echoedArtist = d["artist"]?.string ?? ""
            guard let sc = strictLyricsTrackMatchScore(
                targetTitle: title,
                targetArtist: cleanArtist,
                targetDuration: duration,
                candidateTitle: echoedSong,
                candidateArtist: echoedArtist,
                candidateDuration: d["duration"]?.double
            ) else { return nil }
            matchScore = sc
        }

        guard let raw = (d["ttml"]?.string ?? d["lyrics"]?.string ?? d["content"]?.string ?? d["syncedLyrics"]?.string)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return nil }
        let hint: LyricFormat? = raw.contains("<tt") ? .ttml : nil
        let parsed = LyricParser.parseWithMode(raw, formatHint: hint)
        guard parsed.isSynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: d["language"]?.string) else {
            return nil
        }
        let submitter = (d["submitter"]?["displayName"]?.string ?? d["submitter"]?["name"]?.string)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let credit = (submitter?.isEmpty == false) ? "Lyrics from Unison · \(submitter!)" : "Lyrics from Unison"
        let wordSynced = parsed.syncMode == .wordSynced
        let itemID = d["id"]?.stringified ?? StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10).description
        return MeineResolvedLyricCandidate(
            id: "unison:\(itemID)",
            provider: credit,
            label: credit,
            formatRaw: parsed.format.rawValue,
            text: raw,
            isWordSynced: wordSynced,
            hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
            priority: wordSynced ? 95 : 65,
            matchScore: matchScore
        )
    }

    // MARK: Zing MP3 API v2 (Word-Synced Karaoke `sentences[].words[]` -> TTML + `.lrc` + AC Fallback)

    private actor ZingSessionCookieStore {
        static let shared = ZingSessionCookieStore()
        private var cookieHeader: String?
        private var expiresAt: Date = .distantPast

        func validCookieHeader(forceRefresh: Bool = false) async -> String? {
            if !forceRefresh, let cookieHeader, Date() < expiresAt {
                return cookieHeader
            }
            guard let homeURL = URL(string: "https://zingmp3.vn/") else { return nil }
            var req = URLRequest(url: homeURL)
            req.timeoutInterval = 5.0
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
            guard let (_, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                return nil
            }
            var pairs: [String: String] = [:]
            if let hdrs = http.allHeaderFields as? [String: String] {
                for c in HTTPCookie.cookies(withResponseHeaderFields: hdrs, for: homeURL) {
                    pairs[c.name] = c.value
                }
            }
            if let shared = HTTPCookieStorage.shared.cookies(for: homeURL) {
                for c in shared where pairs[c.name] == nil {
                    pairs[c.name] = c.value
                }
            }
            let joined = pairs.sorted(by: { $0.key < $1.key }).map { "\($0.key)=\($0.value)" }.joined(separator: "; ")
            guard !joined.isEmpty else { return nil }
            cookieHeader = joined
            expiresAt = Date().addingTimeInterval(20 * 60)
            return joined
        }

        func invalidate() {
            cookieHeader = nil
            expiresAt = .distantPast
        }
    }

    private static let zingAPIKey = "88265e23d4284f25963e6eedac8fbfa3"
    private static let zingSecretKey = "2aa2d1c561e809b267f3638c4a307aab"
    private static let zingVersion = "1.6.34"

    static func zingMP3SignedURL(path: String, params: [String: String], ctime: Int? = nil) -> URL? {
        let ts = ctime ?? Int(Date().timeIntervalSince1970)
        var allParams = params
        allParams["ctime"] = "\(ts)"
        allParams["version"] = zingVersion
        let sigKeyOrder = ["count", "ctime", "id", "page", "type", "version"]
        let sigInput = sigKeyOrder.compactMap { k -> String? in
            guard let v = allParams[k] else { return nil }
            return "\(k)=\(v)"
        }.joined()
        let sha = MusicCryptoBridge.sha256Hex(Data(sigInput.utf8))
        let sig = MusicCryptoBridge.hmacSHA512Hex(key: Data(zingSecretKey.utf8), data: Data((path + sha).utf8))
        allParams["apiKey"] = zingAPIKey
        allParams["sig"] = sig
        guard var comps = URLComponents(string: "https://zingmp3.vn\(path)") else { return nil }
        comps.queryItems = allParams.sorted(by: { $0.key < $1.key }).map { URLQueryItem(name: $0.key, value: $0.value) }
        return comps.url
    }

    /// Converts Zing MP3 `/api/v2/lyric/get/lyric` `sentences[].words[]` into standard Apple-style Word-Synced TTML.
    static func convertZingSentencesToTTML(_ sentences: [JSONValue]) -> String? {
        guard !sentences.isEmpty else { return nil }
        var linesXML: [String] = []
        linesXML.reserveCapacity(sentences.count)

        for sentence in sentences {
            guard let rawWords = sentence["words"]?.array, !rawWords.isEmpty else { continue }
            struct ZingWord {
                var startMs: Double
                var endMs: Double
                var text: String
            }
            var words: [ZingWord] = []
            words.reserveCapacity(rawWords.count)
            for w in rawWords {
                let txt = (w["data"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                guard !txt.isEmpty else { continue }
                let sMs = max(0, w["startTime"]?.double ?? 0)
                let eMs = max(0, w["endTime"]?.double ?? 0)
                words.append(ZingWord(startMs: sMs, endMs: eMs, text: txt))
            }
            guard !words.isEmpty else { continue }

            // Normalize degenerate zero-duration words (`endTime <= startTime`) using next word's start time.
            for idx in words.indices {
                if words[idx].endMs <= words[idx].startMs {
                    let nextStart = (idx + 1 < words.count) ? words[idx + 1].startMs : (words[idx].startMs + 320)
                    let fallbackEnd = nextStart > words[idx].startMs + 40 ? nextStart : (words[idx].startMs + 220)
                    words[idx].endMs = fallbackEnd
                }
            }

            let lineStartMs = words.first!.startMs
            let lineEndMs = max(lineStartMs + 200, words.map(\.endMs).max() ?? (lineStartMs + 2500))
            let beginStr = formatTTMLTime(ms: lineStartMs)
            let endStr = formatTTMLTime(ms: lineEndMs)

            if words.count >= 2 {
                var spans = ""
                for (idx, w) in words.enumerated() {
                    spans += "<span begin=\"\(formatTTMLTime(ms: w.startMs))\" end=\"\(formatTTMLTime(ms: w.endMs))\">\(xmlEscape(w.text))</span>"
                    if idx < words.count - 1 {
                        spans += " "
                    }
                }
                linesXML.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\" ttm:agent=\"v1\">\(spans)</p>")
            } else {
                linesXML.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\" ttm:agent=\"v1\">\(xmlEscape(words[0].text))</p>")
            }
        }

        guard linesXML.count >= 2 else { return nil }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xmlns:itunes="http://music.apple.com/lyric-ttml-internal" itunes:timing="Word">
          <head>
            <metadata>
              <ttm:agent type="person" xml:id="v1"/>
            </metadata>
          </head>
          <body>
            <div>
        \(linesXML.joined(separator: "\n"))
            </div>
          </body>
        </tt>
        """
    }

    static func fetchZingMP3Lyrics(title: String, artist: String?, duration: Double? = nil) async -> [MeineResolvedLyricCandidate] {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("zingmp3") else { return [] }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return [] }

        func zingV2Request(path: String, params: [String: String]) async -> JSONValue? {
            for attempt in 0..<2 {
                guard let cookie = await ZingSessionCookieStore.shared.validCookieHeader(forceRefresh: attempt == 1),
                      let url = zingMP3SignedURL(path: path, params: params) else {
                    return nil
                }
                var req = URLRequest(url: url)
                req.timeoutInterval = 5.0
                req.setValue("https://zingmp3.vn/", forHTTPHeaderField: "Referer")
                req.setValue("https://zingmp3.vn", forHTTPHeaderField: "Origin")
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue(cookie, forHTTPHeaderField: "Cookie")
                req.setValue("application/json", forHTTPHeaderField: "Accept")
                guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                      let http = resp as? HTTPURLResponse else {
                    if attempt == 1 {
                        LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "zingmp3")
                    }
                    continue
                }
                LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "zingmp3")
                guard (200..<300).contains(http.statusCode),
                      let decoded = JSONValue.decodeFast(from: data) else {
                    continue
                }
                let errCode = decoded["err"]?.int ?? 0
                if errCode == -201 || errCode == -1023 {
                    await ZingSessionCookieStore.shared.invalidate()
                    continue
                }
                return errCode == 0 ? decoded : nil
            }
            return nil
        }

        // 1) Signed Zing MP3 API v2 search (prefer full `title + primaryArtist`, then title-only if needed)
        let primaryArtist = primaryArtistForLyrics(artist)
        var searchQueries: [String] = []
        if !primaryArtist.isEmpty {
            searchQueries.append("\(cleanTitle) \(primaryArtist)")
        } else if !cleanArtist.isEmpty {
            searchQueries.append("\(cleanTitle) \(cleanArtist)")
        }
        if !searchQueries.contains(cleanTitle) {
            searchQueries.append(cleanTitle)
        }

        var rawSongs: [JSONValue] = []
        var seenSongIDs: Set<String> = []
        for qStr in searchQueries {
            if let searchJSON = await zingV2Request(path: "/api/v2/search", params: [
                "q": qStr,
                "type": "song",
                "page": "1",
                "count": "10"
            ]), let items = searchJSON["data"]?["items"]?.array {
                for item in items {
                    let eid = item["encodeId"]?.string ?? item["id"]?.stringified ?? ""
                    if !eid.isEmpty, seenSongIDs.insert(eid).inserted {
                        rawSongs.append(item)
                    }
                }
                if !rawSongs.isEmpty { break }
            }
        }

        struct ZingMatch {
            var id: String
            var title: String
            var artist: String
            var matchScore: Double
            var rankScore: Double
        }
        var ranked: [ZingMatch] = []
        for s in rawSongs {
            guard let eid = s["encodeId"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !eid.isEmpty else { continue }
            let rTitle = (s["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            // Crucial: read `artists[].name` FIRST because `artistsNames` is often `"Nhiều nghệ sĩ"` on collaborations (e.g. Bắc Bling)!
            let artistList = (s["artists"]?.array ?? []).compactMap { $0["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            let rArtist = artistList.isEmpty ? (s["artistsNames"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines) : artistList.joined(separator: ", ")
            let rDur = s["duration"]?.double
            let hasLyric = s["hasLyric"]?.bool ?? true
            guard !rTitle.isEmpty,
                  let sc = strictLyricsTrackMatchScore(
                      targetTitle: title,
                      targetArtist: cleanArtist,
                      targetDuration: duration,
                      candidateTitle: rTitle,
                      candidateArtist: rArtist,
                      candidateDuration: rDur
                  ) else { continue }
            var rankSc = sc
            if hasLyric { rankSc += 12.0 }
            if s["isOffical"]?.bool == true { rankSc += 6.0 }
            ranked.append(ZingMatch(id: eid, title: rTitle, artist: rArtist, matchScore: sc, rankScore: rankSc))
        }
        ranked.sort { $0.rankScore > $1.rankScore }
        let topV2 = Array(ranked.prefix(3))

        var v2Candidates: [MeineResolvedLyricCandidate] = []
        if !topV2.isEmpty {
            v2Candidates = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
                for (idx, match) in topV2.enumerated() {
                    group.addTask {
                        guard let lyrJSON = await zingV2Request(path: "/api/v2/lyric/get/lyric", params: ["id": match.id]),
                              let dataObj = lyrJSON["data"]?.object else {
                            return []
                        }
                        var items: [MeineResolvedLyricCandidate] = []
                        let artistTag = match.artist.isEmpty ? "" : " — \(match.artist)"

                        // Primary: True word-by-word karaoke TTML built from Zing `sentences[].words[]`
                        if let sentences = dataObj["sentences"]?.array,
                           let ttml = convertZingSentencesToTTML(sentences) {
                            let parsed = LyricParser.parseWithMode(ttml, formatHint: .ttml)
                            if parsed.isSynced
                                && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                                && isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                                let wordSync = parsed.syncMode == .wordSynced
                                items.append(MeineResolvedLyricCandidate(
                                    id: "zingmp3-word:\(match.id)",
                                    provider: "Zing MP3",
                                    label: wordSync
                                        ? "Zing MP3 · Karaoke từng chữ · \(match.title)\(artistTag)"
                                        : "Zing MP3 · \(match.title)\(artistTag)",
                                    formatRaw: "ttml",
                                    text: ttml,
                                    isWordSynced: wordSync,
                                    hasTranslation: false,
                                    priority: (wordSync ? 96 : 72) - idx,
                                    matchScore: match.matchScore
                                ))
                            }
                        }

                        // Secondary: Official Zing `.lrc` file (when karaoke sentences unavailable or as alternate line-synced option)
                        if items.isEmpty,
                           let fileURLStr = dataObj["file"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                           fileURLStr.hasPrefix("http"),
                           let lURL = URL(string: fileURLStr) {
                            var lReq = URLRequest(url: lURL)
                            lReq.timeoutInterval = 6.2
                            lReq.setValue("https://zingmp3.vn/", forHTTPHeaderField: "Referer")
                            lReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                            if let (lData, lResp) = try? await MeineNetwork.fetchLyricsData(for: lReq),
                               (200..<300).contains((lResp as? HTTPURLResponse)?.statusCode ?? 0),
                               let raw = TextEncodingDecoder.decode(lData)?.trimmingCharacters(in: .whitespacesAndNewlines),
                               !raw.isEmpty {
                                let parsed = LyricParser.parseWithMode(raw, formatHint: .lrc)
                                if parsed.isSynced
                                    && LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration)
                                    && isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) {
                                    items.append(MeineResolvedLyricCandidate(
                                        id: "zingmp3-lrc:\(match.id)",
                                        provider: "Zing MP3",
                                        label: "Zing MP3 · \(match.title)\(artistTag)",
                                        formatRaw: parsed.format.rawValue,
                                        text: raw,
                                        isWordSynced: parsed.syncMode == .wordSynced,
                                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                                        priority: (parsed.syncMode == .wordSynced ? 90 : 71) - idx,
                                        matchScore: match.matchScore
                                    ))
                                }
                            }
                        }
                        return items
                    }
                }
                var out: [MeineResolvedLyricCandidate] = []
                for await batch in group { out.append(contentsOf: batch) }
                return out
            }
        }
        if !v2Candidates.isEmpty {
            return v2Candidates
        }

        // 2) Fallback: `ac.zingmp3.vn` autocomplete `lyricLink` (when API v2 returns 0 matches)
        guard var acComps = URLComponents(string: "https://ac.zingmp3.vn/v1/web/ac-suggestions") else { return [] }
        acComps.queryItems = [URLQueryItem(name: "query", value: cleanTitle)]
        guard let acURL = acComps.url else { return [] }
        var acReq = URLRequest(url: acURL)
        acReq.timeoutInterval = 6.2
        acReq.setValue("https://zingmp3.vn/", forHTTPHeaderField: "Referer")
        acReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (acData, acResp) = try? await MeineNetwork.fetchLyricsData(for: acReq),
              (200..<300).contains((acResp as? HTTPURLResponse)?.statusCode ?? 0),
              let acItems = JSONValue.decodeFast(from: acData)?["data"]?["items"]?.array else { return [] }

        var acSongs: [JSONValue] = []
        for it in acItems {
            if let suggs = it["suggestions"]?.array {
                acSongs.append(contentsOf: suggs.filter { $0["type"]?.int == 1 })
            } else if it["type"]?.int == 1 {
                acSongs.append(it)
            }
        }
        var acRanked: [(id: String, title: String, artist: String, lyricLink: String, score: Double)] = []
        var seenLinks: Set<String> = []
        for s in acSongs {
            guard let link = s["lyricLink"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  link.hasPrefix("http"),
                  seenLinks.insert(link).inserted else { continue }
            let rTitle = (s["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (s["artists"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
            let rDur = s["duration"]?.double
            guard !rTitle.isEmpty,
                  let sc = strictLyricsTrackMatchScore(
                      targetTitle: title,
                      targetArtist: cleanArtist,
                      targetDuration: duration,
                      candidateTitle: rTitle,
                      candidateArtist: rArtist,
                      candidateDuration: rDur
                  ) else { continue }
            let sid = s["id"]?.stringified ?? StableHash.sha256Hex(of: link).prefix(8).description
            acRanked.append((sid, rTitle, rArtist, link, sc))
        }
        acRanked.sort { $0.score > $1.score }
        guard let bestAC = acRanked.first, let lURL = URL(string: bestAC.lyricLink) else { return [] }
        var lReq = URLRequest(url: lURL)
        lReq.timeoutInterval = 6.2
        lReq.setValue("https://zingmp3.vn/", forHTTPHeaderField: "Referer")
        lReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (lData, lResp) = try? await MeineNetwork.fetchLyricsData(for: lReq),
              (200..<300).contains((lResp as? HTTPURLResponse)?.statusCode ?? 0),
              let raw = TextEncodingDecoder.decode(lData)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !raw.isEmpty else { return [] }
        let parsed = LyricParser.parseWithMode(raw, formatHint: .lrc)
        guard parsed.isSynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: artist, parsedLines: parsed.lines, metadataLanguage: nil) else {
            return []
        }
        let artistTag = bestAC.artist.isEmpty ? "" : " — \(bestAC.artist)"
        return [MeineResolvedLyricCandidate(
            id: "zingmp3-ac:\(bestAC.id)",
            provider: "Zing MP3",
            label: "Zing MP3 · \(bestAC.title)\(artistTag)",
            formatRaw: parsed.format.rawValue,
            text: raw,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
            priority: parsed.syncMode == .wordSynced ? 90 : 69,
            matchScore: bestAC.score
        )]
    }

    // MARK: NhacCuaTui (`graph.nhaccuatui.com`) — Official Synced LRC + RC4 Decryption

    /// Decrypts NhacCuaTui hex-encoded RC4 `.lrc` payload (key defaults to `"Lyr1cjust4nct"`), or returns plain LRC directly.
    static func decryptNhacCuaTuiRC4Hex(_ rawText: String, key: String = "Lyr1cjust4nct") -> String? {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("[") || trimmed.contains("\n[0") || trimmed.contains("<tt") {
            return trimmed
        }
        let hexChars = trimmed.filter { !$0.isWhitespace }
        guard hexChars.count >= 16, hexChars.count % 2 == 0 else { return nil }
        var cipherBytes: [UInt8] = []
        cipherBytes.reserveCapacity(hexChars.count / 2)
        var idx = hexChars.startIndex
        while idx < hexChars.endIndex {
            let next = hexChars.index(idx, offsetBy: 2)
            guard let byte = UInt8(hexChars[idx..<next], radix: 16) else { return nil }
            cipherBytes.append(byte)
            idx = next
        }
        let keyBytes = Array((key.isEmpty ? "Lyr1cjust4nct" : key).utf8)
        guard !keyBytes.isEmpty else { return nil }
        var s = Array(0..<256).map(UInt8.init)
        var j = 0
        for i in 0..<256 {
            j = (j + Int(s[i]) + Int(keyBytes[i % keyBytes.count])) & 0xFF
            s.swapAt(i, j)
        }
        var out = Data(count: cipherBytes.count)
        var i = 0
        j = 0
        for k in cipherBytes.indices {
            i = (i + 1) & 0xFF
            j = (j + Int(s[i])) & 0xFF
            s.swapAt(i, j)
            let ks = s[(Int(s[i]) + Int(s[j])) & 0xFF]
            out[k] = cipherBytes[k] ^ ks
        }
        guard let decoded = TextEncodingDecoder.decode(out)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !decoded.isEmpty else { return nil }
        return decoded
    }

    static func fetchNhacCuaTuiLyrics(title: String, artist: String?, duration: Double? = nil) async -> [MeineResolvedLyricCandidate] {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("nhaccuatui") else { return [] }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return [] }

        let primaryArtist = primaryArtistForLyrics(artist)
        var queries: [String] = []
        if !primaryArtist.isEmpty {
            queries.append("\(cleanTitle) \(primaryArtist)")
        } else if !cleanArtist.isEmpty {
            queries.append("\(cleanTitle) \(cleanArtist)")
        }
        if !queries.contains(cleanTitle) {
            queries.append(cleanTitle)
        }

        func searchNCT(keyword: String) async -> [JSONValue] {
            guard var comps = URLComponents(string: "https://graph.nhaccuatui.com/api/v1/search/song") else { return [] }
            comps.queryItems = [
                URLQueryItem(name: "keyword", value: keyword),
                URLQueryItem(name: "pageindex", value: "1"),
                URLQueryItem(name: "pagesize", value: "8"),
                URLQueryItem(name: "correct", value: "false")
            ]
            guard let url = comps.url else { return [] }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 5.0
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("https://www.nhaccuatui.com", forHTTPHeaderField: "Origin")
            req.setValue("https://www.nhaccuatui.com/", forHTTPHeaderField: "Referer")
            let bodyObj: [String: Any] = ["keyword": keyword, "pageindex": 1, "pagesize": 8]
            req.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "nhaccuatui")
                return []
            }
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "nhaccuatui")
            guard (200..<300).contains(http.statusCode),
                  let root = JSONValue.decodeFast(from: data) else { return [] }
            if let arr = root["data"]?.array {
                return arr
            }
            if let songs = root["data"]?["songs"]?.array {
                return songs
            }
            if let items = root["data"]?["items"]?.array {
                return items
            }
            return []
        }

        var rawSongs: [JSONValue] = []
        var seenKeys: Set<String> = []
        for qStr in queries {
            let rows = await searchNCT(keyword: qStr)
            for row in rows {
                let k = (row["key"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                if !k.isEmpty, seenKeys.insert(k).inserted {
                    rawSongs.append(row)
                }
            }
            if !rawSongs.isEmpty { break }
        }
        guard !rawSongs.isEmpty else { return [] }

        struct NCTMatch {
            var key: String
            var title: String
            var artist: String
            var score: Double
        }
        var ranked: [NCTMatch] = []
        for row in rawSongs {
            guard let sKey = row["key"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !sKey.isEmpty else { continue }
            let rTitle = (row["name"]?.string ?? row["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let artistFromArr = (row["artists"]?.array ?? row["artist"]?.array ?? [])
                .compactMap { $0["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: ", ")
            let rArtist = artistFromArr.isEmpty
                ? (row["artistName"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                : artistFromArr
            let rDur = row["duration"]?.double
            guard !rTitle.isEmpty,
                  let sc = strictLyricsTrackMatchScore(
                      targetTitle: title,
                      targetArtist: cleanArtist,
                      targetDuration: duration,
                      candidateTitle: rTitle,
                      candidateArtist: rArtist,
                      candidateDuration: rDur
                  ) else { continue }
            ranked.append(NCTMatch(key: sKey, title: rTitle, artist: rArtist, score: sc))
        }
        ranked.sort { $0.score > $1.score }
        let topMatches = Array(ranked.prefix(2))
        guard !topMatches.isEmpty else { return [] }

        return await withTaskGroup(of: MeineResolvedLyricCandidate?.self) { group in
            for (idx, match) in topMatches.enumerated() {
                group.addTask {
                    guard var dComps = URLComponents(string: "https://graph.nhaccuatui.com/api/v1/song/lyric/detail") else { return nil }
                    dComps.queryItems = [URLQueryItem(name: "songKey", value: match.key)]
                    guard let dURL = dComps.url else { return nil }
                    var dReq = URLRequest(url: dURL)
                    dReq.timeoutInterval = 6.2
                    dReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    dReq.setValue("application/json", forHTTPHeaderField: "Accept")
                    dReq.setValue("https://www.nhaccuatui.com", forHTTPHeaderField: "Origin")
                    dReq.setValue("https://www.nhaccuatui.com/", forHTTPHeaderField: "Referer")
                    guard let (dData, dResp) = try? await MeineNetwork.fetchLyricsData(for: dReq),
                          (200..<300).contains((dResp as? HTTPURLResponse)?.statusCode ?? 0),
                          let dataObj = JSONValue.decodeFast(from: dData)?["data"]?.object else {
                        return nil
                    }

                    let decryptKey = (dataObj["keyDecryptLyric"]?.string ?? "Lyr1cjust4nct").trimmingCharacters(in: .whitespacesAndNewlines)
                    let candidateURLs = [
                        dataObj["karaokeLyric"]?.string,
                        dataObj["timedLyric"]?.string
                    ].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.hasPrefix("http") }

                    func fetchAndDecrypt(_ urlStr: String) async -> String? {
                        guard let lURL = URL(string: urlStr) else { return nil }
                        var lReq = URLRequest(url: lURL)
                        lReq.timeoutInterval = 6.2
                        lReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                        lReq.setValue("https://www.nhaccuatui.com/", forHTTPHeaderField: "Referer")
                        guard let (lData, lResp) = try? await MeineNetwork.fetchLyricsData(for: lReq),
                              (200..<300).contains((lResp as? HTTPURLResponse)?.statusCode ?? 0),
                              let raw = TextEncodingDecoder.decode(lData)?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !raw.isEmpty else { return nil }
                        return decryptNhacCuaTuiRC4Hex(raw, key: decryptKey)
                    }

                    var mainLyric: String? = nil
                    for urlStr in candidateURLs {
                        if let dec = await fetchAndDecrypt(urlStr) {
                            let testParsed = LyricParser.parseWithMode(dec)
                            if testParsed.isSynced {
                                mainLyric = dec
                                break
                            }
                        }
                    }
                    guard var finalText = mainLyric else { return nil }

                    // Optional bilingual translation LRC from NhacCuaTui if provided
                    if let transURL = dataObj["translationLyricUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       transURL.hasPrefix("http"),
                       let transDec = await fetchAndDecrypt(transURL),
                       transDec.contains("[0") {
                        finalText = "\(finalText)\n\(transDec)"
                    }

                    let parsed = LyricParser.parseWithMode(finalText)
                    guard parsed.isSynced,
                          LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                          isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
                        return nil
                    }
                    let wordSync = parsed.syncMode == .wordSynced
                    let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                    let artistTag = match.artist.isEmpty ? "" : " — \(match.artist)"
                    return MeineResolvedLyricCandidate(
                        id: "nhaccuatui:\(match.key)",
                        provider: "NhacCuaTui",
                        label: "NhacCuaTui · \(match.title)\(artistTag)",
                        formatRaw: parsed.format.rawValue,
                        text: finalText,
                        isWordSynced: wordSync,
                        hasTranslation: hasTrans,
                        priority: (wordSync ? 94 : 71) - idx,
                        matchScore: match.score
                    )
                }
            }
            var out: [MeineResolvedLyricCandidate] = []
            for await c in group {
                if let c { out.append(c) }
            }
            return out
        }
    }

    // MARK: Lyricify (`api.lyricify.app`) via Deezer ISRC — 403/404 = Clean Miss
    static func fetchLyricifyLyrics(title: String, artist: String?, duration: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lyricify") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty,
              var dzComps = URLComponents(string: "https://api.deezer.com/search") else { return nil }
        let qStr = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
        dzComps.queryItems = [
            URLQueryItem(name: "q", value: qStr),
            URLQueryItem(name: "limit", value: "5")
        ]
        guard let dzURL = dzComps.url else { return nil }
        var dzReq = URLRequest(url: dzURL)
        dzReq.timeoutInterval = 6.2
        guard let (dzData, dzResp) = try? await MeineNetwork.fetchLyricsData(for: dzReq),
              (200..<300).contains((dzResp as? HTTPURLResponse)?.statusCode ?? 0),
              let rows = JSONValue.decodeFast(from: dzData)?["data"]?.array,
              !rows.isEmpty else { return nil }

        var bestTrack: (id: String, score: Double)? = nil
        for row in rows {
            guard let tid = row["id"]?.stringified, !tid.isEmpty,
                  let rTitle = row["title"]?.string else { continue }
            let rArtist = row["artist"]?["name"]?.string ?? ""
            let rDur = row["duration"]?.double
            guard let sc = strictLyricsTrackMatchScore(
                targetTitle: title,
                targetArtist: cleanArtist,
                targetDuration: duration,
                candidateTitle: rTitle,
                candidateArtist: rArtist,
                candidateDuration: rDur
            ) else { continue }
            if bestTrack == nil || sc > bestTrack!.score {
                bestTrack = (tid, sc)
            }
        }
        guard let best = bestTrack,
              let trackURL = URL(string: "https://api.deezer.com/track/\(best.id)") else { return nil }
        var trReq = URLRequest(url: trackURL)
        trReq.timeoutInterval = 6.2
        guard let (trData, trResp) = try? await MeineNetwork.fetchLyricsData(for: trReq),
              (200..<300).contains((trResp as? HTTPURLResponse)?.statusCode ?? 0),
              let isrc = JSONValue.decodeFast(from: trData)?["isrc"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !isrc.isEmpty else { return nil }

        let b64ISRC = Data(isrc.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        let randUser = "m" + String(format: "%08d", Int.random(in: 0...99_999_999))
        guard var lComps = URLComponents(string: "https://api.lyricify.app/lyrics/get/mobile/new") else { return nil }
        lComps.queryItems = [
            URLQueryItem(name: "username", value: randUser),
            URLQueryItem(name: "isrc", value: b64ISRC)
        ]
        guard let lURL = lComps.url else { return nil }
        var lReq = URLRequest(url: lURL)
        lReq.timeoutInterval = 6.2
        lReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        lReq.setValue("application/json", forHTTPHeaderField: "Accept")
        guard let (lData, lResp) = try? await MeineNetwork.fetchLyricsData(for: lReq),
              let lHTTP = lResp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lyricify")
            return nil
        }
        if lHTTP.statusCode != 403 && lHTTP.statusCode != 404 {
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(lHTTP.statusCode, for: "lyricify")
        }
        guard (200..<300).contains(lHTTP.statusCode),
              let txt = JSONValue.decodeFast(from: lData)?["text"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !txt.isEmpty else { return nil }
        let parsed = LyricParser.parseWithMode(txt)
        guard parsed.isSynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
            return nil
        }
        return MeineResolvedLyricCandidate(
            id: "lyricify:\(isrc)",
            provider: "Lyricify",
            label: "Lyricify",
            formatRaw: parsed.format.rawValue,
            text: txt,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
            priority: parsed.syncMode == .wordSynced ? 90 : 67,
            matchScore: best.score
        )
    }

    // MARK: NetEase YRC + LRC + tlyric Merged Bilingual TTML (Top 2 Matches)
    static func fetchNetEaseLyricsForSongID(
        _ id: String,
        titleHint: String? = nil,
        artistHint: String? = nil,
        targetTitle: String? = nil,
        targetArtist: String? = nil,
        duration: Double? = nil,
        rankOffset: Int = 0,
        matchScore: Double = 94.0
    ) async -> [MeineResolvedLyricCandidate] {
        guard !id.isEmpty,
              let url = URL(string: "https://music.163.com/api/song/lyric?id=\(id)&lv=-1&tv=-1&yv=-1&ytv=-1&rv=-1") else { return [] }
        var req = URLRequest(url: url)
        req.timeoutInterval = 5.5
        req.setValue("https://music.163.com/", forHTTPHeaderField: "Referer")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let root = JSONValue.decodeFast(from: data)?.object else { return [] }

        let yrcText = root["yrc"]?["lyric"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let lrcText = root["lrc"]?["lyric"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tlyricText = root["tlyric"]?["lyric"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let metaTag: String = {
            let t = (titleHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let a = (artistHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if t.isEmpty { return "" }
            return a.isEmpty ? " · \(t)" : " · \(t) — \(a)"
        }()
        let langCheckTitle = (targetTitle ?? titleHint ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let langCheckArtist = targetArtist ?? artistHint

        var out: [MeineResolvedLyricCandidate] = []
        if !yrcText.isEmpty && yrcText.contains("[") && yrcText.contains("(") {
            let parsedYRC = LyricParser.parseWithMode(yrcText, formatHint: .yrc)
            if parsedYRC.syncMode != .unsynced,
               LyricParser.isTimingCompatible(lines: parsedYRC.lines, syncMode: parsedYRC.syncMode, trackDuration: duration),
               (langCheckTitle.isEmpty || isLyricsLanguageCompatible(targetTitle: langCheckTitle, targetArtist: langCheckArtist, parsedLines: parsedYRC.lines, metadataLanguage: nil)) {
                if !tlyricText.isEmpty, let bilingualTTML = mergeNetEaseYRCAndTLyricToTTML(yrc: yrcText, tlyric: tlyricText) {
                    out.append(MeineResolvedLyricCandidate(
                        id: "netease-yrc-bi:\(id)",
                        provider: "NetEase",
                        label: "NetEase YRC\(metaTag)",
                        formatRaw: "ttml",
                        text: bilingualTTML,
                        isWordSynced: parsedYRC.syncMode == .wordSynced,
                        hasTranslation: true,
                        priority: 98 - rankOffset,
                        matchScore: matchScore
                    ))
                } else {
                    out.append(MeineResolvedLyricCandidate(
                        id: "netease-yrc:\(id)",
                        provider: "NetEase",
                        label: "NetEase YRC\(metaTag)",
                        formatRaw: "yrc",
                        text: yrcText,
                        isWordSynced: parsedYRC.syncMode == .wordSynced,
                        hasTranslation: false,
                        priority: 92 - rankOffset,
                        matchScore: matchScore
                    ))
                }
            }
        }
        if !lrcText.isEmpty {
            let combined = tlyricText.isEmpty ? lrcText : "\(lrcText)\n\(tlyricText)"
            let parsedLRC = LyricParser.parseWithMode(combined, formatHint: .lrc)
            if LyricParser.isTimingCompatible(lines: parsedLRC.lines, syncMode: parsedLRC.syncMode, trackDuration: duration),
               (langCheckTitle.isEmpty || isLyricsLanguageCompatible(targetTitle: langCheckTitle, targetArtist: langCheckArtist, parsedLines: parsedLRC.lines, metadataLanguage: nil)) {
                out.append(MeineResolvedLyricCandidate(
                    id: "netease-lrc:\(id)",
                    provider: "NetEase",
                    label: "NetEase\(metaTag)",
                    formatRaw: "lrc",
                    text: combined,
                    isWordSynced: false,
                    hasTranslation: !tlyricText.isEmpty,
                    priority: (parsedLRC.isSynced ? (tlyricText.isEmpty ? 62 : 66) : 14) - rankOffset,
                    matchScore: matchScore
                ))
            }
        }
        return out
    }

    static func fetchNetEaseCandidates(
        songID: String?,
        title: String,
        artist: String?,
        duration: Double?,
        maxSongs: Int = 2
    ) async -> [MeineResolvedLyricCandidate] {
        let cap = max(1, maxSongs)
        var targets: [(id: String, title: String, artist: String, score: Double)] = []
        var seenIDs: Set<String> = []
        if let sid = songID, !sid.isEmpty, seenIDs.insert(sid).inserted {
            targets.append((sid, stripTrackNoise(title), cleanArtistForLyrics(artist), 112.0))
        }
        if targets.count < cap {
            let cleanTitle = stripTrackNoise(title)
            let cleanArtist = cleanArtistForLyrics(artist)
            let q = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"
            if !q.isEmpty {
                let hits = await searchNetEaseRaw(query: q, limit: 10)
                let scored: [(song: NetEaseRawSong, score: Double)] = hits.compactMap { s in
                    guard seenIDs.insert(s.id).inserted else { return nil }
                    guard let sc = strictLyricsTrackMatchScore(
                        targetTitle: title,
                        targetArtist: cleanArtist,
                        targetDuration: duration,
                        candidateTitle: s.title,
                        candidateArtist: s.artist,
                        candidateDuration: s.duration
                    ) else { return nil }
                    return (s, sc)
                }.sorted { $0.score > $1.score }
                for item in scored.prefix(cap - targets.count) {
                    targets.append((item.song.id, item.song.title, item.song.artist, item.score))
                }
            }
        }
        guard !targets.isEmpty else { return [] }
        return await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
            for (idx, t) in targets.enumerated() {
                group.addTask {
                    await fetchNetEaseLyricsForSongID(
                        t.id,
                        titleHint: t.title,
                        artistHint: t.artist,
                        targetTitle: title,
                        targetArtist: artist,
                        duration: duration,
                        rankOffset: idx * 2,
                        matchScore: t.score
                    )
                }
            }
            var out: [MeineResolvedLyricCandidate] = []
            for await batch in group {
                out.append(contentsOf: batch)
            }
            return out
        }
    }

    static func fetchNetEaseYRCWithTranslation(songID: String?, title: String, artist: String?, duration: Double?) async -> MeineResolvedLyricCandidate? {
        await fetchNetEaseCandidates(songID: songID, title: title, artist: artist, duration: duration, maxSongs: 1).first
    }

    static func mergeNetEaseYRCAndTLyricToTTML(yrc: String, tlyric: String) -> String? {
        let transLines = LyricParser.parseWithMode(tlyric, formatHint: .lrc).lines
        let yrcParsed = LyricParser.parseWithMode(yrc, formatHint: .yrc)
        guard !yrcParsed.lines.isEmpty else { return nil }

        var pNodes: [String] = []
        for line in yrcParsed.lines {
            let beginStr = formatTTMLTime(ms: line.time * 1000.0)
            let endSec = line.endTime ?? (line.time + 3.5)
            let endStr = formatTTMLTime(ms: max(endSec, line.time + 0.2) * 1000.0)
            var inner = ""
            if !line.words.isEmpty {
                for w in line.words {
                    let wb = formatTTMLTime(ms: w.time * 1000.0)
                    let wEnd = w.endTime ?? (w.time + 0.25)
                    let we = formatTTMLTime(ms: max(wEnd, w.time + 0.05) * 1000.0)
                    inner += "<span begin=\"\(wb)\" end=\"\(we)\">\(xmlEscape(w.text))</span>"
                    if w.trailingSpace {
                        inner += " "
                    }
                }
            } else {
                inner = xmlEscape(line.text)
            }
            // Align nearest translation line within ±350ms
            if let trans = transLines.min(by: { abs($0.time - line.time) < abs($1.time - line.time) }),
               abs(trans.time - line.time) <= 0.35,
               !trans.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                inner += "<span ttm:role=\"x-translation\">\(xmlEscape(trans.text))</span>"
            }
            pNodes.append("      <p begin=\"\(beginStr)\" end=\"\(endStr)\">\(inner)</p>")
        }
        guard !pNodes.isEmpty else { return nil }
        return """
        <?xml version="1.0" encoding="UTF-8"?>
        <tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata">
          <body>
            <div>
        \(pNodes.joined(separator: "\n"))
            </div>
          </body>
        </tt>
        """
    }

    // MARK: lrc.red + lyrics-api.binimum.org `/api/v1` Word-Synced TTML (Follows Top 2 `results[].lyricsUrl`)
    static func fetchLRCRedTTML(title: String, artist: String?, duration: Double?) async -> MeineResolvedLyricCandidate? {
        await fetchLRCRedCandidates(title: title, artist: artist, duration: duration).first
    }

    static func fetchLRCRedCandidates(title: String, artist: String?, duration: Double?) async -> [MeineResolvedLyricCandidate] {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lrcred") else { return [] }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return [] }

        let primaryArtist = primaryArtistForLyrics(artist)
        var artistAttempts: [String] = [cleanArtist]
        if !primaryArtist.isEmpty && primaryArtist.caseInsensitiveCompare(cleanArtist) != .orderedSame {
            artistAttempts.append(primaryArtist)
        }
        let hosts = ["https://lrc.red/api/v1", "https://lyrics-api.binimum.org/api/v1"]

        func queryHost(_ endpoint: String, artistVal: String) async -> (rows: [JSONValue], transportOK: Bool) {
            guard var comps = URLComponents(string: endpoint) else { return ([], false) }
            var q = [URLQueryItem(name: "track", value: cleanTitle)]
            if !artistVal.isEmpty {
                q.append(URLQueryItem(name: "artist", value: artistVal))
            }
            if let duration, duration > 10 {
                q.append(URLQueryItem(name: "duration", value: "\(Int(duration.rounded()))"))
            }
            comps.queryItems = q
            guard let url = comps.url else { return ([], false) }
            var req = URLRequest(url: url)
            req.timeoutInterval = 5.0
            req.setValue("Meine/6.66 (iOS)", forHTTPHeaderField: "User-Agent")
            req.setValue("application/json", forHTTPHeaderField: "Accept")
            guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
                  let http = resp as? HTTPURLResponse else {
                return ([], false)
            }
            guard (200..<300).contains(http.statusCode),
                  let decoded = JSONValue.decodeFast(from: data) else {
                return ([], true)
            }
            let found: [JSONValue] = decoded["results"]?.array
                ?? decoded.array
                ?? (decoded["lyricsUrl"] != nil ? [decoded] : [])
            return (found, true)
        }

        var rows: [JSONValue] = []
        var anyTransportOK = false
        outer: for endpoint in hosts {
            for attemptArtist in artistAttempts {
                let res = await queryHost(endpoint, artistVal: attemptArtist)
                if res.transportOK { anyTransportOK = true }
                if !res.rows.isEmpty {
                    rows = res.rows
                    break outer
                }
                if !res.transportOK { break } // try fallback mirror immediately if primary transport failed
            }
        }
        if anyTransportOK {
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(200, for: "lrcred")
        } else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lrcred")
        }
        guard !rows.isEmpty else { return [] }

        var ranked: [(url: String, id: String, title: String, artist: String, sortScore: Double, matchScore: Double)] = []
        var seenURLs: Set<String> = []
        for (idx, row) in rows.enumerated() {
            guard let lURL = row["lyricsUrl"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                  lURL.hasPrefix("http"),
                  seenURLs.insert(lURL).inserted else { continue }
            let rTitle = (row["track_name"]?.string ?? row["title"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rArtist = (row["artist_name"]?.string ?? row["artist"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rDur = row["duration"]?.double
            let rawMatch: Double
            let sortScore: Double
            if !rTitle.isEmpty {
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: rTitle,
                    candidateArtist: rArtist,
                    candidateDuration: rDur
                ) else { continue }
                rawMatch = sc
                let timingBonus = (row["timing_type"]?.string?.lowercased() == "word") ? 20.0 : 0.0
                sortScore = sc + timingBonus
            } else {
                rawMatch = 76.0 - Double(idx)
                sortScore = rawMatch
            }
            let rid = row["isrc"]?.string ?? row["id"]?.stringified ?? "\(idx)-\(StableHash.sha256Hex(of: lURL).prefix(8))"
            ranked.append((lURL, rid, rTitle, rArtist, sortScore, rawMatch))
        }
        ranked.sort { $0.sortScore > $1.sortScore }
        let topRows = Array(ranked.prefix(2))
        guard !topRows.isEmpty else { return [] }

        return await withTaskGroup(of: MeineResolvedLyricCandidate?.self) { group in
            for (idx, item) in topRows.enumerated() {
                group.addTask {
                    guard let fetchURL = URL(string: item.url) else { return nil }
                    var dlReq = URLRequest(url: fetchURL)
                    dlReq.timeoutInterval = 5.0
                    dlReq.setValue("Meine/6.66 (iOS)", forHTTPHeaderField: "User-Agent")
                    guard let (dlData, dlResp) = try? await MeineNetwork.fetchLyricsData(for: dlReq),
                          (200..<300).contains((dlResp as? HTTPURLResponse)?.statusCode ?? 0),
                          let text = TextEncodingDecoder.decode(dlData)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !text.isEmpty else { return nil }
                    let hint: LyricFormat? = (text.contains("<tt") || text.contains("<p ")) ? .ttml : nil
                    let parsed = LyricParser.parseWithMode(text, formatHint: hint)
                    guard parsed.isSynced,
                          LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
                          isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
                        return nil
                    }
                    let wordSynced = parsed.syncMode == .wordSynced
                    let meta = item.title.isEmpty ? "" : " · \(item.title)"
                    return MeineResolvedLyricCandidate(
                        id: "lrcred:\(item.id)",
                        provider: "lrc.red",
                        label: "lrc.red\(meta)",
                        formatRaw: parsed.format.rawValue,
                        text: text,
                        isWordSynced: wordSynced,
                        hasTranslation: parsed.lines.contains { ($0.translation?.isEmpty == false) },
                        priority: (wordSynced ? 97 : 67) - idx,
                        matchScore: item.matchScore
                    )
                }
            }
            var out: [MeineResolvedLyricCandidate] = []
            for await c in group {
                if let c { out.append(c) }
            }
            return out
        }
    }

    // MARK: KuGou KRC Word-Synced Binary Decoder (2-Step Hash+Duration Resolution + Strict Match)
    static func fetchKuGouKRC(title: String, artist: String?, duration: Double?) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("kugou") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }
        let keyword = !cleanArtist.isEmpty ? "\(cleanTitle) \(cleanArtist)" : cleanTitle

        func kugouData(for url: URL) async -> Data? {
            guard !SharedDeadHostCache.shared.isDeadHost(url.host) else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = 6.2
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
                guard let http = resp as? HTTPURLResponse else { return nil }
                SharedDeadHostCache.shared.recordHealthyHost(url.host)
                LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "kugou")
                guard (200..<300).contains(http.statusCode) else { return nil }
                return data
            } catch {
                if !Task.isCancelled {
                    LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "kugou")
                    SharedDeadHostCache.shared.recordTransportError(error, for: url)
                }
                return nil
            }
        }

        func queryKRCS(kw: String, durSec: Double?, hash: String?) async -> [JSONValue] {
            guard var comps = URLComponents(string: "https://krcs.kugou.com/search") else { return [] }
            var q = [
                URLQueryItem(name: "ver", value: "1"),
                URLQueryItem(name: "man", value: "yes"),
                URLQueryItem(name: "client", value: "mobi"),
                URLQueryItem(name: "keyword", value: kw)
            ]
            if let durSec, durSec > 10 {
                q.append(URLQueryItem(name: "duration", value: "\(Int(durSec * 1000))"))
            }
            if let hash, !hash.isEmpty {
                q.append(URLQueryItem(name: "hash", value: hash))
            }
            comps.queryItems = q
            guard let sURL = comps.url,
                  let sData = await kugouData(for: sURL) else { return [] }
            return JSONValue.decodeFast(from: sData)?["candidates"]?.array ?? []
        }

        var candidates: [JSONValue] = []
        if let duration, duration > 10 {
            candidates = await queryKRCS(kw: keyword, durSec: duration, hash: nil)
        }
        // Automatic 2-step `mobileservice.kugou.com` song hash + exact duration lookup when `duration` is unknown or direct KRCS returned 0 hits
        if candidates.isEmpty,
           LyricsEndpointCircuitBreaker.shared.shouldAllow("kugou"),
           var mComps = URLComponents(string: "https://mobileservice.kugou.com/api/v3/search/song") {
            mComps.queryItems = [
                URLQueryItem(name: "format", value: "json"),
                URLQueryItem(name: "keyword", value: keyword),
                URLQueryItem(name: "page", value: "1"),
                URLQueryItem(name: "pagesize", value: "6"),
                URLQueryItem(name: "showtype", value: "1")
            ]
            if let mURL = mComps.url,
               let mData = await kugouData(for: mURL),
               let infos = JSONValue.decodeFast(from: mData)?["data"]?["info"]?.array {
                let matchingInfos = infos.filter { info in
                    let sName = info["songname"]?.string ?? ""
                    let sArtist = info["singername"]?.string ?? ""
                    let sDur = info["duration"]?.double
                    guard !sName.isEmpty else { return false }
                    return strictLyricsTrackMatchScore(
                        targetTitle: title,
                        targetArtist: cleanArtist,
                        targetDuration: duration,
                        candidateTitle: sName,
                        candidateArtist: sArtist,
                        candidateDuration: sDur
                    ) != nil
                }
                for info in matchingInfos.prefix(2) {
                    let sHash = info["hash"]?.string ?? ""
                    let sName = info["songname"]?.string ?? cleanTitle
                    let sDur = info["duration"]?.double ?? duration ?? 0
                    guard !sHash.isEmpty, sDur > 10 else { continue }
                    let found = await queryKRCS(kw: sName, durSec: sDur, hash: sHash)
                    if !found.isEmpty {
                        candidates = found
                        break
                    }
                }
            }
        }
        guard !candidates.isEmpty else { return nil }

        let scoredInput: [(title: String, artist: String, duration: Double?, value: JSONValue)] = candidates.compactMap { row in
            let rTitle = row["song"]?.string ?? ""
            let rArtist = row["singer"]?.string ?? ""
            let rDurMs = row["duration"]?.double ?? 0
            let rDur: Double? = rDurMs > 1000 ? (rDurMs / 1000.0) : nil
            guard !rTitle.isEmpty else { return nil }
            return (rTitle, rArtist, rDur, row)
        }
        guard let matched = bestDurationMatchWithScore(
            candidates: scoredInput,
            targetTitle: title,
            targetArtist: cleanArtist,
            targetDuration: duration
        ) else { return nil }
        let winner = matched.value
        guard let id = winner["id"]?.stringified, !id.isEmpty,
              let accesskey = winner["accesskey"]?.string, !accesskey.isEmpty else { return nil }

        guard let dlURL = URL(string: "https://lyrics.kugou.com/download?ver=1&client=pc&id=\(id)&accesskey=\(accesskey)&fmt=krc&charset=utf8"),
              let dData = await kugouData(for: dlURL),
              let b64 = JSONValue.decodeFast(from: dData)?["content"]?.string,
              let rawKRC = Data(base64Encoded: b64, options: .ignoreUnknownCharacters) else { return nil }

        let decodedKRC = KRCBinaryDecoder.decodeIfBinaryKRC(rawKRC)
            ?? TextEncodingDecoder.decode(rawKRC)
        guard let krcText = decodedKRC?.trimmingCharacters(in: .whitespacesAndNewlines),
              !krcText.isEmpty else { return nil }
        let parsed = LyricParser.parseWithMode(krcText, formatHint: .krc)
        guard parsed.isSynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration),
              isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) else { return nil }

        return MeineResolvedLyricCandidate(
            id: "kugou-krc:\(id)",
            provider: "KuGou",
            label: parsed.syncMode == .wordSynced ? "KuGou · Từng chữ (KRC)" : "KuGou · Đồng bộ (KRC)",
            formatRaw: "krc",
            text: krcText,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: parsed.lines.contains(where: { ($0.translation?.isEmpty == false) }),
            priority: parsed.syncMode == .wordSynced ? 88 : 60,
            matchScore: matched.score
        )
    }

    // MARK: LRCMux Rich Multi-Format Lyrics Aggregator (`ttml`, `richSyncedLyrics`, `yrc`, `krc`, `qrc`, `elrc`, `syncedLyrics`)
    static func fetchLRCMuxRichLyrics(title: String, artist: String?, durationSec: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("lrcmux") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = (artist ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        guard var comps = URLComponents(string: "https://api.lrcmux.dev/api/lyrics") else { return nil }
        var q = [URLQueryItem(name: "title", value: cleanTitle)]
        if !cleanArtist.isEmpty {
            q.append(URLQueryItem(name: "artist", value: cleanArtist))
        }
        if let durationSec, durationSec > 10 {
            q.append(URLQueryItem(name: "duration", value: "\(Int(durationSec.rounded()))"))
        }
        comps.queryItems = q
        guard let url = comps.url else { return nil }

        var req = URLRequest(url: url)
        req.timeoutInterval = 6.2
        req.setValue("MeineiOS/6.66", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.fetchLyricsData(for: req),
              let http = resp as? HTTPURLResponse else {
            LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "lrcmux")
            return nil
        }
        LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "lrcmux")
        guard (200..<300).contains(http.statusCode),
              !data.isEmpty else { return nil }

        if let rawText = TextEncodingDecoder.decode(data)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawText.hasPrefix("{"), !rawText.hasPrefix("["),
           (rawText.contains("<tt") || rawText.contains("<p ")) {
            let parsed = LyricParser.parseWithMode(rawText, formatHint: .ttml)
            guard parsed.syncMode != .unsynced,
                  LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
                  isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
                return nil
            }
            let wordSynced = parsed.syncMode == .wordSynced
            let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
            return MeineResolvedLyricCandidate(
                id: "lrcmux:\(StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10))",
                provider: "LRCMux",
                label: wordSynced ? "LRCMux · Từng chữ (TTML)" : "LRCMux · Theo câu (TTML)",
                formatRaw: "ttml",
                text: rawText,
                isWordSynced: wordSynced,
                hasTranslation: hasTrans,
                priority: wordSynced ? 96 : 67,
                matchScore: 78.0
            )
        }

        guard let decoded = JSONValue.decodeFast(from: data) else { return nil }
        let candidateObjects: [[String: JSONValue]]
        if let obj = decoded.object {
            if let dataObj = obj["data"]?.object {
                candidateObjects = [dataObj, obj]
            } else if let dataArr = obj["data"]?.array {
                candidateObjects = dataArr.compactMap(\.object) + [obj]
            } else {
                candidateObjects = [obj]
            }
        } else if let arr = decoded.array {
            candidateObjects = arr.compactMap(\.object)
        } else {
            return nil
        }

        let orderedFields: [(key: String, hint: LyricFormat?)] = [
            ("ttml", .ttml),
            ("richSyncedLyrics", nil),
            ("yrc", .yrc),
            ("krc", .krc),
            ("qrc", .qrc),
            ("elrc", .elrc),
            ("syncedLyrics", .lrc)
        ]

        for obj in candidateObjects {
            let echoedTitle = obj["title"]?.string ?? obj["trackName"]?.string ?? obj["name"]?.string
            let echoedArtist = obj["artist"]?.string ?? obj["artistName"]?.string
            let echoedDur = obj["duration"]?.double
                ?? obj["durationSec"]?.double
                ?? ((obj["durationMs"]?.double ?? 0) > 0 ? (obj["durationMs"]!.double! / 1000.0) : nil)
            let echoedMatchScore: Double
            if let echoedTitle, !echoedTitle.isEmpty {
                guard let sc = strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: durationSec,
                    candidateTitle: echoedTitle,
                    candidateArtist: echoedArtist ?? "",
                    candidateDuration: echoedDur
                ) else { continue }
                echoedMatchScore = sc
            } else {
                echoedMatchScore = 78.0
            }

            let transLRC = (obj["tlyric"]?["lyric"]?.string ?? obj["translation"]?.string ?? obj["translatedLyrics"]?.string)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

            for field in orderedFields {
                let rawFieldText = (obj[field.key]?.string ?? obj[field.key]?["lyric"]?.string)?
                    .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                guard !rawFieldText.isEmpty else { continue }

                var effectiveText = rawFieldText
                var effectiveHint = field.hint
                if field.hint == .yrc, !transLRC.isEmpty,
                   let merged = mergeNetEaseYRCAndTLyricToTTML(yrc: rawFieldText, tlyric: transLRC) {
                    effectiveText = merged
                    effectiveHint = .ttml
                } else if field.hint == .lrc, !transLRC.isEmpty {
                    effectiveText = "\(rawFieldText)\n\(transLRC)"
                }

                let parsed = LyricParser.parseWithMode(effectiveText, formatHint: effectiveHint)
                guard parsed.syncMode != .unsynced,
                      LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
                      isLyricsLanguageCompatible(targetTitle: title, targetArtist: cleanArtist, parsedLines: parsed.lines, metadataLanguage: obj["language"]?.string ?? obj["lang"]?.string) else {
                    continue
                }
                let wordSynced = parsed.syncMode == .wordSynced
                let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                let prio = wordSynced ? (parsed.format == .ttml ? 96 : 92) : (hasTrans ? 66 : 63)
                return MeineResolvedLyricCandidate(
                    id: "lrcmux-\(parsed.format.rawValue):\(StableHash.sha256Hex(of: cleanTitle + cleanArtist).prefix(10))",
                    provider: "LRCMux",
                    label: wordSynced ? "LRCMux · Từng chữ (\(parsed.format.badge))" : "LRCMux · Theo câu (\(parsed.format.badge))",
                    formatRaw: parsed.format.rawValue,
                    text: effectiveText,
                    isWordSynced: wordSynced,
                    hasTranslation: hasTrans,
                    priority: prio,
                    matchScore: echoedMatchScore
                )
            }
        }
        return nil
    }

    private static let qqContentTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<content[^>]*>([^<]+)</content>"#, options: [.caseInsensitive])
    private static let qqHTMLTagStripRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"<[^>]+>"#, options: [])
    private static let qqLRCTagStripRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\[[^\]]+\]"#, options: [])
    private static let featuredArtistRegexes: [NSRegularExpression] = [
        #"[\(\[]\s*(?:feat\.?|ft\.?|featuring)\s+([^\)\]]+)[\)\]]"#,
        #"(?:\s+-\s+|\s+)\b(?:feat\.?|ft\.?|featuring)\s+([^\(\[\-\r\n]+)"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    private static let stripTrackNoiseRegexes: [NSRegularExpression] = [
        #"\.(?:mp3|flac|m4a|aac|wav|ogg|opus|alac|wma|aiff|ape)$"#,
        #"^\s*\d{1,3}\s*[.\-_]\s+"#,
        #"\s*[\(\[]\s*(?:feat\.?|ft\.?|featuring)\s+[^\)\]]*[\)\]]"#,
        #"\s*[\(\[]\s*(?:prod\.?(?:\s+by)?|produced\s+by)\s+[^\)\]]*[\)\]]"#,
        #"\s*[\(\[](?:[^\)\]]*(?:original\s+soundtrack|soundtrack|\bost\b))[^\)\]]*[\)\]]"#,
        #"\s*[\(\[]\s*(?:explicit|clean|radio\s+edit|single\s+version|album\s+version|bonus\s+track|remastered)(?:\s+ver\.?|\s+version)?\s*[\)\]]"#,
        #"\s*[\(\[](official(?:\s+audio)?|mv|music video|lyric|lyrics|audio|remix|sped\s*up|slowed(?:\s*[+&]\s*reverb)?|hd|4k|hq|visualizer|video|320\s*kbps|128\s*kbps|lossless|hi-?res|flac)[^\)\]]*[\)\]]"#,
        #"\s*(?:-\s*)?\b(?:feat\.?|ft\.?|featuring)\s+.*$"#,
        #"\s*-\s*(?:prod\.?(?:\s+by)?|produced\s+by)\s+.*$"#,
        #"\s*-\s*(official|mv|audio|lyrics).*$"#
    ].compactMap { try? NSRegularExpression(pattern: $0, options: [.caseInsensitive]) }
    private static let trackNoiseWordRegexes: [NSRegularExpression] = [
        "live", "remix", "karaoke", "instrumental", "beat", "off vocal", "acappella", "a cappella",
        "sped up", "speed up", "slowed", "nightcore", "vinahouse", "jerk drill", "cover",
        "mashup", "medley", "lofi", "lo-fi", "remake", "short version", "short #", "r&b version",
        "metal", "rock version", "chinese cover", "english cover", "korean cover", "japanese cover"
    ].compactMap { noise in
        try? NSRegularExpression(pattern: "(?:^|[^\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: noise) + "(?:$|[^\\p{L}\\p{N}])", options: [.caseInsensitive])
    }

    /// Strict mismatched-version tags that must HARD-REJECT a candidate when absent from the target track title
    /// (prevents Instrumental/Karaoke/Cover/Remix/Mashup/Short tracks from overriding official lyrics).
    private static let hardRejectVersionTagRegexes: [NSRegularExpression] = [
        "instrumental", "karaoke", "off vocal", "mashup", "medley", "remix", "sped up", "speed up",
        "slowed", "nightcore", "vinahouse", "cover", "remake", "lofi", "lo-fi", "short #", "short version",
        "r&b version", "metal", "rock version"
    ].compactMap { noise in
        try? NSRegularExpression(pattern: "(?:^|[^\\p{L}\\p{N}])" + NSRegularExpression.escapedPattern(for: noise) + "(?:$|[^\\p{L}\\p{N}])", options: [.caseInsensitive])
    }

    // MARK: QQ Music Native QRC / Bilingual LRC Resolver (Smart Search + `nobook/qqmusic` / `lyric_download.fcg` / `fcg_query_lyric_new.fcg`, 4.5s Timeout)
    private struct QQSongCandidate: Sendable {
        var songID: String
        var songMid: String
        var title: String
        var artist: String
        var duration: Double?
        var matchScore: Double = 90.0
    }

    private static func qqData(for request: URLRequest) async -> Data? {
        guard !SharedDeadHostCache.shared.isDeadHost(request.url?.host) else { return nil }
        var req = request
        req.timeoutInterval = 6.2
        MeineFastCDN.applyFastTransport(to: &req)
        do {
            let (data, resp) = try await MeineNetwork.fetchLyricsData(for: req)
            guard let http = resp as? HTTPURLResponse else { return nil }
            SharedDeadHostCache.shared.recordHealthyHost(req.url?.host)
            LyricsEndpointCircuitBreaker.shared.recordHTTPStatus(http.statusCode, for: "qqmusic")
            guard (200..<300).contains(http.statusCode) else { return nil }
            return data
        } catch {
            if !Task.isCancelled {
                LyricsEndpointCircuitBreaker.shared.recordTransportFailure(for: "qqmusic")
                SharedDeadHostCache.shared.recordTransportError(error, for: req.url)
            }
            return nil
        }
    }

    private static func parseQQSongCandidates(from list: [JSONValue]) -> [(title: String, artist: String, duration: Double?, value: QQSongCandidate)] {
        list.compactMap { row in
            let sid = row["id"]?.stringified ?? row["songid"]?.stringified ?? ""
            let mid = row["mid"]?.string ?? row["songmid"]?.string ?? ""
            let rTitle = row["name"]?.string ?? row["title"]?.string ?? row["songname"]?.string ?? ""
            guard (!sid.isEmpty || !mid.isEmpty), !rTitle.isEmpty else { return nil }
            let singers = (row["singer"]?.array ?? []).compactMap { $0["name"]?.string }.joined(separator: ", ")
            let interval = row["interval"]?.double ?? 0
            let cand = QQSongCandidate(songID: sid, songMid: mid, title: rTitle, artist: singers, duration: interval > 0 ? interval : nil)
            return (rTitle, singers, cand.duration, cand)
        }
    }

    private static func decodeQQLyricEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&#58;", with: ":")
            .replacingOccurrences(of: "&#46;", with: ".")
            .replacingOccurrences(of: "&#10;", with: "\n")
            .replacingOccurrences(of: "&#13;", with: "\r")
            .replacingOccurrences(of: "&#32;", with: " ")
            .replacingOccurrences(of: "&#38;", with: "&")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&#40;", with: "(")
            .replacingOccurrences(of: "&#41;", with: ")")
            .replacingOccurrences(of: "&#45;", with: "-")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func searchQQMusicU(keyword: String, title: String, cleanArtist: String, durationSec: Double?) async -> QQSongCandidate? {
        guard let searchURL = URL(string: "https://u.y.qq.com/cgi-bin/musicu.fcg") else { return nil }
        let attempts: [[String: Any]] = [
            [
                "comm": [
                    "ct": "11",
                    "cv": "1003006",
                    "v": "1003006",
                    "os_ver": "15.0",
                    "phonetype": "iPhone16,2",
                    "tmeAppID": "qqmusic"
                ],
                "req": [
                    "module": "music.search.SearchCgiService",
                    "method": "DoSearchForQQMusicLite",
                    "param": [
                        "search_id": String(Int64.random(in: 100_000_000_000_000...8_999_999_999_999_999)),
                        "remoteplace": "search.ios.keyboard",
                        "grp": 1,
                        "highlight": 0,
                        "nqc_flag": 0,
                        "page_id": 1,
                        "query": keyword,
                        "num_per_page": 8,
                        "page_num": 1,
                        "search_type": 0
                    ]
                ]
            ],
            [
                "comm": [
                    "ct": "19",
                    "cv": "1859",
                    "uin": "0"
                ],
                "req": [
                    "module": "music.search.SearchCgiService",
                    "method": "DoSearchForQQMusicDesktop",
                    "param": [
                        "grp": 1,
                        "query": keyword,
                        "num_per_page": 8,
                        "page_num": 1,
                        "search_type": 0
                    ]
                ]
            ]
        ]

        for bodyObj in attempts {
            var sReq = URLRequest(url: searchURL)
            sReq.httpMethod = "POST"
            sReq.timeoutInterval = 6.2
            sReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
            sReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
            sReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            sReq.httpBody = try? JSONSerialization.data(withJSONObject: bodyObj)
            guard let sData = await qqData(for: sReq),
                  let body = JSONValue.decodeFast(from: sData)?["req"]?["data"]?["body"] else {
                continue
            }
            let list = body["item_song"]?.array ?? body["song"]?["list"]?.array ?? []
            guard !list.isEmpty else { continue }
            let scored = parseQQSongCandidates(from: list)
            // Always require strictLyricsTrackMatchScore — NEVER blindly pick scored.first!
            if let hit = bestDurationMatchWithScore(candidates: scored, targetTitle: title, targetArtist: cleanArtist, targetDuration: durationSec) {
                var matched = hit.value
                matched.matchScore = hit.score
                return matched
            }
        }
        return nil
    }

    private static func searchQQClientCP(keyword: String, title: String, cleanArtist: String, durationSec: Double?) async -> QQSongCandidate? {
        return nil
    }

    private static func fetchQQQRCXML(songID: String, targetTitle: String, targetArtist: String?, durationSec: Double?, matchScore: Double) async -> MeineResolvedLyricCandidate? {
        guard !songID.isEmpty,
              var qrcComps = URLComponents(string: "https://c.y.qq.com/qqmusic/fcgi-bin/lyric_download.fcg") else { return nil }
        qrcComps.queryItems = [
            URLQueryItem(name: "version", value: "15"),
            URLQueryItem(name: "miniversion", value: "82"),
            URLQueryItem(name: "lrctype", value: "4"),
            URLQueryItem(name: "musicid", value: songID)
        ]
        guard let qURL = qrcComps.url else { return nil }
        var qReq = URLRequest(url: qURL)
        qReq.timeoutInterval = 6.2
        qReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        qReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let qData = await qqData(for: qReq),
              let rawXML = TextEncodingDecoder.decode(qData)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawXML.isEmpty else { return nil }
        let unwrapped = rawXML
            .replacingOccurrences(of: "<!--", with: "")
            .replacingOccurrences(of: "-->", with: "")
            .replacingOccurrences(of: "<![CDATA[", with: "")
            .replacingOccurrences(of: "]]>", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var candidatePayloads: [String] = [unwrapped]
        let uNS = unwrapped as NSString
        if let cm = Self.qqContentTagRegex?.firstMatch(in: unwrapped, range: NSRange(location: 0, length: uNS.length)) {
            let rawMatched = uNS.substring(with: cm.range)
            let stripped: String
            if let stripRx = Self.qqHTMLTagStripRegex {
                let rNS = rawMatched as NSString
                stripped = stripRx.stringByReplacingMatches(in: rawMatched, range: NSRange(location: 0, length: rNS.length), withTemplate: "")
            } else {
                stripped = rawMatched
            }
            let inner = stripped.trimmingCharacters(in: .whitespacesAndNewlines)
            if let qrcDecrypted = QQQRCDecryptor.decryptHexQRC(inner) {
                candidatePayloads.insert(decodeQQLyricEntities(qrcDecrypted), at: 0)
            } else if let b64Data = Data(base64Encoded: inner, options: .ignoreUnknownCharacters),
                      let dec = TextEncodingDecoder.decode(b64Data) {
                candidatePayloads.insert(decodeQQLyricEntities(dec), at: 0)
            } else if !inner.isEmpty {
                candidatePayloads.insert(decodeQQLyricEntities(inner), at: 0)
            }
        }
        for payload in candidatePayloads {
            let parsed = LyricParser.parseWithMode(payload, formatHint: payload.contains("LyricContent=") ? .qrc : nil)
            if parsed.syncMode != .unsynced,
               LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
               isLyricsLanguageCompatible(targetTitle: targetTitle, targetArtist: targetArtist, parsedLines: parsed.lines, metadataLanguage: nil) {
                let wordSynced = parsed.syncMode == .wordSynced
                let hasTrans = parsed.lines.contains { ($0.translation?.isEmpty == false) }
                return MeineResolvedLyricCandidate(
                    id: "qq-qrc:\(songID)",
                    provider: "QQ Music",
                    label: wordSynced ? "QQ Music · Từng chữ (\(parsed.format.badge))" : "QQ Music · Đồng bộ (\(parsed.format.badge))",
                    formatRaw: parsed.format.rawValue,
                    text: payload,
                    isWordSynced: wordSynced,
                    hasTranslation: hasTrans,
                    priority: wordSynced ? 94 : 64,
                    matchScore: matchScore
                )
            }
        }
        return nil
    }

    private static func fetchQQBilingualLRC(songMid: String, targetTitle: String, targetArtist: String?, durationSec: Double?, matchScore: Double) async -> MeineResolvedLyricCandidate? {
        guard !songMid.isEmpty,
              var lrcComps = URLComponents(string: "https://c.y.qq.com/lyric/fcgi-bin/fcg_query_lyric_new.fcg") else { return nil }
        lrcComps.queryItems = [
            URLQueryItem(name: "songmid", value: songMid),
            URLQueryItem(name: "g_tk", value: "5381"),
            URLQueryItem(name: "format", value: "json"),
            URLQueryItem(name: "nobase64", value: "0")
        ]
        guard let lURL = lrcComps.url else { return nil }
        var lReq = URLRequest(url: lURL)
        lReq.timeoutInterval = 6.2
        lReq.setValue("https://y.qq.com/", forHTTPHeaderField: "Referer")
        lReq.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let lData = await qqData(for: lReq),
              let obj = JSONValue.decodeFast(from: lData)?.object else { return nil }
        let rawLyricField = obj["lyric"]?.string ?? ""
        let rawTransField = obj["trans"]?.string ?? ""
        let decodedLyric: String = {
            if let b64 = Data(base64Encoded: rawLyricField, options: .ignoreUnknownCharacters),
               let str = TextEncodingDecoder.decode(b64) {
                return decodeQQLyricEntities(str)
            }
            return decodeQQLyricEntities(rawLyricField)
        }().trimmingCharacters(in: .whitespacesAndNewlines)

        let decodedTrans: String = {
            guard !rawTransField.isEmpty else { return "" }
            let str: String
            if let b64 = Data(base64Encoded: rawTransField, options: .ignoreUnknownCharacters),
               let dec = TextEncodingDecoder.decode(b64) {
                str = decodeQQLyricEntities(dec)
            } else {
                str = decodeQQLyricEntities(rawTransField)
            }
            let cleanedLines = str.components(separatedBy: .newlines).filter { line in
                let stripped: String
                if let rx = Self.qqLRCTagStripRegex {
                    let lNS = line as NSString
                    stripped = rx.stringByReplacingMatches(in: line, range: NSRange(location: 0, length: lNS.length), withTemplate: "")
                } else {
                    stripped = line
                }
                let afterTag = stripped.trimmingCharacters(in: .whitespaces)
                return !afterTag.isEmpty && afterTag != "//"
            }
            return cleanedLines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }()

        guard !decodedLyric.isEmpty else { return nil }
        let combined = decodedTrans.isEmpty ? decodedLyric : "\(decodedLyric)\n\(decodedTrans)"
        let parsed = LyricParser.parseWithMode(combined)
        guard parsed.syncMode != .unsynced,
              LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: durationSec),
              isLyricsLanguageCompatible(targetTitle: targetTitle, targetArtist: targetArtist, parsedLines: parsed.lines, metadataLanguage: nil) else {
            return nil
        }
        let wordSynced = parsed.syncMode == .wordSynced
        let hasTrans = !decodedTrans.isEmpty || parsed.lines.contains { ($0.translation?.isEmpty == false) }
        return MeineResolvedLyricCandidate(
            id: "qq-lrc:\(songMid)",
            provider: "QQ Music",
            label: wordSynced ? "QQ Music · Từng chữ (\(parsed.format.badge))" : (hasTrans ? "QQ Music · Song ngữ (LRC)" : "QQ Music · Đồng bộ (LRC)"),
            formatRaw: parsed.format.rawValue,
            text: combined,
            isWordSynced: wordSynced,
            hasTranslation: hasTrans,
            priority: wordSynced ? 94 : (hasTrans ? 67 : 63),
            matchScore: matchScore
        )
    }

    static func fetchQQMusicQRC(title: String, artist: String?, durationSec: Double? = nil) async -> MeineResolvedLyricCandidate? {
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("qqmusic") else { return nil }
        let cleanTitle = stripTrackNoise(title)
        let cleanArtist = cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }
        let keyword = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"

        // 1) Parallelize independent QQ Music metadata searches (`musicu.fcg` + `client_search_cp`, 4.5s timeout each)
        async let primarySearch = searchQQMusicU(keyword: keyword, title: title, cleanArtist: cleanArtist, durationSec: durationSec)
        async let fallbackSearch = searchQQClientCP(keyword: keyword, title: title, cleanArtist: cleanArtist, durationSec: durationSec)
        let (primaryHit, fallbackHit) = await (primarySearch, fallbackSearch)
        guard let winner = primaryHit ?? fallbackHit else { return nil }
        guard LyricsEndpointCircuitBreaker.shared.shouldAllow("qqmusic") else { return nil }

        // 2) Parallelize QRC XML and Bilingual LRC downloads via `async let`!
        async let qrcCandidate = fetchQQQRCXML(songID: winner.songID, targetTitle: title, targetArtist: artist, durationSec: durationSec, matchScore: winner.matchScore)
        async let lrcCandidate = fetchQQBilingualLRC(songMid: winner.songMid, targetTitle: title, targetArtist: artist, durationSec: durationSec, matchScore: winner.matchScore)
        let (qrcRes, lrcRes) = await (qrcCandidate, lrcCandidate)
        if let q = qrcRes, let l = lrcRes {
            return q.priority >= l.priority ? q : l
        }
        return qrcRes ?? lrcRes
    }

    // MARK: Utilities (Strict Multi-Artist + Featured Artist Extraction + Title + Duration + Language Matching)
    static func extractFeaturedArtists(from title: String) -> [String] {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var results: [String] = []
        let ns = trimmed as NSString
        let fullRange = NSRange(location: 0, length: ns.length)
        for rx in Self.featuredArtistRegexes {
            for m in rx.matches(in: trimmed, range: fullRange) where m.numberOfRanges >= 2 {
                let captured = ns.substring(with: m.range(at: 1))
                let parts = captured
                    .replacingOccurrences(of: " và ", with: ",", options: .caseInsensitive)
                    .replacingOccurrences(of: " x ", with: ",", options: .caseInsensitive)
                    .replacingOccurrences(of: " × ", with: ",")
                    .components(separatedBy: CharacterSet(charactersIn: "&,;/、+"))
                for part in parts {
                    let clean = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    if clean.count >= 2 && !results.contains(where: { $0.caseInsensitiveCompare(clean) == .orderedSame }) {
                        results.append(clean)
                    }
                }
            }
        }
        return results
    }

    static func stripTrackNoise(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        for rx in Self.stripTrackNoiseRegexes {
            s = rx.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "")
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func containsVietnameseDiacritics(_ text: String) -> Bool {
        let vietChars = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ")
        return text.unicodeScalars.contains { vietChars.contains($0) }
    }

    static func containsCJKOrHangul(_ text: String) -> Bool {
        text.unicodeScalars.contains { sc in
            let v = sc.value
            return (0x4E00...0x9FFF).contains(v)
                || (0x3400...0x4DBF).contains(v)
                || (0x3040...0x30FF).contains(v)
                || (0xAC00...0xD7AF).contains(v)
                || (0x1100...0x11FF).contains(v)
        }
    }

    /// Parses duration strings like `"3:52.889"`, `"04:19"`, or `"233"` into seconds.
    static func parseLyricsDurationString(_ raw: String?) -> Double? {
        guard let raw else { return nil }
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if let direct = Double(s), direct > 0 {
            return direct > 36000 ? direct / 1000.0 : direct
        }
        let parts = s.components(separatedBy: ":")
        if parts.count == 2, let m = Double(parts[0]), let sec = Double(parts[1]) {
            let total = m * 60.0 + sec
            return total > 0 ? total : nil
        }
        if parts.count == 3, let h = Double(parts[0]), let m = Double(parts[1]), let sec = Double(parts[2]) {
            let total = h * 3600.0 + m * 60.0 + sec
            return total > 0 ? total : nil
        }
        return nil
    }

    /// Guards against cross-language lyric mismatches (e.g. KPoe returning an English/Korean remake `lang="ko"`
    /// for Vietnamese `"Em Gái Mưa — Hương Tràm"`, or Chinese QQ/KuGou/NetEase lyrics for an English/Vietnamese song!).
    static func isLyricsLanguageCompatible(
        targetTitle: String,
        targetArtist: String?,
        parsedLines: [LyricLine],
        metadataLanguage: String?
    ) -> Bool {
        let metaTarget = targetTitle + " " + (targetArtist ?? "")
        let targetIsVietnamese = containsVietnameseDiacritics(targetTitle)
            || (containsVietnameseDiacritics(targetArtist ?? "") && !containsCJKOrHangul(targetTitle))
        let targetHasCJK = containsCJKOrHangul(metaTarget)

        if let rawLang = metadataLanguage?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !rawLang.isEmpty {
            let langPrefix = String(rawLang.prefix(2))
            if targetIsVietnamese && ["ko", "ja", "zh", "th", "ru", "ar", "hi"].contains(langPrefix) {
                return false
            }
            if !targetHasCJK && ["zh", "ja", "ko"].contains(langPrefix) && containsVietnameseDiacritics(targetTitle) {
                return false
            }
        }

        let bodyLines = parsedLines.map(\.text).filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !bodyLines.isEmpty else { return false }
        let sampleText = bodyLines.prefix(40).joined(separator: " ")
        var letterCount = 0
        var cjkCount = 0
        var vietScalarCount = 0
        let vietSet = CharacterSet(charactersIn: "ăâđêôơưĂÂĐÊÔƠƯáàảãạấầẩẫậắằẳẵặéèẻẽẹếềểễệíìỉĩịóòỏõọốồổỗộớờởỡợúùủũụứừửữựýỳỷỹỵ")
        for sc in sampleText.unicodeScalars {
            let v = sc.value
            if (0x4E00...0x9FFF).contains(v) || (0x3400...0x4DBF).contains(v)
                || (0x3040...0x30FF).contains(v) || (0xAC00...0xD7AF).contains(v) {
                cjkCount += 1
                letterCount += 1
            } else if CharacterSet.letters.contains(sc) {
                letterCount += 1
                if vietSet.contains(sc) {
                    vietScalarCount += 1
                }
            }
        }
        guard letterCount >= 20 else { return true }
        let cjkRatio = Double(cjkCount) / Double(letterCount)
        let vietRatio = Double(vietScalarCount) / Double(letterCount)

        // Pure Latin/Vietnamese track must NEVER match Chinese/Japanese/Korean lyrics!
        if !targetHasCJK && cjkRatio > 0.30 {
            return false
        }
        // Vietnamese-titled song must actually contain Vietnamese diacritics in its lyrics (blocks English/Korean covers!)
        if containsVietnameseDiacritics(targetTitle) && letterCount >= 55 && vietRatio < 0.035 {
            return false
        }
        return true
    }

    private static let shortSlashArtistRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\b([a-z0-9])\s*/\s*([a-z0-9])\b"#,
        options: [.caseInsensitive]
    )

    private static func normalizeTokens(_ s: String) -> Set<String> {
        let folded = s.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
        let rawParts = folded.components(separatedBy: CharacterSet.alphanumerics.inverted)
        let parts = rawParts.filter { $0.count >= 2 }
        if !parts.isEmpty {
            return Set(parts)
        }
        return Set(rawParts.filter { $0.count >= 1 })
    }

    private static func normalizeAccentedTokens(_ s: String) -> Set<String> {
        let lower = s.precomposedStringWithCanonicalMapping.lowercased()
        let rawParts = lower.components(separatedBy: CharacterSet.alphanumerics.inverted)
        let parts = rawParts.filter { $0.count >= 2 }
        if !parts.isEmpty { return Set(parts) }
        return Set(rawParts.filter { $0.count >= 1 })
    }

    private static func splitArtistSegments(_ raw: String) -> [String] {
        let cleaned = cleanArtistForLyrics(raw)
        var folded = cleaned.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .replacingOccurrences(of: "Đ", with: "d")
            .replacingOccurrences(of: "feat.", with: ",")
            .replacingOccurrences(of: "ft.", with: ",")
            .replacingOccurrences(of: "featuring", with: ",")
            .replacingOccurrences(of: " và ", with: ",")
            .replacingOccurrences(of: " x ", with: ",")
            .replacingOccurrences(of: " × ", with: ",")
        if let rx = shortSlashArtistRegex {
            let range = NSRange(folded.startIndex..., in: folded)
            folded = rx.stringByReplacingMatches(in: folded, range: range, withTemplate: "$1$2")
        }
        let rawSegs = folded
            .components(separatedBy: CharacterSet(charactersIn: "&,/、;+()[]"))
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let longSegs = rawSegs.filter { $0.count >= 2 }
        if !longSegs.isEmpty {
            return longSegs
        }
        return rawSegs.filter { $0.count >= 1 }
    }

    static func titleMatchScore(target: String, candidate: String) -> Double {
        let tRaw = stripTrackNoise(target).precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        let cRaw = stripTrackNoise(candidate).precomposedStringWithCanonicalMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        let t = tRaw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let c = cRaw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .replacingOccurrences(of: "đ", with: "d")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty || c.isEmpty { return 0 }

        // Diacritic consistency multiplier:
        // - When BOTH sides have Vietnamese accents, require accented-token consistency (blocks "Mưa" vs "Mùa").
        // - When a single-word accented Vietnamese target ("Mưa") meets an unaccented single-word candidate ("Mua"),
        //   block the collision because stripping accents flips the word's meaning completely.
        var diacriticFactor = 1.0
        let tHasVi = containsVietnameseDiacritics(tRaw)
        let cHasVi = containsVietnameseDiacritics(cRaw)
        if tHasVi && cHasVi {
            let ta = normalizeAccentedTokens(tRaw)
            let ca = normalizeAccentedTokens(cRaw)
            if !ta.isEmpty && !ca.isEmpty {
                let exactAccInter = Double(ta.intersection(ca).count)
                let foldedInter = Double(normalizeTokens(t).intersection(normalizeTokens(c)).count)
                if foldedInter > 0 {
                    let accRatio = exactAccInter / foldedInter
                    if accRatio < 0.55 {
                        diacriticFactor = 0.48
                    } else if accRatio < 0.85 {
                        diacriticFactor = 0.82
                    }
                }
            }
        } else if tHasVi && !cHasVi {
            let tWords = normalizeTokens(t)
            let cWords = normalizeTokens(c)
            if tWords.count == 1 && cWords.count == 1 {
                diacriticFactor = 0.55
            }
        }

        if t == c { return 1.0 * diacriticFactor }

        let tSet = normalizeTokens(t)
        let cSet = normalizeTokens(c)
        guard !tSet.isEmpty && !cSet.isEmpty else {
            return ((c == t) ? 1.0 : ((t.count >= 4 && c.count >= 4 && (c.contains(t) || t.contains(c))) ? 0.72 : 0.0)) * diacriticFactor
        }
        let inter = Double(tSet.intersection(cSet).count)
        guard inter > 0 else { return 0.0 }
        let recall = inter / Double(tSet.count)
        let precision = inter / Double(cSet.count)
        let f1 = (recall + precision) > 0 ? (2.0 * recall * precision / (recall + precision)) : 0

        // Crucial fix: NEVER allow a 1-word title like "Mưa" to match "Mưa Rơi Lặng Thầm" (precision=0.25 -> F1=0.40)!
        // Only grant a mild substring bonus when precision is genuinely high (>= 0.65) or target has >= 3 matched tokens.
        if (c.contains(t) || t.contains(c)) && (precision >= 0.65 || (recall >= 0.99 && tSet.count >= 3 && precision >= 0.50)) {
            return max(f1, min(0.90, 0.52 + 0.38 * precision)) * diacriticFactor
        }
        return f1 * diacriticFactor
    }

    /// Whole-token multi-artist similarity:
    /// - `"OSAD & Hà An Huy"` matches `"OSAD"` or `"Hà An Huy"` (1.0)
    /// - `"Min"` NEVER matches `"Minh Hằng"` (substring inside a different word is rejected!)
    /// - `"Anh"` NEVER matches `"Phương Anh"` (single generic token mismatch!)
    static func artistMatchScore(target: String, candidate: String) -> Double {
        let tSegs = splitArtistSegments(target)
        let cSegs = splitArtistSegments(candidate)
        if tSegs.isEmpty || cSegs.isEmpty { return 0 }
        var bestSeg = 0.0
        var matchedTargetSegs = 0
        for ts in tSegs {
            var segBest = 0.0
            let tTok = normalizeTokens(ts)
            for cs in cSegs {
                if ts == cs {
                    segBest = 1.0
                    break
                }
                let cTok = normalizeTokens(cs)
                if !tTok.isEmpty && !cTok.isEmpty {
                    let inter = Double(tTok.intersection(cTok).count)
                    if inter > 0 {
                        let f1 = 2.0 * inter / Double(tTok.count + cTok.count)
                        // Whole-token subset boost ONLY when shorter artist has >= 2 tokens or is a distinct >= 4-char stage name
                        // (e.g. "Minh Vương M4U" contains whole token "m4u", "Đen Vâu" contains whole token "den" -> only if exact token)
                        let shorterCount = min(tTok.count, cTok.count)
                        let isSubset = tTok.isSubset(of: cTok) || cTok.isSubset(of: tTok)
                        if isSubset && (shorterCount >= 2 || (shorterCount == 1 && (tTok.first?.count ?? 0) >= 4 && (cTok.first?.count ?? 0) >= 4)) {
                            segBest = max(segBest, max(f1, 0.84))
                        } else if isSubset && tTok.count == 1 && (tTok.first == "m4u" || tTok.first == "mtp" || tTok.first == "den" || tTok.first == "bui") {
                            segBest = max(segBest, max(f1, 0.78))
                        } else {
                            segBest = max(segBest, f1)
                        }
                    }
                }
            }
            if segBest >= 0.70 { matchedTargetSegs += 1 }
            bestSeg = max(bestSeg, segBest)
        }
        let coverage = Double(matchedTargetSegs) / Double(tSegs.count)
        return max(bestSeg * 0.80 + coverage * 0.20, coverage)
    }

    /// Strict gate preventing wrong-song, wrong-artist, wrong-version (Remix/Cover/Instrumental/Mashup),
    /// and wrong-duration lyric collisions across ALL providers.
    static func strictLyricsTrackMatchScore(
        targetTitle: String,
        targetArtist: String,
        targetDuration: Double?,
        candidateTitle: String,
        candidateArtist: String,
        candidateDuration: Double?
    ) -> Double? {
        let featuredArtists = extractFeaturedArtists(from: targetTitle)
        var cleanTargetTitle = stripTrackNoise(targetTitle)
        let cleanTargetArtist = cleanArtistForLyrics(targetArtist)
        let cleanCandidateArtist = cleanArtistForLyrics(candidateArtist)

        // HARD REJECT mismatched track versions (Instrumental / Karaoke / Cover / Remix / Mashup / Sped Up / Short / Lofi / Live)
        // unless the user's target track itself explicitly requests that version!
        let qFullLower = (targetTitle + " " + targetArtist).lowercased()
        let cTitleLower = candidateTitle.lowercased()
        let cTitleRange = NSRange(location: 0, length: (cTitleLower as NSString).length)
        let qFullRange = NSRange(location: 0, length: (qFullLower as NSString).length)
        for rx in Self.hardRejectVersionTagRegexes {
            if rx.firstMatch(in: cTitleLower, range: cTitleRange) != nil &&
               rx.firstMatch(in: qFullLower, range: qFullRange) == nil {
                return nil
            }
        }

        // Handle BOTH `"Title - Artist"` AND `"Artist - Title"` embedded upload titles!
        var inferredDashArtist: String? = nil
        var alternateDashTitles: [String] = []
        if let dashRange = cleanTargetTitle.range(of: " - ", options: .backwards) {
            let prefix = String(cleanTargetTitle[..<dashRange.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
            let suffix = String(cleanTargetTitle[dashRange.upperBound...]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !prefix.isEmpty && !suffix.isEmpty {
                if !cleanTargetArtist.isEmpty && artistMatchScore(target: cleanTargetArtist, candidate: suffix) >= 0.78 {
                    cleanTargetTitle = prefix
                } else if !cleanTargetArtist.isEmpty && artistMatchScore(target: cleanTargetArtist, candidate: prefix) >= 0.78 {
                    cleanTargetTitle = suffix
                } else {
                    alternateDashTitles.append(prefix)
                    alternateDashTitles.append(suffix)
                    inferredDashArtist = cleanTargetArtist.isEmpty ? "\(prefix), \(suffix)" : suffix
                }
            }
        }
        guard !cleanTargetTitle.isEmpty else { return nil }

        var tScore = titleMatchScore(target: cleanTargetTitle, candidate: candidateTitle)
        for altT in alternateDashTitles {
            tScore = max(tScore, titleMatchScore(target: altT, candidate: candidateTitle))
        }
        // Tightened title floor: prevents partial 1-word overlap false matches like "Mưa" vs "Mưa Rơi Lặng Thầm"
        guard tScore >= 0.66 else { return nil }

        var artistPool: [String] = []
        if !cleanTargetArtist.isEmpty { artistPool.append(cleanTargetArtist) }
        if let dashArtist = inferredDashArtist, !dashArtist.isEmpty { artistPool.append(dashArtist) }
        artistPool.append(contentsOf: featuredArtists)
        let unionedTargetArtists = artistPool
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: ", ")

        var aScore = 0.0
        if !cleanTargetArtist.isEmpty {
            aScore = artistMatchScore(target: unionedTargetArtists, candidate: cleanCandidateArtist)
            // HARD GATE: require genuine artist match (>= 0.50) whenever target artist is known!
            guard aScore >= 0.50 else { return nil }
        } else if !unionedTargetArtists.isEmpty {
            aScore = artistMatchScore(target: unionedTargetArtists, candidate: cleanCandidateArtist)
            if !featuredArtists.isEmpty {
                guard aScore >= 0.50 else { return nil }
            }
        } else {
            // Unknown target artist: demand near-exact title match so random same-keyword songs never slip in!
            guard tScore >= 0.85 else { return nil }
        }

        var score = tScore * 62.0 + aScore * 38.0

        if let td = targetDuration, let cd = candidateDuration, td > 15, cd > 15 {
            let diff = abs(td - cd)
            // Strict timing-first duration gate:
            // - Exact title + exact artist: allow up to ±22s (radio edit / brief outro), penalizing >5s heavily.
            // - Partial/fuzzy matches: enforce strict ±14s gate so drifted cuts or wrong versions never collide!
            let maxAllowedDiff: Double = (tScore >= 0.96 && aScore >= 0.92) ? 22.0 : 14.0
            guard diff <= maxAllowedDiff else { return nil }
            if diff <= 2.0 { score += 32.0 - diff * 3.0 }
            else if diff <= 5.0 { score += 18.0 - (diff - 2.0) * 3.0 }
            else if diff <= 10.0 { score -= (diff - 5.0) * 3.0 }
            else { score -= 15.0 + (diff - 10.0) * 1.8 }
        }

        for rx in Self.trackNoiseWordRegexes {
            if rx.firstMatch(in: cTitleLower, range: cTitleRange) != nil &&
               rx.firstMatch(in: qFullLower, range: qFullRange) == nil {
                score -= 28.0
            }
        }

        let minThreshold: Double = cleanTargetArtist.isEmpty ? 52.0 : 62.0
        guard score >= minThreshold else { return nil }
        return score
    }

    private static func bestDurationMatchWithScore<T>(
        candidates: [(title: String, artist: String, duration: Double?, value: T)],
        targetTitle: String,
        targetArtist: String,
        targetDuration: Double?
    ) -> (score: Double, value: T)? {
        var best: (score: Double, value: T)?
        for c in candidates {
            guard let score = strictLyricsTrackMatchScore(
                targetTitle: targetTitle,
                targetArtist: targetArtist,
                targetDuration: targetDuration,
                candidateTitle: c.title,
                candidateArtist: c.artist,
                candidateDuration: c.duration
            ) else { continue }
            if best == nil || score > best!.score {
                best = (score, c.value)
            }
        }
        return best
    }

    private static func bestDurationMatch<T>(
        candidates: [(title: String, artist: String, duration: Double?, value: T)],
        targetTitle: String,
        targetArtist: String,
        targetDuration: Double?
    ) -> T? {
        bestDurationMatchWithScore(
            candidates: candidates,
            targetTitle: targetTitle,
            targetArtist: targetArtist,
            targetDuration: targetDuration
        )?.value
    }

    static func xmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func formatTTMLTime(ms: Double) -> String {
        let clamped = max(0, ms)
        let totalSec = clamped / 1000.0
        let mins = Int(totalSec) / 60
        let secs = totalSec - Double(mins * 60)
        return String(format: "%02d:%06.3f", mins, secs)
    }
}

// MARK: - RFC-3986 Safe `meine-music://` Track & Collection Payloads

struct MeineMusicTrackPayload: Codable, Hashable, Sendable {
    var engine: MeineMusicEngineKind
    var pluginKey: String
    var scriptURL: String?
    var trackID: String
    var platform: String
    var title: String
    var artist: String
    var album: String?
    var duration: Double?
    var artwork: String?
    var extraURL: String?
    var rawItemJSON: String?
}

struct MeineMusicCollectionPayload: Codable, Hashable, Sendable {
    var kind: String // "album" or "playlist"
    var pluginKey: String
    var scriptURL: String
    var collectionID: String
    var title: String
    var rawItemJSON: String
}

// MARK: - Meine Music Upstream Engine (Catalog, Search, Detail, Stream Resolution, Two-Stage Lyrics Waterfall)

enum MeineMusicUpstreamEngine {
    static let scheme = "meine-music"

    private actor StreamResolutionCache {
        static let shared = StreamResolutionCache()
        private struct Entry: Sendable {
            let stream: MeineResolvedAudioStream
            let cachedAt: Date
            var lastAccessedAt: Date
        }

        private let maxEntries = 180
        private let ttlSeconds: TimeInterval = 720 // 12-minute TTL
        private var entries: [String: Entry] = [:]

        func get(_ key: String) -> MeineResolvedAudioStream? {
            guard var e = entries[key] else { return nil }
            let now = Date()
            guard now.timeIntervalSince(e.cachedAt) < ttlSeconds else {
                entries.removeValue(forKey: key)
                return nil
            }
            e.lastAccessedAt = now
            entries[key] = e
            return e.stream
        }

        func set(_ key: String, stream: MeineResolvedAudioStream) {
            let now = Date()
            entries[key] = Entry(stream: stream, cachedAt: now, lastAccessedAt: now)
            guard entries.count > maxEntries else { return }
            // Prune expired entries first before evicting least-recently-used live entries.
            entries = entries.filter { now.timeIntervalSince($0.value.cachedAt) < ttlSeconds }
            while entries.count > maxEntries,
                  let oldest = entries.min(by: { $0.value.lastAccessedAt < $1.value.lastAccessedAt })?.key {
                entries.removeValue(forKey: oldest)
            }
        }

        func invalidate(prefix: String) {
            entries = entries.filter { !$0.key.hasPrefix(prefix) }
        }
    }

    static func isMusicScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.lowercased().hasPrefix("meine-music://")
    }

    static func isTrackScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.lowercased().hasPrefix("meine-music://track")
    }

    static func isCollectionScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        let low = raw.lowercased()
        return low.hasPrefix("meine-music://album") || low.hasPrefix("meine-music://playlist")
    }

    static func buildTrackURL(_ payload: MeineMusicTrackPayload) -> String {
        let encoded = b64URLEncode(payload)
        let key = MeineMusicRepoParser.sanitizeKey(payload.pluginKey)
        return "meine-music://track?p=\(key)&q=\(encoded)"
    }

    static func parseTrackURL(_ raw: String) -> MeineMusicTrackPayload? {
        guard isTrackScheme(raw),
              let comps = URLComponents(string: raw),
              let q = comps.queryItems?.first(where: { $0.name == "q" })?.value else { return nil }
        return b64URLDecode(q, as: MeineMusicTrackPayload.self)
    }

    static func buildCollectionURL(_ payload: MeineMusicCollectionPayload) -> String {
        let encoded = b64URLEncode(payload)
        let key = MeineMusicRepoParser.sanitizeKey(payload.pluginKey)
        let host = payload.kind == "album" ? "album" : "playlist"
        return "meine-music://\(host)?p=\(key)&q=\(encoded)"
    }

    static func parseCollectionURL(_ raw: String) -> MeineMusicCollectionPayload? {
        guard isCollectionScheme(raw),
              let comps = URLComponents(string: raw),
              let q = comps.queryItems?.first(where: { $0.name == "q" })?.value else { return nil }
        return b64URLDecode(q, as: MeineMusicCollectionPayload.self)
    }

    private static func b64URLEncode<T: Encodable>(_ value: T) -> String {
        guard let data = try? JSONEncoder().encode(value) else { return "" }
        return data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func b64URLDecode<T: Decodable>(_ raw: String, as type: T.Type) -> T? {
        var s = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = s.count % 4
        if rem > 0 { s += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: s) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func role(for config: JSONValue) -> MeineMusicRole {
        MeineMusicRole(rawValue: (config["role"]?.string ?? "audio").lowercased()) ?? .audio
    }

    static func engineKind(for config: JSONValue) -> MeineMusicEngineKind {
        MeineMusicEngineKind(rawValue: (config["engine"]?.string ?? "musicfree").lowercased()) ?? .musicfree
    }

    // MARK: Catalog Browse
    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre? = nil
    ) async -> CatalogPageResult {
        let role = role(for: config)
        guard role.canBrowseOrSearchAudio else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
        }
        let engine = engineKind(for: config)
        let key = config["key"]?.string ?? upstreamID
        let siteName = config["name"]?.string ?? key

        if engine == .native {
            let items: [CatalogItem]
            switch key.lowercased() {
            case "soundcloud":
                items = await MeineNativeMusicEngine.fetchSoundCloudCatalog(page: page, query: genre?.name)
            case "audius":
                items = await MeineNativeMusicEngine.fetchAudiusCatalog(page: page, query: genre?.name)
            case "deezer":
                items = await MeineNativeMusicEngine.fetchDeezerCatalog(page: page, query: genre?.name)
            case "netease-native":
                items = await MeineNativeMusicEngine.fetchNetEaseCatalog(page: page, query: genre?.name)
            default:
                items = []
            }
            let hydrated = await MeineMusicCoverHydrator.shared.hydrateCovers(for: items)
            return CatalogPageResult(items: hydrated, hasNextPage: hydrated.count >= 20, nextPage: page + 1, error: nil)
        }

        guard engine == .musicfree,
              let scriptURL = config["scriptURL"]?.string, !scriptURL.isEmpty,
              let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: scriptURL) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được mã nguồn plugin nhạc \(siteName).")
        }

        // Try getTopLists -> getTopListDetail first (only on page 1 when no genre filter is active), fallback to search(genre/top, page, "music")
        var collected: [CatalogItem] = []
        if page == 1, genre == nil,
           let topGroups = await MusicFreeJSRuntime.shared.invoke(pluginKey: key, script: loaded.script, scriptHash: loaded.sha256Hash, method: "getTopLists", args: [], budgetSeconds: 8.0)?.array {
            for grp in topGroups {
                if let firstChart = grp["data"]?.array?.first {
                    if let detail = await MusicFreeJSRuntime.shared.invoke(pluginKey: key, script: loaded.script, scriptHash: loaded.sha256Hash, method: "getTopListDetail", args: [firstChart], budgetSeconds: 9.0),
                       let list = detail["musicList"]?.array ?? detail.array {
                        collected = list.compactMap { mapMusicFreeTrack($0, pluginKey: key, siteName: siteName, scriptURL: scriptURL) }
                        if !collected.isEmpty { break }
                    }
                }
            }
        }
        if collected.isEmpty {
            let fallbackQuery = (genre?.name.isEmpty == false) ? genre!.name : "热门"
            let searchRes = await search(upstreamID: upstreamID, config: config, query: fallbackQuery, page: page)
            collected = searchRes.items
        }
        collected = await MeineMusicCoverHydrator.shared.hydrateCovers(for: collected)
        return CatalogPageResult(items: collected, hasNextPage: collected.count >= 15, nextPage: page + 1, error: nil)
    }

    // MARK: Search
    static func search(
        upstreamID: String,
        config: JSONValue,
        query: String,
        page: Int = 1,
        creatorRole: CreatorRole? = nil
    ) async -> (items: [CatalogItem], error: String?) {
        let role = role(for: config)
        guard role.canBrowseOrSearchAudio else { return ([], nil) }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return ([], nil) }
        let isCreatorSearch = (creatorRole != nil)

        let engine = engineKind(for: config)
        let key = config["key"]?.string ?? upstreamID
        let siteName = config["name"]?.string ?? key

        if engine == .native {
            let items: [CatalogItem]
            switch key.lowercased() {
            case "soundcloud":
                items = await MeineNativeMusicEngine.fetchSoundCloudCatalog(page: page, query: trimmed)
            case "audius":
                items = await MeineNativeMusicEngine.fetchAudiusCatalog(page: page, query: trimmed)
            case "deezer":
                items = await MeineNativeMusicEngine.fetchDeezerCatalog(page: page, query: trimmed)
            case "netease-native":
                items = await MeineNativeMusicEngine.fetchNetEaseCatalog(page: page, query: trimmed)
            default:
                items = []
            }
            let filtered = isCreatorSearch
                ? items.filter { item in
                    let creators = CatalogWorkGrouper.buildWork(from: [item], sourceID: SourceID(rawValue: "tmp")).allCreators
                    return SearchRelevanceScorer.matchesCreator(queryName: trimmed, creators: creators)
                        || SearchRelevanceScorer.fold(item.artist ?? "").contains(SearchRelevanceScorer.fold(trimmed))
                }
                : items
            let hydrated = await MeineMusicCoverHydrator.shared.hydrateCovers(for: filtered)
            return (hydrated, nil)
        }

        guard engine == .musicfree,
              let scriptURL = config["scriptURL"]?.string, !scriptURL.isEmpty,
              let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: scriptURL) else {
            return ([], "Không tải được plugin nhạc \(siteName).")
        }

        var mapped: [CatalogItem] = []
        if isCreatorSearch {
            // Try artist endpoint first if plugin supports `artist` + `getArtistWorks`, else fall back to `music` filtered by artist!
            if let artistRes = await MusicFreeJSRuntime.shared.invoke(
                pluginKey: key,
                script: loaded.script,
                scriptHash: loaded.sha256Hash,
                method: "search",
                args: [.string(trimmed), .number(1), .string("artist")],
                budgetSeconds: 5.5
            ) {
                let artistRows = artistRes["data"]?.array ?? artistRes.array ?? []
                let needle = SearchRelevanceScorer.fold(trimmed)
                let matchedArtist = artistRows.first { row in
                    let nm = SearchRelevanceScorer.fold(row["name"]?.string ?? row["artist"]?.string ?? row["title"]?.string ?? "")
                    return !nm.isEmpty && (nm == needle || nm.contains(needle) || needle.contains(nm))
                } ?? artistRows.first
                if let matchedArtist,
                   let worksRes = await MusicFreeJSRuntime.shared.invoke(
                    pluginKey: key,
                    script: loaded.script,
                    scriptHash: loaded.sha256Hash,
                    method: "getArtistWorks",
                    args: [matchedArtist, .number(Double(page)), .string("music")],
                    budgetSeconds: 6.0
                   ) {
                    let workRows = worksRes["data"]?.array ?? worksRes.array ?? []
                    mapped = workRows.compactMap { row -> CatalogItem? in
                        guard var item = mapMusicFreeTrack(row, pluginKey: key, siteName: siteName, scriptURL: scriptURL) else { return nil }
                        if !item.tags.contains("meine:creator-hit") { item.tags.append("meine:creator-hit") }
                        return item
                    }
                }
            }
        }

        if mapped.isEmpty {
            guard let res = await MusicFreeJSRuntime.shared.invoke(
                pluginKey: key,
                script: loaded.script,
                scriptHash: loaded.sha256Hash,
                method: "search",
                args: [.string(trimmed), .number(Double(page)), .string("music")],
                budgetSeconds: 7.5
            ) else {
                return ([], nil)
            }
            let rows = res["data"]?.array ?? res.array ?? []
            mapped = rows.compactMap { mapMusicFreeTrack($0, pluginKey: key, siteName: siteName, scriptURL: scriptURL) }
            if isCreatorSearch {
                let needle = SearchRelevanceScorer.fold(trimmed)
                mapped = mapped.filter { item in
                    let aFold = SearchRelevanceScorer.fold(item.artist ?? item.subtitle)
                    return aFold.contains(needle) || needle.contains(aFold) && aFold.count >= 2
                }
            }
        }
        let hydrated = await MeineMusicCoverHydrator.shared.hydrateCovers(for: mapped)
        return (hydrated, nil)
    }

    // MARK: Album / Playlist Detail Hydration
    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        guard let parsed = parseCollectionURL(detailSchemeURL),
              let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: parsed.scriptURL),
              let rawData = parsed.rawItemJSON.data(using: .utf8),
              let rawVal = JSONValue.decodeFast(from: rawData) else {
            return nil
        }
        let method = parsed.kind == "album" ? "getAlbumInfo" : "getMusicSheetInfo"
        guard let res = await MusicFreeJSRuntime.shared.invoke(
            pluginKey: parsed.pluginKey,
            script: loaded.script,
            scriptHash: loaded.sha256Hash,
            method: method,
            args: [rawVal, .number(1)],
            budgetSeconds: 9.0
        ) else { return nil }
        let list = res["musicList"]?.array ?? res["data"]?.array ?? []
        var tracks = list.compactMap { mapMusicFreeTrack($0, pluginKey: parsed.pluginKey, siteName: source.name, scriptURL: parsed.scriptURL) }
        guard !tracks.isEmpty else { return nil }
        tracks = await MeineMusicCoverHydrator.shared.hydrateCovers(for: tracks)
        var copy = work
        copy.episodes = tracks
        return copy
    }

    // MARK: Playable Stream Resolution (Quality Fallback + LX Rescue + 5-min Cache)
    static func resolveTrackStream(
        trackURL: String,
        preferredQuality: MeineMusicQuality,
        installedUpstreams: [UpstreamDescriptor],
        forceRefresh: Bool = false
    ) async -> MeineResolvedAudioStream? {
        guard let payload = parseTrackURL(trackURL) else { return nil }
        let cacheKey = "\(payload.pluginKey)|\(payload.trackID)|\(preferredQuality.rawValue)"
        if forceRefresh {
            await StreamResolutionCache.shared.invalidate(prefix: "\(payload.pluginKey)|\(payload.trackID)|")
        } else if let hit = await StreamResolutionCache.shared.get(cacheKey) {
            return hit
        }

        let resolved: MeineResolvedAudioStream?
        switch payload.engine {
        case .native:
            switch payload.pluginKey.lowercased() {
            case "soundcloud":
                resolved = await MeineNativeMusicEngine.resolveSoundCloudStream(transcodeURL: payload.extraURL ?? "")
            case "audius":
                if let direct = payload.extraURL, direct.hasPrefix("http") {
                    resolved = MeineResolvedAudioStream(streamURL: direct, headers: [:], actualQuality: .high320, mimeHint: "audio/mpeg", lyrics: nil, isPreview: false, providerName: "Audius 320k")
                } else {
                    resolved = nil
                }
            case "deezer":
                resolved = await MeineNativeMusicEngine.resolveDeezerFullTrack(
                    payload: payload,
                    preferredQuality: preferredQuality,
                    installedUpstreams: installedUpstreams
                )
            case "netease-native":
                resolved = await LXAudioResolverPool.shared.resolve(
                    platform: "wy",
                    musicInfo: ["songmid": payload.trackID, "id": payload.trackID, "name": payload.title, "singer": payload.artist],
                    preferredQuality: preferredQuality,
                    installedUpstreams: installedUpstreams
                )
            default:
                resolved = nil
            }

        case .musicfree:
            var mfResult: MeineResolvedAudioStream?
            if let scriptURL = payload.scriptURL,
               let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: scriptURL),
               let rawJSON = payload.rawItemJSON,
               let rawData = rawJSON.data(using: .utf8),
               let musicItemVal = JSONValue.decodeFast(from: rawData) {
                for q in preferredQuality.musicFreeFallbackChain {
                    if let res = await MusicFreeJSRuntime.shared.invoke(
                        pluginKey: payload.pluginKey,
                        script: loaded.script,
                        scriptHash: loaded.sha256Hash,
                        method: "getMediaSource",
                        args: [musicItemVal, .string(q)],
                        budgetSeconds: 11.0
                    ), let u = res["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       (u.hasPrefix("http://") || u.hasPrefix("https://")) {
                        var hdrs: [String: String] = [:]
                        if let hObj = res["headers"]?.object {
                            for (hk, hv) in hObj {
                                if let s = hv.stringified, !s.isEmpty { hdrs[hk] = s }
                            }
                        }
                        if let ua = res["userAgent"]?.string, !ua.isEmpty, hdrs["User-Agent"] == nil {
                            hdrs["User-Agent"] = ua
                        }
                        let actualQ = MeineMusicQuality.fromBadgeOrLX(q)
                        let mime = inferAudioMime(url: u, quality: actualQ)
                        mfResult = MeineResolvedAudioStream(
                            streamURL: u,
                            headers: hdrs,
                            actualQuality: actualQ,
                            mimeHint: mime,
                            lyrics: nil,
                            isPreview: false,
                            providerName: payload.pluginKey
                        )
                        break
                    }
                }
            }
            let isLikelyPreviewClip: (String) -> Bool = { rawURL in
                let low = rawURL.lowercased()
                return low.contains("cdnt-preview.dzcdn.net")
                    || low.contains("audio-ssl.itunes.apple.com")
                    || low.contains("p.scdn.co/mp3-preview")
                    || low.contains("preview.")
                    || low.contains("/preview")
                    || low.contains("preview=1")
                    || (low.contains("126.net") && low.contains("trial"))
            }
            if let mfResult {
                resolved = mfResult
            } else if let direct = payload.extraURL,
                      direct.hasPrefix("http"),
                      !isLikelyPreviewClip(direct) {
                resolved = MeineResolvedAudioStream(streamURL: direct, headers: [:], actualQuality: .standard128, mimeHint: inferAudioMime(url: direct, quality: .standard128), lyrics: nil, isPreview: false, providerName: payload.pluginKey)
            } else {
                // Automatic cross-match rescue via LX / Audius if MusicFree CDN expired or only gave a 30s preview!
                resolved = await MeineNativeMusicEngine.resolveDeezerFullTrack(
                    payload: payload,
                    preferredQuality: preferredQuality,
                    installedUpstreams: installedUpstreams
                )
            }

        case .lx:
            resolved = await LXAudioResolverPool.shared.resolve(
                platform: payload.platform.isEmpty ? "wy" : payload.platform,
                musicInfo: ["songmid": payload.trackID, "id": payload.trackID, "name": payload.title, "singer": payload.artist],
                preferredQuality: preferredQuality,
                installedUpstreams: installedUpstreams
            )
        }

        if let resolved {
            await StreamResolutionCache.shared.set(cacheKey, stream: resolved)
        }
        return resolved
    }

    // MARK: Ordered MusicFree Lyrics Plugins (User-Added First, Never Re-Adding Explicitly Disabled Built-Ins)
    static let defaultBuiltInLyricsAPIs: [(key: String, name: String, scriptURL: String)] = {
        let lyricsBase = "https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/music"
        return [
            ("mf_lrc_zingmp3", "Zing MP3 Lyrics (Karaoke & LRC)", "\(lyricsBase)/mf_lrc_zingmp3.js"),
            ("mf_lrc_nhaccuatui", "NhacCuaTui Lyrics (Synced LRC)", "\(lyricsBase)/mf_lrc_nhaccuatui.js"),
            ("mf_lrc_lrcred", "LRC.red (Apple TTML)", "\(lyricsBase)/mf_lrc_lrcred.js"),
            ("mf_lrc_lyricsplus", "LyricsPlus (KPoe Word-Sync)", "\(lyricsBase)/mf_lrc_lyricsplus.js"),
            ("mf_lrc_simpmusic", "SimpMusic Lyrics (V-Pop ELRC)", "\(lyricsBase)/mf_lrc_simpmusic.js"),
            ("mf_lrc_apple_ttml", "LrcApi · Apple Syllable TTML", "\(lyricsBase)/mf_lrc_apple_ttml.js"),
            ("mf_lrc_vpop", "V-Pop Lyrics · Nhạc Việt", "\(lyricsBase)/mf_lrc_vpop.js"),
            ("mf_lrc_lrclib", "LRCLIB · Synced LRC", "\(lyricsBase)/mf_lrc_lrclib.js"),
            ("mf_lrc_unison", "Unison Lyrics (TTML)", "\(lyricsBase)/mf_lrc_unison.js"),
            ("mf_lrc_amll", "AMLL TTML DB (Hand-Timed)", "\(lyricsBase)/mf_lrc_amll.js"),
            ("mf_lrc_qqmusic", "QQ Music · Song Ngữ & LRC", "\(lyricsBase)/mf_lrc_qqmusic.js"),
            ("mf_lrc_kugou_pro", "KuGou Pro · Synced LRC", "\(lyricsBase)/mf_lrc_kugou_pro.js"),
            ("mf_lrc_netease", "NetEase Lyrics API", "\(lyricsBase)/mf_lrc_netease.js"),
            ("mf_lrcmux", "LrcMux (Word-Synced)", "\(lyricsBase)/mf_lrcmux.js"),
            ("mf_megalobiz", "Megalobiz LRC (Quốc tế)", "\(lyricsBase)/mf_megalobiz.js"),
            ("mf_lrc_lyricsovh", "Lyrics.ovh · US-UK & Global", "\(lyricsBase)/mf_lrc_lyricsovh.js"),
            ("mf_lrc_xiaogou", "XiaoGou Lyrics API", "\(lyricsBase)/mf_lrc_xiaogou.js"),
            ("mf_lrc_xiaoyun", "XiaoYun Lyrics API", "\(lyricsBase)/mf_lrc_xiaoyun.js"),
            ("mf_lrc_migu", "MiGu Lyrics API", "\(lyricsBase)/mf_lrc_migu.js"),
            ("mf_lrc_qishui", "QiShui Lyrics API", "\(lyricsBase)/mf_lrc_qishui.js"),
            ("mf_lrc_streetvoice", "StreetVoice Lyrics API", "\(lyricsBase)/mf_lrc_streetvoice.js"),
            ("mf_lrc_zongzi", "ZongZi Lyrics API", "\(lyricsBase)/mf_lrc_zongzi.js"),
            ("mf_lrc_wangyi", "WangYi Lyrics API", "\(lyricsBase)/mf_lrc_wangyi.js"),
            ("mf_lrc_udio", "Udio Lyrics API", "\(lyricsBase)/mf_lrc_udio.js"),
            ("mf_geciwang", "GeciWang Lyrics (歌词网)", "\(lyricsBase)/mf_geciwang.js"),
            ("mf_geciqianxun", "GeciQianXun Lyrics (歌词千寻)", "\(lyricsBase)/mf_geciqianxun.js")
        ]
    }()

    static func orderedMusicFreeLyricsTargets(
        installedUpstreams: [UpstreamDescriptor],
        builtInDefaults: [(key: String, name: String, scriptURL: String)] = defaultBuiltInLyricsAPIs,
        cap: Int
    ) -> [(key: String, name: String, scriptURL: String)] {
        guard cap > 0 else { return [] }
        let builtInKeySet = Set(builtInDefaults.map { $0.key.lowercased() })
        var enabledKeys: Set<String> = []
        var disabledKeys: Set<String> = []
        for u in installedUpstreams where u.kind == .meineMusic {
            let key = (u.config["key"]?.string ?? u.id).trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !key.isEmpty else { continue }
            if u.enabled {
                enabledKeys.insert(key)
            } else {
                disabledKeys.insert(key)
            }
        }
        disabledKeys.subtract(enabledKeys)

        var seenKeys: Set<String> = []
        var seenURLs: Set<String> = []
        var customLyrics: [(key: String, name: String, scriptURL: String)] = []
        var enabledBuiltInLyrics: [(key: String, name: String, scriptURL: String)] = []
        var hybridTargets: [(key: String, name: String, scriptURL: String)] = []

        func canAdd(key: String, url: String) -> Bool {
            let nk = key.lowercased()
            let nu = url.lowercased()
            guard !nk.isEmpty, !nu.isEmpty, !seenKeys.contains(nk), !seenURLs.contains(nu) else { return false }
            seenKeys.insert(nk)
            seenURLs.insert(nu)
            return true
        }

        for u in installedUpstreams where u.enabled && u.kind == .meineMusic {
            let eng = (u.config["engine"]?.string ?? "").lowercased()
            let role = (u.config["role"]?.string ?? "").lowercased()
            let sURL = (u.config["scriptURL"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let key = (u.config["key"]?.string ?? u.id).trimmingCharacters(in: .whitespacesAndNewlines)
            guard eng == "musicfree", !sURL.isEmpty, !key.isEmpty else { continue }
            let name = u.name ?? u.config["name"]?.string ?? key
            if role == "lyrics" {
                if !builtInKeySet.contains(key.lowercased()) {
                    if canAdd(key: key, url: sURL) {
                        customLyrics.append((key, name, sURL))
                    }
                } else if canAdd(key: key, url: sURL) {
                    enabledBuiltInLyrics.append((key, name, sURL))
                }
            } else if role == "hybrid" {
                if canAdd(key: key, url: sURL) {
                    hybridTargets.append((key, name, sURL))
                }
            }
        }

        var remainingBuiltIns: [(key: String, name: String, scriptURL: String)] = []
        for api in builtInDefaults {
            let nk = api.key.lowercased()
            if disabledKeys.contains(nk) { continue }
            if canAdd(key: api.key, url: api.scriptURL) {
                remainingBuiltIns.append(api)
            }
        }

        let ordered = customLyrics + enabledBuiltInLyrics + remainingBuiltIns + hybridTargets
        return Array(ordered.prefix(cap))
    }

    private static func preferMusicFirstForLyricsPlugin(key: String, name: String) -> Bool {
        let lk = key.lowercased()
        let ln = name.lowercased()
        return lk.contains("netease") || lk.contains("wangyi") || lk == "wy" || lk.hasSuffix("_wy")
            || ln.contains("netease") || ln.contains("wangyi")
    }

    static func dedupeAndRankLyricsCandidates(
        _ raw: [MeineResolvedLyricCandidate],
        duration: Double?,
        enforceTiming: Bool
    ) -> [MeineResolvedLyricCandidate] {
        struct Scored {
            var candidate: MeineResolvedLyricCandidate
            var trimmed: String
            var tier: Int // 2 = wordSynced, 1 = lineSynced, 0 = unsynced
        }
        var scored: [Scored] = []
        scored.reserveCapacity(raw.count)
        for var cand in raw {
            let trimmed = cand.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let hint = LyricFormat(rawValue: cand.formatRaw.lowercased())
            let parsed = LyricParser.parseWithMode(trimmed, formatHint: hint)
            if enforceTiming {
                guard LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: duration) else {
                    continue
                }
            } else {
                guard !parsed.lines.isEmpty else { continue }
            }
            let tier: Int = parsed.syncMode == .wordSynced ? 2 : (parsed.syncMode == .lineSynced ? 1 : 0)
            cand.isWordSynced = parsed.syncMode == .wordSynced
            if !cand.hasTranslation {
                cand.hasTranslation = parsed.lines.contains { ($0.translation?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false) }
            }
            scored.append(Scored(candidate: cand, trimmed: trimmed, tier: tier))
        }
        // Sort BEFORE deduplicating so the highest-confidence, best-timed track match is always kept.
        // Timing accuracy takes precedence over word-sync format so a drifted (±6–22s) studio/MV word-sync
        // NEVER overrides a duration-locked (≤2.5s) line-synced match!
        scored.sort { lhs, rhs in
            let lhsHigh = lhs.candidate.matchScore >= 82.0
            let rhsHigh = rhs.candidate.matchScore >= 82.0
            if lhsHigh != rhsHigh { return lhsHigh }

            if lhs.tier > 0 && rhs.tier > 0 {
                let lhsTight = (lhs.candidate.durationDiff ?? .infinity) <= 2.5
                let rhsTight = (rhs.candidate.durationDiff ?? .infinity) <= 2.5
                let lhsDrifted = (lhs.candidate.durationDiff ?? 0) > 5.0
                let rhsDrifted = (rhs.candidate.durationDiff ?? 0) > 5.0
                if lhsTight && rhsDrifted { return true }
                if rhsTight && lhsDrifted { return false }
                // A verified exact-duration match beats an unverified-duration hit with lower matchScore.
                if lhsTight && rhs.candidate.durationDiff == nil && lhs.candidate.matchScore >= rhs.candidate.matchScore + 10.0 {
                    return true
                }
                if rhsTight && lhs.candidate.durationDiff == nil && rhs.candidate.matchScore >= lhs.candidate.matchScore + 10.0 {
                    return false
                }
                // Significant duration/metadata score advantage (>= 12 pts) beats format tier.
                if abs(lhs.candidate.matchScore - rhs.candidate.matchScore) >= 12.0 {
                    return lhs.candidate.matchScore > rhs.candidate.matchScore
                }
            }
            if lhs.tier != rhs.tier { return lhs.tier > rhs.tier }
            if abs(lhs.candidate.matchScore - rhs.candidate.matchScore) >= 6.0 {
                return lhs.candidate.matchScore > rhs.candidate.matchScore
            }
            if lhs.candidate.priority != rhs.candidate.priority { return lhs.candidate.priority > rhs.candidate.priority }
            if lhs.candidate.hasTranslation != rhs.candidate.hasTranslation { return lhs.candidate.hasTranslation }
            return lhs.candidate.provider < rhs.candidate.provider
        }
        var seen: Set<String> = []
        var out: [MeineResolvedLyricCandidate] = []
        out.reserveCapacity(scored.count)
        for item in scored {
            let h = StableHash.sha256Hex(of: item.trimmed)
            if seen.insert(h).inserted {
                out.append(item.candidate)
            }
        }
        return out
    }

    private static func mapLRCLIBHitsToCandidates(
        _ hits: [LRCLIBHit],
        idPrefix: String,
        targetDuration: Double? = nil
    ) -> [MeineResolvedLyricCandidate] {
        hits.enumerated().map { idx, hit in
            let parsed = LyricParser.parseWithMode(hit.text)
            let artistTag = hit.artist.isEmpty ? "" : " — \(hit.artist)"
            let durTag: String = {
                guard let d = hit.duration, d > 1 else { return "" }
                let m = Int(d) / 60
                let s = Int(d) % 60
                return String(format: " (%d:%02d)", m, s)
            }()
            let wordSynced = parsed.syncMode == .wordSynced
            let durDiff: Double? = {
                guard let td = targetDuration, let cd = hit.duration, td > 10, cd > 10 else { return nil }
                return abs(td - cd)
            }()
            return MeineResolvedLyricCandidate(
                id: "\(idPrefix):\(StableHash.sha256Hex(of: hit.text).prefix(10))",
                provider: "LRCLIB",
                label: "LRCLIB · \(hit.title)\(artistTag)\(durTag)",
                formatRaw: parsed.format.rawValue,
                text: hit.text,
                isWordSynced: wordSynced,
                hasTranslation: false,
                priority: (wordSynced ? 88 : (parsed.isSynced ? 64 : 18)) - min(idx, 5),
                matchScore: hit.score,
                durationDiff: durDiff
            )
        }
    }

    // MARK: Parallel Lyrics Waterfall (lrc.red, LyricsPlus, LrcApi, SimpMusic, BetterLyrics, Portato QQ, AMLL, Unison, Paxsenix, NetEase, Zing MP3, Lyricify, LRCLIB, KuGou, QQ, Legato, Lyrics.ovh, MusicFree Plugins)
    static func resolveTrackLyrics(
        title: String,
        artist: String?,
        album: String?,
        duration: Double?,
        trackURL: String?,
        installedUpstreams: [UpstreamDescriptor],
        includeAllStages: Bool = false
    ) async -> [MeineResolvedLyricCandidate] {
        let payload = trackURL.flatMap(parseTrackURL)
        let neSongID: String? = (payload?.pluginKey == "netease-native" || payload?.platform == "wy") ? payload?.trackID : nil
        let rawTrimmedTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanedArtistStr = MeineNativeMusicEngine.cleanArtistForLyrics(artist)
        let cleanedArtist: String? = cleanedArtistStr.isEmpty ? nil : cleanedArtistStr

        let stage2Targets = orderedMusicFreeLyricsTargets(
            installedUpstreams: installedUpstreams,
            builtInDefaults: defaultBuiltInLyricsAPIs,
            cap: includeAllStages ? 30 : 10
        )

        func addStage1Tasks(to group: inout TaskGroup<[MeineResolvedLyricCandidate]>, qTitle: String, qArtist: String?, includeOwner: Bool) {
            if includeOwner, let payload, payload.engine == .musicfree, let scriptURL = payload.scriptURL, let rawJSON = payload.rawItemJSON {
                group.addTask {
                    if let c = await fetchMusicFreePluginLyric(pluginKey: payload.pluginKey, label: payload.pluginKey, scriptURL: scriptURL, rawItemJSON: rawJSON, trackDuration: duration) {
                        return [c]
                    }
                    return []
                }
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchLRCRedCandidates(title: qTitle, artist: qArtist, duration: duration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchLyricsPlusKPoe(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchLrcCxCandidates(title: qTitle, artist: qArtist, durationSec: duration, maxResults: 4)
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchSimpMusicCandidates(title: qTitle, artist: qArtist, duration: duration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchBoiduAppleTTML(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchBetterLyricsPortatoQRC(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchAMLLTTML(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchUnisonLyrics(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchPaxsenixAppleTTML(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchNetEaseCandidates(songID: includeOwner ? neSongID : nil, title: qTitle, artist: qArtist, duration: duration, maxSongs: 2)
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchZingMP3Lyrics(title: qTitle, artist: qArtist, duration: duration)
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchNhacCuaTuiLyrics(title: qTitle, artist: qArtist, duration: duration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchLyricifyLyrics(title: qTitle, artist: qArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                let cleanT = MeineNativeMusicEngine.stripTrackNoise(qTitle)
                let primaryA = MeineNativeMusicEngine.primaryArtistForLyrics(qArtist)
                var hits = await LyricsAPIResolver.fetchMultiFromLRCLIB(
                    title: cleanT.isEmpty ? qTitle : cleanT,
                    artist: qArtist,
                    album: album,
                    duration: duration,
                    maxSynced: 5,
                    bypassCache: includeAllStages
                )
                if hits.isEmpty && (cleanT != qTitle || (!primaryA.isEmpty && primaryA != qArtist)) {
                    hits = await LyricsAPIResolver.fetchMultiFromLRCLIB(
                        title: cleanT.isEmpty ? qTitle : cleanT,
                        artist: primaryA.isEmpty ? nil : primaryA,
                        album: nil,
                        duration: duration,
                        maxSynced: 5,
                        bypassCache: includeAllStages
                    )
                }
                if hits.isEmpty && !cleanT.isEmpty && cleanT != qTitle {
                    hits = await LyricsAPIResolver.fetchMultiFromLRCLIB(
                        title: qTitle,
                        artist: qArtist,
                        album: nil,
                        duration: duration,
                        maxSynced: 5,
                        bypassCache: includeAllStages
                    )
                }
                return mapLRCLIBHitsToCandidates(hits, idPrefix: "lrclib", targetDuration: duration)
            }
        }

        func addStage2Tasks(to group: inout TaskGroup<[MeineResolvedLyricCandidate]>) {
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchKuGouKRC(title: title, artist: cleanedArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchQQMusicQRC(title: title, artist: cleanedArtist, durationSec: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchBetterLyricsLegatoLRC(title: title, artist: cleanedArtist, duration: duration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchLyricsOvhPlain(title: title, artist: cleanedArtist) {
                    return [c]
                }
                return []
            }
            for lp in stage2Targets {
                group.addTask {
                    if let c = await searchAndFetchMusicFreeLyricPlugin(pluginKey: lp.key, pluginName: lp.name, scriptURL: lp.scriptURL, title: title, artist: cleanedArtist, duration: duration) {
                        return [c]
                    }
                    return []
                }
            }
        }

        var collected: [MeineResolvedLyricCandidate] = []
        if includeAllStages {
            // Manual picker / full scan: gather ALL Stage 1 & Stage 2 providers concurrently (never skip on 1 hit!).
            collected = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
                addStage1Tasks(to: &group, qTitle: rawTrimmedTitle, qArtist: cleanedArtist, includeOwner: true)
                addStage2Tasks(to: &group)
                var out: [MeineResolvedLyricCandidate] = []
                for await batch in group {
                    out.append(contentsOf: batch)
                }
                return out
            }
        } else {
            collected = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
                addStage1Tasks(to: &group, qTitle: rawTrimmedTitle, qArtist: cleanedArtist, includeOwner: true)
                var out: [MeineResolvedLyricCandidate] = []
                for await batch in group {
                    out.append(contentsOf: batch)
                }
                return out
            }
        }

        // Diacritic-folded fallback when Vietnamese track returns 0 hits in Stage 1.
        if collected.isEmpty && MeineNativeMusicEngine.containsVietnameseDiacritics(rawTrimmedTitle + " " + cleanedArtistStr) {
            let foldedTitle = MeineNativeMusicEngine.foldVietnameseDiacritics(rawTrimmedTitle)
            let foldedArtistStr = MeineNativeMusicEngine.foldVietnameseDiacritics(cleanedArtistStr)
            let foldedArtist: String? = foldedArtistStr.isEmpty ? nil : foldedArtistStr
            if foldedTitle != rawTrimmedTitle || foldedArtist != cleanedArtist {
                let foldedHits = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
                    addStage1Tasks(to: &group, qTitle: foldedTitle, qArtist: foldedArtist, includeOwner: false)
                    var out: [MeineResolvedLyricCandidate] = []
                    for await batch in group {
                        out.append(contentsOf: batch)
                    }
                    return out
                }
                collected.append(contentsOf: foldedHits)
            }
        }

        // Stage 2 for background playback when Stage 1 had no word-synced result.
        if !includeAllStages && !collected.contains(where: \.isWordSynced) {
            let stage2 = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
                addStage2Tasks(to: &group)
                var out: [MeineResolvedLyricCandidate] = []
                for await batch in group {
                    out.append(contentsOf: batch)
                }
                return out
            }
            collected.append(contentsOf: stage2)
        }

        return dedupeAndRankLyricsCandidates(collected, duration: duration, enforceTiming: true)
    }

    /// Manual custom-keyword search across the entire Kho Lyrics (all native 2026 APIs + MusicFree Lyrics JS plugins).
    static func searchLyricsByCustomQuery(
        query: String,
        installedUpstreams: [UpstreamDescriptor],
        trackDuration: Double? = nil
    ) async -> [MeineResolvedLyricCandidate] {
        let cleanQ = MeineNativeMusicEngine.stripTrackNoise(query)
        guard !cleanQ.isEmpty else { return [] }

        let dashParts = cleanQ.components(separatedBy: " - ")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let qTitle = dashParts.first ?? cleanQ
        let qArtistRaw = dashParts.count >= 2 ? dashParts.dropFirst().joined(separator: " ") : ""
        let qArtistClean = MeineNativeMusicEngine.cleanArtistForLyrics(qArtistRaw)
        let qArtist: String? = qArtistClean.isEmpty ? nil : qArtistClean

        let cappedTargets = orderedMusicFreeLyricsTargets(
            installedUpstreams: installedUpstreams,
            builtInDefaults: defaultBuiltInLyricsAPIs,
            cap: 18
        )

        let rawResults: [MeineResolvedLyricCandidate] = await withTaskGroup(of: [MeineResolvedLyricCandidate].self) { group in
            group.addTask {
                await MeineNativeMusicEngine.searchLrcCxCatalog(query: cleanQ, limit: 6)
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchLRCRedCandidates(title: qTitle, artist: qArtist, duration: trackDuration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchLyricsPlusKPoe(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchSimpMusicCandidates(title: qTitle, artist: qArtist, duration: trackDuration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchBoiduAppleTTML(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchBetterLyricsPortatoQRC(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchAMLLTTML(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchUnisonLyrics(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchZingMP3Lyrics(title: qTitle, artist: qArtist, duration: trackDuration)
            }
            group.addTask {
                await MeineNativeMusicEngine.fetchNhacCuaTuiLyrics(title: qTitle, artist: qArtist, duration: trackDuration)
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchLyricifyLyrics(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                if let c = await MeineNativeMusicEngine.fetchPaxsenixAppleTTML(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [c]
                }
                return []
            }
            group.addTask {
                let hits = await LyricsAPIResolver.searchLRCLIBCatalog(query: cleanQ, limit: 10)
                return hits.enumerated().map { idx, hit in
                    let parsed = LyricParser.parseWithMode(hit.text)
                    let artistTag = hit.artist.isEmpty ? "" : " — \(hit.artist)"
                    let wordSynced = parsed.syncMode == .wordSynced
                    return MeineResolvedLyricCandidate(
                        id: "lrclib-q:\(StableHash.sha256Hex(of: hit.text).prefix(10))",
                        provider: "LRCLIB",
                        label: "LRCLIB · \(hit.title)\(artistTag)",
                        formatRaw: parsed.format.rawValue,
                        text: hit.text,
                        isWordSynced: wordSynced,
                        hasTranslation: false,
                        priority: (wordSynced ? 86 : (parsed.isSynced ? 62 : 20)) - min(idx, 5)
                    )
                }
            }
            group.addTask {
                let hits = await MeineNativeMusicEngine.searchNetEaseRaw(query: cleanQ, limit: 3)
                var out: [MeineResolvedLyricCandidate] = []
                for (idx, h) in hits.enumerated() {
                    let batch = await MeineNativeMusicEngine.fetchNetEaseLyricsForSongID(h.id, titleHint: h.title, artistHint: h.artist, duration: nil, rankOffset: idx * 2)
                    out.append(contentsOf: batch)
                }
                return out
            }
            group.addTask {
                if let cand = await MeineNativeMusicEngine.fetchKuGouKRC(title: qTitle, artist: qArtist, duration: trackDuration) {
                    return [cand]
                }
                return []
            }
            group.addTask {
                if let cand = await MeineNativeMusicEngine.fetchQQMusicQRC(title: qTitle, artist: qArtist, durationSec: trackDuration) {
                    return [cand]
                }
                return []
            }
            group.addTask {
                if let cand = await MeineNativeMusicEngine.fetchLyricsOvhPlain(title: qTitle, artist: qArtist) {
                    return [cand]
                }
                return []
            }

            // MusicFree Lyrics JS plugins (relaxed match for manual query; NetEase/WangYi uses type="music" first)
            for lp in cappedTargets {
                group.addTask {
                    guard let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: lp.scriptURL) else { return [] }
                    let musicFirst = preferMusicFirstForLyricsPlugin(key: lp.key, name: lp.name)
                    let primaryType = musicFirst ? "music" : "lyric"
                    let fallbackType = musicFirst ? "lyric" : "music"
                    let primaryRes = await MusicFreeJSRuntime.shared.invoke(
                        pluginKey: lp.key,
                        script: loaded.script,
                        scriptHash: loaded.sha256Hash,
                        method: "search",
                        args: [.string(cleanQ), .number(1), .string(primaryType)],
                        budgetSeconds: 6.5
                    )
                    let searchRes: JSONValue?
                    if let primaryRes, !(primaryRes["data"]?.array ?? primaryRes.array ?? []).isEmpty {
                        searchRes = primaryRes
                    } else {
                        searchRes = await MusicFreeJSRuntime.shared.invoke(
                            pluginKey: lp.key,
                            script: loaded.script,
                            scriptHash: loaded.sha256Hash,
                            method: "search",
                            args: [.string(cleanQ), .number(1), .string(fallbackType)],
                            budgetSeconds: 6.5
                        )
                    }
                    guard let searchRes,
                          let rows = (searchRes["data"]?.array ?? searchRes.array),
                          let first = rows.first,
                          let matchedObj = first.toSwiftFoundationObject(),
                          let rawData = try? JSONSerialization.data(withJSONObject: matchedObj),
                          let rawJSON = String(data: rawData, encoding: .utf8),
                          var cand = await fetchMusicFreePluginLyric(
                              pluginKey: lp.key,
                              label: lp.name,
                              scriptURL: lp.scriptURL,
                              rawItemJSON: rawJSON,
                              trackDuration: nil
                          ) else { return [] }
                    let rTitle = (first["title"]?.string ?? first["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let rArtist = (first["artist"]?.string ?? first["singer"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    if !rTitle.isEmpty {
                        let artistTag = rArtist.isEmpty ? "" : " — \(rArtist)"
                        cand.label = "\(lp.name) · \(rTitle)\(artistTag)"
                    }
                    return [cand]
                }
            }

            var collected: [MeineResolvedLyricCandidate] = []
            for await batch in group {
                collected.append(contentsOf: batch)
            }
            return collected
        }

        return dedupeAndRankLyricsCandidates(rawResults, duration: nil, enforceTiming: false)
    }

    private static func fetchMusicFreePluginLyric(
        pluginKey: String,
        label: String,
        scriptURL: String,
        rawItemJSON: String,
        trackDuration: Double? = nil,
        targetTitle: String? = nil,
        targetArtist: String? = nil,
        matchScore: Double = 94.0
    ) async -> MeineResolvedLyricCandidate? {
        guard let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: scriptURL),
              let data = rawItemJSON.data(using: .utf8),
              let itemVal = JSONValue.decodeFast(from: data),
              let res = await MusicFreeJSRuntime.shared.invoke(pluginKey: pluginKey, script: loaded.script, scriptHash: loaded.sha256Hash, method: "getLyric", args: [itemVal], budgetSeconds: 7.0) else {
            return nil
        }
        let rawLrc = (res["rawLrc"]?.string ?? res["lyric"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let translation = (res["translation"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawLrc.isEmpty else { return nil }
        let combined = translation.isEmpty ? rawLrc : "\(rawLrc)\n\(translation)"
        let parsed = LyricParser.parseWithMode(combined)
        guard LyricParser.isTimingCompatible(lines: parsed.lines, syncMode: parsed.syncMode, trackDuration: trackDuration) else {
            return nil
        }
        if let tTitle = targetTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !tTitle.isEmpty {
            guard MeineNativeMusicEngine.isLyricsLanguageCompatible(
                targetTitle: tTitle,
                targetArtist: targetArtist,
                parsedLines: parsed.lines,
                metadataLanguage: nil
            ) else { return nil }
        }
        return MeineResolvedLyricCandidate(
            id: "mf-lyric:\(pluginKey):\(StableHash.sha256Hex(of: rawLrc).prefix(8))",
            provider: label,
            label: label,
            formatRaw: parsed.format.rawValue,
            text: combined,
            isWordSynced: parsed.syncMode == .wordSynced,
            hasTranslation: !translation.isEmpty,
            priority: parsed.syncMode == .wordSynced ? 91 : (parsed.isSynced ? 65 : 16),
            matchScore: matchScore
        )
    }

    private static func searchAndFetchMusicFreeLyricPlugin(
        pluginKey: String,
        pluginName: String,
        scriptURL: String,
        title: String,
        artist: String?,
        duration: Double? = nil
    ) async -> MeineResolvedLyricCandidate? {
        guard let loaded = await MusicFreeJSRuntime.shared.loadScriptWithHash(from: scriptURL) else { return nil }
        let cleanTitle = MeineNativeMusicEngine.stripTrackNoise(title)
        let cleanArtist = MeineNativeMusicEngine.cleanArtistForLyrics(artist)
        guard !cleanTitle.isEmpty else { return nil }

        let musicFirst = preferMusicFirstForLyricsPlugin(key: pluginKey, name: pluginName)
        let typeOrder = musicFirst ? ["music", "lyric"] : ["lyric", "music"]
        let queryVariants: [String] = {
            if cleanArtist.isEmpty { return [cleanTitle] }
            let dashQ = "\(cleanTitle) - \(cleanArtist)"
            let spaceQ = "\(cleanTitle) \(cleanArtist)"
            return musicFirst ? [spaceQ, cleanTitle] : [dashQ, cleanTitle, spaceQ]
        }()

        func scoreBestRow(from rows: [JSONValue]) -> (score: Double, row: JSONValue)? {
            var bestRow: (score: Double, row: JSONValue)? = nil
            for row in rows.prefix(12) {
                let rTitle = (row["title"]?.string ?? row["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                let rArtist = (row["artist"]?.string ?? row["singer"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                var rDur = row["duration"]?.double
                if let d = rDur, d > 36000 { rDur = d / 1000.0 }
                guard let score = MeineNativeMusicEngine.strictLyricsTrackMatchScore(
                    targetTitle: title,
                    targetArtist: cleanArtist,
                    targetDuration: duration,
                    candidateTitle: rTitle,
                    candidateArtist: rArtist,
                    candidateDuration: rDur
                ) else { continue }
                if bestRow == nil || score > bestRow!.score {
                    bestRow = (score, row)
                }
            }
            return bestRow
        }

        var matched: (score: Double, row: JSONValue)? = nil
        outer: for q in queryVariants {
            for searchType in typeOrder {
                guard let res = await MusicFreeJSRuntime.shared.invoke(
                    pluginKey: pluginKey,
                    script: loaded.script,
                    scriptHash: loaded.sha256Hash,
                    method: "search",
                    args: [.string(q), .number(1), .string(searchType)],
                    budgetSeconds: 6.5
                ) else { continue }
                let rows = res["data"]?.array ?? res.array ?? []
                if rows.isEmpty { continue }
                if let best = scoreBestRow(from: rows) {
                    matched = best
                    break outer
                }
            }
        }
        guard let matched,
              let matchedObj = matched.row.toSwiftFoundationObject(),
              let rawData = try? JSONSerialization.data(withJSONObject: matchedObj),
              let rawJSON = String(data: rawData, encoding: .utf8) else { return nil }
        return await fetchMusicFreePluginLyric(
            pluginKey: pluginKey,
            label: pluginName,
            scriptURL: scriptURL,
            rawItemJSON: rawJSON,
            trackDuration: duration,
            targetTitle: title,
            targetArtist: cleanArtist,
            matchScore: matched.score
        )
    }

    private static func mapMusicFreeTrack(_ row: JSONValue, pluginKey: String, siteName: String, scriptURL: String) -> CatalogItem? {
        guard let title = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !title.isEmpty else { return nil }
        let id = row["id"]?.stringified ?? row["songmid"]?.stringified ?? StableHash.sha256Hex(of: "\(pluginKey)|\(title)").prefix(12).description
        let artist = (row["artist"]?.string ?? row["singer"]?.string ?? siteName).trimmingCharacters(in: .whitespacesAndNewlines)
        let album = row["album"]?.string
        let artwork = MeineMusicCoverHydrator.normalizeArtworkURL(
            row["artwork"]?.string ?? row["cover"]?.string ?? row["pic"]?.string
        )
        var dur = row["duration"]?.double
        if let d = dur, d > 36000 { dur = d / 1000.0 } // normalize ms -> sec
        let rawDirectURL = row["url"]?.string
        let rawObj = row.toSwiftFoundationObject()
        let rawJSON = rawObj.flatMap { try? JSONSerialization.data(withJSONObject: $0) }.flatMap { String(data: $0, encoding: .utf8) }
        let payload = MeineMusicTrackPayload(
            engine: .musicfree,
            pluginKey: pluginKey,
            scriptURL: scriptURL,
            trackID: id,
            platform: row["platform"]?.string ?? pluginKey,
            title: title,
            artist: artist.isEmpty ? siteName : artist,
            album: album,
            duration: dur,
            artwork: artwork,
            extraURL: rawDirectURL,
            rawItemJSON: rawJSON
        )
        let scheme = buildTrackURL(payload)
        return CatalogItem(
            id: "mf_\(pluginKey)_\(id)",
            title: title,
            subtitle: artist.isEmpty ? siteName : artist,
            kind: .music,
            symbol: "music.note",
            streamURL: scheme,
            coverURL: artwork,
            badge: siteName,
            duration: dur,
            artist: artist.isEmpty ? siteName : artist,
            album: album,
            detailURL: scheme
        )
    }

    private static func inferAudioMime(url: String, quality: MeineMusicQuality) -> String? {
        let low = url.lowercased()
        if low.contains(".m3u8") { return nil }
        if low.contains(".flac") { return "audio/flac" }
        if low.contains(".m4a") || low.contains(".mp4") { return "audio/mp4" }
        if low.contains(".aac") { return "audio/aac" }
        if low.contains(".wav") { return "audio/wav" }
        if low.contains(".ogg") { return "audio/ogg" }
        if low.contains(".mp3") { return "audio/mpeg" }
        return quality == .losslessFLAC || quality == .hiRes ? "audio/flac" : "audio/mpeg"
    }
}

// MARK: - Concurrent HD Music Artwork Hydrator (Spotify oEmbed + iTunes + Deezer)

actor MeineMusicCoverHydrator {
    static let shared = MeineMusicCoverHydrator()

    private var cache: [String: String] = [:]
    private let session: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 4.2
        cfg.timeoutIntervalForResource = 8.0
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.httpShouldUsePipelining = true
        cfg.requestCachePolicy = .returnCacheDataElseLoad
        return URLSession(configuration: cfg)
    }()

    nonisolated static func normalizeArtworkURL(_ raw: String?) -> String? {
        guard let raw else { return nil }
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return nil }
        if s.lowercased().hasPrefix("http://") {
            s = "https://" + s.dropFirst(7)
        }
        guard s.lowercased().hasPrefix("https://") else { return nil }
        // Normalize regional Spotify CDN hosts (image-cdn-fa/ak.spotifycdn.com) -> universal i.scdn.co
        if let regex = try? NSRegularExpression(pattern: #"^https://image-cdn-[^/]+\.spotifycdn\.com/image/"#, options: [.caseInsensitive]) {
            let range = NSRange(s.startIndex..., in: s)
            s = regex.stringByReplacingMatches(in: s, range: range, withTemplate: "https://i.scdn.co/image/")
        }
        // Upgrade Spotify 300px/64px thumbnails to 640x640 HD
        s = s.replacingOccurrences(of: "ab67616d00001e02", with: "ab67616d0000b273")
        s = s.replacingOccurrences(of: "ab67616d00004851", with: "ab67616d0000b273")
        // Upgrade Apple/iTunes low-res artwork to 600x600 HD
        if let itRegex = try? NSRegularExpression(pattern: #"/\d+x\d+bb\.(jpg|png|webp)"#, options: [.caseInsensitive]) {
            let range = NSRange(s.startIndex..., in: s)
            s = itRegex.stringByReplacingMatches(in: s, range: range, withTemplate: "/600x600bb.$1")
        }
        return s
    }

    nonisolated static func extractSpotifyTrackID(from item: CatalogItem) -> String? {
        // Matches e.g. "mf_spotify_sp_2plbrEY59IikOBgBGLjaoe" or "sp_2plbrEY59IikOBgBGLjaoe"
        if let range = item.id.range(of: "sp_") {
            let candidate = String(item.id[range.upperBound...])
            if candidate.count == 22, candidate.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber) }) {
                return candidate
            }
        }
        return nil
    }

    nonisolated static func repeatedFallbackCovers(in items: [CatalogItem]) -> Set<String> {
        var counts: [String: Int] = [:]
        for item in items {
            guard let cov = normalizeArtworkURL(item.coverURL) else { continue }
            counts[cov, default: 0] += 1
        }
        var repeated: Set<String> = []
        for (url, count) in counts {
            if count >= 4 || url.lowercased().contains("charts-images.scdn.co") {
                repeated.insert(url)
            }
        }
        return repeated
    }

    nonisolated static func needsHydration(item: CatalogItem, repeatedFallbackCovers: Set<String>) -> Bool {
        guard let normalized = normalizeArtworkURL(item.coverURL) else { return true }
        if normalized.lowercased().contains("charts-images.scdn.co") { return true }
        if repeatedFallbackCovers.contains(normalized) { return true }
        return false
    }

    func hydrateCovers(for rawItems: [CatalogItem], maxConcurrency: Int = 10) async -> [CatalogItem] {
        guard !rawItems.isEmpty else { return rawItems }

        // 1) Normalize all existing URLs immediately
        var items = rawItems.map { item -> CatalogItem in
            var copy = item
            copy.coverURL = Self.normalizeArtworkURL(item.coverURL)
            return copy
        }

        let repeated = Self.repeatedFallbackCovers(in: items)
        var pendingIndices: [Int] = []
        pendingIndices.reserveCapacity(items.count)

        for idx in items.indices {
            guard Self.needsHydration(item: items[idx], repeatedFallbackCovers: repeated) else { continue }
            let cacheKey = Self.cacheKey(for: items[idx])
            if let hit = cache[cacheKey] {
                items[idx].coverURL = hit
            } else {
                pendingIndices.append(idx)
            }
        }

        guard !pendingIndices.isEmpty else { return items }

        // 2) Resolve all remaining missing/playlist-placeholder covers concurrently via bounded TaskGroup
        let workerLimit = max(1, min(maxConcurrency, pendingIndices.count))
        let snapshot = items
        var resolvedByIndex: [Int: (key: String, url: String)] = [:]

        await withTaskGroup(of: (Int, String, String?)?.self) { group in
            var nextCursor = 0

            func enqueueNext() {
                guard nextCursor < pendingIndices.count else { return }
                let idx = pendingIndices[nextCursor]
                nextCursor += 1
                let item = snapshot[idx]
                let key = Self.cacheKey(for: item)
                let sess = self.session
                group.addTask {
                    let cover = await Self.resolveSingleCover(for: item, session: sess)
                    return (idx, key, cover)
                }
            }

            for _ in 0..<workerLimit {
                enqueueNext()
            }

            for await result in group {
                if let (idx, key, url) = result, let url, !url.isEmpty {
                    resolvedByIndex[idx] = (key, url)
                }
                enqueueNext()
            }
        }

        for (idx, entry) in resolvedByIndex {
            items[idx].coverURL = entry.url
            cache[entry.key] = entry.url
        }
        if cache.count > 1200 {
            let excess = cache.count - 900
            for k in Array(cache.keys.prefix(excess)) {
                cache.removeValue(forKey: k)
            }
        }

        return items
    }

    private nonisolated static func cacheKey(for item: CatalogItem) -> String {
        if let spID = extractSpotifyTrackID(from: item) {
            return "sp:\(spID)"
        }
        let t = item.title.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let a = (item.artist ?? item.subtitle).folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current).lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        return "q:\(t)|\(a)"
    }

    private nonisolated static func resolveSingleCover(for item: CatalogItem, session: URLSession) async -> String? {
        // Priority 1: Exact Spotify Track oEmbed -> 640x640 HD i.scdn.co cover
        if let spID = extractSpotifyTrackID(from: item),
           let spCover = await fetchSpotifyOEmbedCover(trackID: spID, session: session) {
            return spCover
        }

        let cleanTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanTitle.isEmpty else { return nil }
        let rawArtist = (item.artist ?? item.subtitle).trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanArtist = rawArtist.lowercased() == "spotify" ? "" : rawArtist
        let query = cleanArtist.isEmpty ? cleanTitle : "\(cleanTitle) \(cleanArtist)"

        // Priority 2: iTunes Search API -> 600x600 HD artwork
        if let itunesCover = await fetchITunesCover(query: query, session: session) {
            return itunesCover
        }

        // Priority 3: Deezer Search API -> cover_big
        return await fetchDeezerCover(query: query, session: session)
    }

    private nonisolated static func fetchSpotifyOEmbedCover(trackID: String, session: URLSession) async -> String? {
        var comps = URLComponents(string: "https://open.spotify.com/oembed")
        comps?.queryItems = [URLQueryItem(name: "url", value: "https://open.spotify.com/track/\(trackID)")]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 3.6)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 Chrome/126.0.0.0 Safari/537.36", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let thumb = obj["thumbnail_url"] as? String else {
            return nil
        }
        return normalizeArtworkURL(thumb)
    }

    private nonisolated static func fetchITunesCover(query: String, session: URLSession) async -> String? {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "country", value: "vn"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "2")
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 3.6)
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["results"] as? [[String: Any]],
              let first = rows.first,
              let rawArt = (first["artworkUrl100"] as? String) ?? (first["artworkUrl60"] as? String) else {
            return nil
        }
        return normalizeArtworkURL(rawArt)
    }

    private nonisolated static func fetchDeezerCover(query: String, session: URLSession) async -> String? {
        var comps = URLComponents(string: "https://api.deezer.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "2")
        ]
        guard let url = comps?.url else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 3.6)
        guard let (data, resp) = try? await session.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = obj["data"] as? [[String: Any]],
              let first = rows.first,
              let album = first["album"] as? [String: Any],
              let rawArt = (album["cover_big"] as? String) ?? (album["cover_medium"] as? String) else {
            return nil
        }
        return normalizeArtworkURL(rawArt)
    }
}

private extension JSONValue {
    func toSwiftFoundationObject() -> Any? {
        switch self {
        case .null: return NSNull()
        case .bool(let b): return b
        case .number(let n): return n
        case .string(let s): return s
        case .array(let a): return a.compactMap { $0.toSwiftFoundationObject() }
        case .object(let o):
            var dict: [String: Any] = [:]
            for (k, v) in o {
                if let val = v.toSwiftFoundationObject() { dict[k] = val }
            }
            return dict
        }
    }
}

// MARK: - Native Tencent QQ Music QRC Decryptor (3DES + RFC-1950 Zlib)

enum QQQRCDecryptor {
    private static let qrcKeyBytes: [UInt8] = Array("!@#)(*$%123ZXC!@!@#)(NHL".utf8)

    private static let sboxes: [[UInt8]] = [
        [
            14,  4, 13,  1,  2, 15, 11,  8,  3, 10,  6, 12,  5,  9,  0,  7,
             0, 15,  7,  4, 14,  2, 13,  1, 10,  6, 12, 11,  9,  5,  3,  8,
             4,  1, 14,  8, 13,  6,  2, 11, 15, 12,  9,  7,  3, 10,  5,  0,
            15, 12,  8,  2,  4,  9,  1,  7,  5, 11,  3, 14, 10,  0,  6, 13
        ],
        [
            15,  1,  8, 14,  6, 11,  3,  4,  9,  7,  2, 13, 12,  0,  5, 10,
             3, 13,  4,  7, 15,  2,  8, 15, 12,  0,  1, 10,  6,  9, 11,  5,
             0, 14,  7, 11, 10,  4, 13,  1,  5,  8, 12,  6,  9,  3,  2, 15,
            13,  8, 10,  1,  3, 15,  4,  2, 11,  6,  7, 12,  0,  5, 14,  9
        ],
        [
            10,  0,  9, 14,  6,  3, 15,  5,  1, 13, 12,  7, 11,  4,  2,  8,
            13,  7,  0,  9,  3,  4,  6, 10,  2,  8,  5, 14, 12, 11, 15,  1,
            13,  6,  4,  9,  8, 15,  3,  0, 11,  1,  2, 12,  5, 10, 14,  7,
             1, 10, 13,  0,  6,  9,  8,  7,  4, 15, 14,  3, 11,  5,  2, 12
        ],
        [
             7, 13, 14,  3,  0,  6,  9, 10,  1,  2,  8,  5, 11, 12,  4, 15,
            13,  8, 11,  5,  6, 15,  0,  3,  4,  7,  2, 12,  1, 10, 14,  9,
            10,  6,  9,  0, 12, 11,  7, 13, 15,  1,  3, 14,  5,  2,  8,  4,
             3, 15,  0,  6, 10, 10, 13,  8,  9,  4,  5, 11, 12,  7,  2, 14
        ],
        [
             2, 12,  4,  1,  7, 10, 11,  6,  8,  5,  3, 15, 13,  0, 14,  9,
            14, 11,  2, 12,  4,  7, 13,  1,  5,  0, 15, 10,  3,  9,  8,  6,
             4,  2,  1, 11, 10, 13,  7,  8, 15,  9, 12,  5,  6,  3,  0, 14,
            11,  8, 12,  7,  1, 14,  2, 13,  6, 15,  0,  9, 10,  4,  5,  3
        ],
        [
            12,  1, 10, 15,  9,  2,  6,  8,  0, 13,  3,  4, 14,  7,  5, 11,
            10, 15,  4,  2,  7, 12,  9,  5,  6,  1, 13, 14,  0, 11,  3,  8,
             9, 14, 15,  5,  2,  8, 12,  3,  7,  0,  4, 10,  1, 13, 11,  6,
             4,  3,  2, 12,  9,  5, 15, 10, 11, 14,  1,  7,  6,  0,  8, 13
        ],
        [
             4, 11,  2, 14, 15,  0,  8, 13,  3, 12,  9,  7,  5, 10,  6,  1,
            13,  0, 11,  7,  4,  9,  1, 10, 14,  3,  5, 12,  2, 15,  8,  6,
             1,  4, 11, 13, 12,  3,  7, 14, 10, 15,  6,  8,  0,  5,  9,  2,
             6, 11, 13,  8,  1,  4, 10,  7,  9,  5,  0, 15, 14,  2,  3, 12
        ],
        [
            13,  2,  8,  4,  6, 15, 11,  1, 10,  9,  3, 14,  5,  0, 12,  7,
             1, 15, 13,  8, 10,  3,  7,  4, 12,  5,  6, 11,  0, 14,  9,  2,
             7, 11,  4,  1,  9, 12, 14,  2,  0,  6, 10, 13, 15,  3,  5,  8,
             2,  1, 14,  7,  4, 10,  8, 13, 15, 12,  9,  0,  3,  5,  6, 11
        ]
    ]

    private static let ip0Table: [Int] = [
        57, 49, 41, 33, 25, 17,  9,  1, 59, 51, 43, 35, 27, 19, 11,  3,
        61, 53, 45, 37, 29, 21, 13,  5, 63, 55, 47, 39, 31, 23, 15,  7
    ]
    private static let ip1Table: [Int] = [
        56, 48, 40, 32, 24, 16,  8,  0, 58, 50, 42, 34, 26, 18, 10,  2,
        60, 52, 44, 36, 28, 20, 12,  4, 62, 54, 46, 38, 30, 22, 14,  6
    ]
    private static let pPermTable: [Int] = [
        15,  6, 19, 20, 28, 11, 27, 16,  0, 14, 22, 25,  4, 17, 30,  9,
         1,  7, 23, 13, 31, 26,  2,  8, 18, 12, 29,  5, 21, 10,  3, 24
    ]

    private static let decryptSchedule: [[[UInt8]]] = [
        buildKeySchedule(Array(qrcKeyBytes[16..<24]), encrypt: false),
        buildKeySchedule(Array(qrcKeyBytes[8..<16]), encrypt: true),
        buildKeySchedule(Array(qrcKeyBytes[0..<8]), encrypt: false)
    ]

    @inline(__always)
    private static func bitNum(_ a: UnsafeBufferPointer<UInt8>, _ b: Int, _ c: Int) -> UInt32 {
        let byteIdx = (b / 32) * 4 + 3 - ((b % 32) / 8)
        let bitVal = (a[byteIdx] >> (7 - (b % 8))) & 0x01
        return UInt32(bitVal) << UInt32(c)
    }

    @inline(__always)
    private static func bitNumIntR(_ a: UInt32, _ b: Int, _ c: Int) -> UInt8 {
        UInt8(((a >> UInt32(31 - b)) & 0x01) << UInt32(c))
    }

    @inline(__always)
    private static func bitNumIntL(_ a: UInt32, _ b: Int, _ c: Int) -> UInt32 {
        ((a << UInt32(b)) & 0x8000_0000) >> UInt32(c)
    }

    @inline(__always)
    private static func sboxBit(_ a: UInt8) -> Int {
        Int((a & 0x20) | ((a & 0x1F) >> 1) | ((a & 0x01) << 4))
    }

    private static func buildKeySchedule(_ key: [UInt8], encrypt: Bool) -> [[UInt8]] {
        let shifts = [1, 1, 2, 2, 2, 2, 2, 2, 1, 2, 2, 2, 2, 2, 2, 1]
        let permC = [
            56, 48, 40, 32, 24, 16,  8,  0, 57, 49, 41, 33, 25, 17,
             9,  1, 58, 50, 42, 34, 26, 18, 10,  2, 59, 51, 43, 35
        ]
        let permD = [
            62, 54, 46, 38, 30, 22, 14,  6, 61, 53, 45, 37, 29, 21,
            13,  5, 60, 52, 44, 36, 28, 20, 12,  4, 27, 19, 11,  3
        ]
        let comp = [
            13, 16, 10, 23,  0,  4,  2, 27, 14,  5, 20,  9,
            22, 18, 11,  3, 25,  7, 15,  6, 26, 19, 12,  1,
            40, 51, 30, 36, 46, 54, 29, 39, 50, 44, 32, 47,
            43, 48, 38, 55, 33, 52, 45, 41, 49, 35, 28, 31
        ]
        var sched = Array(repeating: Array(repeating: UInt8(0), count: 6), count: 16)
        key.withUnsafeBufferPointer { keyBuf in
            var c: UInt32 = 0
            var d: UInt32 = 0
            for i in 0..<28 {
                c |= bitNum(keyBuf, permC[i], 31 - i)
                d |= bitNum(keyBuf, permD[i], 31 - i)
            }
            for i in 0..<16 {
                let s = UInt32(shifts[i])
                c = ((c << s) | (c >> (28 - s))) & 0xFFFF_FFF0
                d = ((d << s) | (d >> (28 - s))) & 0xFFFF_FFF0
                let target = encrypt ? i : (15 - i)
                for j in 0..<24 {
                    sched[target][j / 8] |= bitNumIntR(c, comp[j], 7 - (j % 8))
                }
                for j in 24..<48 {
                    sched[target][j / 8] |= bitNumIntR(d, comp[j] - 27, 7 - (j % 8))
                }
            }
        }
        return sched
    }

    private static func feistel(_ state: UInt32, _ roundKey: [UInt8]) -> UInt32 {
        let t1 = bitNumIntL(state, 31, 0) | ((state & 0xF000_0000) >> 1) | bitNumIntL(state, 4, 5)
            | bitNumIntL(state, 3, 6) | ((state & 0x0F00_0000) >> 3) | bitNumIntL(state, 8, 11)
            | bitNumIntL(state, 7, 12) | ((state & 0x00F0_0000) >> 5) | bitNumIntL(state, 12, 17)
            | bitNumIntL(state, 11, 18) | ((state & 0x000F_0000) >> 7) | bitNumIntL(state, 16, 23)

        let t2 = bitNumIntL(state, 15, 0) | ((state & 0x0000_F000) << 15) | bitNumIntL(state, 20, 5)
            | bitNumIntL(state, 19, 6) | ((state & 0x0000_0F00) << 13) | bitNumIntL(state, 24, 11)
            | bitNumIntL(state, 23, 12) | ((state & 0x0000_00F0) << 11) | bitNumIntL(state, 28, 17)
            | bitNumIntL(state, 27, 18) | ((state & 0x0000_000F) << 9) | bitNumIntL(state, 0, 23)

        let l0 = UInt8((t1 >> 24) & 0xFF) ^ roundKey[0]
        let l1 = UInt8((t1 >> 16) & 0xFF) ^ roundKey[1]
        let l2 = UInt8((t1 >> 8) & 0xFF) ^ roundKey[2]
        let l3 = UInt8((t2 >> 24) & 0xFF) ^ roundKey[3]
        let l4 = UInt8((t2 >> 16) & 0xFF) ^ roundKey[4]
        let l5 = UInt8((t2 >> 8) & 0xFF) ^ roundKey[5]

        let sOut = (UInt32(sboxes[0][sboxBit(l0 >> 2)]) << 28)
            | (UInt32(sboxes[1][sboxBit(((l0 & 0x03) << 4) | (l1 >> 4))]) << 24)
            | (UInt32(sboxes[2][sboxBit(((l1 & 0x0F) << 2) | (l2 >> 6))]) << 20)
            | (UInt32(sboxes[3][sboxBit(l2 & 0x3F)]) << 16)
            | (UInt32(sboxes[4][sboxBit(l3 >> 2)]) << 12)
            | (UInt32(sboxes[5][sboxBit(((l3 & 0x03) << 4) | (l4 >> 4))]) << 8)
            | (UInt32(sboxes[6][sboxBit(((l4 & 0x0F) << 2) | (l5 >> 6))]) << 4)
            | UInt32(sboxes[7][sboxBit(l5 & 0x3F)])

        var permuted: UInt32 = 0
        for idx in 0..<32 {
            permuted |= bitNumIntL(sOut, pPermTable[idx], idx)
        }
        return permuted
    }

    private static func cryptBlock(_ block: UnsafeBufferPointer<UInt8>, schedule: [[UInt8]], into out: inout [UInt8]) {
        var s0: UInt32 = 0
        var s1: UInt32 = 0
        for i in 0..<32 {
            s0 |= bitNum(block, ip0Table[i], 31 - i)
            s1 |= bitNum(block, ip1Table[i], 31 - i)
        }
        for r in 0..<15 {
            let nextS0 = s1
            s1 = feistel(s1, schedule[r]) ^ s0
            s0 = nextS0
        }
        s0 = feistel(s1, schedule[15]) ^ s0

        let outPositions = [3, 2, 1, 0, 7, 6, 5, 4]
        for (idx, pos) in outPositions.enumerated() {
            let b = 7 - idx
            out[pos] = bitNumIntR(s1, b, 7) | bitNumIntR(s0, b, 6)
                | bitNumIntR(s1, b + 8, 5) | bitNumIntR(s0, b + 8, 4)
                | bitNumIntR(s1, b + 16, 3) | bitNumIntR(s0, b + 16, 2)
                | bitNumIntR(s1, b + 24, 1) | bitNumIntR(s0, b + 24, 0)
        }
    }

    static func decryptHexQRC(_ rawHex: String) -> String? {
        var bytes: [UInt8] = []
        bytes.reserveCapacity(rawHex.utf8.count / 2)
        var highNibble: UInt8? = nil
        for byte in rawHex.utf8 {
            let nib: UInt8
            switch byte {
            case 0x30...0x39: nib = byte - 0x30
            case 0x41...0x46: nib = byte - 0x41 + 10
            case 0x61...0x66: nib = byte - 0x61 + 10
            case 0x20, 0x09, 0x0A, 0x0D: continue
            default: return nil
            }
            if let hi = highNibble {
                bytes.append((hi << 4) | nib)
                highNibble = nil
            } else {
                highNibble = nib
            }
        }
        guard highNibble == nil, bytes.count >= 16, bytes.count % 8 == 0 else { return nil }

        let sched = decryptSchedule
        var decrypted = [UInt8](repeating: 0, count: bytes.count)
        var tmpA = [UInt8](repeating: 0, count: 8)
        var tmpB = [UInt8](repeating: 0, count: 8)
        var tmpC = [UInt8](repeating: 0, count: 8)

        bytes.withUnsafeBufferPointer { srcBuf in
            guard let base = srcBuf.baseAddress else { return }
            for offset in stride(from: 0, to: bytes.count, by: 8) {
                let blk0 = UnsafeBufferPointer(start: base.advanced(by: offset), count: 8)
                cryptBlock(blk0, schedule: sched[0], into: &tmpA)
                tmpA.withUnsafeBufferPointer { b1 in
                    cryptBlock(b1, schedule: sched[1], into: &tmpB)
                }
                tmpB.withUnsafeBufferPointer { b2 in
                    cryptBlock(b2, schedule: sched[2], into: &tmpC)
                }
                for j in 0..<8 {
                    decrypted[offset + j] = tmpC[j]
                }
            }
        }

        // Inflate RFC-1950 zlib stream (strip 2-byte 0x78 header for Apple COMPRESSION_ZLIB raw DEFLATE)
        var deflateSlices: [Data] = []
        if decrypted.count >= 6 {
            let cmf = decrypted[0]
            let flg = decrypted[1]
            let isZlib = (cmf & 0x0F) == 8 && ((Int(cmf) * 256 + Int(flg)) % 31 == 0)
            if isZlib {
                let hdrLen = (flg & 0x20) != 0 ? 6 : 2
                if decrypted.count > hdrLen + 4 {
                    deflateSlices.append(Data(decrypted[hdrLen..<(decrypted.count - 4)]))
                }
                if decrypted.count > hdrLen {
                    deflateSlices.append(Data(decrypted[hdrLen...]))
                }
            }
        }
        deflateSlices.append(Data(decrypted))

        for slice in deflateSlices {
            if let inflated = inflateRawDeflate(slice),
               let text = TextEncodingDecoder.decode(inflated)?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                return text
            }
        }
        return nil
    }

    private static func inflateRawDeflate(_ compressed: Data) -> Data? {
        guard !compressed.isEmpty else { return nil }
        var capacity = max(compressed.count * 6, 4096)
        for _ in 0..<5 {
            var output = Data(count: capacity)
            let decodedCount: Int = compressed.withUnsafeBytes { srcPtr in
                guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return output.withUnsafeMutableBytes { dstPtr in
                    guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                output.count = decodedCount
                return output
            }
            if decodedCount == capacity && capacity < 8 * 1024 * 1024 {
                capacity *= 2
                continue
            }
            if decodedCount > 0 {
                output.count = decodedCount
                return output
            }
            break
        }
        return nil
    }
}
