import CommonCrypto
import CoreGraphics
import CryptoKit
import Foundation
import ImageIO
import JavaScriptCore
import Security
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#endif

// MARK: - Native iOS vBook Extension Ecosystem (JavaScriptCore Runtime + Repo Browser + plugin.zip Installer)
// Compatible with vBook (`Darkrai9x/vbook-extensions`) `plugin.json`, `video_plugin.json`, `audio.json`, and `plugin.zip` packages.

struct VBookRepoEntry: Codable, Identifiable, Hashable, Sendable {
    var id: String { "\(path)|\(name)" }
    var name: String
    var author: String
    var path: String        // URL to plugin.zip
    var version: Int
    var source: String      // Website origin e.g. https://truyenfull.live
    var icon: String?
    var description: String
    var type: String        // novel, comic, video, audio, chinese_novel, ...
    var locale: String
    var tag: String?

    var mediaKind: MediaKind {
        let lower = type.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch lower {
        case "comic", "manga", "manhua", "manhwa", "webtoon":
            return .manga
        case "short", "shorts", "short_drama", "shortdrama", "short_video", "reel":
            return .shorts
        case "video", "movie", "anime", "film", "cinema", "drama", "tv", "video_clip", "clip", "livestream":
            return .cinema
        case "audio", "music", "podcast", "radio", "audiobook", "asmr":
            return .music
        default:
            if lower.contains("comic") || lower.contains("manga") { return .manga }
            if lower == "short" || lower.hasPrefix("short_") || lower.hasSuffix("_short") { return .shorts }
            if lower.contains("video") || lower.contains("movie") || lower.contains("anime") { return .cinema }
            if lower.contains("audio") || lower.contains("music") || lower.contains("podcast") || lower.contains("asmr") { return .music }
            return .novel
        }
    }

    var isSupportedContentType: Bool {
        // Keep all valid repo types so Meine does not drop 40+ extensions from mixed vBook repositories.
        let t = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !t.isEmpty || t.isEmpty
    }

    var isNSFW: Bool {
        if tag?.lowercased().contains("nsfw") == true { return true }
        let hay = "\(name) \(source) \(description)".lowercased()
        let nsfwTokens = [
            "hentai", "18+", "91porna", "vlxx", "jav", "viet69", "sextoico",
            "stripchat", "xpink", "asmr18", "asmr+18", "asmrgay", "2048ai",
            "truyện sex", "truyen sex", "phim sex"
        ]
        return nsfwTokens.contains(where: { hay.contains($0) })
    }
}

struct VBookRepoIndex: Sendable {
    var repoURL: String
    var author: String
    var description: String
    var defaultAudioMode: String? = nil
    var entries: [VBookRepoEntry]
}

struct VBookPluginManifest: Codable, Sendable {
    struct Metadata: Codable, Sendable {
        var name: String
        var author: String?
        var version: Int?
        var source: String?
        var regexp: String?
        var description: String?
        var locale: String?
        var type: String?
        var tag: String?
        var encrypt: Bool? = nil

        enum CodingKeys: String, CodingKey {
            case name, author, version, source, regexp, description, locale, type, tag, encrypt
        }

        init(
            name: String,
            author: String? = nil,
            version: Int? = nil,
            source: String? = nil,
            regexp: String? = nil,
            description: String? = nil,
            locale: String? = nil,
            type: String? = nil,
            tag: String? = nil,
            encrypt: Bool? = nil
        ) {
            self.name = name
            self.author = author
            self.version = version
            self.source = source
            self.regexp = regexp
            self.description = description
            self.locale = locale
            self.type = type
            self.tag = tag
            self.encrypt = encrypt
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            self.name = (try? c.decode(String.self, forKey: .name)) ?? "Plugin"
            self.author = try? c.decodeIfPresent(String.self, forKey: .author)
            if let vInt = try? c.decodeIfPresent(Int.self, forKey: .version) {
                self.version = vInt
            } else if let vDouble = try? c.decodeIfPresent(Double.self, forKey: .version) {
                self.version = Int(vDouble)
            } else if let vStr = try? c.decodeIfPresent(String.self, forKey: .version),
                      let parsed = Int(vStr.trimmingCharacters(in: .whitespacesAndNewlines)) {
                self.version = parsed
            } else {
                self.version = nil
            }
            self.source = try? c.decodeIfPresent(String.self, forKey: .source)
            self.regexp = try? c.decodeIfPresent(String.self, forKey: .regexp)
            self.description = try? c.decodeIfPresent(String.self, forKey: .description)
            self.locale = try? c.decodeIfPresent(String.self, forKey: .locale)
            self.type = try? c.decodeIfPresent(String.self, forKey: .type)
            self.tag = try? c.decodeIfPresent(String.self, forKey: .tag)
            if let eBool = try? c.decodeIfPresent(Bool.self, forKey: .encrypt) {
                self.encrypt = eBool
            } else if let eInt = try? c.decodeIfPresent(Int.self, forKey: .encrypt) {
                self.encrypt = eInt != 0
            } else if let eStr = try? c.decodeIfPresent(String.self, forKey: .encrypt) {
                let lower = eStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                if lower == "true" || lower == "1" { self.encrypt = true }
                else if lower == "false" || lower == "0" { self.encrypt = false }
                else { self.encrypt = nil }
            } else {
                self.encrypt = nil
            }
        }
    }

    var metadata: Metadata
    var script: [String: String]
    var config: JSONValue? = nil

    enum CodingKeys: String, CodingKey {
        case metadata, script, config
    }

    init(metadata: Metadata, script: [String: String], config: JSONValue? = nil) {
        self.metadata = metadata
        self.script = script
        self.config = config
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.metadata = try c.decode(Metadata.self, forKey: .metadata)
        self.script = (try? c.decodeIfPresent([String: String].self, forKey: .script)) ?? [:]
        self.config = try? c.decodeIfPresent(JSONValue.self, forKey: .config)
    }

    var defaultConfigValues: [String: String] {
        guard let obj = config?.object else { return [:] }
        var out: [String: String] = [:]
        for (k, v) in obj {
            if let defVal = v["default"]?.stringified {
                out[k] = defVal
            } else if v.object == nil, v.array == nil, let s = v.stringified {
                out[k] = s
            }
        }
        return out
    }
}

struct VBookJSResult: Sendable {
    var ok: Bool
    var dataJSON: JSONValue
    var data2: String?
    var error: String?
    var sawChallengeOrBlocked: Bool = false
}

// MARK: - vBook Repo Parser & plugin.zip Disk Store

enum VBookRepoParser {
    static func isLikelyVBookRepoURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        if lower.contains("/sources/catalog/") || lower.contains("keiyoushi-meine.json") {
            return false
        }
        if lower.contains("vbook") && lower.hasSuffix(".json") { return true }
        if lower.contains("/vbook.json")
            || lower.contains("/vbook_movie.json")
            || lower.contains("/vbook_short.json")
            || lower.contains("/vbook_clips.json")
            || lower.contains("/vbook_audio.json")
            || lower.contains("/vbook_comic.json")
            || lower.contains("/vbook_novel.json")
            || lower.contains("/sources/meine/audio.json")
            || lower.contains("/tyt.json")
            || (lower.contains("tyt") && lower.hasSuffix(".json")) {
            return true
        }
        if lower.hasSuffix("/plugin.json") || lower.hasSuffix("/video_plugin.json")
            || lower.hasSuffix("/audio.json") || lower.hasSuffix("/chinese_plugin.json") {
            return true
        }
        return false
    }

    /// Rewrites `raw.githubusercontent.com` / legacy `raw.github.com` / `github.com/.../blob/...?raw=true` URLs into canonical `cdn.jsdelivr.net/gh/...` edge links.
    static func normalizeGitHubZipURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http") else { return trimmed }
        let patterns: [(String, String)] = [
            (#"^https?://raw\.githubusercontent\.com/([^/]+)/([^/]+)/(?:refs/heads/)?([^/]+)/([^?#]+).*$"#, "https://cdn.jsdelivr.net/gh/$1/$2@$3/$4"),
            (#"^https?://raw\.github\.com/([^/]+)/([^/]+)/([^/]+)/(.+)$"#, "https://cdn.jsdelivr.net/gh/$1/$2@$3/$4"),
            (#"^https?://github\.com/([^/]+)/([^/]+)/(?:blob|raw)/([^/]+)/([^?#]+).*$"#, "https://cdn.jsdelivr.net/gh/$1/$2@$3/$4")
        ]
        for (pat, tpl) in patterns {
            if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                let range = NSRange(trimmed.startIndex..., in: trimmed)
                if rx.firstMatch(in: trimmed, range: range) != nil {
                    return rx.stringByReplacingMatches(in: trimmed, range: range, withTemplate: tpl)
                }
            }
        }
        return trimmed
    }

    static func parseRepoIndex(data: Data, repoURL: String) -> VBookRepoIndex? {
        guard let root = JSONValue.decodeFast(from: data) else { return nil }
        let dataArr: [JSONValue]
        if let wrapped = root["data"]?.array, !wrapped.isEmpty {
            dataArr = wrapped
        } else if let direct = root.array, !direct.isEmpty {
            dataArr = direct
        } else if let plugins = root["plugins"]?.array, !plugins.isEmpty {
            dataArr = plugins
        } else {
            return nil
        }

        var entries: [VBookRepoEntry] = []
        entries.reserveCapacity(dataArr.count)
        let origin = URL(string: repoURL)
        let originStr: String = {
            guard let u = origin, let scheme = u.scheme, let host = u.host else { return "" }
            if let port = u.port { return "\(scheme)://\(host):\(port)" }
            return "\(scheme)://\(host)"
        }()
        let baseDir: String = {
            guard let u = origin else { return originStr }
            let dir = u.deletingLastPathComponent().absoluteString
            return dir.hasSuffix("/") ? String(dir.dropLast()) : dir
        }()

        for row in dataArr {
            guard let name = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let rawPath = (row["path"]?.string ?? row["url"]?.string ?? row["zip"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawPath.isEmpty else {
                continue
            }
            let resolvedPath: String = {
                if rawPath.hasPrefix("http://") || rawPath.hasPrefix("https://") {
                    return normalizeGitHubZipURL(rawPath)
                }
                if rawPath.hasPrefix("/") {
                    return originStr.isEmpty ? rawPath : (originStr + rawPath)
                }
                if !baseDir.isEmpty {
                    return "\(baseDir)/\(rawPath)"
                }
                return DynamicAPIMapper.resolveAssetURL(rawPath, baseURL: nil, fallbackOrigin: origin) ?? rawPath
            }()
            let entry = VBookRepoEntry(
                name: name,
                author: row["author"]?.string ?? "vBook",
                path: resolvedPath,
                version: row["version"]?.int ?? Int(row["version"]?.string ?? "") ?? 1,
                source: row["source"]?.string ?? row["baseUrl"]?.string ?? row["baseURL"]?.string ?? "",
                icon: DynamicAPIMapper.resolveAssetURL(row["icon"]?.string, baseURL: nil, fallbackOrigin: origin),
                description: row["description"]?.string ?? "",
                type: row["type"]?.string ?? "novel",
                locale: row["locale"]?.string ?? "vi_VN",
                tag: row["tag"]?.string
            )
            if entry.isSupportedContentType {
                entries.append(entry)
            }
        }

        guard !entries.isEmpty else { return nil }
        let meta = root["metadata"]
        let lowerRepo = repoURL.lowercased()
        let inferredAudioMode = meta?["defaultAudioMode"]?.string
            ?? ((lowerRepo.contains("vbook_audio") || lowerRepo.hasSuffix("/audio.json")) ? "spokenWord" : nil)
        return VBookRepoIndex(
            repoURL: repoURL,
            author: meta?["author"]?.string ?? "vBook Repository",
            description: meta?["description"]?.string ?? "",
            defaultAudioMode: inferredAudioMode,
            entries: entries
        )
    }

    static func fetchRepoIndex(from urlString: String) async throws -> VBookRepoIndex {
        let candidates = MeineFastCDN.edgeAcceleratedURLs(for: urlString, preferOrigin: false)
        guard !candidates.isEmpty else { throw URLError(.badURL) }
        var lastError: Error = URLError(.cannotParseResponse)
        for cand in candidates {
            guard let url = URL(string: cand) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 14
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                if (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                   let parsed = parseRepoIndex(data: data, repoURL: urlString.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    return parsed
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func makeManifest(from entry: VBookRepoEntry, repoURL: String? = nil, repoDefaultAudioMode: String? = nil) -> SourceManifest {
        let slug = String(StableHash.sha256Hex(of: "\(entry.path)|\(entry.source)|\(entry.name)").prefix(10))
        let kind = entry.mediaKind
        let lowerType = entry.type.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveAudioMode: String? = {
            guard kind == .music else { return nil }
            if let explicit = repoDefaultAudioMode, !explicit.isEmpty { return explicit }
            if ["audio", "podcast", "radio", "audiobook", "asmr"].contains(lowerType) {
                return "spokenWord"
            }
            return nil
        }()
        let accent: String = {
            switch kind {
            case .manga: return "#E11D48"
            case .shorts: return "#F43F5E"
            case .cinema: return "#2563EB"
            case .music: return effectiveAudioMode == "spokenWord" ? "#0D9488" : "#7C3AED"
            default: return "#D97706"
            }
        }()
        var cfg: [String: JSONValue] = [
            "pluginZipURL": .string(entry.path),
            "sourceURL": .string(entry.source),
            "pluginType": .string(entry.type),
            "pluginName": .string(entry.name),
            "locale": .string(entry.locale),
            "defaultKind": .string(kind.rawValue)
        ]
        if let effectiveAudioMode {
            cfg["defaultAudioMode"] = .string(effectiveAudioMode)
        }
        if let repoURL, !repoURL.isEmpty {
            cfg["repoURL"] = .string(repoURL)
        }
        return SourceManifest(
            id: SourceID(rawValue: "vbook.\(slug)"),
            name: entry.name,
            version: "\(entry.version)",
            updateURL: nil,
            passwordProtected: false,
            design: SourceDesignTheme(
                eyebrow: effectiveAudioMode == "spokenWord" ? "MEINE · TRUYỆN AUDIO" : "VBOOK · \(entry.type.uppercased())",
                tagline: entry.description.isEmpty ? (URL(string: entry.source)?.host ?? "vBook Extension") : entry.description,
                iconSymbol: effectiveAudioMode == "spokenWord" ? "headphones" : kind.symbol,
                accentHex: accent,
                fontStyle: kind == .novel ? "editorialSerif" : "cleanSans",
                cardStyle: "glass",
                defaultLayout: kind == .manga ? "grid3" : (kind == .music ? "trackList" : "grid2")
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "vbook-\(slug)",
                    kind: .vbookJS,
                    config: .object(cfg),
                    name: entry.name,
                    isNSFW: entry.isNSFW,
                    enabled: true
                )
            ],
            mirrors: [],
            home: nil,
            catalog: [],
            defaultAudioMode: effectiveAudioMode
        )
    }

    static func makeManifestFromPluginZipURL(_ zipURL: URL, customName: String? = nil, defaultKind: MediaKind = .novel) -> SourceManifest {
        let fallbackName = zipURL.deletingLastPathComponent().lastPathComponent
        let title = (customName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (fallbackName.isEmpty || fallbackName == "/" ? "vBook Plugin" : fallbackName.capitalized)
        let typeStr: String = {
            switch defaultKind {
            case .manga: return "comic"
            case .shorts: return "short"
            case .cinema: return "video"
            case .music: return "audio"
            default: return "novel"
            }
        }()
        let entry = VBookRepoEntry(
            name: title,
            author: "vBook",
            path: zipURL.absoluteString,
            version: 1,
            source: "",
            icon: nil,
            description: "Tiện ích mở rộng vBook (.zip)",
            type: typeStr,
            locale: "vi_VN",
            tag: nil
        )
        return makeManifest(from: entry)
    }
}

// MARK: - Extracted vBook Package Cache (Disk + Memory)

struct LoadedVBookPackage: Sendable {
    var pluginID: String
    var manifest: VBookPluginManifest
    var scripts: [String: String] // filename (e.g. "home.js", "config.js") -> source code

    /// Sanitizes `metadata.source` (unwraps Markdown `[label](https://...)`, prepends `https://` if schemeless, strips trailing `/`)
    /// without mutating `manifest.metadata.source` (preserving exact key derivation for `decryptV1`/`decryptV2`).
    static func sanitizeSourceURL(_ raw: String?) -> String {
        var s = (raw ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !s.isEmpty else { return "" }
        if s.contains("]("),
           let openParen = s.range(of: "]("),
           let closeParen = s.range(of: ")", range: openParen.upperBound..<s.endIndex) {
            s = String(s[openParen.upperBound..<closeParen.lowerBound]).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        while s.hasSuffix("/") { s.removeLast() }
        guard !s.isEmpty else { return "" }
        if !s.lowercased().hasPrefix("http://") && !s.lowercased().hasPrefix("https://") {
            if s.hasPrefix("//") {
                s = "https:" + s
            } else {
                s = "https://" + s
            }
        }
        return s
    }

    static func originOnly(_ raw: String) -> String {
        guard let u = URL(string: raw), let scheme = u.scheme, let host = u.host else { return raw }
        if let port = u.port { return "\(scheme)://\(host):\(port)" }
        return "\(scheme)://\(host)"
    }

    var baseHost: String {
        Self.sanitizeSourceURL(manifest.metadata.source)
    }

    var pureOrigin: String {
        Self.originOnly(baseHost)
    }

    var mediaKind: MediaKind {
        let lower = (manifest.metadata.type ?? "novel").lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        switch lower {
        case "comic", "manga", "manhua", "manhwa", "webtoon":
            return .manga
        case "short", "shorts", "short_drama", "shortdrama", "short_video", "reel":
            return .shorts
        case "video", "movie", "anime", "film", "cinema", "drama", "tv", "video_clip", "clip", "livestream":
            return .cinema
        case "audio", "music", "podcast", "radio", "audiobook", "asmr":
            return .music
        default:
            if lower.contains("comic") || lower.contains("manga") { return .manga }
            if lower == "short" || lower.hasPrefix("short_") || lower.hasSuffix("_short") { return .shorts }
            if lower.contains("video") || lower.contains("movie") || lower.contains("anime") { return .cinema }
            if lower.contains("audio") || lower.contains("music") || lower.contains("podcast") || lower.contains("asmr") { return .music }
            return .novel
        }
    }
}

actor VBookPackageStore {
    static let shared = VBookPackageStore()

    private static let buildStampDefaultsKey = "meine.vbookPkgCache.buildVersion"
    private static let diskFreshTTLSeconds: TimeInterval = 21_600

    private var memory: [String: LoadedVBookPackage] = [:]
    private var inFlight: [String: Task<LoadedVBookPackage?, Never>] = [:]
    private var didCheckBuildStamp = false

    private let rootDir: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("MeineVBookPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    nonisolated static func canonicalFixedMeineZipURL(for rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        guard !lower.isEmpty, !lower.contains("maymayne/meine-ios") else { return trimmed }
        if lower.hasSuffix("/youku/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/youku.zip"
        }
        if lower.hasSuffix("/avdb/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/avdb.zip"
        }
        if lower.hasSuffix("/2048ai/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/2048ai.zip"
        }
        if lower.hasSuffix("/kychi_hhhtq/plugin.zip") || lower.hasSuffix("/hhhtq/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/hhhtq.zip"
        }
        if lower.hasSuffix("/yanhh3d/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/yanhh3d.zip"
        }
        if lower.hasSuffix("/kychi_kenhtruyenma/plugin.zip") || lower.hasSuffix("/kenhtruyenma/plugin.zip") {
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/vbook/kenhtruyenma.zip"
        }
        return trimmed
    }

    nonisolated static func extractZipURL(from config: JSONValue) -> String? {
        for key in ["pluginZipURL", "zipURL", "pluginURL", "url", "path"] {
            if let s = config[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !s.isEmpty {
                return canonicalFixedMeineZipURL(for: s)
            }
        }
        return nil
    }

    func clearAll() {
        memory.removeAll()
        for (_, task) in inFlight { task.cancel() }
        inFlight.removeAll()
        try? FileManager.default.removeItem(at: rootDir)
        try? FileManager.default.createDirectory(at: rootDir, withIntermediateDirectories: true)
    }

    private func ensureBuildVersionFresh() {
        guard !didCheckBuildStamp else { return }
        didCheckBuildStamp = true
        let currentBuild = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
        let savedBuild = UserDefaults.standard.string(forKey: Self.buildStampDefaultsKey)
        if savedBuild != currentBuild {
            clearAll()
            UserDefaults.standard.set(currentBuild, forKey: Self.buildStampDefaultsKey)
        }
    }

    func invalidate(zipURL: String) {
        let canonical = Self.canonicalFixedMeineZipURL(for: zipURL)
        let clean = VBookRepoParser.normalizeGitHubZipURL(canonical)
        for candidate in Set([zipURL, canonical, clean]) where !candidate.isEmpty {
            let key = StableHash.sha256Hex(of: candidate)
            memory.removeValue(forKey: key)
            inFlight[key]?.cancel()
            inFlight.removeValue(forKey: key)
            try? FileManager.default.removeItem(at: rootDir.appendingPathComponent(key, isDirectory: true))
        }
    }

    func loadPackage(fromZipURL rawURL: String, inlineScripts: [String: String]? = nil, inlineManifest: VBookPluginManifest? = nil) async -> LoadedVBookPackage? {
        ensureBuildVersionFresh()
        if let inlineManifest, let inlineScripts, !inlineScripts.isEmpty {
            let pid = StableHash.sha256Hex(of: inlineManifest.metadata.name + (inlineManifest.metadata.source ?? ""))
            return LoadedVBookPackage(pluginID: pid, manifest: inlineManifest, scripts: inlineScripts)
        }
        let canonicalRaw = Self.canonicalFixedMeineZipURL(for: rawURL)
        let clean = VBookRepoParser.normalizeGitHubZipURL(canonicalRaw)
        guard !clean.isEmpty else { return nil }
        let key = StableHash.sha256Hex(of: clean)
        if let hit = memory[key] { return hit }
        if let existing = inFlight[key] { return await existing.value }

        let dir = rootDir.appendingPathComponent(key, isDirectory: true)
        let manifestFile = dir.appendingPathComponent("plugin.json")
        if let diskPkg = Self.readPackageFromDisk(dir: dir, pluginID: key) {
            memory[key] = diskPkg
            let mdate = (try? FileManager.default.attributesOfItem(atPath: manifestFile.path)[.modificationDate] as? Date) ?? .distantPast
            if Date().timeIntervalSince(mdate) >= Self.diskFreshTTLSeconds {
                Task.detached(priority: .utility) {
                    if let refreshed = await Self.downloadAndExtractPackage(clean: clean, rawURL: rawURL, key: key, dir: dir) {
                        await VBookPackageStore.shared.storeRefreshedPackage(key: key, pkg: refreshed)
                    }
                }
            }
            return diskPkg
        }

        let task = Task.detached(priority: .userInitiated) { () -> LoadedVBookPackage? in
            await Self.downloadAndExtractPackage(clean: clean, rawURL: rawURL, key: key, dir: dir)
        }
        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        if let result { memory[key] = result }
        return result
    }

    private func storeRefreshedPackage(key: String, pkg: LoadedVBookPackage) {
        memory[key] = pkg
    }

    nonisolated static var localPluginsRootDir: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        return appSupport.appendingPathComponent("Meine/VBookLocalPlugins", isDirectory: true)
    }

    /// Resolves durable `meine-local-vbook://<relative>` URLs AND heals stale container-UUID `file://.../VBookLocalPlugins/...` paths across app reinstalls/updates.
    nonisolated static func resolveLocalPluginURL(from raw: String) -> URL? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = "meine-local-vbook://"
        if trimmed.lowercased().hasPrefix(prefix) {
            let rel = String(trimmed.dropFirst(prefix.count))
                .removingPercentEncoding ?? String(trimmed.dropFirst(prefix.count))
            let safeParts = rel.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." && !$0.isEmpty }
            guard !safeParts.isEmpty else { return nil }
            var dest = localPluginsRootDir
            for p in safeParts { dest.appendPathComponent(p) }
            return dest
        }
        if let u = URL(string: trimmed), u.isFileURL {
            if FileManager.default.fileExists(atPath: u.path) {
                return u
            }
            // Recover from rotated iOS sandbox container UUIDs for previously saved VBookLocalPlugins paths
            let marker = "/VBookLocalPlugins/"
            if let range = u.path.range(of: marker) {
                let rel = String(u.path[range.upperBound...])
                let safeParts = rel.split(separator: "/").map(String.init).filter { $0 != ".." && $0 != "." && !$0.isEmpty }
                if !safeParts.isEmpty {
                    var healed = localPluginsRootDir
                    for p in safeParts { healed.appendPathComponent(p) }
                    if FileManager.default.fileExists(atPath: healed.path) {
                        return healed
                    }
                }
            }
            return u
        }
        return nil
    }

    private nonisolated static func downloadAndExtractPackage(clean: String, rawURL: String, key: String, dir: URL) async -> LoadedVBookPackage? {
        if let localURL = Self.resolveLocalPluginURL(from: clean) ?? Self.resolveLocalPluginURL(from: rawURL) {
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: localURL.path, isDirectory: &isDir), isDir.boolValue {
                if let folderPkg = Self.readPackageFromDisk(dir: localURL, pluginID: key) {
                    return folderPkg
                }
            }
            if let d = try? Data(contentsOf: localURL) {
                return Self.extractPackageFromZIPData(d, key: key, dir: dir)
            }
            return nil
        }
        guard let url = URL(string: clean) else { return nil }
        let zipData: Data
        if url.isFileURL {
            guard let d = try? Data(contentsOf: url) else { return nil }
            zipData = d
        } else {
            let preferOrigin = clean.lowercased().contains("maymayne/meine-ios")
            var candURLs = MeineFastCDN.edgeAcceleratedURLs(for: clean, preferOrigin: preferOrigin)
            let trimmedOrig = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmedOrig.isEmpty && !candURLs.contains(trimmedOrig) {
                candURLs.append(trimmedOrig)
            }
            let validURLs = candURLs.compactMap(URL.init(string:))
            let downloaded: Data? = await withTaskGroup(of: Data?.self) { group in
                for (idx, candURL) in validURLs.enumerated() {
                    group.addTask {
                        if idx > 0 {
                            try? await Task.sleep(nanoseconds: UInt64(idx) * 280_000_000)
                            if Task.isCancelled { return nil }
                        }
                        var req = URLRequest(url: candURL)
                        req.timeoutInterval = 6.5
                        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                        MeineFastCDN.applyFastTransport(to: &req)
                        if let (d, resp) = try? await MeineNetwork.apiSession.data(for: req),
                           (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                           d.count >= 32 {
                            return d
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
            guard let downloaded else { return nil }
            zipData = downloaded
        }

        return Self.extractPackageFromZIPData(zipData, key: key, dir: dir)
    }

    nonisolated static func extractPackageFromZIPData(_ zipData: Data, key: String, dir: URL) -> LoadedVBookPackage? {
        guard let entries = try? ZIPStreamArchive.indexEntries(in: zipData) else { return nil }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var rawScripts: [(normPath: String, fileName: String, data: Data)] = []
        var manifestData: Data?

        for entry in entries where !entry.isDirectory && !entry.isSystemJunk {
            let normPath = entry.name.replacingOccurrences(of: "\\", with: "/")
            let fileName = (normPath as NSString).lastPathComponent
            if fileName == "plugin.json", manifestData == nil {
                if let d = try? ZIPStreamArchive.readEntry(entry, from: zipData) {
                    manifestData = d
                    try? d.write(to: dir.appendingPathComponent("plugin.json"), options: .atomic)
                }
            } else if fileName.lowercased().hasSuffix(".js") {
                if let d = try? ZIPStreamArchive.readEntry(entry, from: zipData) {
                    rawScripts.append((normPath, fileName, d))
                }
            }
        }

        guard let manifestData,
              let manifest = try? JSONDecoder().decode(VBookPluginManifest.self, from: manifestData) else {
            return nil
        }

        let srcURL = manifest.metadata.source ?? ""
        let author = manifest.metadata.author ?? ""
        let declaredEncrypt = manifest.metadata.encrypt ?? false
        var scripts: [String: String] = [:]
        let srcDir = dir.appendingPathComponent("src", isDirectory: true)
        try? FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

        for item in rawScripts {
            let rawText = String(data: item.data, encoding: .utf8) ?? String(data: item.data, encoding: .isoLatin1) ?? ""
            let code = Self.decryptEncryptedVBookScriptIfNeeded(rawText, source: srcURL, author: author, forceAttempt: declaredEncrypt)
            scripts[item.fileName] = code
            if let srcRange = item.normPath.range(of: "src/") {
                let rel = String(item.normPath[srcRange.lowerBound...])
                scripts[rel] = code
            }
            if let outData = code.data(using: .utf8) {
                try? outData.write(to: srcDir.appendingPathComponent(item.fileName), options: .atomic)
            }
        }
        return LoadedVBookPackage(pluginID: key, manifest: manifest, scripts: scripts)
    }

    /// Unified local `.zip` source classifier & stager used by SourceImportSheet (all tabs) and Files "Mở bằng Meine".
    /// Handles:
    /// 1) Multi-plugin vBook bundles (`>= 2` `plugin.json`) → stages into durable `meine-local-vbook://` directories & returns `.vbookBundle`.
    /// 2) Single vBook plugin (`1` `plugin.json`, root or nested) → reads REAL `plugin.json` metadata (`name`, `type`, `source`, `locale`, `author`) & stages with durable `meine-local-vbook://` path!
    /// 3) ZIP containing Meine `.json` source manifest(s), vBook/Vax/MeineMusic/Mihon repo `.json`, or `.m3u`/`.m3u8` IPTV playlists!
    /// 4) Media folder `.zip` (movies, music, manga, books) → returns `.mediaFolderArchive` for `AppModel.importZIPFolderSource`.
    enum LocalZIPClassification: Sendable {
        case manifests([SourceManifest])
        case vbookBundle(VBookRepoIndex)
        case vaxRepo(VaxRepoIndex)
        case meineMusicRepo(MeineMusicRepoIndex)
        case mihonRepo(MihonRepoIndex)
        case mediaFolderArchive(URL)
        case error(String)
    }

    nonisolated static func inspectAndStageLocalZIP(
        at sourceURL: URL,
        storageRoot: URL? = nil
    ) -> LocalZIPClassification {
        let accessed = sourceURL.startAccessingSecurityScopedResource()
        defer { if accessed { sourceURL.stopAccessingSecurityScopedResource() } }

        let destRoot = storageRoot ?? localPluginsRootDir
        try? FileManager.default.createDirectory(at: destRoot, withIntermediateDirectories: true)

        guard let entries = try? ZIPStreamArchive.indexEntries(at: sourceURL) else {
            return .error("Tệp .zip bị hỏng hoặc không đúng chuẩn ZIP.")
        }
        let validFiles = entries.filter { !$0.isDirectory && !$0.isSystemJunk }
        guard !validFiles.isEmpty else {
            return .error("Tệp .zip đang trống.")
        }

        // 1. Check for vBook `plugin.json` entries (root or nested inside folders)
        let pluginManifestEntries = validFiles.filter { entry in
            let norm = entry.name.replacingOccurrences(of: "\\", with: "/")
            return (norm as NSString).lastPathComponent.lowercased() == "plugin.json"
        }

        if !pluginManifestEntries.isEmpty {
            let batchSlug = "pack-\(UUID().uuidString.prefix(8).lowercased())"
            let batchRoot = destRoot.appendingPathComponent(batchSlug, isDirectory: true)
            try? FileManager.default.createDirectory(at: batchRoot, withIntermediateDirectories: true)

            var repoEntries: [VBookRepoEntry] = []
            for (idx, mEntry) in pluginManifestEntries.enumerated() {
                let norm = mEntry.name.replacingOccurrences(of: "\\", with: "/")
                let prefix: String = {
                    if let slash = norm.lastIndex(of: "/") {
                        return String(norm[...slash])
                    }
                    return ""
                }()
                let subSlug = "p\(idx)"
                let relDurablePath = "\(batchSlug)/\(subSlug)"
                let pluginDir = batchRoot.appendingPathComponent(subSlug, isDirectory: true)
                let srcDir = pluginDir.appendingPathComponent("src", isDirectory: true)
                try? FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

                guard let mData = try? ZIPStreamArchive.readEntry(mEntry, from: sourceURL) else { continue }
                try? mData.write(to: pluginDir.appendingPathComponent("plugin.json"), options: .atomic)
                guard let decoded = try? JSONDecoder().decode(VBookPluginManifest.self, from: mData) else { continue }

                let srcURL = decoded.metadata.source ?? ""
                let author = decoded.metadata.author ?? "vBook"
                let declaredEncrypt = decoded.metadata.encrypt ?? false

                for e in validFiles {
                    let eNorm = e.name.replacingOccurrences(of: "\\", with: "/")
                    guard prefix.isEmpty || eNorm.hasPrefix(prefix) else { continue }
                    let fileName = (eNorm as NSString).lastPathComponent
                    guard fileName.lowercased().hasSuffix(".js"),
                          let fd = try? ZIPStreamArchive.readEntry(e, from: sourceURL) else { continue }
                    let rawStr = String(data: fd, encoding: .utf8) ?? String(data: fd, encoding: .isoLatin1) ?? ""
                    let plainStr = decryptEncryptedVBookScriptIfNeeded(
                        rawStr,
                        source: srcURL,
                        author: author,
                        forceAttempt: declaredEncrypt
                    )
                    if let outD = plainStr.data(using: .utf8) {
                        try? outD.write(to: srcDir.appendingPathComponent(fileName), options: .atomic)
                    }
                }

                let meta = decoded.metadata
                let durableURL = storageRoot == nil
                    ? "meine-local-vbook://\(relDurablePath)"
                    : pluginDir.absoluteString
                repoEntries.append(VBookRepoEntry(
                    name: meta.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                        ? sourceURL.deletingPathExtension().lastPathComponent
                        : meta.name,
                    author: author,
                    path: durableURL,
                    version: meta.version ?? 1,
                    source: srcURL,
                    icon: nil,
                    description: meta.description ?? "",
                    type: meta.type ?? "novel",
                    locale: meta.locale ?? "vi_VN",
                    tag: meta.tag
                ))
            }

            if repoEntries.count == 1, let single = repoEntries.first {
                return .manifests([VBookRepoParser.makeManifest(from: single)])
            }
            if repoEntries.count >= 2 {
                let zipFileName = sourceURL.lastPathComponent
                let repo = VBookRepoIndex(
                    repoURL: zipFileName,
                    author: "vBook Bundle",
                    description: "\(repoEntries.count) tiện ích mở rộng từ \(zipFileName)",
                    entries: repoEntries
                )
                return .vbookBundle(repo)
            }
        }

        // 2. Check for Meine JSON manifests, Repo indexes, or M3U/M3U8 IPTV playlists inside the ZIP
        let jsonOrPlaylistEntries = validFiles.filter { entry in
            let ext = ((entry.name as NSString).pathExtension).lowercased()
            return ext == "json" || ext == "m3u" || ext == "m3u8"
        }
        if !jsonOrPlaylistEntries.isEmpty {
            var parsedManifests: [SourceManifest] = []
            for entry in jsonOrPlaylistEntries {
                guard entry.uncompressedSize <= 32 * 1024 * 1024,
                      let data = try? ZIPStreamArchive.readEntry(entry, from: sourceURL),
                      !data.isEmpty else { continue }
                let ext = ((entry.name as NSString).pathExtension).lowercased()
                let fileLabel = ((entry.name as NSString).lastPathComponent as NSString).deletingPathExtension
                if ext == "m3u" || ext == "m3u8" {
                    let unzipped = IPTVExtendedParser.gunzipIfNeeded(data)
                    if let text = String(data: unzipped, encoding: .utf8) ?? String(data: unzipped, encoding: .isoLatin1),
                       text.contains("#EXTM3U") || text.contains("#EXTINF") {
                        let slug = String(StableHash.sha256Hex(of: unzipped).prefix(10))
                        let upID = "m3u-zip-\(slug)"
                        let parsed = IPTVExtendedParser.parseExtendedM3U(text, upstreamID: upID, origin: nil)
                        if !parsed.items.isEmpty {
                            var cfg: [String: JSONValue] = [:]
                            if let epg = parsed.epgURL { cfg["epgURL"] = .string(epg) }
                            parsedManifests.append(SourceManifest(
                                id: SourceID(rawValue: "iptv.zip.\(slug)"),
                                name: fileLabel.isEmpty ? "IPTV Playlist" : fileLabel,
                                version: "1.0",
                                design: SourceDesignTheme(
                                    eyebrow: "IPTV · ZIP",
                                    tagline: "\(parsed.items.count) kênh IPTV từ tệp nén",
                                    iconSymbol: "tv.and.mediabox",
                                    accentHex: "#EF4444",
                                    fontStyle: "cleanSans",
                                    cardStyle: "glass",
                                    defaultLayout: "auto"
                                ),
                                upstreams: cfg.isEmpty ? [] : [UpstreamDescriptor(id: upID, kind: .iptvM3U, config: .object(cfg))],
                                catalog: parsed.items
                            ))
                        }
                    }
                    continue
                }
                if let musicRepo = MeineMusicRepoParser.parseRepoIndex(data: data, repoURL: entry.name) {
                    if parsedManifests.isEmpty { return .meineMusicRepo(musicRepo) }
                }
                if let vaxRepo = VaxRepoParser.parseRepoIndex(data: data, repoURL: entry.name) {
                    if parsedManifests.isEmpty { return .vaxRepo(vaxRepo) }
                }
                if let vRepo = VBookRepoParser.parseRepoIndex(data: data, repoURL: entry.name) {
                    if parsedManifests.isEmpty { return .vbookBundle(vRepo) }
                }
                if let mRepo = MihonRepoParser.parse(data: data, repoURL: entry.name), !mRepo.extensions.isEmpty {
                    if parsedManifests.isEmpty { return .mihonRepo(mRepo) }
                }
                if let nuvio = NuvioPluginRepoParser.parseManifestIfNuvioRepo(data: data) {
                    parsedManifests.append(nuvio)
                    continue
                }
                if let manifest = try? SourceImporter.decode(data: data),
                   (!manifest.upstreams.isEmpty || !manifest.catalog.isEmpty || manifest.home != nil) {
                    parsedManifests.append(manifest)
                }
            }
            if !parsedManifests.isEmpty {
                return .manifests(parsedManifests)
            }
        }

        // 3. Check if the ZIP is a local media folder archive (videos, music, manga images, ebooks, etc.)
        if let summary = ZIPStreamArchive.inspectArchiveContentKind(at: sourceURL),
           summary.isFolderArchive || summary.imageCount > 0 {
            let tempSubdir = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine-smartzip-\(UUID().uuidString)", isDirectory: true)
            let cleanName = sourceURL.lastPathComponent.isEmpty ? "Archive.zip" : sourceURL.lastPathComponent
            let stagedZIP = tempSubdir.appendingPathComponent(cleanName)
            try? FileManager.default.createDirectory(at: tempSubdir, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: stagedZIP)
            if (try? FileManager.default.copyItem(at: sourceURL, to: stagedZIP)) != nil {
                return .mediaFolderArchive(stagedZIP)
            }
            return .mediaFolderArchive(sourceURL)
        }

        return .error("Tệp .zip chưa chứa plugin vBook (plugin.json), nguồn JSON/M3U hay dữ liệu phim/nhạc/truyện hỗ trợ.")
    }

    private nonisolated static func readPackageFromDisk(dir: URL, pluginID: String) -> LoadedVBookPackage? {
        let manifestURL = dir.appendingPathComponent("plugin.json")
        guard let mData = try? Data(contentsOf: manifestURL),
              let manifest = try? JSONDecoder().decode(VBookPluginManifest.self, from: mData) else {
            return nil
        }
        let srcURL = manifest.metadata.source ?? ""
        let author = manifest.metadata.author ?? ""
        let declaredEncrypt = manifest.metadata.encrypt ?? false
        var scripts: [String: String] = [:]
        let srcDir = dir.appendingPathComponent("src", isDirectory: true)
        for scanDir in [srcDir, dir] {
            if let files = try? FileManager.default.contentsOfDirectory(at: scanDir, includingPropertiesForKeys: nil) {
                for file in files where file.pathExtension.lowercased() == "js" {
                    if let rawText = try? String(contentsOf: file, encoding: .utf8) {
                        let code = decryptEncryptedVBookScriptIfNeeded(rawText, source: srcURL, author: author, forceAttempt: declaredEncrypt)
                        scripts[file.lastPathComponent] = code
                        scripts["src/\(file.lastPathComponent)"] = code
                    }
                }
            }
        }
        guard !scripts.isEmpty else { return nil }
        return LoadedVBookPackage(pluginID: pluginID, manifest: manifest, scripts: scripts)
    }

    nonisolated static func decryptEncryptedVBookScriptIfNeeded(_ rawText: String, source: String, author: String, forceAttempt: Bool = false) -> String {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasMarkers = trimmed.contains("x0P1Xx") || trimmed.contains("x0P2Xx") || trimmed.contains("x0P3Xx")
        let looksSingleLineBase64 = forceAttempt && !trimmed.contains("function") && !trimmed.contains("var ") && !trimmed.contains("let ") && !trimmed.contains("const ") && !trimmed.contains(";") && trimmed.count >= 22
        guard hasMarkers || looksSingleLineBase64 else {
            return rawText
        }
        let b64Clean = trimmed
            .replacingOccurrences(of: "x0P1Xx", with: "+")
            .replacingOccurrences(of: "x0P2Xx", with: "/")
            .replacingOccurrences(of: "x0P3Xx", with: "=")
            .components(separatedBy: .whitespacesAndNewlines)
            .joined()
        let padNeeded = (4 - (b64Clean.count % 4)) % 4
        let padded = b64Clean + String(repeating: "=", count: padNeeded)
        guard let rawBytes = Data(base64Encoded: padded), !rawBytes.isEmpty else {
            return rawText
        }

        let v2Magic = Data([0xA7, 0xE4, 0x1D, 0x02])
        if rawBytes.count >= 52 && rawBytes.prefix(4) == v2Magic {
            if let pt = decryptV2(rawBytes, source: source, author: author), !pt.isEmpty {
                return pt
            }
        }
        if rawBytes.count % 16 == 0 {
            if let pt = decryptV1(rawBytes, source: source, author: author), !pt.isEmpty {
                return pt
            }
        }
        return rawText
    }

    private nonisolated static func decryptV1(_ raw: Data, source: String, author: String) -> String? {
        var mdInput = Data("com.vbook.app".utf8)
        mdInput.append(contentsOf: source.utf8)
        mdInput.append(contentsOf: author.utf8)
        let md5Hex = Insecure.MD5.hash(data: mdInput).map { String(format: "%02x", $0) }.joined()
        let key = Data(SHA256.hash(data: Data(md5Hex.utf8)))
        var out = Data(count: raw.count + kCCBlockSizeAES128)
        var numOut = 0
        let status = out.withUnsafeMutableBytes { outBuf in
            raw.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionPKCS7Padding),
                        keyBuf.baseAddress, kCCKeySizeAES256,
                        nil,
                        inBuf.baseAddress, raw.count,
                        outBuf.baseAddress, outBuf.count,
                        &numOut
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        return String(data: out.prefix(numOut), encoding: .utf8)
    }

    private nonisolated static func decryptV2(_ raw: Data, source: String, author: String) -> String? {
        guard raw.count >= 52 else { return nil }
        let iv = raw.subdata(in: 4..<20)
        let ct = raw.subdata(in: 20..<(raw.count - 32))
        let mac = raw.subdata(in: (raw.count - 32)..<raw.count)

        let baseKeyHex = "a973cd842ce755bffa18d66e9b3288c10da6db4ff7209d69e43f76b229c58ad3"
        let postSeedHex = "73259fee57f43b69a20dd62e4188641cff5aa336dd0748912a60ceb57ceb12af"
        guard let baseKey = hexToData(baseKeyHex), let postSeed = hexToData(postSeedHex) else { return nil }

        let srcData = Data(source.utf8)
        let autData = Data(author.utf8)
        var info = Data("vbook-src-v2".utf8)
        info.append(srcData)
        info.append(autData)

        var ikmInput = Data(baseKey)
        ikmInput.append(srcData)
        ikmInput.append(autData)
        let ikm = Data(SHA256.hash(data: ikmInput))
        let prk = Data(HMAC<SHA256>.authenticationCode(for: ikm, using: SymmetricKey(data: iv)))

        var encInput = Data(info)
        encInput.append(0x01)
        let encKey = Data(HMAC<SHA256>.authenticationCode(for: encInput, using: SymmetricKey(data: prk)))

        var macInput = Data(encKey)
        macInput.append(info)
        macInput.append(0x02)
        let macKey = Data(HMAC<SHA256>.authenticationCode(for: macInput, using: SymmetricKey(data: prk)))

        let calcMac = Data(HMAC<SHA256>.authenticationCode(for: raw.subdata(in: 0..<(raw.count - 32)), using: SymmetricKey(data: macKey)))
        guard calcMac == mac else { return nil }

        var cryptor: CCCryptorRef?
        let createSt = iv.withUnsafeBytes { ivBuf in
            encKey.withUnsafeBytes { keyBuf in
                CCCryptorCreateWithMode(
                    CCOperation(kCCDecrypt),
                    CCMode(kCCModeCTR),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCPadding(ccNoPadding),
                    ivBuf.baseAddress,
                    keyBuf.baseAddress,
                    kCCKeySizeAES256,
                    nil, 0, 0,
                    CCModeOptions(kCCModeOptionCTR_BE),
                    &cryptor
                )
            }
        }
        guard createSt == kCCSuccess, let cryptor else { return nil }
        defer { CCCryptorRelease(cryptor) }

        var pt = Data(count: ct.count)
        var outLen = 0
        let upSt = ct.withUnsafeBytes { inBuf in
            pt.withUnsafeMutableBytes { outBuf in
                CCCryptorUpdate(cryptor, inBuf.baseAddress, ct.count, outBuf.baseAddress, ct.count, &outLen)
            }
        }
        guard upSt == kCCSuccess else { return nil }
        pt = pt.prefix(outLen)

        var skInput = Data(postSeed)
        skInput.append(srcData)
        skInput.append(autData)
        skInput.append(iv)
        let streamKey = Data(SHA256.hash(data: skInput))

        let blockCount = (pt.count + 31) / 32
        for blk in 0..<blockCount {
            var ksIn = Data(streamKey)
            var le = UInt32(blk).littleEndian
            withUnsafeBytes(of: &le) { ksIn.append(contentsOf: $0) }
            let ks = Data(SHA256.hash(data: ksIn))
            let start = blk * 32
            let end = min(start + 32, pt.count)
            for j in 0..<(end - start) {
                pt[start + j] ^= ks[j]
            }
        }
        return String(data: pt, encoding: .utf8)
    }

    private nonisolated static func hexToData(_ hex: String) -> Data? {
        guard hex.count % 2 == 0 else { return nil }
        var out = Data(capacity: hex.count / 2)
        var idx = hex.startIndex
        while idx < hex.endIndex {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return nil }
            out.append(b)
            idx = next
        }
        return out
    }
}

// MARK: - vBook Domain Override Registry (Persists & Rewrites User-Swapped Domains End-to-End)

final class VBookDomainOverrideRegistry: @unchecked Sendable {
    static let shared = VBookDomainOverrideRegistry()

    private let lock = NSLock()
    private let defaultsKey = "meine.vbook.domainOverrides.v1"
    private var overridesByZipKey: [String: String] = [:]
    private var overridesByUpstreamID: [String: String] = [:]
    private var overridesByPluginID: [String: String] = [:]
    private var runtimeHostRedirects: [String: String] = [:]

    private static let multiPartPublicTLDs: Set<String> = [
        "com.vn", "net.vn", "org.vn", "io.vn", "edu.vn", "gov.vn", "id.vn",
        "co.uk", "org.uk", "co.jp", "ne.jp", "or.jp", "co.kr",
        "com.cn", "net.cn", "org.cn", "com.tw", "com.hk", "com.au", "com.br", "com.my", "com.sg"
    ]

    static func registrableRootDomain(_ rawHost: String) -> String {
        let low = rawHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let parts = low.split(separator: ".").map(String.init)
        guard parts.count >= 2 else { return low }
        let tail2 = parts.suffix(2).joined(separator: ".")
        if parts.count >= 3 && multiPartPublicTLDs.contains(tail2) {
            return parts.suffix(3).joined(separator: ".")
        }
        return tail2
    }

    private init() {
        if let raw = UserDefaults.standard.dictionary(forKey: defaultsKey) {
            if let z = raw["zip"] as? [String: String] { overridesByZipKey = z }
            if let u = raw["upstream"] as? [String: String] { overridesByUpstreamID = u }
            if let p = raw["plugin"] as? [String: String] { overridesByPluginID = p }
            if let r = raw["redirect"] as? [String: String] {
                // Scrub previously poisoned same-registrable-domain redirects (e.g. `www.youku.tv` -> `https://m.youku.tv`)
                var cleaned: [String: String] = [:]
                for (oldH, newOrig) in r {
                    if let newH = URL(string: newOrig)?.host?.lowercased(),
                       Self.registrableRootDomain(oldH) != Self.registrableRootDomain(newH) {
                        cleaned[oldH] = newOrig
                    }
                }
                runtimeHostRedirects = cleaned
            }
        }
    }

    private func persistLocked() {
        let payload: [String: [String: String]] = [
            "zip": overridesByZipKey,
            "upstream": overridesByUpstreamID,
            "plugin": overridesByPluginID,
            "redirect": runtimeHostRedirects
        ]
        UserDefaults.standard.set(payload, forKey: defaultsKey)
    }

    private func canonicalZipKey(_ rawZip: String?) -> String? {
        guard let rawZip else { return nil }
        let norm = VBookRepoParser.normalizeGitHubZipURL(VBookPackageStore.canonicalFixedMeineZipURL(for: rawZip))
        return norm.isEmpty ? nil : norm
    }

    func recordRuntimeHostRedirect(fromHost rawOldHost: String, toOrigin rawNewOrigin: String) {
        let oldHost = rawOldHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanOrigin = LoadedVBookPackage.sanitizeSourceURL(rawNewOrigin)
        guard !oldHost.isEmpty,
              !cleanOrigin.isEmpty,
              let newHost = URL(string: cleanOrigin)?.host?.lowercased(),
              !newHost.isEmpty,
              oldHost != newHost,
              Self.registrableRootDomain(oldHost) != Self.registrableRootDomain(newHost),
              !oldHost.contains("github"),
              !oldHost.contains("jsdelivr") else {
            return
        }
        let bareOld = oldHost.hasPrefix("www.") ? String(oldHost.dropFirst(4)) : oldHost
        lock.lock()
        let changed = (runtimeHostRedirects[oldHost] != cleanOrigin)
        runtimeHostRedirects[oldHost] = cleanOrigin
        if bareOld != oldHost {
            runtimeHostRedirects[bareOld] = cleanOrigin
        }
        if changed { persistLocked() }
        lock.unlock()
        SharedDeadHostCache.shared.clearHost(oldHost)
        SharedDeadHostCache.shared.clearHost(cleanOrigin)
    }

    func setOverride(_ rawURL: String?, zipURL: String? = nil, upstreamID: String? = nil, pluginID: String? = nil) {
        let rawSanitized = LoadedVBookPackage.sanitizeSourceURL(rawURL)
        let sanitized = rawSanitized.isEmpty ? "" : RuntimeDomainRedirectRegistry.shared.rewriteURLString(rawSanitized)
        var changed = false
        lock.lock()
        if sanitized.isEmpty {
            if let zk = canonicalZipKey(zipURL), overridesByZipKey.removeValue(forKey: zk) != nil { changed = true }
            if let uid = upstreamID, !uid.isEmpty, overridesByUpstreamID.removeValue(forKey: uid) != nil { changed = true }
            if let pid = pluginID, !pid.isEmpty, overridesByPluginID.removeValue(forKey: pid) != nil { changed = true }
        } else {
            if let zk = canonicalZipKey(zipURL) {
                if overridesByZipKey[zk] != sanitized { changed = true }
                overridesByZipKey[zk] = sanitized
            }
            if let uid = upstreamID, !uid.isEmpty {
                if overridesByUpstreamID[uid] != sanitized { changed = true }
                overridesByUpstreamID[uid] = sanitized
            }
            if let pid = pluginID, !pid.isEmpty {
                if overridesByPluginID[pid] != sanitized { changed = true }
                overridesByPluginID[pid] = sanitized
            }
        }
        if changed { persistLocked() }
        lock.unlock()
        guard changed else { return }
        VBookJSRuntime.clearFastFetchCache()
        if !sanitized.isEmpty {
            SharedDeadHostCache.shared.clearHost(sanitized)
        }
        Task {
            await BrowsePageCache.shared.clearAll()
            await WorkDetailCache.shared.clearEntriesOnly()
        }
    }

    func resolveAndSync(zipURL: String?, upstreamID: String? = nil, config: JSONValue, pkg: LoadedVBookPackage) -> String {
        let cfgRaw = config["sourceURL"]?.string ?? config["baseURL"]?.string
        let cfgSanitized = LoadedVBookPackage.sanitizeSourceURL(cfgRaw)
        let pkgBase = pkg.baseHost
        if !cfgSanitized.isEmpty {
            if cfgSanitized.caseInsensitiveCompare(pkgBase) != .orderedSame {
                let rewritten = RuntimeDomainRedirectRegistry.shared.rewriteURLString(cfgSanitized)
                let sanitized = rewritten.isEmpty ? cfgSanitized : rewritten
                setOverride(sanitized, zipURL: zipURL, upstreamID: upstreamID, pluginID: pkg.pluginID)
                return sanitized
            } else {
                let hasStoredOverride: Bool = {
                    lock.lock()
                    defer { lock.unlock() }
                    if let zk = canonicalZipKey(zipURL), overridesByZipKey[zk] != nil { return true }
                    if let uid = upstreamID, !uid.isEmpty, overridesByUpstreamID[uid] != nil { return true }
                    if !pkg.pluginID.isEmpty, overridesByPluginID[pkg.pluginID] != nil { return true }
                    return false
                }()
                if hasStoredOverride {
                    setOverride(nil, zipURL: zipURL, upstreamID: upstreamID, pluginID: pkg.pluginID)
                }
                return effectiveBaseHost(for: pkg, zipURL: zipURL, upstreamID: upstreamID)
            }
        }
        return effectiveBaseHost(for: pkg, zipURL: zipURL, upstreamID: upstreamID)
    }

    func effectiveBaseHost(
        for pkg: LoadedVBookPackage,
        zipURL: String? = nil,
        upstreamID: String? = nil,
        explicitOverride: String? = nil
    ) -> String {
        let exp = LoadedVBookPackage.sanitizeSourceURL(explicitOverride)
        if !exp.isEmpty {
            return Self.migrateKnownDeadDomain(RuntimeDomainRedirectRegistry.shared.rewriteURLString(exp))
        }
        lock.lock()
        if let uid = upstreamID, let hit = overridesByUpstreamID[uid], !hit.isEmpty {
            lock.unlock()
            return Self.migrateKnownDeadDomain(RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit))
        }
        if let zk = canonicalZipKey(zipURL), let hit = overridesByZipKey[zk], !hit.isEmpty {
            lock.unlock()
            return Self.migrateKnownDeadDomain(RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit))
        }
        if let hit = overridesByPluginID[pkg.pluginID], !hit.isEmpty {
            lock.unlock()
            return Self.migrateKnownDeadDomain(RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit))
        }
        let pkgHost = URL(string: pkg.baseHost)?.host?.lowercased() ?? ""
        let barePkgHost = pkgHost.hasPrefix("www.") ? String(pkgHost.dropFirst(4)) : pkgHost
        let runtimeHit = runtimeHostRedirects[pkgHost] ?? runtimeHostRedirects[barePkgHost]
        lock.unlock()
        if let runtimeHit, !runtimeHit.isEmpty,
           let newH = URL(string: runtimeHit)?.host?.lowercased(),
           Self.registrableRootDomain(pkgHost) != Self.registrableRootDomain(newH) {
            return Self.migrateKnownDeadDomain(runtimeHit)
        }
        return Self.migrateKnownDeadDomain(RuntimeDomainRedirectRegistry.shared.rewriteURLString(pkg.baseHost))
    }

    func clearAll() {
        lock.lock()
        overridesByZipKey.removeAll()
        overridesByUpstreamID.removeAll()
        overridesByPluginID.removeAll()
        runtimeHostRedirects.removeAll()
        UserDefaults.standard.removeObject(forKey: defaultsKey)
        lock.unlock()
    }

    static func migrateKnownDeadDomain(_ raw: String) -> String {
        var out = raw
        if out.range(of: "api.asmr.one", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "api.asmr.one", with: "api.asmr-200.com", options: .caseInsensitive)
        }
        if out.range(of: "api.asmr-100.com", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "api.asmr-100.com", with: "api.asmr-200.com", options: .caseInsensitive)
        }
        if out.range(of: "www.asmr.one", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "www.asmr.one", with: "asmr-200.com", options: .caseInsensitive)
        }
        if out.range(of: "://asmr.one", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "://asmr.one", with: "://asmr-200.com", options: .caseInsensitive)
        }
        if out.range(of: "minotruyenv7.xyz", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "minotruyenv7.xyz", with: "minotruyenv1.com", options: .caseInsensitive)
        }
        if out.range(of: "api.khotruyen.site/api/assets/", options: .caseInsensitive) != nil {
            out = out.replacingOccurrences(of: "?proxy=1&", with: "?")
                .replacingOccurrences(of: "?proxy=1", with: "")
                .replacingOccurrences(of: "&proxy=1", with: "")
        }
        return out
    }

    static func rewriteString(_ input: String, originalBaseHost: String, effectiveBaseHost: String) -> String {
        guard !input.isEmpty else { return input }
        let orig = LoadedVBookPackage.sanitizeSourceURL(originalBaseHost)
        let eff = LoadedVBookPackage.sanitizeSourceURL(effectiveBaseHost)
        var out = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let headLower = out.prefix(7).lowercased()
        if headLower.hasPrefix("tps://") {
            out = "https://" + String(out.dropFirst(6))
        } else if headLower.hasPrefix("ttps://") {
            out = "https://" + String(out.dropFirst(7))
        } else if headLower.hasPrefix("tp://") {
            out = "http://" + String(out.dropFirst(5))
        }
        if !orig.isEmpty, !eff.isEmpty, orig.caseInsensitiveCompare(eff) != .orderedSame {
            // 1) Replace full base URL (preserving or swapping path prefix if user supplied one)
            if out.range(of: orig, options: .caseInsensitive) != nil {
                out = out.replacingOccurrences(of: orig, with: eff, options: .caseInsensitive)
            }
            let origOrigin = LoadedVBookPackage.originOnly(orig)
            let effOrigin = LoadedVBookPackage.originOnly(eff)
            if origOrigin.caseInsensitiveCompare(effOrigin) != .orderedSame {
                out = out.replacingOccurrences(of: origOrigin, with: effOrigin, options: .caseInsensitive)
                if origOrigin.lowercased().hasPrefix("https://") {
                    let httpOrig = "http://" + String(origOrigin.dropFirst("https://".count))
                    out = out.replacingOccurrences(of: httpOrig, with: effOrigin, options: .caseInsensitive)
                } else if origOrigin.lowercased().hasPrefix("http://") {
                    let httpsOrig = "https://" + String(origOrigin.dropFirst("http://".count))
                    out = out.replacingOccurrences(of: httpsOrig, with: effOrigin, options: .caseInsensitive)
                }
            }
            // 2) Subdomain-aware host replacement (e.g. `api.animevietsub.sale` -> `api.animevietsub.zone`)
            if let origHost = URL(string: origOrigin)?.host?.lowercased(),
               let effHost = URL(string: effOrigin)?.host?.lowercased(),
               origHost != effHost,
               !origHost.contains("github"),
               !origHost.contains("jsdelivr") {
                let dotOrig = "." + origHost
                let dotEff = "." + effHost
                if out.range(of: dotOrig, options: .caseInsensitive) != nil {
                    out = out.replacingOccurrences(of: dotOrig, with: dotEff, options: .caseInsensitive)
                }
                let slashOrig = "//" + origHost
                let slashEff = "//" + effHost
                if out.range(of: slashOrig, options: .caseInsensitive) != nil {
                    out = out.replacingOccurrences(of: slashOrig, with: slashEff, options: .caseInsensitive)
                }
            }
        }
        out = migrateKnownDeadDomain(out)
        if out.hasPrefix("http://") || out.hasPrefix("https://") {
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(out)
        }
        return out
    }
}

// MARK: - Native JavaScriptCore vBook Script Sandbox Runner

enum VBookJSRuntime {
    private static let loadDirectiveRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|[\r\n;{}])\s*(load\s*\(\s*['"]([^'"]+)['"]\s*\)\s*;?)"#
    )
    private static let rhinoSingleStmtLetRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(\b(?:if\s*\([^()\r\n]*\)|else)\s+)let\s+([A-Za-z_$][A-Za-z0-9_$]*\s*=)"#
    )

    private static let builtinCryptoScriptNames: Set<String> = [
        "crypto.js", "crypto-js.js", "cryptojs.js", "crypto-js.min.js"
    ]

    private static func lookupScript(_ name: String, in scripts: [String: String]) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = scripts[clean] { return direct }
        let noDot = clean.hasPrefix("./") ? String(clean.dropFirst(2)) : clean
        if let hit = scripts[noDot] { return hit }
        if let hit = scripts["src/" + noDot] { return hit }
        let base = (noDot as NSString).lastPathComponent
        if let hit = scripts[base] { return hit }
        if let hit = scripts["src/" + base] { return hit }
        if builtinCryptoScriptNames.contains(base.lowercased()) {
            // `CryptoJS` 4.x is injected natively into every JSContext prelude (`VBookCryptoJSScript.source`)
            return ""
        }
        return nil
    }

    /// Expands `load('config.js')` text substitutions recursively (up to depth 4) per vBook specification,
    /// deduplicating repeated loads of the same helper file and normalizing Rhino single-statement `if (...) let` syntax.
    static func preprocessLoads(_ source: String, scripts: [String: String], depth: Int = 0) -> String {
        var loaded = Set<String>()
        let expanded = preprocessLoads(source, scripts: scripts, depth: depth, loaded: &loaded)
        guard let rxLet = rhinoSingleStmtLetRegex else { return expanded }
        let nsExpanded = expanded as NSString
        return rxLet.stringByReplacingMatches(
            in: expanded,
            range: NSRange(location: 0, length: nsExpanded.length),
            withTemplate: "$1var $2"
        )
    }

    private static func preprocessLoads(_ source: String, scripts: [String: String], depth: Int, loaded: inout Set<String>) -> String {
        guard depth < 4, let rx = loadDirectiveRegex else { return source }
        let ns = source as NSString
        let matches = rx.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return source }

        var result = source
        for m in matches.reversed() where m.numberOfRanges >= 3 {
            let loadCallRange = m.range(at: 1)
            // Ignore `load(...)` inside `// ...` single-line comments (e.g. `// { load("foo.js")`)
            let lineRange = ns.lineRange(for: NSRange(location: loadCallRange.location, length: 0))
            if loadCallRange.location > lineRange.location {
                let prefixOnLine = ns.substring(with: NSRange(location: lineRange.location, length: loadCallRange.location - lineRange.location))
                if prefixOnLine.contains("//") {
                    continue
                }
            }
            let fileName = ns.substring(with: m.range(at: 2))
            let normKey = (fileName.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).lastPathComponent.lowercased()
            let replacement: String
            if loaded.contains(normKey) {
                replacement = ""
            } else {
                loaded.insert(normKey)
                let rawReplacement = lookupScript(fileName, in: scripts) ?? ""
                replacement = rawReplacement.isEmpty ? "" : "\n" + preprocessLoads(rawReplacement, scripts: scripts, depth: depth + 1, loaded: &loaded) + "\n"
            }
            if let swiftRange = Range(loadCallRange, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }

    /// 6-slot serial-queue-pinned `JSVirtualMachine` pool (4 shared background/catalog slots + 2 reserved foreground priority slots)
    /// so each VM is accessed exclusively on its own serial queue while catalog sweeps never starve chapter/detail loads.
    private final class VMPoolSlot: @unchecked Sendable {
        let queue: DispatchQueue
        let key: DispatchSpecificKey<Int>
        let index: Int
        var vm: JSVirtualMachine?
        var inFlightCount: Int = 0

        init(index: Int) {
            self.index = index
            self.key = DispatchSpecificKey<Int>()
            self.queue = DispatchQueue(label: "app.meine.vbook.js.vm.\(index)", qos: .userInitiated)
            self.queue.setSpecific(key: key, value: index)
        }
    }

    private static let backgroundVMSlotLimit = 4
    private static let vmSlots: [VMPoolSlot] = {
        let slots = (0..<6).map(VMPoolSlot.init)
        #if canImport(UIKit)
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { _ in
            for slot in slots {
                slot.queue.async { slot.vm = nil }
            }
        }
        #endif
        return slots
    }()
    private static let vmSlotLock = NSLock()
    private static var vmSlotCursor: Int = 0

    /// Picks the least-busy VM slot (tie-breaking round-robin). Non-priority calls cap at the first 4 slots;
    /// priority calls (`detail`/`page`/`toc`/`chap`/`track`) prefer the 2 reserved slots (4..5) when idle and can spill across all 6.
    private static func acquireLeastBusyVMSlot(priority: Bool = false) -> VMPoolSlot {
        vmSlotLock.lock()
        let total = vmSlots.count
        let bgCount = min(backgroundVMSlotLimit, total)
        let candidateIndices: [Int]
        if priority {
            let reserved = Array(bgCount..<total)
            let shared = Array(0..<bgCount)
            if !reserved.isEmpty {
                let rStart = vmSlotCursor % reserved.count
                let rotatedReserved = (0..<reserved.count).map { reserved[(rStart + $0) % reserved.count] }
                let sStart = vmSlotCursor % max(1, shared.count)
                let rotatedShared = (0..<shared.count).map { shared[(sStart + $0) % shared.count] }
                candidateIndices = rotatedReserved + rotatedShared
            } else {
                let start = vmSlotCursor % total
                candidateIndices = (0..<total).map { (start + $0) % total }
            }
        } else {
            let start = vmSlotCursor % bgCount
            candidateIndices = (0..<bgCount).map { (start + $0) % bgCount }
        }
        var bestSlot = vmSlots[candidateIndices[0]]
        var bestLoad = bestSlot.inFlightCount
        if bestLoad > 0 {
            for idx in candidateIndices.dropFirst() {
                let cand = vmSlots[idx]
                if cand.inFlightCount < bestLoad {
                    bestSlot = cand
                    bestLoad = cand.inFlightCount
                    if bestLoad == 0 { break }
                }
            }
        }
        bestSlot.inFlightCount += 1
        vmSlotCursor = (vmSlotCursor &+ 1) % max(1, total)
        vmSlotLock.unlock()
        return bestSlot
    }

    private static func releaseVMSlot(_ slot: VMPoolSlot) {
        vmSlotLock.lock()
        slot.inFlightCount = max(0, slot.inFlightCount - 1)
        vmSlotLock.unlock()
    }

    private static func isCurrentlyOnAnyVMSlotQueue() -> Bool {
        for slot in vmSlots where DispatchQueue.getSpecific(key: slot.key) != nil {
            return true
        }
        return false
    }

    private static let preprocessedCacheLock = NSLock()
    private static var preprocessedScriptCache: [String: String] = [:]

    private static func cachedPreprocessedScript(named scriptName: String, rawCode: String, in package: LoadedVBookPackage) -> String {
        let cacheKey = "\(package.pluginID)|\(scriptName)|\(rawCode.count)"
        preprocessedCacheLock.lock()
        if let hit = preprocessedScriptCache[cacheKey] {
            preprocessedCacheLock.unlock()
            return hit
        }
        preprocessedCacheLock.unlock()

        let expanded = preprocessLoads(rawCode, scripts: package.scripts)
        preprocessedCacheLock.lock()
        if preprocessedScriptCache.count >= 256 {
            preprocessedScriptCache.removeAll(keepingCapacity: true)
        }
        preprocessedScriptCache[cacheKey] = expanded
        preprocessedCacheLock.unlock()
        return expanded
    }

    /// Executes a vBook JS script (`execute(arg1, arg2, ...)`) off-MainActor inside an isolated `JSContext`.
    static func executeScript(
        named scriptName: String,
        in package: LoadedVBookPackage,
        arguments: [String] = [],
        overrideBaseHost: String? = nil,
        timeoutSeconds: TimeInterval = 11.5,
        priority: Bool = false
    ) async -> VBookJSResult {
        guard let rawCode = lookupScript(scriptName, in: package.scripts) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không tìm thấy script \(scriptName) trong plugin \(package.manifest.metadata.name).")
        }
        let effectiveBase = VBookDomainOverrideRegistry.shared.effectiveBaseHost(
            for: package,
            explicitOverride: overrideBaseHost
        )
        let expandedCode = cachedPreprocessedScript(named: scriptName, rawCode: rawCode, in: package)
        let token = JSCancellationToken(timeoutSeconds: timeoutSeconds, startImmediately: false)
        let slot = acquireLeastBusyVMSlot(priority: priority)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                slot.queue.async {
                    defer { releaseVMSlot(slot) }
                    token.armOnExecutionStart()
                    if token.isCancelledOrExpired {
                        cont.resume(returning: VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Đã huỷ hoặc hết thời gian tải nguồn."))
                        return
                    }
                    let result: VBookJSResult = autoreleasepool {
                        let vm: JSVirtualMachine
                        if let existing = slot.vm {
                            vm = existing
                        } else if let created = JSVirtualMachine() {
                            slot.vm = created
                            vm = created
                        } else {
                            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không khởi tạo được JavaScriptCore.")
                        }
                        return runSynchronouslyOnVM(
                            vm: vm,
                            code: expandedCode,
                            pluginID: package.pluginID,
                            baseHost: effectiveBase,
                            originalBaseHost: package.baseHost,
                            arguments: arguments,
                            configDefaults: package.manifest.defaultConfigValues,
                            cancelToken: token,
                            mockFetch: nil
                        )
                    }
                    cont.resume(returning: result)
                }
            }
        } onCancel: {
            token.cancel()
        }
    }

    /// Pure synchronous `JSContext` execution (directly unit-testable and safe from any thread).
    static func runSynchronously(
        code: String,
        pluginID: String,
        baseHost: String,
        originalBaseHost: String? = nil,
        arguments: [String] = [],
        configDefaults: [String: String] = [:],
        cancelToken: JSCancellationToken? = nil,
        mockFetch: ((String, [String: Any]) -> (status: Int, url: String, headers: [String: String], body: Data))? = nil
    ) -> VBookJSResult {
        let cleanBase = LoadedVBookPackage.sanitizeSourceURL(baseHost)
        let origBase = LoadedVBookPackage.sanitizeSourceURL(originalBaseHost ?? baseHost)
        if mockFetch != nil || isCurrentlyOnAnyVMSlotQueue() {
            return autoreleasepool {
                guard let vm = JSVirtualMachine() else {
                    return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không khởi tạo được JavaScriptCore.")
                }
                return runSynchronouslyOnVM(
                    vm: vm,
                    code: code,
                    pluginID: pluginID,
                    baseHost: cleanBase,
                    originalBaseHost: origBase,
                    arguments: arguments,
                    configDefaults: configDefaults,
                    cancelToken: cancelToken,
                    mockFetch: mockFetch
                )
            }
        }
        let slot = acquireLeastBusyVMSlot()
        defer { releaseVMSlot(slot) }
        return slot.queue.sync {
            autoreleasepool {
                let vm: JSVirtualMachine
                if let existing = slot.vm {
                    vm = existing
                } else if let created = JSVirtualMachine() {
                    slot.vm = created
                    vm = created
                } else {
                    return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không khởi tạo được JavaScriptCore.")
                }
                return runSynchronouslyOnVM(
                    vm: vm,
                    code: code,
                    pluginID: pluginID,
                    baseHost: cleanBase,
                    originalBaseHost: origBase,
                    arguments: arguments,
                    configDefaults: configDefaults,
                    cancelToken: cancelToken,
                    mockFetch: nil
                )
            }
        }
    }

    /// Decodes standard, URL-safe (`-`/`_`), whitespace-wrapped, or unpadded (`len % 4 != 0`) Base64 payloads cleanly.
    static func decodeFlexibleBase64(_ raw: String) -> Data? {
        var clean = raw
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        clean.removeAll { $0 == " " || $0 == "\n" || $0 == "\r" || $0 == "\t" }
        guard !clean.isEmpty else { return Data() }
        while clean.hasSuffix("=") { clean.removeLast() }
        let rem = clean.count % 4
        if rem == 1 { return nil }
        if rem > 0 {
            clean.append(String(repeating: "=", count: 4 - rem))
        }
        return Data(base64Encoded: clean, options: [.ignoreUnknownCharacters])
    }

    /// Detects both dot-notation (`.first().text()`) and obfuscated bracket-notation (`['first']()['text']()`)
    /// DOM null-dereference errors so encrypted `kychi` plugins automatically retry in null-safe DOM mode.
    static func looksLikeNullDerefError(_ rawErr: String) -> Bool {
        let lowerErr = rawErr.lowercased()
        let isNullDeref = lowerErr.contains("null is not an object")
            || lowerErr.contains("undefined is not an object")
            || lowerErr.contains("cannot read propert")
        guard isNullDeref else { return false }
        let domMethods = [
            "attr", "absurl", "text", "owntext", "html", "outerhtml",
            "select", "selectfirst", "first", "last", "get",
            "parent", "children", "hasclass", "hasattr", "val", "data",
            "remove", "clone", "tagname"
        ]
        for m in domMethods {
            if lowerErr.contains(".\(m)")
                || lowerErr.contains("'\(m)'")
                || lowerErr.contains("\"\(m)\"")
                || lowerErr.contains("reading '\(m)") {
                return true
            }
        }
        return false
    }

    private static func runSynchronouslyOnVM(
        vm: JSVirtualMachine,
        code: String,
        pluginID: String,
        baseHost: String,
        originalBaseHost: String,
        arguments: [String],
        configDefaults: [String: String],
        cancelToken: JSCancellationToken?,
        mockFetch: ((String, [String: Any]) -> (status: Int, url: String, headers: [String: String], body: Data))?
    ) -> VBookJSResult {
        guard let ctx = JSContext(virtualMachine: vm) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không khởi tạo được JavaScriptCore.")
        }

        let effectiveBaseHost = LoadedVBookPackage.sanitizeSourceURL(baseHost)
        let effectiveOrigin = LoadedVBookPackage.originOnly(effectiveBaseHost)
        let origBaseHost = LoadedVBookPackage.sanitizeSourceURL(originalBaseHost)

        // Pre-evaluation domain rewrite so `const BASE_URL = "..."` and derived `const API_URL = BASE_URL + ...`
        // automatically point to the user-swapped domain without triggering ES6 `const` assignment TypeErrors.
        let activeCode = VBookDomainOverrideRegistry.rewriteString(
            code,
            originalBaseHost: origBaseHost,
            effectiveBaseHost: effectiveBaseHost
        )
        let activeArguments = arguments.map {
            VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: origBaseHost, effectiveBaseHost: effectiveBaseHost)
        }

        var capturedException: String?
        ctx.exceptionHandler = { _, exc in
            capturedException = exc?.toString()
        }

        final class DOMRegistry {
            var nodes: [Int: HTMLNode] = [:]
            var nextID = 1
            func register(_ node: HTMLNode) -> Int {
                let id = nextID
                nextID += 1
                nodes[id] = node
                return id
            }
            func node(for id: Int) -> HTMLNode? { nodes[id] }
        }
        let domRegistry = DOMRegistry()

        final class GraphicsRegistry {
            var images: [Int: CGImage] = [:]
            var fingerprintCache: [String: Int] = [:]
            var nextID = 1
            static func fingerprint(of b64: String) -> String {
                guard b64.count >= 64 else { return b64 }
                return "\(b64.count)|\(b64.prefix(32))|\(b64.suffix(32))"
            }
            func register(_ img: CGImage, b64: String? = nil) -> Int {
                let id = nextID
                nextID += 1
                images[id] = img
                if let b64, !b64.isEmpty {
                    fingerprintCache[Self.fingerprint(of: b64)] = id
                }
                return id
            }
            func clear() {
                images.removeAll()
                fingerprintCache.removeAll()
            }
        }
        let graphicsRegistry = GraphicsRegistry()

        final class SeenGETTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var keys = Set<String>()
            func insertFirst(_ k: String) -> Bool {
                lock.lock()
                defer { lock.unlock() }
                return keys.insert(k).inserted
            }
            func clear() {
                lock.lock()
                keys.removeAll()
                lock.unlock()
            }
        }
        let seenGETTracker = SeenGETTracker()
        final class ChallengeFlag: @unchecked Sendable {
            private let lock = NSLock()
            private var value = false
            func mark() {
                lock.lock(); value = true; lock.unlock()
            }
            func isSet() -> Bool {
                lock.lock(); defer { lock.unlock() }; return value
            }
        }
        let challengeFlag = ChallengeFlag()

        final class BrowserLeaseTracker: @unchecked Sendable {
            private let lock = NSLock()
            private var ids = Set<String>()
            func insert(_ id: String) {
                lock.lock(); ids.insert(id); lock.unlock()
            }
            func remove(_ id: String) {
                lock.lock(); ids.remove(id); lock.unlock()
            }
            func drainAll() -> [String] {
                lock.lock()
                let out = Array(ids)
                ids.removeAll()
                lock.unlock()
                return out
            }
        }
        let browserLeases = BrowserLeaseTracker()

        let nativeBridgeKeys: [String] = [
            "__nativeFetch", "__nativeFetchAll", "__vbookResolveStreamfree", "__vbookCryptoJSAesDecrypt",
            "__nativeBrowserLaunch", "__nativeBrowserLoadHtml",
            "__nativeBrowserEval", "__nativeBrowserGetVar", "__nativeBrowserClose",
            "__cryptoRandomBytes", "__cryptoHash", "__cryptoHMAC", "__cryptoAES", "__ensureFullCryptoJS",
            "__decodeB64", "__encodeB64", "__encodeB64Latin1",
            "__graphicsDecodeImage", "__graphicsRenderCanvas",
            "__htmlParse", "__htmlSelect", "__htmlText", "__htmlData", "__htmlInner", "__htmlOuter",
            "__htmlAttr", "__htmlSetAttr", "__htmlRemoveAttr", "__htmlAttrs", "__htmlRemove",
            "__htmlOwnText", "__htmlTextNodes", "__htmlTagName", "__htmlHasAttr", "__htmlMatches",
            "__htmlParent", "__htmlChildren", "__htmlNext", "__htmlPrev", "__htmlClone", "__sleep", "__htmlClean",
            "__cookieGet", "__cookieSet", "__storeGet", "__storeSet", "__storeRemove"
        ]

        defer {
            ctx.exceptionHandler = nil
            for k in nativeBridgeKeys {
                ctx.setObject(nil, forKeyedSubscript: k as NSString)
            }
            domRegistry.nodes.removeAll()
            graphicsRegistry.clear()
            let leakedSessions = browserLeases.drainAll()
            if !leakedSessions.isEmpty {
                Task { @MainActor in
                    for sid in leakedSessions {
                        HeadlessWebViewFetcher.shared.closeBrowserSession(sessionID: sid)
                    }
                }
            }
        }

        // 1) Native HTTP bridge: __nativeFetch(url, optionsJSON) -> JSON string { ok, status, statusText, url, headers, bodyBase64 }
        let nativeFetch: @convention(block) (String, String) -> String = { rawURL, optsJSON in
            if cancelToken?.isCancelledOrExpired == true {
                return #"{"ok":false,"status":499,"statusText":"Cancelled","url":"","headers":{},"bodyBase64":""}"#
            }
            let parsedOpts: [String: Any] = {
                guard let d = optsJSON.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
                return obj
            }()

            let rewrittenRawURL = VBookDomainOverrideRegistry.rewriteString(
                rawURL,
                originalBaseHost: origBaseHost,
                effectiveBaseHost: effectiveBaseHost
            )

            if let mockFetch {
                let r = mockFetch(rewrittenRawURL, parsedOpts)
                let out: [String: Any] = [
                    "ok": (200..<300).contains(r.status),
                    "status": r.status,
                    "statusText": r.status == 200 ? "OK" : "\(r.status)",
                    "url": r.url,
                    "headers": r.headers,
                    "bodyBase64": r.body.base64EncodedString()
                ]
                if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                    return s
                }
                return #"{"ok":false,"status":504,"url":"","headers":{},"bodyBase64":""}"#
            }

            var targetStr = rewrittenRawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if targetStr.hasPrefix("//") { targetStr = "https:" + targetStr }
            else if targetStr.hasPrefix("/") && !effectiveOrigin.isEmpty { targetStr = effectiveOrigin + targetStr }

            var comps = URLComponents(string: targetStr)
            if comps == nil, let encoded = targetStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) {
                comps = URLComponents(string: encoded)
            }
            guard var resolvedComps = comps else {
                return #"{"ok":false,"status":400,"url":"","headers":{},"bodyBase64":""}"#
            }
            let jsParamString: (Any) -> String = { val in
                if let num = val as? NSNumber, CFGetTypeID(num) == CFBooleanGetTypeID() {
                    return num.boolValue ? "true" : "false"
                }
                return "\(val)"
            }
            if let queries = parsedOpts["queries"] as? [String: Any], !queries.isEmpty {
                var items = resolvedComps.queryItems ?? []
                for (k, v) in queries {
                    items.append(URLQueryItem(name: k, value: jsParamString(v)))
                }
                resolvedComps.queryItems = items
            }
            guard let finalURL = resolvedComps.url else {
                return #"{"ok":false,"status":400,"url":"","headers":{},"bodyBase64":""}"#
            }

            if SharedDeadHostCache.shared.isDeadHost(finalURL.host) {
                return #"{"ok":false,"status":504,"statusText":"DeadHost","url":"","headers":{},"bodyBase64":""}"#
            }

            let method = (parsedOpts["method"] as? String ?? "GET").uppercased()
            let reqHeadersDict = (parsedOpts["headers"] as? [String: Any]) ?? [:]
            let hasSensitiveCustomHeader = reqHeadersDict.keys.contains { k in
                let lk = k.lowercased()
                return lk == "authorization" || lk == "cookie" || lk == "x-requested-with" || lk.hasPrefix("x-")
            }
            let cacheableGET = (method == "GET") && !hasSensitiveCustomHeader
            let headerDigest = reqHeadersDict.keys.sorted().map { "\($0.lowercased())=\(reqHeadersDict[$0] ?? "")" }.joined(separator: "&")
            let cacheKey = headerDigest.isEmpty ? finalURL.absoluteString : "\(finalURL.absoluteString)|\(headerDigest)"
            let isFirstAttemptInThisRun = seenGETTracker.insertFirst(cacheKey)
            var inFlightLeaderEntry: InFlightFastFetchEntry? = nil
            var inFlightPublishedJSON: String? = nil
            if cacheableGET && isFirstAttemptInThisRun {
                switch Self.acquireOrJoinInFlightGET(cacheKey) {
                case .cached(let hit):
                    return hit
                case .wait(let entry, let waitSem):
                    cancelToken?.onCancel { waitSem.signal() }
                    let waitCap = min(14.0, max(2.0, cancelToken?.deadline.timeIntervalSinceNow ?? 12.0))
                    _ = waitSem.wait(timeout: .now() + waitCap)
                    if cancelToken?.isCancelledOrExpired == true {
                        return #"{"ok":false,"status":504,"statusText":"Timeout","url":"","headers":{},"bodyBase64":""}"#
                    }
                    if let shared = entry.readResult() {
                        return shared
                    }
                case .leader(let entry):
                    inFlightLeaderEntry = entry
                }
            }
            defer {
                if let entry = inFlightLeaderEntry {
                    Self.finishInFlightGET(cacheKey, entry: entry, result: inFlightPublishedJSON)
                }
            }

            let cookieAttributeKeys: Set<String> = ["path", "domain", "expires", "max-age", "samesite", "secure", "httponly", "priority", "partitioned"]
            let mergeCookieHeader: (String, String) -> String = { base, overlay in
                var order: [String] = []
                var map: [String: String] = [:]
                let ingest: (String) -> Void = { raw in
                    for part in raw.split(separator: ";") {
                        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let eq = trimmed.firstIndex(of: "=") else { continue }
                        let k = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
                        let v = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                        guard !k.isEmpty, !cookieAttributeKeys.contains(k.lowercased()) else { continue }
                        if map[k] == nil { order.append(k) }
                        map[k] = v
                    }
                }
                ingest(base)
                ingest(overlay)
                return order.compactMap { k in map[k].map { "\(k)=\($0)" } }.joined(separator: "; ")
            }

            let hostLower = (finalURL.host ?? "").lowercased()
            let isLargeMediaOrSlowNovelHost = hostLower.contains("fqnovelvod")
                || hostLower.contains("qznovelvod")
                || hostLower.contains("douyinvod")
                || hostLower.contains("hongguoduanju")
                || hostLower.contains("fanqienovel")
                || hostLower.contains("novelfull")
                || hostLower.contains("novelnext")
            let maxTimeoutCap: Double = isLargeMediaOrSlowNovelHost ? 28.0 : 10.0
            let remainingBudget = cancelToken.map { max(1.5, $0.deadline.timeIntervalSinceNow) } ?? maxTimeoutCap
            var req = URLRequest(url: finalURL)
            req.httpMethod = method
            let requestedMs = (parsedOpts["timeout"] as? Double) ?? (isLargeMediaOrSlowNovelHost ? 25_000 : 7_000)
            let clampedSeconds = min(max(min(requestedMs, maxTimeoutCap * 1000.0) / 1000.0, 2.5), min(maxTimeoutCap - 0.5, remainingBudget))
            req.timeoutInterval = clampedSeconds
            req.setValue("vi-VN,vi;q=0.9,zh-CN;q=0.7,en-US;q=0.6", forHTTPHeaderField: "Accept-Language")
            req.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)

            var explicitScriptCookie: String? = nil
            var explicitScriptAccept: String? = nil
            var explicitScriptUA: String? = nil
            for (k, v) in reqHeadersDict {
                let valStr = VBookDomainOverrideRegistry.rewriteString(
                    jsParamString(v),
                    originalBaseHost: origBaseHost,
                    effectiveBaseHost: effectiveBaseHost
                )
                // Never allow manual `Accept-Encoding: br, gzip` to disable CFNetwork's automatic Brotli/Gzip decompression!
                if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                   valStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                if k.caseInsensitiveCompare("Cookie") == .orderedSame {
                    explicitScriptCookie = valStr
                    continue
                }
                if k.caseInsensitiveCompare("Accept") == .orderedSame {
                    explicitScriptAccept = valStr
                }
                if k.caseInsensitiveCompare("User-Agent") == .orderedSame {
                    explicitScriptUA = valStr
                }
                req.setValue(valStr, forHTTPHeaderField: k)
            }
            let isTwimgHost = (hostLower == "twimg.com" || hostLower.hasSuffix(".twimg.com"))
            if !isTwimgHost, req.value(forHTTPHeaderField: "Referer") == nil, !effectiveBaseHost.isEmpty {
                let baseHostLower = URL(string: effectiveBaseHost)?.host?.lowercased() ?? ""
                let isSameSite = !baseHostLower.isEmpty && (hostLower == baseHostLower || hostLower.hasSuffix("." + baseHostLower) || baseHostLower.hasSuffix("." + hostLower))
                if isSameSite {
                    req.setValue(effectiveBaseHost.hasSuffix("/") ? effectiveBaseHost : (effectiveBaseHost + "/"), forHTTPHeaderField: "Referer")
                }
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if isTwimgHost {
                req.setValue(nil, forHTTPHeaderField: "Referer")
                req.setValue(nil, forHTTPHeaderField: "Origin")
            }

            let liveStorageCookies = HTTPCookieStorage.shared.cookies(for: finalURL) ?? []
            let hasCFClearance = liveStorageCookies.contains { c in
                let n = c.name.lowercased()
                return n == "cf_clearance" || n.hasPrefix("cf_chl") || n.hasPrefix("__ddg")
            } || ((req.value(forHTTPHeaderField: "Cookie") ?? "").contains("cf_clearance="))
            let explicitIsDesktopUA: Bool = {
                guard let ua = explicitScriptUA else { return false }
                return (ua.contains("Windows NT") || ua.contains("Macintosh; Intel") || ua.contains("X11; Linux"))
                    && !ua.contains("Mobile/") && !ua.contains("iPhone")
            }()

            // Pair synced WebView User-Agent with `cf_clearance`, WITHOUT clobbering an explicit Desktop UA when no CF clearance exists (e.g. Youku SSR!).
            if let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: finalURL.host), !syncedUA.isEmpty {
                if hasCFClearance || !explicitIsDesktopUA {
                    req.setValue(syncedUA, forHTTPHeaderField: "User-Agent")
                } else if let explicitScriptUA {
                    req.setValue(explicitScriptUA, forHTTPHeaderField: "User-Agent")
                }
            } else if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            }
            // Ensure manual Accept-Encoding wasn't re-added by any stored host header
            if let ae = req.value(forHTTPHeaderField: "Accept-Encoding"),
               ae.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                req.setValue(nil, forHTTPHeaderField: "Accept-Encoding")
            }
            // Merge stored registry cookies + live HTTPCookieStorage (`cf_clearance`) + explicit script cookies without clobbering clearance!
            var mergedCookie = req.value(forHTTPHeaderField: "Cookie") ?? ""
            if !liveStorageCookies.isEmpty,
               let storageHeader = HTTPCookie.requestHeaderFields(with: liveStorageCookies)["Cookie"], !storageHeader.isEmpty {
                mergedCookie = mergeCookieHeader(mergedCookie, storageHeader)
            }
            if let explicitScriptCookie, !explicitScriptCookie.isEmpty {
                mergedCookie = mergeCookieHeader(mergedCookie, explicitScriptCookie)
            }
            if !mergedCookie.isEmpty {
                req.setValue(mergedCookie, forHTTPHeaderField: "Cookie")
            }

            if method != "GET" && method != "HEAD" {
                let cType = (req.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                let isFormParams = (parsedOpts["isFormParams"] as? Bool) == true
                if let bodyStr = parsedOpts["body"] as? String {
                    req.httpBody = bodyStr.data(using: .utf8)
                    if req.value(forHTTPHeaderField: "Content-Type") == nil {
                        let trimmed = bodyStr.trimmingCharacters(in: .whitespacesAndNewlines)
                        let inferred = (trimmed.hasPrefix("{") || trimmed.hasPrefix("["))
                            ? "application/json; charset=utf-8"
                            : "application/x-www-form-urlencoded"
                        req.setValue(inferred, forHTTPHeaderField: "Content-Type")
                    }
                } else if let bodyObj = parsedOpts["body"], !(bodyObj is NSNull) {
                    let wantsForm = cType.contains("application/x-www-form-urlencoded") || (isFormParams && !cType.contains("application/json"))
                    if !wantsForm,
                       JSONSerialization.isValidJSONObject(bodyObj),
                       let jsonData = try? JSONSerialization.data(withJSONObject: bodyObj) {
                        req.httpBody = jsonData
                        if req.value(forHTTPHeaderField: "Content-Type") == nil {
                            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                        }
                    } else if let bodyDict = bodyObj as? [String: Any] {
                        var formAllowed = CharacterSet.alphanumerics
                        formAllowed.insert(charactersIn: "-._~")
                        let encoded = bodyDict.map { k, v in
                            let ek = k.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? k
                            let ev = jsParamString(v).addingPercentEncoding(withAllowedCharacters: formAllowed) ?? jsParamString(v)
                            return "\(ek)=\(ev)"
                        }.joined(separator: "&")
                        req.httpBody = encoded.data(using: .utf8)
                        if req.value(forHTTPHeaderField: "Content-Type") == nil {
                            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
                        }
                    } else if JSONSerialization.isValidJSONObject(bodyObj),
                              let jsonData = try? JSONSerialization.data(withJSONObject: bodyObj) {
                        req.httpBody = jsonData
                        if req.value(forHTTPHeaderField: "Content-Type") == nil {
                            req.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
                        }
                    }
                }
            }

            let sem = DispatchSemaphore(value: 0)
            final class Box: @unchecked Sendable {
                private let lock = NSLock()
                private var data: Data?
                private var response: URLResponse?
                private var error: Error?

                func store(data: Data?, response: URLResponse?, error: Error?) {
                    lock.lock()
                    self.data = data
                    self.response = response
                    self.error = error
                    lock.unlock()
                }

                func snapshot() -> (data: Data?, response: URLResponse?, error: Error?) {
                    lock.lock()
                    defer { lock.unlock() }
                    return (data, response, error)
                }
            }
            let originalReq = req
            var relayedViaWorker = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
            let box = Box()
            let task = MeineNetwork.apiSession.dataTask(with: req) { data, resp, err in
                box.store(data: data, response: resp, error: err)
                sem.signal()
            }
            cancelToken?.onCancel {
                task.cancel()
                sem.signal()
            }
            task.resume()
            let waitRes = sem.wait(timeout: .now() + req.timeoutInterval + 0.6)
            if waitRes == .timedOut || cancelToken?.isCancelledOrExpired == true {
                task.cancel()
                return #"{"ok":false,"status":504,"statusText":"Timeout","url":"","headers":{},"bodyBase64":""}"#
            }

            var boxSnap = box.snapshot()
            // Automatic http -> https upgrade retry before recording transport strike
            if boxSnap.response == nil,
               !(cancelToken?.isCancelledOrExpired ?? false),
               finalURL.scheme?.lowercased() == "http",
               var httpsComps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false) {
                httpsComps.scheme = "https"
                if let httpsURL = httpsComps.url {
                    var retryReq = originalReq
                    retryReq.url = httpsURL
                    retryReq.timeoutInterval = min(3.5, max(1.5, cancelToken?.deadline.timeIntervalSinceNow ?? 3.5))
                    let retryRelayed = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &retryReq)
                    let retrySem = DispatchSemaphore(value: 0)
                    let retryBox = Box()
                    let retryTask = MeineNetwork.apiSession.dataTask(with: retryReq) { d, r, e in
                        retryBox.store(data: d, response: r, error: e)
                        retrySem.signal()
                    }
                    cancelToken?.onCancel {
                        retryTask.cancel()
                        retrySem.signal()
                    }
                    retryTask.resume()
                    let retryWait = retrySem.wait(timeout: .now() + retryReq.timeoutInterval + 0.4)
                    if retryWait == .timedOut || cancelToken?.isCancelledOrExpired == true {
                        retryTask.cancel()
                        if cancelToken?.isCancelledOrExpired == true {
                            return #"{"ok":false,"status":504,"statusText":"Timeout","url":"","headers":{},"bodyBase64":""}"#
                        }
                    } else {
                        let retrySnap = retryBox.snapshot()
                        if retrySnap.response != nil || retrySnap.error != nil {
                            boxSnap = retrySnap
                            relayedViaWorker = retryRelayed
                        }
                    }
                }
            }
            if boxSnap.response == nil, let err = boxSnap.error {
                SharedDeadHostCache.shared.recordTransportError(err, for: finalURL)
            }

            let http = boxSnap.response as? HTTPURLResponse
            let effectiveRespURL: URL? = relayedViaWorker ? finalURL : http?.url
            if http != nil {
                SharedDeadHostCache.shared.recordHealthyHost(effectiveRespURL?.host ?? finalURL.host)
                if !relayedViaWorker,
                   let respURL = effectiveRespURL,
                   let respHost = respURL.host,
                   let origHost = finalURL.host,
                   respHost.caseInsensitiveCompare(origHost) != .orderedSame {
                    SharedDeadHostCache.shared.recordHealthyHost(origHost)
                }
            }
            var status = http?.statusCode ?? (boxSnap.data != nil ? 200 : 504)
            var finalData = boxSnap.data ?? Data()
            var resolvedURLString = relayedViaWorker ? finalURL.absoluteString : (http?.url?.absoluteString ?? finalURL.absoluteString)
            var respHeaders: [String: String] = [:]
            if let all = http?.allHeaderFields {
                var strFields: [String: String] = [:]
                for (k, v) in all {
                    let ks = "\(k)"
                    let vs = "\(v)"
                    respHeaders[ks.lowercased()] = vs
                    strFields[ks] = vs
                }
                if let respURL = relayedViaWorker ? finalURL : (http?.url ?? resolvedComps.url) {
                    let newCookies = HTTPCookie.cookies(withResponseHeaderFields: strFields, for: respURL)
                    for c in newCookies { HTTPCookieStorage.shared.setCookie(c) }
                }
            }

            let respContentTypeLow = (respHeaders["content-type"] ?? "").lowercased()
            let isBinaryResp = respContentTypeLow.hasPrefix("image/")
                || respContentTypeLow.hasPrefix("video/")
                || respContentTypeLow.hasPrefix("audio/")
                || respContentTypeLow.contains("application/octet-stream")
            var finalLooksChallenge = false
            if !isBinaryResp && !finalData.isEmpty {
                let rawText = TextEncodingDecoder.decode(finalData)
                    ?? String(data: finalData, encoding: .utf8)
                    ?? ""
                finalLooksChallenge = HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rawText, title: "")
            }
            let cfMitigated = (respHeaders["cf-mitigated"] ?? "").lowercased().contains("challenge")
            if !relayedViaWorker,
               (200..<300).contains(status),
               !finalLooksChallenge,
               !cfMitigated,
               let respURL = effectiveRespURL,
               let respHost = respURL.host,
               let origHost = finalURL.host,
               respHost.caseInsensitiveCompare(origHost) != .orderedSame,
               let scheme = respURL.scheme {
                let respPathLow = respURL.path.lowercased()
                let respHostLow = respHost.lowercased()
                let looksBadRedirect = respPathLow.contains("/cdn-cgi/")
                    || respPathLow.contains("/challenge")
                    || respPathLow.contains("/captcha")
                    || respPathLow.contains("/parking")
                    || respPathLow.contains("/lander")
                    || respPathLow.contains("/suspended")
                    || respPathLow.contains("/blocked")
                    || respPathLow.contains("/error")
                    || respHostLow.contains("sedoparking")
                    || respHostLow.contains("bodis.com")
                    || respHostLow.contains("dan.com")
                    || respHostLow.contains("afternic")
                    || respHostLow.contains("hugedomains")
                    || respHostLow.contains("parkingcrew")
                    || respHostLow.contains("doubleclick")
                    || respHostLow.contains("googlesyndication")
                    || respHostLow.contains("cloudflare")
                if !looksBadRedirect {
                    VBookDomainOverrideRegistry.shared.recordRuntimeHostRedirect(
                        fromHost: origHost,
                        toOrigin: "\(scheme)://\(respHost)"
                    )
                }
            }
            let looksCF = (status != 429) && (status == 403 || status == 503 || cfMitigated || finalLooksChallenge)
            let cfRemaining = cancelToken.map { $0.deadline.timeIntervalSinceNow } ?? 6.0
            if looksCF, method == "GET", !(cancelToken?.isCancelledOrExpired ?? false), cfRemaining > 1.8 {
                let cfBudget = min(5.5, max(2.2, cfRemaining - 0.3))
                let explicitAcceptLow = (explicitScriptAccept ?? "").lowercased()
                let isXHR = (originalReq.value(forHTTPHeaderField: "X-Requested-With") ?? "").lowercased().contains("xmlhttprequest")
                let lowerPath = finalURL.path.lowercased()
                let wantsJSON = respContentTypeLow.contains("json")
                    || (explicitAcceptLow.contains("json") && !explicitAcceptLow.contains("text/html"))
                    || isXHR
                    || lowerPath.contains("/api/")
                    || lowerPath.hasSuffix(".json")
                let sameHostOrigin = URL(string: "\(finalURL.scheme ?? "https")://\(finalURL.host ?? "")/") ?? finalURL
                let refererHeader = originalReq.value(forHTTPHeaderField: "Referer")
                let cfSem = DispatchSemaphore(value: 0)
                final class CFBox: @unchecked Sendable {
                    private let lock = NSLock()
                    private var status: Int?
                    private var url: String?
                    private var data: Data?

                    func store(status: Int, url: String, data: Data) {
                        lock.lock()
                        self.status = status
                        self.url = url
                        self.data = data
                        lock.unlock()
                    }

                    func snapshot() -> (status: Int?, url: String?, data: Data?) {
                        lock.lock()
                        defer { lock.unlock() }
                        return (status, url, data)
                    }
                }
                let cfBox = CFBox()
                let cfStart = Date()
                let cfTask = Task.detached(priority: .userInitiated) {
                    // Purge expired/UA-mismatched clearance cookies from BOTH HTTPCookieStorage & WKHTTPCookieStore before headless retry.
                    await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: finalURL.host)
                    var gotJSON = false
                    if wantsJSON {
                        let jsonBudget = max(1.5, cfBudget - Date().timeIntervalSince(cfStart))
                        if let jsonData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(
                            url: finalURL,
                            origin: sameHostOrigin,
                            timeout: jsonBudget
                        ), !jsonData.isEmpty {
                            cfBox.store(status: 200, url: finalURL.absoluteString, data: jsonData)
                            gotJSON = true
                        }
                    }
                    let remainingForHTML = cfBudget - Date().timeIntervalSince(cfStart)
                    if !gotJSON, !Task.isCancelled, (!wantsJSON || remainingForHTML > 1.8), remainingForHTML > 1.0 {
                        if case .html(let renderedHTML, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                            url: finalURL,
                            referer: refererHeader,
                            timeout: remainingForHTML
                        ), !renderedHTML.isEmpty {
                            var payloadText = renderedHTML
                            if wantsJSON,
                               let preStart = payloadText.range(of: "<pre", options: .caseInsensitive),
                               let gt = payloadText[preStart.upperBound...].firstIndex(of: ">"),
                               let preEnd = payloadText.range(of: "</pre>", options: .caseInsensitive, range: payloadText.index(after: gt)..<payloadText.endIndex) {
                                let inner = String(payloadText[payloadText.index(after: gt)..<preEnd.lowerBound])
                                    .replacingOccurrences(of: "&quot;", with: "\"")
                                    .replacingOccurrences(of: "&amp;", with: "&")
                                    .replacingOccurrences(of: "&lt;", with: "<")
                                    .replacingOccurrences(of: "&gt;", with: ">")
                                if !inner.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    payloadText = inner
                                }
                            }
                            if let d = payloadText.data(using: .utf8) {
                                cfBox.store(status: 200, url: navURL.absoluteString, data: d)
                            }
                        }
                    }
                    cfSem.signal()
                }
                cancelToken?.onCancel {
                    cfTask.cancel()
                    cfSem.signal()
                }
                if cfSem.wait(timeout: .now() + cfBudget + 0.6) == .timedOut {
                    cfTask.cancel()
                }
                let cfSnap = cfBox.snapshot()
                if let cfStatus = cfSnap.status, let cfData = cfSnap.data, !cfData.isEmpty {
                    let cfText = TextEncodingDecoder.decode(cfData)
                        ?? String(data: cfData, encoding: .utf8)
                        ?? ""
                    if !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: cfText, title: "") {
                        SharedDeadHostCache.shared.recordHealthyHost(finalURL.host)
                        Self.clearFastFetchCache(forHost: finalURL.host)
                        status = cfStatus
                        finalData = cfData
                        finalLooksChallenge = false
                        resolvedURLString = cfSnap.url ?? resolvedURLString
                        if wantsJSON {
                            respHeaders["content-type"] = "application/json; charset=utf-8"
                        }
                    }
                }
            }
            if status == 403 || status == 503 || finalLooksChallenge || (cfMitigated && !(200..<300).contains(status)) {
                challengeFlag.mark()
            }

            let detectedCharset: String = {
                if let ct = respHeaders["content-type"]?.lowercased(),
                   let range = ct.range(of: #"charset\s*=\s*["']?([a-z0-9\-_]+)"#, options: .regularExpression) {
                    let sub = String(ct[range])
                    if let eq = sub.firstIndex(of: "=") {
                        return sub[sub.index(after: eq)...].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
                    }
                }
                return "auto"
            }()

            let out: [String: Any] = [
                "ok": (200..<300).contains(status),
                "status": status,
                "statusText": HTTPURLResponse.localizedString(forStatusCode: status),
                "url": resolvedURLString,
                "headers": respHeaders,
                "detectedCharset": detectedCharset,
                "bodyBase64": finalData.base64EncodedString()
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                inFlightPublishedJSON = s
                let setCookieRaw = (respHeaders["set-cookie"] ?? "").lowercased()
                let hasSetCookie = !setCookieRaw.isEmpty
                let hasSensitiveAuthCookie = hasSetCookie && (
                    setCookieRaw.contains("sess")
                        || setCookieRaw.contains("token")
                        || setCookieRaw.contains("auth")
                        || setCookieRaw.contains("login")
                        || setCookieRaw.contains("jwt")
                        || setCookieRaw.contains("cf_clearance")
                )
                if cacheableGET && !hasSensitiveAuthCookie && !finalLooksChallenge && (200..<300).contains(status) && finalData.count > 0 && finalData.count <= 2_500_000 {
                    Self.fastFetchCacheStore(cacheKey, responseJSON: s, ttl: hasSetCookie ? 10 : 45)
                }
                return s
            }
            return #"{"ok":false,"status":500,"url":"","headers":{},"bodyBase64":""}"#
        }
        ctx.setObject(nativeFetch, forKeyedSubscript: "__nativeFetch" as NSString)

        // 1a-2) Parallel batch HTTP bridge: `__nativeFetchAll(urlsJSON, optionsJSON)` executes ALL URLs in concurrent waves of 8!
        let nativeFetchAll: @convention(block) (String, String) -> [String] = { urlsJSON, optsJSON in
            guard let d = urlsJSON.data(using: .utf8),
                  let urls = (try? JSONSerialization.jsonObject(with: d)) as? [String],
                  !urls.isEmpty else { return [] }
            if urls.count == 1 {
                return [nativeFetch(urls[0], optsJSON)]
            }
            final class BatchBox: @unchecked Sendable {
                private let l = NSLock()
                var slots: [String]
                init(count: Int) {
                    self.slots = Array(repeating: #"{"ok":false,"status":504,"url":"","headers":{},"bodyBase64":""}"#, count: count)
                }
                func store(_ idx: Int, _ val: String) {
                    l.lock(); slots[idx] = val; l.unlock()
                }
            }
            let box = BatchBox(count: urls.count)
            let waveSize = 8
            var waveStart = 0
            while waveStart < urls.count {
                if cancelToken?.isCancelledOrExpired == true { break }
                let waveEnd = min(waveStart + waveSize, urls.count)
                let grp = DispatchGroup()
                for idx in waveStart..<waveEnd {
                    let targetURL = urls[idx]
                    grp.enter()
                    DispatchQueue.global(qos: .userInitiated).async {
                        let res = nativeFetch(targetURL, optsJSON)
                        box.store(idx, res)
                        grp.leave()
                    }
                }
                let waveBudget = cancelToken.map { max(1.0, min(12.0, $0.deadline.timeIntervalSinceNow)) } ?? 12.0
                _ = grp.wait(timeout: .now() + waveBudget)
                waveStart = waveEnd
            }
            return box.slots
        }
        ctx.setObject(nativeFetchAll, forKeyedSubscript: "__nativeFetchAll" as NSString)

        let vbookResolveStreamfree: @convention(block) (String, String) -> String = { sfURL, refURL in
            StreamfreeStreamEngine.shared.resolveSyncJSON(embedURL: sfURL, referer: refURL.isEmpty ? nil : refURL)
        }
        ctx.setObject(vbookResolveStreamfree, forKeyedSubscript: "__vbookResolveStreamfree" as NSString)

        let vbookCryptoJSAesDecrypt: @convention(block) (String, String) -> String = { pass, payload in
            VaxJSRuntime.cryptoJSAesDecrypt(passphrase: pass, payload: payload)
        }
        ctx.setObject(vbookCryptoJSAesDecrypt, forKeyedSubscript: "__vbookCryptoJSAesDecrypt" as NSString)

        // 1b) Stateful Headless WKWebView Bridge for `Engine.newBrowser()` (`launch` -> `loadHtml` -> `callJs` -> `getVariable` -> `waitUrl` -> `close`)
        let nativeBrowserLaunch: @convention(block) (String, Double, String) -> String = { rawURL, timeoutMs, customUA in
            if cancelToken?.isCancelledOrExpired == true {
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            var targetStr = VBookDomainOverrideRegistry.rewriteString(
                rawURL,
                originalBaseHost: origBaseHost,
                effectiveBaseHost: effectiveBaseHost
            ).trimmingCharacters(in: .whitespacesAndNewlines)

            let remaining = cancelToken.map { max(2.0, $0.deadline.timeIntervalSinceNow) } ?? 8.0
            let budget = min(max(timeoutMs / 1000.0, 3.0), min(7.5, remaining))
            let sessionID = UUID().uuidString
            browserLeases.insert(sessionID)

            let sem = DispatchSemaphore(value: 0)
            final class BrowserBox: @unchecked Sendable {
                private let lock = NSLock()
                private var html: String = ""
                private var url: String = ""
                private var discoveredURLs: [String] = []
                private var opened: Bool = false

                func setInitialURL(_ u: String) {
                    lock.lock(); url = u; lock.unlock()
                }

                func markOpened(html: String, url: String, discoveredURLs: [String]) {
                    lock.lock()
                    self.opened = true
                    self.html = html
                    self.url = url
                    self.discoveredURLs = discoveredURLs
                    lock.unlock()
                }

                func snapshot() -> (opened: Bool, html: String, url: String, discoveredURLs: [String]) {
                    lock.lock()
                    defer { lock.unlock() }
                    return (opened, html, url, discoveredURLs)
                }
            }
            let bBox = BrowserBox()
            let uaOpt = customUA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customUA

            if targetStr.isEmpty || targetStr.lowercased() == "about:blank" {
                let fallbackBase = URL(string: effectiveOrigin.isEmpty ? "https://example.com/" : effectiveOrigin)
                bBox.setInitialURL(fallbackBase?.absoluteString ?? "https://example.com/")
                let launchTask = Task { @MainActor in
                    if let snap = await HeadlessWebViewFetcher.shared.openBrowserHTMLSession(
                        sessionID: sessionID,
                        html: "<!DOCTYPE html><html><head></head><body></body></html>",
                        baseURL: fallbackBase,
                        userAgent: uaOpt,
                        timeout: budget
                    ) {
                        bBox.markOpened(html: snap.html, url: snap.finalURL, discoveredURLs: snap.capturedURLs)
                    }
                    sem.signal()
                }
                cancelToken?.onCancel {
                    launchTask.cancel()
                    sem.signal()
                }
                if sem.wait(timeout: .now() + budget + 1.0) == .timedOut {
                    launchTask.cancel()
                }
                let snap = bBox.snapshot()
                if !snap.opened {
                    browserLeases.remove(sessionID)
                    Task { @MainActor in
                        HeadlessWebViewFetcher.shared.closeBrowserSession(sessionID: sessionID)
                    }
                }
                let out: [String: Any] = [
                    "ok": snap.opened,
                    "sessionID": snap.opened ? sessionID : "",
                    "url": snap.url,
                    "html": snap.html,
                    "urls": snap.discoveredURLs
                ]
                if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                    return s
                }
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }

            if targetStr.hasPrefix("//") { targetStr = "https:" + targetStr }
            else if targetStr.hasPrefix("/") && !effectiveOrigin.isEmpty { targetStr = effectiveOrigin + targetStr }
            guard let targetURL = URL(string: targetStr) ?? targetStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:)) else {
                browserLeases.remove(sessionID)
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            bBox.setInitialURL(targetURL.absoluteString)
            let ref = effectiveBaseHost.isEmpty ? nil : (effectiveBaseHost.hasSuffix("/") ? effectiveBaseHost : (effectiveBaseHost + "/"))
            let launchTask = Task { @MainActor in
                if let snap = await HeadlessWebViewFetcher.shared.openBrowserSession(
                    sessionID: sessionID,
                    url: targetURL,
                    userAgent: uaOpt,
                    referer: ref,
                    timeout: budget
                ) {
                    let navURL = URL(string: snap.finalURL) ?? targetURL
                    SharedDeadHostCache.shared.recordHealthyHost(navURL.host ?? targetURL.host)
                    var merged = snap.capturedURLs
                    for u in Self.extractEmbeddedMediaAndAPIURLs(fromHTML: snap.html, baseURL: navURL) where !merged.contains(u) {
                        merged.append(u)
                    }
                    bBox.markOpened(html: snap.html, url: snap.finalURL, discoveredURLs: merged)
                }
                sem.signal()
            }
            cancelToken?.onCancel {
                launchTask.cancel()
                sem.signal()
            }
            if sem.wait(timeout: .now() + budget + 1.2) == .timedOut {
                launchTask.cancel()
            }
            let snap = bBox.snapshot()
            if !snap.opened {
                browserLeases.remove(sessionID)
                Task { @MainActor in
                    HeadlessWebViewFetcher.shared.closeBrowserSession(sessionID: sessionID)
                }
            }
            let out: [String: Any] = [
                "ok": !snap.html.isEmpty,
                "sessionID": snap.opened ? sessionID : "",
                "url": snap.url,
                "html": snap.html,
                "urls": snap.discoveredURLs
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                return s
            }
            return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
        }
        ctx.setObject(nativeBrowserLaunch, forKeyedSubscript: "__nativeBrowserLaunch" as NSString)

        let nativeBrowserLoadHtml: @convention(block) (String, String, Double, String) -> String = { rawHTML, rawBaseURL, timeoutMs, customUA in
            if cancelToken?.isCancelledOrExpired == true {
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            let rewrittenBase = VBookDomainOverrideRegistry.rewriteString(
                rawBaseURL,
                originalBaseHost: origBaseHost,
                effectiveBaseHost: effectiveBaseHost
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let resolvedBaseStr = rewrittenBase.isEmpty ? (effectiveOrigin.isEmpty ? "https://example.com/" : effectiveOrigin) : rewrittenBase
            let baseURL = URL(string: resolvedBaseStr) ?? URL(string: effectiveOrigin.isEmpty ? "https://example.com/" : effectiveOrigin)
            let remaining = cancelToken.map { max(1.5, $0.deadline.timeIntervalSinceNow) } ?? 6.0
            let budget = min(max(timeoutMs / 1000.0, 1.8), min(6.5, remaining))
            let sessionID = UUID().uuidString
            browserLeases.insert(sessionID)

            let sem = DispatchSemaphore(value: 0)
            final class LoadHTMLBox: @unchecked Sendable {
                var html: String = ""
                var url: String = ""
                var urls: [String] = []
                var opened: Bool = false
            }
            let lBox = LoadHTMLBox()
            lBox.url = baseURL?.absoluteString ?? resolvedBaseStr
            let uaOpt = customUA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customUA
            let loadTask = Task { @MainActor in
                if let snap = await HeadlessWebViewFetcher.shared.openBrowserHTMLSession(
                    sessionID: sessionID,
                    html: rawHTML,
                    baseURL: baseURL,
                    userAgent: uaOpt,
                    timeout: budget
                ) {
                    lBox.opened = true
                    lBox.html = snap.html
                    lBox.url = snap.finalURL
                    let navURL = URL(string: snap.finalURL) ?? baseURL ?? URL(string: "https://example.com/")!
                    var merged = snap.capturedURLs
                    for u in Self.extractEmbeddedMediaAndAPIURLs(fromHTML: snap.html, baseURL: navURL) where !merged.contains(u) {
                        merged.append(u)
                    }
                    lBox.urls = merged
                }
                sem.signal()
            }
            cancelToken?.onCancel {
                loadTask.cancel()
                sem.signal()
            }
            if sem.wait(timeout: .now() + budget + 1.0) == .timedOut {
                loadTask.cancel()
            }
            if !lBox.opened {
                browserLeases.remove(sessionID)
            }
            let out: [String: Any] = [
                "ok": lBox.opened,
                "sessionID": lBox.opened ? sessionID : "",
                "url": lBox.url,
                "html": lBox.html,
                "urls": lBox.urls
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                return s
            }
            return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
        }
        ctx.setObject(nativeBrowserLoadHtml, forKeyedSubscript: "__nativeBrowserLoadHtml" as NSString)

        let nativeBrowserEval: @convention(block) (String, String, Double) -> String = { sessionID, script, waitMs in
            guard !sessionID.isEmpty, !(cancelToken?.isCancelledOrExpired ?? false) else {
                return #"{"ok":false,"url":"","html":"","urls":[],"result":""}"#
            }
            let waitSec = min(max(waitMs / 1000.0, 0.15), 3.5)
            let sem = DispatchSemaphore(value: 0)
            final class EvalBox: @unchecked Sendable {
                var html: String = ""
                var url: String = ""
                var urls: [String] = []
                var result: String = ""
                var ok: Bool = false
            }
            let eBox = EvalBox()
            let evalTask = Task { @MainActor in
                if let snap = await HeadlessWebViewFetcher.shared.evaluateBrowserSessionJS(
                    sessionID: sessionID,
                    script: script,
                    waitSeconds: waitSec
                ) {
                    eBox.ok = true
                    eBox.html = snap.html
                    eBox.url = snap.finalURL
                    eBox.result = snap.jsResult ?? ""
                    let navURL = URL(string: snap.finalURL) ?? URL(string: "https://localhost/")!
                    var merged = snap.capturedURLs
                    for u in Self.extractEmbeddedMediaAndAPIURLs(fromHTML: snap.html, baseURL: navURL) where !merged.contains(u) {
                        merged.append(u)
                    }
                    eBox.urls = merged
                }
                sem.signal()
            }
            cancelToken?.onCancel {
                evalTask.cancel()
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + waitSec + 2.5)
            let out: [String: Any] = [
                "ok": eBox.ok,
                "url": eBox.url,
                "html": eBox.html,
                "urls": eBox.urls,
                "result": eBox.result
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                return s
            }
            return #"{"ok":false,"url":"","html":"","urls":[],"result":""}"#
        }
        ctx.setObject(nativeBrowserEval, forKeyedSubscript: "__nativeBrowserEval" as NSString)

        let nativeBrowserGetVar: @convention(block) (String, String) -> String = { sessionID, key in
            guard !sessionID.isEmpty, !key.isEmpty, !(cancelToken?.isCancelledOrExpired ?? false) else { return "" }
            let sem = DispatchSemaphore(value: 0)
            final class VarBox: @unchecked Sendable {
                var value: String = ""
            }
            let vBox = VarBox()
            let vTask = Task { @MainActor in
                vBox.value = await HeadlessWebViewFetcher.shared.getBrowserSessionVariable(sessionID: sessionID, key: key)
                sem.signal()
            }
            cancelToken?.onCancel {
                vTask.cancel()
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + 2.0)
            return vBox.value
        }
        ctx.setObject(nativeBrowserGetVar, forKeyedSubscript: "__nativeBrowserGetVar" as NSString)

        let nativeBrowserClose: @convention(block) (String) -> Void = { sessionID in
            guard !sessionID.isEmpty else { return }
            browserLeases.remove(sessionID)
            Task { @MainActor in
                HeadlessWebViewFetcher.shared.closeBrowserSession(sessionID: sessionID)
            }
        }
        ctx.setObject(nativeBrowserClose, forKeyedSubscript: "__nativeBrowserClose" as NSString)

        // 1c) CSPRNG (`SecRandomCopyBytes` for CryptoJS 4.x `crypto.getRandomValues`) + Native Crypto primitives
        let nativeCryptoRandomBytes: @convention(block) (Int) -> [Int] = { count in
            let n = max(0, min(count, 4096))
            guard n > 0 else { return [] }
            var buf = [UInt8](repeating: 0, count: n)
            _ = SecRandomCopyBytes(kSecRandomDefault, n, &buf)
            return buf.map { Int($0) }
        }
        let nativeCryptoHash: @convention(block) (String, String) -> String = { alg, input in
            let data = Data(input.utf8)
            switch alg.lowercased() {
            case "md5":
                return Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
            case "sha1":
                return Insecure.SHA1.hash(data: data).map { String(format: "%02x", $0) }.joined()
            case "sha512":
                return SHA512.hash(data: data).map { String(format: "%02x", $0) }.joined()
            case "sha384":
                return SHA384.hash(data: data).map { String(format: "%02x", $0) }.joined()
            default:
                return SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            }
        }
        let nativeCryptoHMAC: @convention(block) (String, String, String) -> String = { alg, input, secret in
            let key = SymmetricKey(data: Data(secret.utf8))
            let data = Data(input.utf8)
            switch alg.lowercased() {
            case "sha1":
                return HMAC<Insecure.SHA1>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
            case "md5":
                return HMAC<Insecure.MD5>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
            case "sha512":
                return HMAC<SHA512>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
            case "sha384":
                return HMAC<SHA384>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
            default:
                return HMAC<SHA256>.authenticationCode(for: data, using: key).map { String(format: "%02x", $0) }.joined()
            }
        }
        let nativeCryptoAES: @convention(block) (String, String, String, String, String, Bool) -> String = { op, cipherOrPlainB64, keyB64, ivB64, mode, pkcs7 in
            guard let inData = Self.decodeFlexibleBase64(cipherOrPlainB64),
                  var keyData = Self.decodeFlexibleBase64(keyB64), !keyData.isEmpty else { return "" }
            if keyData.count != 16 && keyData.count != 24 && keyData.count != 32 {
                if keyData.count < 16 { keyData.append(Data(count: 16 - keyData.count)) }
                else if keyData.count < 24 { keyData.append(Data(count: 24 - keyData.count)) }
                else if keyData.count < 32 { keyData.append(Data(count: 32 - keyData.count)) }
                else { keyData = keyData.prefix(32) }
            }
            let ivData = Self.decodeFlexibleBase64(ivB64)
            let isECB = mode.lowercased() == "ecb"
            var opts: CCOptions = pkcs7 ? CCOptions(kCCOptionPKCS7Padding) : 0
            if isECB { opts |= CCOptions(kCCOptionECBMode) }
            let ccOp = (op.lowercased() == "encrypt") ? CCOperation(kCCEncrypt) : CCOperation(kCCDecrypt)
            var out = Data(count: inData.count + kCCBlockSizeAES128 * 2)
            var outLen = 0
            let status: CCCryptorStatus = out.withUnsafeMutableBytes { outBuf in
                inData.withUnsafeBytes { inBuf in
                    keyData.withUnsafeBytes { keyBuf in
                        if !isECB, let ivData, ivData.count >= kCCBlockSizeAES128 {
                            return ivData.withUnsafeBytes { ivBuf in
                                CCCrypt(ccOp, CCAlgorithm(kCCAlgorithmAES), opts, keyBuf.baseAddress, keyData.count, ivBuf.baseAddress, inBuf.baseAddress, inData.count, outBuf.baseAddress, outBuf.count, &outLen)
                            }
                        } else {
                            return CCCrypt(ccOp, CCAlgorithm(kCCAlgorithmAES), opts, keyBuf.baseAddress, keyData.count, nil, inBuf.baseAddress, inData.count, outBuf.baseAddress, outBuf.count, &outLen)
                        }
                    }
                }
            }
            guard status == kCCSuccess else { return "" }
            return out.prefix(outLen).base64EncodedString()
        }
        let ensureFullCryptoJS: @convention(block) () -> Void = { [weak ctx] in
            guard let ctx else { return }
            ctx.evaluateScript(VBookCryptoJSScript.source)
            ctx.evaluateScript(Self.cryptoJSNativePatchJS)
        }
        ctx.setObject(nativeCryptoRandomBytes, forKeyedSubscript: "__cryptoRandomBytes" as NSString)
        ctx.setObject(nativeCryptoHash, forKeyedSubscript: "__cryptoHash" as NSString)
        ctx.setObject(nativeCryptoHMAC, forKeyedSubscript: "__cryptoHMAC" as NSString)
        ctx.setObject(nativeCryptoAES, forKeyedSubscript: "__cryptoAES" as NSString)
        ctx.setObject(ensureFullCryptoJS, forKeyedSubscript: "__ensureFullCryptoJS" as NSString)

        // 2) Flexible Base64 <-> Multi-Charset (UTF-8 / GBK / GB18030 / Big5 / Shift_JIS / EUC-KR / Latin1) decode & encode bridge
        let nativeDecodeBase64: @convention(block) (String, String) -> String = { b64, charset in
            guard let data = Self.decodeFlexibleBase64(b64), !data.isEmpty else { return "" }
            let cs = charset.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if cs.isEmpty || cs == "auto" {
                return TextEncodingDecoder.decode(data)
                    ?? String(data: data, encoding: .utf8)
                    ?? String(data: data, encoding: .isoLatin1)
                    ?? ""
            }
            if cs.contains("gb") || cs.contains("18030") {
                let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
                if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
            }
            if cs.contains("big5") {
                let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.big5.rawValue))
                if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
            }
            if cs.contains("shift") || cs.contains("sjis") {
                if let s = String(data: data, encoding: .shiftJIS) { return s }
            }
            if cs.contains("euc-kr") || cs.contains("korean") {
                let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.EUC_KR.rawValue))
                if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
            }
            if cs.contains("1258") || cs.contains("cp1258") {
                let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue))
                if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
            }
            if cs.contains("utf-16") || cs.contains("utf16") {
                if let s = String(data: data, encoding: .utf16) { return s }
            }
            if cs.contains("latin") || cs.contains("iso-8859") || cs.contains("windows-1252") {
                if let s = String(data: data, encoding: .isoLatin1) { return s }
            }
            return String(data: data, encoding: .utf8) ?? TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .isoLatin1) ?? ""
        }
        ctx.setObject(nativeDecodeBase64, forKeyedSubscript: "__decodeB64" as NSString)

        let nativeEncodeBase64: @convention(block) (String) -> String = { text in
            Data(text.utf8).base64EncodedString()
        }
        ctx.setObject(nativeEncodeBase64, forKeyedSubscript: "__encodeB64" as NSString)

        // Standard Web `btoa` Latin-1 byte encoder (preserves raw binary bytes 0x00..0xFF without UTF-8 2-byte expansion)
        let nativeEncodeBase64Latin1: @convention(block) (String) -> String = { text in
            if let d = text.data(using: .isoLatin1) {
                return d.base64EncodedString()
            }
            var bytes = [UInt8]()
            bytes.reserveCapacity(text.utf16.count)
            for cu in text.utf16 {
                bytes.append(UInt8(cu & 0xFF))
            }
            return Data(bytes).base64EncodedString()
        }
        ctx.setObject(nativeEncodeBase64Latin1, forKeyedSubscript: "__encodeB64Latin1" as NSString)

        // 2b) Batched CoreGraphics `Graphics` Bridge (`Graphics.createImage(b64)`, `Graphics.createCanvas(w, h)`)
        let nativeGraphicsDecodeImage: @convention(block) (String) -> [String: Any] = { rawB64 in
            var cleanB64 = rawB64.trimmingCharacters(in: .whitespacesAndNewlines)
            if cleanB64.lowercased().hasPrefix("data:image/"),
               let comma = cleanB64.firstIndex(of: ",") {
                cleanB64 = String(cleanB64[cleanB64.index(after: comma)...])
            }
            guard !cleanB64.isEmpty else { return ["id": 0, "width": 0, "height": 0] }
            let fp = GraphicsRegistry.fingerprint(of: cleanB64)
            if let cachedID = graphicsRegistry.fingerprintCache[fp],
               let cachedCG = graphicsRegistry.images[cachedID] {
                return ["id": cachedID, "width": cachedCG.width, "height": cachedCG.height]
            }
            guard let imgData = Self.decodeFlexibleBase64(cleanB64), !imgData.isEmpty,
                  let src = CGImageSourceCreateWithData(imgData as CFData, nil),
                  let cgImage = CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) else {
                return ["id": 0, "width": 0, "height": 0]
            }
            let id = graphicsRegistry.register(cgImage, b64: cleanB64)
            return ["id": id, "width": cgImage.width, "height": cgImage.height]
        }
        ctx.setObject(nativeGraphicsDecodeImage, forKeyedSubscript: "__graphicsDecodeImage" as NSString)

        let nativeGraphicsRenderCanvas: @convention(block) (Int, Int, String) -> String = { outW, outH, opsJSON in
            guard outW > 0, outW <= 8192, outH > 0, outH <= 65535, outW * outH <= 36_000_000,
                  let opsData = opsJSON.data(using: .utf8),
                  let ops = (try? JSONSerialization.jsonObject(with: opsData)) as? [[Double]] else {
                return ""
            }
            var allSourcesOpaque = !ops.isEmpty
            for op in ops where op.count >= 9 {
                guard let src = graphicsRegistry.images[Int(op[0])] else { continue }
                let ai = src.alphaInfo
                if ai != .none && ai != .noneSkipFirst && ai != .noneSkipLast {
                    allSourcesOpaque = false
                    break
                }
            }
            let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
            let bitmapInfo: UInt32 = allSourcesOpaque
                ? CGImageAlphaInfo.noneSkipLast.rawValue
                : CGImageAlphaInfo.premultipliedLast.rawValue
            guard let cgCtx = CGContext(
                data: nil,
                width: outW,
                height: outH,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: colorSpace,
                bitmapInfo: bitmapInfo
            ) else {
                return ""
            }
            let canvasHeight = CGFloat(outH)
            for op in ops where op.count >= 9 {
                let imgID = Int(op[0])
                guard let src = graphicsRegistry.images[imgID] else { continue }
                let sx = CGFloat(op[1]), sy = CGFloat(op[2]), sw = CGFloat(op[3]), sh = CGFloat(op[4])
                let dx = CGFloat(op[5]), dy = CGFloat(op[6]), dw = CGFloat(op[7]), dh = CGFloat(op[8])
                guard sw > 0, sh > 0, dw > 0, dh > 0 else { continue }
                let bounds = CGRect(x: 0, y: 0, width: CGFloat(src.width), height: CGFloat(src.height))
                let cropRect = CGRect(x: sx, y: sy, width: sw, height: sh).intersection(bounds)
                guard !cropRect.isNull, !cropRect.isEmpty, let slice = src.cropping(to: cropRect) else { continue }
                cgCtx.interpolationQuality = (abs(sw - dw) < 0.01 && abs(sh - dh) < 0.01) ? .none : .high
                let destRect = CGRect(x: dx, y: canvasHeight - dy - dh, width: dw, height: dh)
                cgCtx.draw(slice, in: destRect)
            }
            guard let outImage = cgCtx.makeImage() else { return "" }
            let outData = NSMutableData()
            let targetUTType = allSourcesOpaque ? UTType.jpeg.identifier : UTType.png.identifier
            guard let dest = CGImageDestinationCreateWithData(outData as CFMutableData, targetUTType as CFString, 1, nil) else {
                return ""
            }
            let encodeProps: CFDictionary? = allSourcesOpaque
                ? ([kCGImageDestinationLossyCompressionQuality: 0.92] as CFDictionary)
                : nil
            CGImageDestinationAddImage(dest, outImage, encodeProps)
            guard CGImageDestinationFinalize(dest), outData.length > 0 else { return "" }
            let b64 = (outData as Data).base64EncodedString()
            _ = graphicsRegistry.register(outImage, b64: b64)
            return b64
        }
        ctx.setObject(nativeGraphicsRenderCanvas, forKeyedSubscript: "__graphicsRenderCanvas" as NSString)

        // 3) Native HTML DOM + CSS Selector bridge
        let defaultBaseURL = URL(string: effectiveBaseHost)
        let nativeParseHTML: @convention(block) (String, String) -> Int = { html, rawBase in
            let trimmedBase = rawBase.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedBase = trimmedBase.isEmpty ? defaultBaseURL : (URL(string: trimmedBase) ?? defaultBaseURL)
            return domRegistry.register(HTMLParser.parse(html, baseURL: parsedBase))
        }
        let nativeSelect: @convention(block) (Int, String) -> [Int] = { nodeID, selector in
            guard let node = domRegistry.node(for: nodeID) else { return [] }
            return node.select(selector).map { domRegistry.register($0) }
        }
        let nativeText: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.text() ?? ""
        }
        let nativeData: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.rawDataText() ?? ""
        }
        let nativeHTML: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.innerHTML() ?? ""
        }
        let nativeOuterHTML: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.outerHTML() ?? ""
        }
        let nativeAttr: @convention(block) (Int, String) -> String = { nodeID, key in
            domRegistry.node(for: nodeID)?.attr(key) ?? ""
        }
        let nativeSetAttr: @convention(block) (Int, String, String) -> Void = { nodeID, key, val in
            guard let node = domRegistry.node(for: nodeID), !key.isEmpty else { return }
            if let existing = node.attributes.keys.first(where: { $0.caseInsensitiveCompare(key) == .orderedSame }) {
                node.attributes[existing] = val
            } else {
                node.attributes[key] = val
            }
        }
        let nativeRemoveAttr: @convention(block) (Int, String) -> Void = { nodeID, key in
            guard let node = domRegistry.node(for: nodeID), !key.isEmpty else { return }
            let targets = node.attributes.keys.filter { $0.caseInsensitiveCompare(key) == .orderedSame }
            for t in targets { node.attributes.removeValue(forKey: t) }
        }
        let nativeAttrs: @convention(block) (Int) -> [String: String] = { nodeID in
            domRegistry.node(for: nodeID)?.attributes ?? [:]
        }
        let nativeRemove: @convention(block) (Int) -> Void = { nodeID in
            domRegistry.node(for: nodeID)?.remove()
        }
        let nativeOwnText: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.ownText() ?? ""
        }
        let nativeTextNodes: @convention(block) (Int) -> [String] = { nodeID in
            guard let node = domRegistry.node(for: nodeID), !node.isRemoved else { return [] }
            var out: [String] = []
            for child in node.children where !child.isRemoved {
                if case .text(let s) = child.kind {
                    out.append(s)
                }
            }
            return out
        }
        let nativeTagName: @convention(block) (Int) -> String = { nodeID in
            domRegistry.node(for: nodeID)?.tagName ?? ""
        }
        let nativeHasAttr: @convention(block) (Int, String) -> Bool = { nodeID, key in
            guard let node = domRegistry.node(for: nodeID) else { return false }
            let lower = key.lowercased()
            if lower.hasPrefix("abs:") {
                let stripped = String(lower.dropFirst(4))
                return node.attributes.keys.contains { $0.lowercased() == stripped }
            }
            return node.attributes.keys.contains { $0.lowercased() == lower }
        }
        let nativeMatches: @convention(block) (Int, String) -> Bool = { nodeID, selector in
            guard let node = domRegistry.node(for: nodeID) else { return false }
            return CSSSelectorEngine.matchesAny(node: node, rawSelector: selector)
        }
        let nativeParent: @convention(block) (Int) -> Int = { nodeID in
            guard let p = domRegistry.node(for: nodeID)?.parent, p.isElement else { return 0 }
            return domRegistry.register(p)
        }
        let nativeChildren: @convention(block) (Int) -> [Int] = { nodeID in
            guard let node = domRegistry.node(for: nodeID) else { return [] }
            return node.elementChildren.map { domRegistry.register($0) }
        }
        let nativeNext: @convention(block) (Int) -> Int = { nodeID in
            guard let node = domRegistry.node(for: nodeID),
                  let sibs = node.parent?.elementChildren,
                  let idx = sibs.firstIndex(where: { $0 === node }),
                  idx + 1 < sibs.count else { return 0 }
            return domRegistry.register(sibs[idx + 1])
        }
        let nativePrev: @convention(block) (Int) -> Int = { nodeID in
            guard let node = domRegistry.node(for: nodeID),
                  let sibs = node.parent?.elementChildren,
                  let idx = sibs.firstIndex(where: { $0 === node }),
                  idx > 0 else { return 0 }
            return domRegistry.register(sibs[idx - 1])
        }
        let nativeClone: @convention(block) (Int) -> Int = { id in
            guard let cloned = domRegistry.node(for: id)?.deepClone() else { return 0 }
            return domRegistry.register(cloned)
        }
        let nativeSleep: @convention(block) (Int) -> Void = { ms in
            var remainingMs = max(0, min(ms, 2000))
            while remainingMs > 0 {
                if cancelToken?.isCancelledOrExpired == true { break }
                let step = min(remainingMs, 100)
                Thread.sleep(forTimeInterval: Double(step) / 1000.0)
                remainingMs -= step
            }
        }
        let nativeHTMLClean: @convention(block) (String, String) -> String = { raw, allowedTagsCSV in
            let parsed = HTMLParser.parse(raw)
            for script in parsed.select("script, style, noscript, iframe") {
                script.remove()
            }
            let allowedSet = Set(
                allowedTagsCSV
                    .lowercased()
                    .split { $0 == "," || $0 == " " || $0 == ";" }
                    .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
            )
            if !allowedSet.isEmpty {
                func unwrapDisallowed(_ parent: HTMLNode) {
                    var i = 0
                    while i < parent.children.count {
                        let child = parent.children[i]
                        if child.isRemoved {
                            i += 1
                            continue
                        }
                        unwrapDisallowed(child)
                        if child.isElement && !allowedSet.contains(child.tagName) {
                            let grandchildren = child.children.filter { !$0.isRemoved }
                            for gc in grandchildren { gc.parent = parent }
                            parent.children.replaceSubrange(i...i, with: grandchildren)
                            i += grandchildren.count
                        } else {
                            i += 1
                        }
                    }
                }
                unwrapDisallowed(parsed)
            }
            return parsed.innerHTML()
        }

        ctx.setObject(nativeParseHTML, forKeyedSubscript: "__htmlParse" as NSString)
        ctx.setObject(nativeSelect, forKeyedSubscript: "__htmlSelect" as NSString)
        ctx.setObject(nativeText, forKeyedSubscript: "__htmlText" as NSString)
        ctx.setObject(nativeData, forKeyedSubscript: "__htmlData" as NSString)
        ctx.setObject(nativeHTML, forKeyedSubscript: "__htmlInner" as NSString)
        ctx.setObject(nativeOuterHTML, forKeyedSubscript: "__htmlOuter" as NSString)
        ctx.setObject(nativeAttr, forKeyedSubscript: "__htmlAttr" as NSString)
        ctx.setObject(nativeSetAttr, forKeyedSubscript: "__htmlSetAttr" as NSString)
        ctx.setObject(nativeRemoveAttr, forKeyedSubscript: "__htmlRemoveAttr" as NSString)
        ctx.setObject(nativeAttrs, forKeyedSubscript: "__htmlAttrs" as NSString)
        ctx.setObject(nativeRemove, forKeyedSubscript: "__htmlRemove" as NSString)
        ctx.setObject(nativeOwnText, forKeyedSubscript: "__htmlOwnText" as NSString)
        ctx.setObject(nativeTextNodes, forKeyedSubscript: "__htmlTextNodes" as NSString)
        ctx.setObject(nativeTagName, forKeyedSubscript: "__htmlTagName" as NSString)
        ctx.setObject(nativeHasAttr, forKeyedSubscript: "__htmlHasAttr" as NSString)
        ctx.setObject(nativeMatches, forKeyedSubscript: "__htmlMatches" as NSString)
        ctx.setObject(nativeParent, forKeyedSubscript: "__htmlParent" as NSString)
        ctx.setObject(nativeChildren, forKeyedSubscript: "__htmlChildren" as NSString)
        ctx.setObject(nativeNext, forKeyedSubscript: "__htmlNext" as NSString)
        ctx.setObject(nativePrev, forKeyedSubscript: "__htmlPrev" as NSString)
        ctx.setObject(nativeClone, forKeyedSubscript: "__htmlClone" as NSString)
        ctx.setObject(nativeSleep, forKeyedSubscript: "__sleep" as NSString)
        ctx.setObject(nativeHTMLClean, forKeyedSubscript: "__htmlClean" as NSString)

        // 4) Persistent per-plugin storage + live CookieJar (`HTTPCookieStorage.shared` & `WebOriginStorageRegistry`)
        let resolveCookieURL: (String) -> URL? = { raw in
            let rewritten = VBookDomainOverrideRegistry.rewriteString(
                raw,
                originalBaseHost: origBaseHost,
                effectiveBaseHost: effectiveBaseHost
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if !rewritten.isEmpty, let u = URL(string: rewritten), u.host != nil { return u }
            return defaultBaseURL
        }
        let nativeCookieGet: @convention(block) (String) -> String = { rawURL in
            guard let url = resolveCookieURL(rawURL) else { return "" }
            var pairs: [String: String] = [:]
            var order: [String] = []
            if let regCookie = CloudHTTPAuthRegistry.shared.headers(for: url)["Cookie"] {
                for part in regCookie.split(separator: ";") {
                    let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let eq = trimmed.firstIndex(of: "=") {
                        let k = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
                        let v = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                        if !k.isEmpty {
                            if pairs[k] == nil { order.append(k) }
                            pairs[k] = v
                        }
                    }
                }
            }
            if let live = HTTPCookieStorage.shared.cookies(for: url) {
                for c in live where !c.name.isEmpty {
                    if pairs[c.name] == nil { order.append(c.name) }
                    pairs[c.name] = c.value
                }
            }
            return order.compactMap { k in pairs[k].map { "\(k)=\($0)" } }.joined(separator: "; ")
        }
        let nativeCookieSet: @convention(block) (String, String) -> Void = { rawURL, rawCookie in
            guard let url = resolveCookieURL(rawURL), let host = url.host, !rawCookie.isEmpty else { return }
            let setCookies = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": rawCookie], for: url)
            for c in setCookies { HTTPCookieStorage.shared.setCookie(c) }
            let reservedAttrs: Set<String> = ["path", "domain", "expires", "max-age", "secure", "httponly", "samesite"]
            for part in rawCookie.split(separator: ";") {
                let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                guard let eq = trimmed.firstIndex(of: "=") else { continue }
                let k = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
                let v = String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                guard !k.isEmpty, !reservedAttrs.contains(k.lowercased()) else { continue }
                if let cookie = HTTPCookie(properties: [
                    .domain: host,
                    .path: "/",
                    .name: k,
                    .value: v
                ]) {
                    HTTPCookieStorage.shared.setCookie(cookie)
                }
            }
        }
        ctx.setObject(nativeCookieGet, forKeyedSubscript: "__cookieGet" as NSString)
        ctx.setObject(nativeCookieSet, forKeyedSubscript: "__cookieSet" as NSString)

        let storagePrefix = "meine.vbook.store.\(pluginID)."
        let storageGet: @convention(block) (String) -> Any = { k in
            if let direct = UserDefaults.standard.string(forKey: storagePrefix + k) {
                return direct
            }
            if k == "__cookie" {
                let live = nativeCookieGet(effectiveBaseHost)
                if !live.isEmpty { return live }
            }
            if let synced = WebOriginStorageRegistry.shared.value(forKey: k, originURL: defaultBaseURL?.absoluteString ?? effectiveBaseHost) {
                return synced
            }
            return NSNull()
        }
        let storageSet: @convention(block) (String, String) -> Void = { k, v in
            UserDefaults.standard.set(v, forKey: storagePrefix + k)
            if k == "__cookie" {
                nativeCookieSet(effectiveBaseHost, v)
            }
        }
        let storageRemove: @convention(block) (String) -> Void = { k in
            UserDefaults.standard.removeObject(forKey: storagePrefix + k)
        }
        ctx.setObject(storageGet, forKeyedSubscript: "__storeGet" as NSString)
        ctx.setObject(storageSet, forKeyedSubscript: "__storeSet" as NSString)
        ctx.setObject(storageRemove, forKeyedSubscript: "__storeRemove" as NSString)
        ctx.setObject(
            WebViewCookieBridge.syncedUserAgent(forHost: defaultBaseURL?.host) ?? LiveMangaSourceEngine.browserUA,
            forKeyedSubscript: "__defaultUA" as NSString
        )
        ctx.setObject(effectiveBaseHost, forKeyedSubscript: "__baseHost" as NSString)

        // 5) Inject vBook JS Standard Library Prelude + lazy native-accelerated CryptoJS 4.x
        // Non-CryptoJS scripts skip parsing/evaluating the 48 KB CryptoJS bundle completely while keeping a lazy globalThis getter for dynamic access.
        ctx.evaluateScript(Self.vbookPreludeJS)
        let hasLexicalDecl: (String) -> Bool = { ident in
            let escaped = NSRegularExpression.escapedPattern(for: ident)
            return activeCode.range(of: #"(?:^|[\r\n;{])\s*(?:let|const)\s+"# + escaped + #"\b"#, options: .regularExpression) != nil
        }
        if !hasLexicalDecl("CryptoJS") {
            if activeCode.contains("CryptoJS") {
                ctx.evaluateScript(VBookCryptoJSScript.source)
                ctx.evaluateScript(Self.cryptoJSNativePatchJS)
            } else {
                ctx.evaluateScript(Self.cryptoJSLazyGetterJS)
            }
        }
        capturedException = nil

        if !hasLexicalDecl("BASE_URL") {
            ctx.setObject(effectiveBaseHost, forKeyedSubscript: "BASE_URL" as NSString)
        }
        if !hasLexicalDecl("HOST") && !effectiveOrigin.isEmpty {
            ctx.setObject(effectiveOrigin, forKeyedSubscript: "HOST" as NSString)
        }
        var effectiveDefaults = configDefaults
        if origBaseHost.caseInsensitiveCompare(effectiveBaseHost) != .orderedSame {
            for k in ["DOMAIN", "CONFIG_URL", "URL", "BASE_URL"] {
                if let existing = effectiveDefaults[k] {
                    effectiveDefaults[k] = VBookDomainOverrideRegistry.rewriteString(
                        existing,
                        originalBaseHost: origBaseHost,
                        effectiveBaseHost: effectiveBaseHost
                    )
                } else {
                    effectiveDefaults[k] = effectiveBaseHost
                }
            }
        }
        for (cfgKey, cfgVal) in effectiveDefaults where !hasLexicalDecl(cfgKey) {
            ctx.setObject(cfgVal, forKeyedSubscript: cfgKey as NSString)
        }

        // 6) Evaluate plugin script and invoke `execute(...arguments)`
        ctx.evaluateScript(activeCode)
        if let err = capturedException {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Lỗi JS: \(err)", sawChallengeOrBlocked: challengeFlag.isSet())
        }

        guard let executeFn = ctx.objectForKeyedSubscript("execute"), !executeFn.isUndefined else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Script không định nghĩa hàm execute().", sawChallengeOrBlocked: challengeFlag.isSet())
        }

        var didNullSafeRetry = false
        var rawReturn = executeFn.call(withArguments: activeArguments)
        if let err = capturedException,
           Self.looksLikeNullDerefError(err),
           !(cancelToken?.isCancelledOrExpired ?? false),
           let toggleNullSafe = ctx.objectForKeyedSubscript("__setVBookNullSafeDOM"),
           !toggleNullSafe.isUndefined {
            // Automatic 1-shot retry for encrypted official `kychi` plugins that unconditionally chain `.first().attr(...)`
            // or obfuscated `['first']()['text']()` while keeping Attempt 1 100% compliant with `doc.select(".nope").first() === null`!
            didNullSafeRetry = true
            capturedException = nil
            seenGETTracker.clear()
            _ = toggleNullSafe.call(withArguments: [true])
            rawReturn = executeFn.call(withArguments: activeArguments)
            _ = toggleNullSafe.call(withArguments: [false])
        }
        if let err = capturedException {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Lỗi chạy execute(): \(err)", sawChallengeOrBlocked: challengeFlag.isSet())
        }

        // Serialize JS return value cleanly to JSON string
        guard let serializer = ctx.objectForKeyedSubscript("__serializeResult"),
              var jsonString = serializer.call(withArguments: [rawReturn as Any])?.toString(),
              var data = jsonString.data(using: .utf8),
              var parsed = JSONValue.decodeFast(from: data) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không giải mã được kết quả trả về từ script vBook.", sawChallengeOrBlocked: challengeFlag.isSet())
        }

        if !didNullSafeRetry,
           parsed["__vbook_ok"]?.bool == false,
           let caughtMsg = parsed["error"]?.string,
           Self.looksLikeNullDerefError(caughtMsg),
           !(cancelToken?.isCancelledOrExpired ?? false),
           let toggleNullSafe = ctx.objectForKeyedSubscript("__setVBookNullSafeDOM"),
           !toggleNullSafe.isUndefined {
            didNullSafeRetry = true
            capturedException = nil
            seenGETTracker.clear()
            _ = toggleNullSafe.call(withArguments: [true])
            let retryReturn = executeFn.call(withArguments: activeArguments)
            _ = toggleNullSafe.call(withArguments: [false])
            if capturedException == nil,
               let retryStr = serializer.call(withArguments: [retryReturn as Any])?.toString(),
               let retryData = retryStr.data(using: .utf8),
               let retryParsed = JSONValue.decodeFast(from: retryData) {
                jsonString = retryStr
                data = retryData
                parsed = retryParsed
            }
        }

        if let okFlag = parsed["__vbook_ok"]?.bool {
            if okFlag {
                let d2 = parsed["data2"]?.stringified
                return VBookJSResult(ok: true, dataJSON: parsed["data"] ?? .null, data2: d2, error: nil, sawChallengeOrBlocked: challengeFlag.isSet())
            } else {
                return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: parsed["error"]?.string ?? "Script trả về lỗi.", sawChallengeOrBlocked: challengeFlag.isSet())
            }
        }
        if parsed == .null {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Script trả về rỗng.", sawChallengeOrBlocked: challengeFlag.isSet())
        }
        return VBookJSResult(ok: true, dataJSON: parsed, data2: nil, error: nil, sawChallengeOrBlocked: challengeFlag.isSet())
    }

    // MARK: 45-Second Thread-Safe GET Response Cache, In-Flight Coalescer & Embedded Media URL Extractor

    private final class InFlightFastFetchEntry: @unchecked Sendable {
        private let lock = NSLock()
        private var completedResult: String? = nil
        private var finished = false
        private var waiters: [DispatchSemaphore] = []

        func addWaiter() -> DispatchSemaphore? {
            lock.lock()
            defer { lock.unlock() }
            if finished { return nil }
            let sem = DispatchSemaphore(value: 0)
            waiters.append(sem)
            return sem
        }

        func readResult() -> String? {
            lock.lock()
            defer { lock.unlock() }
            return completedResult
        }

        func complete(with result: String?) {
            lock.lock()
            finished = true
            completedResult = result
            let pending = waiters
            waiters.removeAll()
            lock.unlock()
            for sem in pending { sem.signal() }
        }
    }

    private enum InFlightFastFetchDisposition {
        case cached(String)
        case wait(InFlightFastFetchEntry, DispatchSemaphore)
        case leader(InFlightFastFetchEntry)
    }

    private static let fastFetchCacheLock = NSLock()
    private static var fastFetchCache: [String: (json: String, expiresAt: Date)] = [:]
    private static var inFlightFastFetches: [String: InFlightFastFetchEntry] = [:]

    private static func acquireOrJoinInFlightGET(_ key: String) -> InFlightFastFetchDisposition {
        fastFetchCacheLock.lock()
        defer { fastFetchCacheLock.unlock() }
        if let hit = fastFetchCache[key] {
            if Date() < hit.expiresAt {
                return .cached(hit.json)
            }
            fastFetchCache.removeValue(forKey: key)
        }
        if let existing = inFlightFastFetches[key], let sem = existing.addWaiter() {
            return .wait(existing, sem)
        }
        let fresh = InFlightFastFetchEntry()
        inFlightFastFetches[key] = fresh
        return .leader(fresh)
    }

    private static func finishInFlightGET(_ key: String, entry: InFlightFastFetchEntry, result: String?) {
        fastFetchCacheLock.lock()
        if inFlightFastFetches[key] === entry {
            inFlightFastFetches.removeValue(forKey: key)
        }
        fastFetchCacheLock.unlock()
        entry.complete(with: result)
    }

    static func clearFastFetchCache() {
        fastFetchCacheLock.lock()
        fastFetchCache.removeAll()
        fastFetchCacheLock.unlock()
    }

    static func clearFastFetchCache(forHost rawHost: String?) {
        guard let host = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !host.isEmpty else {
            clearFastFetchCache()
            return
        }
        let bare = host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        fastFetchCacheLock.lock()
        fastFetchCache = fastFetchCache.filter { key, _ in
            let urlPart = key.split(separator: "|", maxSplits: 1).first.map(String.init) ?? key
            guard let keyHost = URL(string: urlPart)?.host?.lowercased() else { return true }
            let keyBare = keyHost.hasPrefix("www.") ? String(keyHost.dropFirst(4)) : keyHost
            return keyBare != bare && !keyBare.hasSuffix("." + bare) && !bare.hasSuffix("." + keyBare)
        }
        fastFetchCacheLock.unlock()
    }

    private static func fastFetchCacheGet(_ key: String) -> String? {
        fastFetchCacheLock.lock()
        defer { fastFetchCacheLock.unlock() }
        guard let hit = fastFetchCache[key] else { return nil }
        if Date() >= hit.expiresAt {
            fastFetchCache.removeValue(forKey: key)
            return nil
        }
        return hit.json
    }

    private static func fastFetchCacheStore(_ key: String, responseJSON: String, ttl: TimeInterval = 45) {
        guard ttl > 0 else { return }
        fastFetchCacheLock.lock()
        defer { fastFetchCacheLock.unlock() }
        if fastFetchCache.count >= 120 {
            let now = Date()
            fastFetchCache = fastFetchCache.filter { $0.value.expiresAt > now }
            if fastFetchCache.count >= 120 { fastFetchCache.removeAll(keepingCapacity: true) }
        }
        fastFetchCache[key] = (responseJSON, Date().addingTimeInterval(ttl))
    }

    private static let embeddedMediaURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"https?:\\?/\\?/[^\s"'<>\\)]+(?:\.m3u8|\.mp4|\.mpd|/hls/|/api/|/embed/|/player)[^\s"'<>\\)]*"#,
        options: [.caseInsensitive]
    )

    private static let cryptoJSLazyGetterJS: String = #"""
    (function() {
        if (typeof globalThis.CryptoJS !== "undefined") return;
        Object.defineProperty(globalThis, "CryptoJS", {
            configurable: true,
            enumerable: true,
            get: function() {
                delete globalThis.CryptoJS;
                if (typeof __ensureFullCryptoJS === "function") {
                    __ensureFullCryptoJS();
                }
                return globalThis.CryptoJS;
            },
            set: function(v) {
                delete globalThis.CryptoJS;
                globalThis.CryptoJS = v;
            }
        });
    })();
    """#

    /// Monkey-patches `CryptoJS` onto native CryptoKit (`__cryptoHash` / `__cryptoHMAC`) and CommonCrypto (`__cryptoAES`)
    /// bridges while preserving 100% `WordArray` / `CipherParams` / `OpenSSL` compatibility.
    private static let cryptoJSNativePatchJS: String = #"""
    (function() {
        if (typeof CryptoJS === "undefined" || CryptoJS.__meineNativePatched) return;
        CryptoJS.__meineNativePatched = true;
        if (CryptoJS.enc && CryptoJS.enc.Base64) {
            var __origB64Parse = CryptoJS.enc.Base64.parse;
            CryptoJS.enc.Base64.parse = function(s) {
                var clean = String(s || "").replace(/[\s\r\n]+/g, "").replace(/-/g, "+").replace(/_/g, "/");
                return __origB64Parse.call(CryptoJS.enc.Base64, clean);
            };
        }
        if (typeof __cryptoHash === "function" && CryptoJS.enc && CryptoJS.enc.Hex) {
            var __wrapHash = function(alg, orig) {
                if (typeof orig !== "function") return orig;
                return function(message, cfg) {
                    if (typeof message === "string" && !cfg) {
                        var hex = __cryptoHash(alg, message);
                        if (hex) return CryptoJS.enc.Hex.parse(hex);
                    }
                    return orig.apply(this, arguments);
                };
            };
            CryptoJS.MD5 = __wrapHash("md5", CryptoJS.MD5);
            CryptoJS.SHA1 = __wrapHash("sha1", CryptoJS.SHA1);
            CryptoJS.SHA256 = __wrapHash("sha256", CryptoJS.SHA256);
            CryptoJS.SHA512 = __wrapHash("sha512", CryptoJS.SHA512);
        }
        if (typeof __cryptoHMAC === "function" && CryptoJS.enc && CryptoJS.enc.Hex) {
            var __wrapHmac = function(alg, orig) {
                if (typeof orig !== "function") return orig;
                return function(message, key) {
                    if (typeof message === "string" && typeof key === "string") {
                        var hex = __cryptoHMAC(alg, message, key);
                        if (hex) return CryptoJS.enc.Hex.parse(hex);
                    }
                    return orig.apply(this, arguments);
                };
            };
            CryptoJS.HmacMD5 = __wrapHmac("md5", CryptoJS.HmacMD5);
            CryptoJS.HmacSHA1 = __wrapHmac("sha1", CryptoJS.HmacSHA1);
            CryptoJS.HmacSHA256 = __wrapHmac("sha256", CryptoJS.HmacSHA256);
            CryptoJS.HmacSHA512 = __wrapHmac("sha512", CryptoJS.HmacSHA512);
        }
        if (typeof __cryptoAES === "function" && CryptoJS.AES && CryptoJS.enc && CryptoJS.enc.Base64 && CryptoJS.enc.Utf8 && CryptoJS.lib && CryptoJS.lib.CipherParams) {
            var __origAesEncrypt = CryptoJS.AES.encrypt;
            var __origAesDecrypt = CryptoJS.AES.decrypt;
            CryptoJS.AES.encrypt = function(message, key, cfg) {
                try {
                    if (key && typeof key !== "string" && typeof key.sigBytes === "number" && (key.sigBytes === 16 || key.sigBytes === 24 || key.sigBytes === 32)) {
                        var modeObj = (cfg && cfg.mode) || CryptoJS.mode.CBC;
                        var padObj = (cfg && cfg.padding) || CryptoJS.pad.Pkcs7;
                        var isCBC = (modeObj === CryptoJS.mode.CBC);
                        var isECB = (modeObj === CryptoJS.mode.ECB);
                        var isPkcs7 = (padObj === CryptoJS.pad.Pkcs7);
                        var isNoPad = (padObj === CryptoJS.pad.NoPadding);
                        if ((isCBC || isECB) && (isPkcs7 || isNoPad)) {
                            var ivWA = cfg && cfg.iv;
                            if (isECB || (ivWA && typeof ivWA.sigBytes === "number" && ivWA.sigBytes === 16)) {
                                var plainWA = (typeof message === "string") ? CryptoJS.enc.Utf8.parse(message) : message;
                                if (plainWA && typeof plainWA.sigBytes === "number" && (!isNoPad || (plainWA.sigBytes % 16 === 0))) {
                                    var plainB64 = CryptoJS.enc.Base64.stringify(plainWA);
                                    var keyB64 = CryptoJS.enc.Base64.stringify(key);
                                    var ivB64 = isECB ? "" : CryptoJS.enc.Base64.stringify(ivWA);
                                    var ctB64 = __cryptoAES("encrypt", plainB64, keyB64, ivB64, isECB ? "ecb" : "cbc", isPkcs7);
                                    if (ctB64) {
                                        var ctWA = CryptoJS.enc.Base64.parse(ctB64);
                                        return CryptoJS.lib.CipherParams.create({
                                            ciphertext: ctWA,
                                            key: key,
                                            iv: ivWA,
                                            algorithm: CryptoJS.algo.AES,
                                            mode: modeObj,
                                            padding: padObj,
                                            blockSize: 4,
                                            formatter: (cfg && cfg.format) || CryptoJS.format.OpenSSL
                                        });
                                    }
                                }
                            }
                        }
                    }
                } catch (e) {}
                return __origAesEncrypt.apply(CryptoJS.AES, arguments);
            };
            CryptoJS.AES.decrypt = function(ciphertext, key, cfg) {
                try {
                    if (typeof ciphertext === "string" && typeof key === "string" && (!cfg || (!cfg.iv && !cfg.mode && !cfg.padding && !cfg.format)) && ciphertext.indexOf("U2FsdGVkX1") === 0 && typeof __vbookCryptoJSAesDecrypt === "function") {
                        var openSSLPlain = __vbookCryptoJSAesDecrypt(key, ciphertext);
                        if (openSSLPlain) return CryptoJS.enc.Utf8.parse(openSSLPlain);
                    }
                    if (key && typeof key !== "string" && typeof key.sigBytes === "number" && (key.sigBytes === 16 || key.sigBytes === 24 || key.sigBytes === 32)) {
                        var modeObj = (cfg && cfg.mode) || CryptoJS.mode.CBC;
                        var padObj = (cfg && cfg.padding) || CryptoJS.pad.Pkcs7;
                        var isCBC = (modeObj === CryptoJS.mode.CBC);
                        var isECB = (modeObj === CryptoJS.mode.ECB);
                        var isPkcs7 = (padObj === CryptoJS.pad.Pkcs7);
                        var isNoPad = (padObj === CryptoJS.pad.NoPadding);
                        var isZeroPad = !!(CryptoJS.pad.ZeroPadding && padObj === CryptoJS.pad.ZeroPadding);
                        var fmtObj = (cfg && cfg.format) || CryptoJS.format.OpenSSL;
                        if ((isCBC || isECB) && (isPkcs7 || isNoPad || isZeroPad)) {
                            var ivWA = cfg && cfg.iv;
                            if (isECB || (ivWA && typeof ivWA.sigBytes === "number" && ivWA.sigBytes === 16)) {
                                var ctB64 = "";
                                if (typeof ciphertext === "string") {
                                    if (fmtObj === CryptoJS.format.Hex && CryptoJS.enc.Hex) {
                                        ctB64 = CryptoJS.enc.Base64.stringify(CryptoJS.enc.Hex.parse(ciphertext));
                                    } else if (fmtObj === CryptoJS.format.OpenSSL && ciphertext.indexOf("U2FsdGVkX1") !== 0) {
                                        ctB64 = ciphertext.replace(/[\s\r\n]+/g, "").replace(/-/g, "+").replace(/_/g, "/");
                                    }
                                } else if (ciphertext && ciphertext.ciphertext && typeof ciphertext.ciphertext.sigBytes === "number") {
                                    ctB64 = CryptoJS.enc.Base64.stringify(ciphertext.ciphertext);
                                }
                                if (ctB64) {
                                    var keyB64 = CryptoJS.enc.Base64.stringify(key);
                                    var ivB64 = isECB ? "" : CryptoJS.enc.Base64.stringify(ivWA);
                                    var outB64 = __cryptoAES("decrypt", ctB64, keyB64, ivB64, isECB ? "ecb" : "cbc", isPkcs7);
                                    if (outB64) {
                                        var outWA = CryptoJS.enc.Base64.parse(outB64);
                                        if (isZeroPad && CryptoJS.pad.ZeroPadding && typeof CryptoJS.pad.ZeroPadding.unpad === "function") {
                                            CryptoJS.pad.ZeroPadding.unpad(outWA);
                                        }
                                        return outWA;
                                    }
                                }
                            }
                        }
                    }
                } catch (e) {}
                return __origAesDecrypt.apply(CryptoJS.AES, arguments);
            };
        }
    })();
    """#

    /// Extracts media/stream/embed/API URLs from rendered HTML (intentionally excluding static `.jpg`/`.png`/`.webp` covers
    /// so cover images never pollute `Engine.newBrowser().urls()` or `waitUrl()`).
    private static func extractEmbeddedMediaAndAPIURLs(fromHTML html: String, baseURL: URL) -> [String] {
        var found: [String] = []
        var seen = Set<String>()
        func add(_ raw: String) {
            let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "&amp;", with: "&")
            guard !clean.isEmpty else { return }
            let resolved: String
            if clean.hasPrefix("http://") || clean.hasPrefix("https://") {
                resolved = clean
            } else if clean.hasPrefix("//") {
                resolved = "https:" + clean
            } else if let abs = URL(string: clean, relativeTo: baseURL)?.absoluteString {
                resolved = abs
            } else {
                return
            }
            if seen.insert(resolved).inserted {
                found.append(resolved)
            }
        }
        if let rx = embeddedMediaURLRegex {
            let ns = html as NSString
            let matches = rx.matches(in: html, range: NSRange(location: 0, length: min(ns.length, 300_000)))
            for m in matches.prefix(60) {
                add(ns.substring(with: m.range))
            }
        }
        return found
    }

    private static let vbookPreludeJS: String = """
    if (typeof globalThis === "undefined") { var globalThis = this; }
    if (typeof window === "undefined") { var window = globalThis; }
    if (typeof self === "undefined") { var self = globalThis; }
    if (typeof crypto === "undefined" || !crypto.getRandomValues) {
        globalThis.crypto = {
            getRandomValues: function(typedArr) {
                if (!typedArr || typeof typedArr.length !== "number") return typedArr;
                var byteLen = typedArr.byteLength || typedArr.length;
                var bytes = __cryptoRandomBytes(byteLen);
                if (typedArr.buffer && typeof Uint8Array !== "undefined") {
                    var view = new Uint8Array(typedArr.buffer, typedArr.byteOffset || 0, typedArr.byteLength);
                    for (var i = 0; i < view.length && i < bytes.length; i++) view[i] = bytes[i] & 0xff;
                } else {
                    for (var j = 0; j < typedArr.length && j < bytes.length; j++) typedArr[j] = bytes[j];
                }
                return typedArr;
            }
        };
    }
    if (!String.prototype.replaceAll) {
        String.prototype.replaceAll = function(search, replacement) {
            if (search instanceof RegExp) return this.replace(search, replacement);
            return this.split(String(search)).join(String(replacement));
        };
    }
    if (typeof TextEncoder === "undefined") {
        function TextEncoder() { this.encoding = "utf-8"; }
        TextEncoder.prototype.encode = function(str) {
            var s = unescape(encodeURIComponent(String(str === undefined ? "" : str)));
            var out = new Uint8Array(s.length);
            for (var i = 0; i < s.length; i++) out[i] = s.charCodeAt(i) & 0xff;
            return out;
        };
        globalThis.TextEncoder = TextEncoder;
    }
    if (typeof TextDecoder === "undefined") {
        function TextDecoder(label) { this.encoding = String(label || "utf-8").toLowerCase(); }
        TextDecoder.prototype.decode = function(input) {
            if (!input) return "";
            var bytes = input instanceof Uint8Array
                ? input
                : (input.buffer ? new Uint8Array(input.buffer, input.byteOffset || 0, input.byteLength) : new Uint8Array(input));
            var chunks = [];
            for (var i = 0; i < bytes.length; i += 8192) {
                var sub = bytes.subarray ? bytes.subarray(i, Math.min(i + 8192, bytes.length)) : Array.prototype.slice.call(bytes, i, i + 8192);
                var arr = (typeof Array.from === "function") ? Array.from(sub) : Array.prototype.slice.call(sub);
                chunks.push(String.fromCharCode.apply(null, arr));
            }
            var latin1 = chunks.join("");
            if (this.encoding === "latin1" || this.encoding === "iso-8859-1") return latin1;
            return __decodeB64(__encodeB64Latin1(latin1), this.encoding || "utf-8");
        };
        globalThis.TextDecoder = TextDecoder;
    }
    if (typeof URLSearchParams === "undefined") {
        function URLSearchParams(init) {
            this._pairs = [];
            if (typeof init === "string") {
                var q = init.charAt(0) === "?" ? init.slice(1) : init;
                if (q) q.split("&").forEach(function(part) {
                    var idx = part.indexOf("=");
                    if (idx >= 0) this._pairs.push([decodeURIComponent(part.slice(0, idx).replace(/\\+/g, " ")), decodeURIComponent(part.slice(idx + 1).replace(/\\+/g, " "))]);
                    else if (part) this._pairs.push([decodeURIComponent(part.replace(/\\+/g, " ")), ""]);
                }, this);
            } else if (init && typeof init === "object") {
                for (var k in init) if (Object.prototype.hasOwnProperty.call(init, k)) this._pairs.push([String(k), String(init[k])]);
            }
        }
        URLSearchParams.prototype.append = function(k, v) { this._pairs.push([String(k), String(v)]); };
        URLSearchParams.prototype.set = function(k, v) {
            var sk = String(k), sv = String(v), replaced = false;
            this._pairs = this._pairs.filter(function(p) {
                if (p[0] === sk) { if (!replaced) { replaced = true; p[1] = sv; return true; } return false; }
                return true;
            });
            if (!replaced) this._pairs.push([sk, sv]);
        };
        URLSearchParams.prototype.get = function(k) {
            for (var i = 0; i < this._pairs.length; i++) if (this._pairs[i][0] === String(k)) return this._pairs[i][1];
            return null;
        };
        URLSearchParams.prototype.toString = function() {
            return this._pairs.map(function(p) { return encodeURIComponent(p[0]) + "=" + encodeURIComponent(p[1]); }).join("&");
        };
        URLSearchParams.prototype.toJSON = function() {
            return this.toString();
        };
    }
    var Json = {
        parse: function(str) {
            if (str && typeof str === "object") return str;
            try { return JSON.parse(String(str || "")); } catch (e) { return null; }
        },
        stringify: function(obj) {
            try { return JSON.stringify(obj); } catch (e) { return ""; }
        }
    };
    var Regexp = {
        find: function(str, pattern, group) {
            try {
                var m = String(str || "").match(new RegExp(pattern));
                if (!m) return "";
                var idx = (typeof group === "number") ? group : 0;
                return (m[idx] !== undefined && m[idx] !== null) ? String(m[idx]) : "";
            } catch (e) { return ""; }
        },
        findAll: function(str, pattern, group) {
            try {
                var re = new RegExp(pattern, "g");
                var out = [], m, s = String(str || ""), idx = (typeof group === "number") ? group : 0;
                while ((m = re.exec(s)) !== null) {
                    if (m[idx] !== undefined && m[idx] !== null) out.push(String(m[idx]));
                    if (m.index === re.lastIndex) re.lastIndex++;
                }
                return out;
            } catch (e) { return []; }
        },
        match: function(str, pattern) {
            try { return new RegExp(pattern).test(String(str || "")); } catch (e) { return false; }
        }
    };
    var Response = {
        success: function(data, data2) {
            return { __vbook_ok: true, data: data, data2: (data2 === undefined || data2 === null) ? null : String(data2) };
        },
        error: function(msg) {
            return { __vbook_ok: false, error: String(msg || "Unknown error") };
        }
    };
    var UserAgent = {
        system: function() { return __defaultUA; },
        android: function() { return "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36"; },
        chrome: function() { return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"; },
        ios: function() { return __defaultUA; }
    };
    var Console = { log: function() {}, d: function() {}, i: function() {}, w: function() {}, e: function() {}, error: function() {} };
    var Log = { log: function() {}, d: function() {}, i: function() {}, w: function() {}, e: function() {}, error: function() {} };
    var console = { log: function() {}, debug: function() {}, info: function() {}, warn: function() {}, error: function() {} };
    var localStorage = {
        getItem: function(k) { var v = __storeGet(String(k)); return v === null ? null : String(v); },
        setItem: function(k, v) { __storeSet(String(k), String(v)); },
        removeItem: function(k) { __storeRemove(String(k)); },
        clear: function() {}
    };
    var cacheStorage = localStorage;
    var localConfig = {
        getItem: function(k, fallback) {
            var v = localStorage.getItem("cfg." + k);
            return (v === null || v === undefined) ? (fallback !== undefined ? fallback : null) : v;
        }
    };
    var Cookie = {
        get: function(url) { return __cookieGet(String(url || __baseHost || "")); },
        getCookie: function(url) { return __cookieGet(String(url || __baseHost || "")); },
        set: function(a, b) {
            if (arguments.length >= 2) __cookieSet(String(a || __baseHost || ""), String(b || ""));
            else __cookieSet(String(__baseHost || ""), String(a || ""));
        },
        setCookie: function(a, b) {
            if (arguments.length >= 2) __cookieSet(String(a || __baseHost || ""), String(b || ""));
            else __cookieSet(String(__baseHost || ""), String(a || ""));
        }
    };
    var localCookie = {
        get: function(url) { return url ? Cookie.get(url) : (localStorage.getItem("__cookie") || Cookie.get(__baseHost) || ""); },
        getCookie: function(url) { return url ? Cookie.get(url) : (localStorage.getItem("__cookie") || Cookie.get(__baseHost) || ""); },
        set: function(a, b) {
            if (arguments.length >= 2) { Cookie.set(a, b); localStorage.setItem("__cookie", String(b || "")); }
            else { Cookie.set(__baseHost, a); localStorage.setItem("__cookie", String(a || "")); }
        },
        setCookie: function(a, b) {
            if (arguments.length >= 2) { Cookie.set(a, b); localStorage.setItem("__cookie", String(b || "")); }
            else { Cookie.set(__baseHost, a); localStorage.setItem("__cookie", String(a || "")); }
        }
    };
    function atob(s) { return __decodeB64(String(s || ""), "latin1"); }
    function btoa(s) { return __encodeB64Latin1(String(s || "")); }
    var Base64 = {
        encode: function(s) { return __encodeB64(String(s || "")); },
        decode: function(s, charset) { return __decodeB64(String(s || ""), charset || "utf-8"); }
    };
    var java = {
        lang: {
            String: function(v, charset) {
                var s = (v && typeof v === "object" && typeof v.__b64Bytes === "string")
                    ? __decodeB64(v.__b64Bytes, charset || "utf-8")
                    : String(v === undefined || v === null ? "" : v);
                return (this instanceof java.lang.String) ? new String(s) : s;
            }
        },
        util: {
            Base64: {
                getDecoder: function() {
                    return {
                        decode: function(s) { return { __b64Bytes: String(s || "") }; }
                    };
                },
                getUrlDecoder: function() {
                    return {
                        decode: function(s) { return { __b64Bytes: String(s || "") }; }
                    };
                },
                getEncoder: function() {
                    return {
                        encodeToString: function(v) {
                            if (v && typeof v === "object" && typeof v.__b64Bytes === "string") return v.__b64Bytes;
                            return __encodeB64(String(v || ""));
                        }
                    };
                }
            }
        }
    };
    var android = {
        util: {
            Base64: {
                DEFAULT: 0,
                NO_WRAP: 2,
                URL_SAFE: 8,
                decode: function(s) { return { __b64Bytes: String(s || "") }; },
                encodeToString: function(v) {
                    if (v && typeof v === "object" && typeof v.__b64Bytes === "string") return v.__b64Bytes;
                    return __encodeB64(String(v || ""));
                }
            }
        }
    };
    function sleep(ms) { __sleep(Number(ms || 0) | 0); }

    var Graphics = {
        createImage: function(b64) {
            var meta = __graphicsDecodeImage(String(b64 || ""));
            if (!meta || !meta.id) return null;
            return { _id: meta.id, width: Number(meta.width) || 0, height: Number(meta.height) || 0 };
        },
        createCanvas: function(width, height) {
            var _w = Math.max(1, Number(width) | 0);
            var _h = Math.max(1, Number(height) | 0);
            var _ops = [];
            function _renderB64() {
                return __graphicsRenderCanvas(_w, _h, JSON.stringify(_ops));
            }
            var _canvas = {
                width: _w,
                height: _h,
                drawImage: function(img) {
                    if (!img || !img._id) return this;
                    var sx = 0, sy = 0, sw = img.width, sh = img.height, dx = 0, dy = 0, dw = img.width, dh = img.height;
                    if (arguments.length === 3) {
                        dx = Number(arguments[1]) || 0;
                        dy = Number(arguments[2]) || 0;
                    } else if (arguments.length === 5) {
                        dx = Number(arguments[1]) || 0;
                        dy = Number(arguments[2]) || 0;
                        dw = Number(arguments[3]) || 0;
                        dh = Number(arguments[4]) || 0;
                    } else if (arguments.length >= 9) {
                        sx = Number(arguments[1]) || 0;
                        sy = Number(arguments[2]) || 0;
                        sw = Number(arguments[3]) || 0;
                        sh = Number(arguments[4]) || 0;
                        dx = Number(arguments[5]) || 0;
                        dy = Number(arguments[6]) || 0;
                        dw = Number(arguments[7]) || 0;
                        dh = Number(arguments[8]) || 0;
                    }
                    _ops.push([img._id, sx, sy, sw, sh, dx, dy, dw, dh]);
                    return this;
                },
                fillRect: function() { return this; },
                clearRect: function() { return this; },
                getContext: function() { return _canvas; },
                capture: _renderB64,
                encode: _renderB64,
                toBase64: _renderB64,
                toDataURL: function(mime) {
                    var b64 = _renderB64();
                    return b64 ? ("data:" + (mime || "image/png") + ";base64," + b64) : "";
                }
            };
            return _canvas;
        }
    };

    var __vbookNullSafeDOM = false;
    function __vbookEmptyElement() {
        return __vbookNullSafeDOM ? "" : null;
    }

    if (!Array.prototype.size) {
        Object.defineProperty(Array.prototype, "size", {
            value: function() { return this.length; },
            enumerable: false, writable: true, configurable: true
        });
    }
    if (!Array.prototype.get) {
        Object.defineProperty(Array.prototype, "get", {
            value: function(i) { return (i >= 0 && i < this.length) ? this[i] : __vbookEmptyElement(); },
            enumerable: false, writable: true, configurable: true
        });
    }
    if (!Array.prototype.isEmpty) {
        Object.defineProperty(Array.prototype, "isEmpty", {
            value: function() { return this.length === 0; },
            enumerable: false, writable: true, configurable: true
        });
    }

    function __VElement(id) {
        Object.defineProperty(this, "_id", { value: id | 0, enumerable: false, writable: true, configurable: true });
    }
    __VElement.prototype.text = function() { return this._id ? __htmlText(this._id) : ""; };
    __VElement.prototype.ownText = function() { return this._id ? __htmlOwnText(this._id) : ""; };
    __VElement.prototype.title = function() {
        var t = this.select("title");
        return t.size() > 0 ? t._list[0].text() : "";
    };
    __VElement.prototype.body = function() {
        var b = this.select("body");
        return b.size() > 0 ? b._list[0] : this;
    };
    __VElement.prototype.head = function() {
        var h = this.select("head");
        return h.size() > 0 ? h._list[0] : this;
    };
    __VElement.prototype.textNodes = function() {
        if (!this._id) return [];
        var arr = __htmlTextNodes(this._id) || [];
        var out = [];
        for (var i = 0; i < arr.length; i++) {
            (function(raw) {
                out.push({
                    text: function() { return String(raw).replace(/\\s+/g, " ").trim(); },
                    getWholeText: function() { return String(raw); },
                    isBlank: function() { return String(raw).trim().length === 0; },
                    toString: function() { return String(raw); }
                });
            })(arr[i]);
        }
        return out;
    };
    __VElement.prototype.data = function() { return this._id ? __htmlData(this._id) : ""; };
    __VElement.prototype.tagName = function() { return this._id ? __htmlTagName(this._id) : ""; };
    __VElement.prototype.nodeName = __VElement.prototype.tagName;
    __VElement.prototype.className = function() { return this.attr("class"); };
    __VElement.prototype.id = function() { return this.attr("id"); };
    __VElement.prototype.html = function() { return this._id ? __htmlInner(this._id) : ""; };
    __VElement.prototype.outerHtml = function() { return this._id ? __htmlOuter(this._id) : ""; };
    __VElement.prototype.attr = function(name, value) {
        if (arguments.length >= 2) {
            if (this._id) __htmlSetAttr(this._id, String(name || ""), String(value === undefined || value === null ? "" : value));
            return this;
        }
        return this._id ? __htmlAttr(this._id, String(name || "")) : "";
    };
    __VElement.prototype.absUrl = function(name) {
        if (!this._id || !name) return "";
        return __htmlAttr(this._id, "abs:" + String(name)) || __htmlAttr(this._id, String(name));
    };
    __VElement.prototype.removeAttr = function(name) {
        if (this._id && name) __htmlRemoveAttr(this._id, String(name));
        return this;
    };
    __VElement.prototype.hasAttr = function(name) { return this._id ? !!__htmlHasAttr(this._id, String(name || "")) : false; };
    __VElement.prototype.hasClass = function(cls) {
        var c = this.attr("class");
        if (!c || !cls) return false;
        return (" " + c.replace(/\\s+/g, " ") + " ").indexOf(" " + String(cls).trim() + " ") >= 0;
    };
    __VElement.prototype.addClass = function(cls) {
        if (cls && !this.hasClass(cls)) {
            var cur = this.attr("class").trim();
            this.attr("class", cur ? (cur + " " + String(cls).trim()) : String(cls).trim());
        }
        return this;
    };
    __VElement.prototype.removeClass = function(cls) {
        if (!cls) return this;
        var target = String(cls).trim();
        var parts = this.attr("class").split(/\\s+/).filter(function(p) { return p && p !== target; });
        this.attr("class", parts.join(" "));
        return this;
    };
    __VElement.prototype.is = function(sel) { return (this._id && sel) ? !!__htmlMatches(this._id, String(sel)) : false; };
    __VElement.prototype.val = function(v) {
        if (arguments.length >= 1) return this.attr("value", v);
        return this.attr("value");
    };
    __VElement.prototype.attributes = function() { return this._id ? __htmlAttrs(this._id) : {}; };
    __VElement.prototype.remove = function() { if (this._id) __htmlRemove(this._id); return this; };
    __VElement.prototype.clone = function() { return this._id ? new __VElement(__htmlClone(this._id)) : new __VElement(0); };
    __VElement.prototype.parent = function() {
        var pid = this._id ? __htmlParent(this._id) : 0;
        return pid ? new __VElement(pid) : __vbookEmptyElement();
    };
    __VElement.prototype.parents = function() {
        var out = [], cur = this._id ? __htmlParent(this._id) : 0;
        while (cur) {
            out.push(new __VElement(cur));
            cur = __htmlParent(cur);
        }
        return new __VElements(out);
    };
    __VElement.prototype.closest = function(sel) {
        if (!sel) return __vbookEmptyElement();
        var cur = this;
        while (cur && cur._id) {
            if (cur.is(sel)) return cur;
            var pid = __htmlParent(cur._id);
            cur = pid ? new __VElement(pid) : null;
        }
        return __vbookEmptyElement();
    };
    __VElement.prototype.children = function() {
        if (!this._id) return new __VElements([]);
        var ids = __htmlChildren(this._id);
        var arr = [];
        for (var i = 0; i < ids.length; i++) arr.push(new __VElement(ids[i]));
        return new __VElements(arr);
    };
    __VElement.prototype.child = function(i) { return this.children().get(i); };
    __VElement.prototype.childrenSize = function() { return this._id ? __htmlChildren(this._id).length : 0; };
    __VElement.prototype.siblingElements = function() {
        var p = this._id ? __htmlParent(this._id) : 0;
        if (!p) return new __VElements([]);
        var ids = __htmlChildren(p), out = [];
        for (var i = 0; i < ids.length; i++) {
            if (ids[i] !== this._id) out.push(new __VElement(ids[i]));
        }
        return new __VElements(out);
    };
    __VElement.prototype.elementSiblingIndex = function() {
        var p = this._id ? __htmlParent(this._id) : 0;
        if (!p) return 0;
        var ids = __htmlChildren(p);
        for (var i = 0; i < ids.length; i++) if (ids[i] === this._id) return i;
        return 0;
    };
    __VElement.prototype.nextElementSibling = function() {
        var nid = this._id ? __htmlNext(this._id) : 0;
        return nid ? new __VElement(nid) : __vbookEmptyElement();
    };
    __VElement.prototype.previousElementSibling = function() {
        var pid = this._id ? __htmlPrev(this._id) : 0;
        return pid ? new __VElement(pid) : __vbookEmptyElement();
    };
    __VElement.prototype.next = __VElement.prototype.nextElementSibling;
    __VElement.prototype.prev = __VElement.prototype.previousElementSibling;
    __VElement.prototype.select = function(sel) {
        if (!this._id) return new __VElements([]);
        var ids = __htmlSelect(this._id, String(sel || ""));
        var arr = [];
        for (var i = 0; i < ids.length; i++) arr.push(new __VElement(ids[i]));
        return new __VElements(arr);
    };
    __VElement.prototype.selectFirst = function(sel) {
        var list = this.select(sel);
        return list.size() > 0 ? list._list[0] : __vbookEmptyElement();
    };
    __VElement.prototype.getElementById = function(id) {
        return id ? this.selectFirst("#" + String(id)) : __vbookEmptyElement();
    };
    __VElement.prototype.getElementsByTag = function(tag) {
        return tag ? this.select(String(tag)) : new __VElements([]);
    };
    __VElement.prototype.getElementsByClass = function(cls) {
        if (!cls) return new __VElements([]);
        var parts = String(cls).trim().split(/\\s+/).filter(Boolean);
        return parts.length ? this.select("." + parts.join(".")) : new __VElements([]);
    };
    __VElement.prototype.getElementsByAttribute = function(attr) {
        return attr ? this.select("[" + String(attr) + "]") : new __VElements([]);
    };
    __VElement.prototype.first = function() { return this._id ? this : __vbookEmptyElement(); };
    __VElement.prototype.last = function() { return this._id ? this : __vbookEmptyElement(); };
    __VElement.prototype.eq = function(i) { return (i === 0 && this._id) ? new __VElements([this]) : new __VElements([]); };
    __VElement.prototype.isEmpty = function() { return !this._id; };
    __VElement.prototype.toString = function() { return this.html(); };
    __VElement.prototype.toJSON = function() { return this.outerHtml(); };

    function __VElements(list) {
        var arr = list || [];
        Object.defineProperty(this, "_list", { value: arr, enumerable: false, writable: true, configurable: true });
        Object.defineProperty(this, "length", { value: arr.length, enumerable: false, writable: true, configurable: true });
        for (var i = 0; i < arr.length; i++) {
            this[i] = arr[i];
        }
    }
    __VElements.prototype.size = function() { return this._list.length; };
    __VElements.prototype.isEmpty = function() { return this._list.length === 0; };
    __VElements.prototype.toArray = function() { return this._list.slice(); };
    __VElements.prototype.slice = function(start, end) { return new __VElements(this._list.slice(start, end)); };
    __VElements.prototype.get = function(i) {
        var idx = Number(i);
        return (idx >= 0 && idx < this._list.length) ? this._list[idx] : __vbookEmptyElement();
    };
    __VElements.prototype.eq = function(i) {
        var idx = i < 0 ? (this._list.length + i) : i;
        return (idx >= 0 && idx < this._list.length) ? new __VElements([this._list[idx]]) : new __VElements([]);
    };
    __VElements.prototype.first = function() { return this._list.length > 0 ? this._list[0] : __vbookEmptyElement(); };
    __VElements.prototype.last = function() { return this._list.length > 0 ? this._list[this._list.length - 1] : __vbookEmptyElement(); };
    __VElements.prototype.forEach = function(cb) {
        for (var i = 0; i < this._list.length; i++) cb(this._list[i], i, this._list);
    };
    __VElements.prototype.each = function(cb) {
        for (var i = 0; i < this._list.length; i++) {
            if (cb.call(this._list[i], i, this._list[i]) === false) break;
        }
        return this;
    };
    __VElements.prototype.eachText = function() {
        var out = [];
        for (var i = 0; i < this._list.length; i++) {
            var t = this._list[i].text();
            if (t) out.push(t);
        }
        return out;
    };
    __VElements.prototype.eachAttr = function(name) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) {
            if (this._list[i].hasAttr(name)) out.push(this._list[i].attr(name));
        }
        return out;
    };
    __VElements.prototype.filter = function(pred) {
        var out = [];
        if (typeof pred === "function") {
            for (var i = 0; i < this._list.length; i++) {
                if (pred(this._list[i], i)) out.push(this._list[i]);
            }
        } else if (typeof pred === "string") {
            for (var j = 0; j < this._list.length; j++) {
                if (this._list[j].is(pred) || this._list[j].select(pred).size() > 0) out.push(this._list[j]);
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.not = function(sel) {
        var out = [];
        if (typeof sel === "function") {
            for (var i = 0; i < this._list.length; i++) {
                if (!sel(this._list[i], i)) out.push(this._list[i]);
            }
        } else if (typeof sel === "string" && sel) {
            for (var j = 0; j < this._list.length; j++) {
                if (!this._list[j].is(sel)) out.push(this._list[j]);
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.is = function(sel) {
        if (!sel) return false;
        for (var i = 0; i < this._list.length; i++) {
            if (this._list[i].is(sel)) return true;
        }
        return false;
    };
    __VElements.prototype.next = function(sel) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) {
            var nid = this._list[i]._id ? __htmlNext(this._list[i]._id) : 0;
            if (nid) {
                var nEl = new __VElement(nid);
                if (!sel || nEl.is(sel)) out.push(nEl);
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.prev = function(sel) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) {
            var pid = this._list[i]._id ? __htmlPrev(this._list[i]._id) : 0;
            if (pid) {
                var pEl = new __VElement(pid);
                if (!sel || pEl.is(sel)) out.push(pEl);
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.parents = function() {
        var out = [], seen = {};
        for (var i = 0; i < this._list.length; i++) {
            var ps = this._list[i].parents();
            for (var j = 0; j < ps._list.length; j++) {
                var id = ps._list[j]._id;
                if (id && !seen[id]) { seen[id] = true; out.push(ps._list[j]); }
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.children = function() {
        var out = [], seen = {};
        for (var i = 0; i < this._list.length; i++) {
            var cs = this._list[i].children();
            for (var j = 0; j < cs._list.length; j++) {
                var id = cs._list[j]._id;
                if (id && !seen[id]) { seen[id] = true; out.push(cs._list[j]); }
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.map = function(cb) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) out.push(cb(this._list[i], i));
        return out;
    };
    if (typeof Symbol !== "undefined" && Symbol.iterator) {
        __VElements.prototype[Symbol.iterator] = function() {
            var idx = 0, arr = this._list;
            return {
                next: function() {
                    return idx < arr.length ? { value: arr[idx++], done: false } : { done: true };
                }
            };
        };
    }
    __VElements.prototype.text = function() {
        var parts = [];
        for (var i = 0; i < this._list.length; i++) {
            var t = this._list[i].text();
            if (t) parts.push(t);
        }
        return parts.join(" ");
    };
    __VElements.prototype.ownText = function() {
        var parts = [];
        for (var i = 0; i < this._list.length; i++) {
            var t = this._list[i].ownText();
            if (t) parts.push(t);
        }
        return parts.join(" ");
    };
    __VElements.prototype.html = function() {
        var parts = [];
        for (var i = 0; i < this._list.length; i++) parts.push(this._list[i].html());
        return parts.join("");
    };
    __VElements.prototype.outerHtml = function() {
        var parts = [];
        for (var i = 0; i < this._list.length; i++) parts.push(this._list[i].outerHtml());
        return parts.join("");
    };
    __VElements.prototype.attr = function(name, value) {
        if (arguments.length >= 2) {
            for (var k = 0; k < this._list.length; k++) this._list[k].attr(name, value);
            return this;
        }
        for (var i = 0; i < this._list.length; i++) {
            var v = this._list[i].attr(name);
            if (v) return v;
        }
        return "";
    };
    __VElements.prototype.hasAttr = function(name) {
        for (var i = 0; i < this._list.length; i++) {
            if (this._list[i].hasAttr(name)) return true;
        }
        return false;
    };
    __VElements.prototype.hasClass = function(cls) {
        for (var i = 0; i < this._list.length; i++) {
            if (this._list[i].hasClass(cls)) return true;
        }
        return false;
    };
    __VElements.prototype.remove = function() {
        for (var i = 0; i < this._list.length; i++) this._list[i].remove();
        return this;
    };
    __VElements.prototype.clone = function() {
        var out = [];
        for (var i = 0; i < this._list.length; i++) out.push(this._list[i].clone());
        return new __VElements(out);
    };
    __VElements.prototype.select = function(sel) {
        var out = [], seen = {};
        for (var i = 0; i < this._list.length; i++) {
            var sub = this._list[i].select(sel);
            for (var j = 0; j < sub._list.length; j++) {
                var id = sub._list[j]._id;
                if (!id || !seen[id]) {
                    if (id) seen[id] = true;
                    out.push(sub._list[j]);
                }
            }
        }
        return new __VElements(out);
    };
    __VElements.prototype.selectFirst = function(sel) {
        var list = this.select(sel);
        return list.size() > 0 ? list._list[0] : __vbookEmptyElement();
    };
    __VElements.prototype.toString = function() {
        return this.outerHtml();
    };
    __VElements.prototype.toJSON = function() {
        return this._list.map(function(e) { return e.outerHtml(); });
    };
    (function(protos) {
        for (var p = 0; p < protos.length; p++) {
            var proto = protos[p];
            var names = Object.getOwnPropertyNames(proto);
            for (var n = 0; n < names.length; n++) {
                var desc = Object.getOwnPropertyDescriptor(proto, names[n]);
                if (desc && desc.enumerable) {
                    desc.enumerable = false;
                    Object.defineProperty(proto, names[n], desc);
                }
            }
        }
    })([__VElement.prototype, __VElements.prototype]);

    var __installedStringDOMShims = [];
    function __setVBookNullSafeDOM(enabled) {
        __vbookNullSafeDOM = !!enabled;
        if (enabled) {
            var stringShims = {
                attr: function() { return ""; },
                absUrl: function() { return ""; },
                text: function() { return String(this); },
                ownText: function() { return String(this); },
                html: function() { return String(this); },
                outerHtml: function() { return String(this); },
                data: function() { return String(this); },
                val: function() { return ""; },
                tagName: function() { return ""; },
                className: function() { return ""; },
                hasAttr: function() { return false; },
                hasClass: function() { return false; },
                is: function() { return false; },
                select: function() { return new __VElements([]); },
                selectFirst: function() { return ""; },
                children: function() { return new __VElements([]); },
                parent: function() { return ""; },
                nextElementSibling: function() { return ""; },
                previousElementSibling: function() { return ""; },
                next: function() { return ""; },
                prev: function() { return ""; },
                first: function() { return ""; },
                last: function() { return ""; },
                remove: function() { return this; },
                clone: function() { return this; }
            };
            for (var k in stringShims) {
                if (Object.prototype.hasOwnProperty.call(stringShims, k) && !(k in String.prototype)) {
                    Object.defineProperty(String.prototype, k, {
                        value: stringShims[k],
                        enumerable: false, writable: true, configurable: true
                    });
                    __installedStringDOMShims.push(k);
                }
            }
        } else {
            while (__installedStringDOMShims.length > 0) {
                var key = __installedStringDOMShims.pop();
                try { delete String.prototype[key]; } catch (e) {}
            }
        }
    }

    var Html = {
        parse: function(str, baseUrl) {
            if (str instanceof __VElement) return str;
            if (str && typeof str === "object" && typeof str.html === "function" && typeof str.status === "number") {
                return str.html();
            }
            return new __VElement(__htmlParse(String(str || ""), String(baseUrl || __baseHost || "")));
        },
        clean: function(str, tags) {
            var allowed = "";
            if (Array.isArray(tags)) allowed = tags.join(",");
            else if (typeof tags === "string") allowed = tags;
            return __htmlClean(String(str || ""), allowed);
        }
    };
    var Jsoup = Html;

    var Engine = {
        newBrowser: function() {
            var _doc = new __VElement(0);
            var _html = "";
            var _url = "";
            var _urls = [];
            var _sid = "";
            var _ua = "";
            var _extraHeaders = {};
            function _mergeUrls(arr) {
                if (!Array.isArray(arr)) return;
                for (var i = 0; i < arr.length; i++) {
                    if (arr[i] && _urls.indexOf(arr[i]) === -1) _urls.push(arr[i]);
                }
            }
            return {
                setUserAgent: function(ua) { _ua = String(ua || ""); return this; },
                setHeaders: function(h) { if (h && typeof h === "object") _extraHeaders = h; return this; },
                setExtraHeaders: function(h) { if (h && typeof h === "object") _extraHeaders = h; return this; },
                setCookie: function(a, b) {
                    if (arguments.length >= 2) Cookie.set(a, b);
                    else Cookie.set(_url || __baseHost, a);
                    return this;
                },
                getCookie: function(u) { return Cookie.get(u || _url || __baseHost); },
                block: function() { return this; },
                urls: function() { return _urls.slice(); },
                launch: function(url, timeout) {
                    if (_sid) { __nativeBrowserClose(_sid); _sid = ""; }
                    _url = String(url || "");
                    var rawJSON = __nativeBrowserLaunch(_url, Number(timeout || 7000), _ua);
                    var res = {};
                    try { res = JSON.parse(rawJSON); } catch (e) {}
                    _sid = (res && res.sessionID) ? String(res.sessionID) : "";
                    if (res && res.ok) {
                        _url = res.url || _url;
                        _html = res.html || "";
                        _urls = Array.isArray(res.urls) ? res.urls.slice() : [];
                        _doc = Html.parse(_html, _url);
                    } else if (_url && _url.toLowerCase() !== "about:blank") {
                        var hdrs = { "Accept": "text/html,application/xhtml+xml,application/json,*/*" };
                        for (var hk in _extraHeaders) if (Object.prototype.hasOwnProperty.call(_extraHeaders, hk)) hdrs[hk] = _extraHeaders[hk];
                        var fallback = fetch(_url, { method: "GET", headers: hdrs, timeout: timeout || 6500 });
                        _url = fallback.url || _url;
                        _html = fallback.text("utf-8") || "";
                        _urls = [];
                        _doc = Html.parse(_html, _url);
                    }
                    return _doc;
                },
                launchAsync: function(url) { this.launch(url, 7000); return this; },
                loadHtml: function(a, b, c) {
                    if (_sid) { __nativeBrowserClose(_sid); _sid = ""; }
                    var htmlArg = String(a || "");
                    var baseArg = "";
                    var timeoutArg = 5000;
                    if (typeof b === "number") {
                        timeoutArg = b;
                    } else if (typeof b === "string") {
                        if (/^https?:\\/\\/[^\\s<>]+$/i.test(htmlArg.trim()) && b.indexOf("<") >= 0) {
                            baseArg = htmlArg.trim();
                            htmlArg = b;
                        } else {
                            baseArg = b;
                        }
                        if (typeof c === "number") timeoutArg = c;
                    }
                    _html = htmlArg;
                    _url = String(baseArg || _url || __baseHost || "");
                    _doc = Html.parse(_html, _url);
                    try {
                        var rawJSON = __nativeBrowserLoadHtml(_html, _url, Number(timeoutArg || 5000), _ua);
                        var res = {};
                        try { res = JSON.parse(rawJSON); } catch (e) {}
                        _sid = (res && res.sessionID) ? String(res.sessionID) : "";
                        if (res && res.ok) {
                            if (res.url) _url = res.url;
                            if (res.html) {
                                _html = res.html;
                                _doc = Html.parse(_html, _url);
                            }
                            _mergeUrls(res.urls);
                        }
                    } catch (e) {}
                    return _doc;
                },
                callJs: function(script, wait) {
                    if (!_sid) {
                        this.loadHtml(_html || "<!DOCTYPE html><html><body></body></html>", _url || __baseHost, 2500);
                        if (!_sid) return _doc;
                    }
                    var rawJSON = __nativeBrowserEval(_sid, String(script || ""), Number(wait || 600));
                    var res = {};
                    try { res = JSON.parse(rawJSON); } catch (e) {}
                    if (res && res.ok) {
                        if (res.url) _url = res.url;
                        if (res.html) {
                            _html = res.html;
                            _doc = Html.parse(_html, _url);
                        }
                        _mergeUrls(res.urls);
                        if (typeof res.result === "string" && res.result.length > 0) {
                            return Html.parse(res.result, _url);
                        }
                    }
                    return _doc;
                },
                getVariable: function(key) {
                    if (!_sid || !key) return "";
                    return __nativeBrowserGetVar(_sid, String(key));
                },
                waitUrl: function(pattern, timeout) {
                    if (!pattern) return _urls[0] || "";
                    var rx = null;
                    try { rx = new RegExp(String(pattern), "i"); } catch (e) {}
                    function _findMatch() {
                        for (var i = 0; i < _urls.length; i++) {
                            if (rx ? rx.test(_urls[i]) : (_urls[i].indexOf(String(pattern)) >= 0)) return _urls[i];
                        }
                        return "";
                    }
                    var hit = _findMatch();
                    if (hit) return hit;
                    var pollRounds = _sid ? Math.min(4, Math.max(1, Math.floor(Number(timeout || 1800) / 450))) : 0;
                    for (var r = 0; r < pollRounds; r++) {
                        var rawJSON = __nativeBrowserEval(_sid, "window.__meineNetUrls || []", 450);
                        try {
                            var res = JSON.parse(rawJSON);
                            if (res && res.ok) _mergeUrls(res.urls);
                        } catch (e) {}
                        hit = _findMatch();
                        if (hit) return hit;
                    }
                    return "";
                },
                html: function(timeout) {
                    if (_sid && typeof timeout === "number" && timeout > 0) {
                        var rawJSON = __nativeBrowserEval(_sid, "", Number(timeout));
                        try {
                            var res = JSON.parse(rawJSON);
                            if (res && res.ok && res.html) {
                                if (res.url) _url = res.url;
                                _html = res.html;
                                _doc = Html.parse(_html, _url);
                                _mergeUrls(res.urls);
                            }
                        } catch (e) {}
                    }
                    return _doc;
                },
                dom: function(timeout) { return this.html(timeout); },
                text: function() { return _html; },
                close: function() {
                    if (_sid) {
                        __nativeBrowserClose(_sid);
                        _sid = "";
                    }
                }
            };
        }
    };

    function __wrapNativeFetchResponse(rawJSON, reqUrl, opts) {
        var res = JSON.parse(rawJSON);
        var resolvedPageUrl = res.url || String(reqUrl || "");
        var _decodedByCharset = Object.create(null);
        function _decodeText(charset) {
            var cs = charset || res.detectedCharset || "auto";
            if (!Object.prototype.hasOwnProperty.call(_decodedByCharset, cs)) {
                _decodedByCharset[cs] = __decodeB64(res.bodyBase64 || "", cs);
            }
            return _decodedByCharset[cs];
        }
        return {
            ok: !!res.ok,
            status: res.status || 0,
            statusText: res.statusText || "",
            url: resolvedPageUrl,
            headers: res.headers || {},
            request: { url: String(reqUrl || ""), headers: (opts && opts.headers) || {} },
            header: function(k) {
                var lk = String(k || "").toLowerCase();
                return (res.headers && res.headers[lk]) ? String(res.headers[lk]) : "";
            },
            base64: function() { return res.bodyBase64 || ""; },
            text: function(charset) { return _decodeText(charset); },
            string: function(charset) { return _decodeText(charset); },
            json: function() { return JSON.parse(_decodeText(res.detectedCharset || "auto")); },
            html: function(charset) { return Html.parse(_decodeText(charset), resolvedPageUrl); },
            dom: function(charset) { return Html.parse(_decodeText(charset), resolvedPageUrl); }
        };
    }

    function fetch(url, options) {
        var opts = options || {};
        var rawJSON = __nativeFetch(String(url || ""), JSON.stringify(opts));
        return __wrapNativeFetchResponse(rawJSON, url, opts);
    }

    function fetchAll(urls, options) {
        if (!Array.isArray(urls) || urls.length === 0) return [];
        var opts = options || {};
        var cleanUrls = [];
        for (var i = 0; i < urls.length; i++) cleanUrls.push(String(urls[i] || ""));
        var rawList = __nativeFetchAll(JSON.stringify(cleanUrls), JSON.stringify(opts));
        var out = [];
        for (var j = 0; j < rawList.length; j++) {
            out.push(__wrapNativeFetchResponse(rawList[j], cleanUrls[j], opts));
        }
        return out;
    }

    var AppCrypto = {
        resolveStreamfree: function(sfurl, pageUrl) {
            return __vbookResolveStreamfree(String(sfurl || ""), String(pageUrl || ""));
        },
        aesDecrypt: function(passphrase, payload) {
            return __vbookCryptoJSAesDecrypt(String(passphrase || ""), String(payload || ""));
        }
    };

    function __HttpReq(method, url) {
        this._method = String(method || "GET").toUpperCase();
        this._url = url;
        this._headers = {};
        this._queries = {};
        this._params = {};
        this._body = undefined;
        this._timeout = 6500;
    }
    __HttpReq.prototype.method = function(m) { this._method = String(m || "GET").toUpperCase(); return this; };
    __HttpReq.prototype.header = function(k, v) { if (k) this._headers[k] = v; return this; };
    __HttpReq.prototype.headers = function(h) {
        if (h && typeof h === "object") { for (var k in h) if (Object.prototype.hasOwnProperty.call(h, k)) this._headers[k] = h[k]; }
        return this;
    };
    __HttpReq.prototype.params = function(q) {
        if (q && typeof q === "object") { for (var k in q) if (Object.prototype.hasOwnProperty.call(q, k)) this._params[k] = q[k]; }
        return this;
    };
    __HttpReq.prototype.queries = function(q) {
        if (q && typeof q === "object") { for (var k in q) if (Object.prototype.hasOwnProperty.call(q, k)) this._queries[k] = q[k]; }
        return this;
    };
    __HttpReq.prototype.body = function(b) { this._body = b; return this; };
    __HttpReq.prototype.timeout = function(t) { this._timeout = t || 6500; return this; };
    __HttpReq.prototype._exec = function() {
        var isGetLike = (this._method === "GET" || this._method === "HEAD");
        var mergedQueries = {};
        for (var k in this._queries) mergedQueries[k] = this._queries[k];
        var postBody = this._body;
        var isFormParams = false;
        if (isGetLike) {
            for (var p in this._params) {
                if (mergedQueries[p] === undefined) mergedQueries[p] = this._params[p];
            }
        } else if (postBody === undefined && this._params && Object.keys(this._params).length > 0) {
            postBody = this._params;
            isFormParams = true;
        }
        return fetch(this._url, { method: this._method, headers: this._headers, queries: mergedQueries, body: postBody, isFormParams: isFormParams, timeout: this._timeout });
    };
    __HttpReq.prototype.exec = function() { return this._exec(); };
    __HttpReq.prototype.string = function(charset) { return this._exec().text(charset); };
    __HttpReq.prototype.text = function(charset) { return this._exec().text(charset); };
    __HttpReq.prototype.html = function(charset) { return this._exec().html(charset); };
    __HttpReq.prototype.json = function() { return this._exec().json(); };

    var Http = {
        get: function(url) { return new __HttpReq("GET", url); },
        post: function(url) { return new __HttpReq("POST", url); },
        request: function(url) { return new __HttpReq("GET", url); }
    };

    function __serializeResult(val) {
        try { return JSON.stringify(val); } catch (e) { return JSON.stringify({ __vbook_ok: false, error: String(e) }); }
    }
    """
}

// MARK: - High-Level vBook Upstream Adapter (Catalog, Search, Detail, Chapters, Video/Audio Tracks)

actor VBookHomeTabCache {
    static let shared = VBookHomeTabCache()
    private struct Entry {
        let tabs: [JSONValue]
        let expiresAt: Date
    }
    private struct GenreEntry {
        let genres: [SourceGenre]
        let expiresAt: Date
    }
    private var cache: [String: Entry] = [:]
    private var genreCache: [String: GenreEntry] = [:]
    private var cursors: [String: String] = [:]

    func tabs(for cacheKey: String) -> [JSONValue]? {
        guard let hit = cache[cacheKey] else { return nil }
        if Date() >= hit.expiresAt {
            cache.removeValue(forKey: cacheKey)
            return nil
        }
        return hit.tabs
    }

    func store(_ tabs: [JSONValue], for cacheKey: String) {
        cache[cacheKey] = Entry(tabs: tabs, expiresAt: Date().addingTimeInterval(600))
    }

    func cachedGenres(for cacheKey: String) -> [SourceGenre]? {
        guard let hit = genreCache[cacheKey] else { return nil }
        if Date() >= hit.expiresAt {
            genreCache.removeValue(forKey: cacheKey)
            return nil
        }
        return hit.genres
    }

    func storeGenres(_ genres: [SourceGenre], for cacheKey: String) {
        genreCache[cacheKey] = GenreEntry(genres: genres, expiresAt: Date().addingTimeInterval(600))
    }

    func cursor(cacheKey: String, scope: String, page: Int) -> String? {
        cursors["\(cacheKey)|\(scope)|\(page)"]
    }

    func storeCursor(_ token: String?, cacheKey: String, scope: String, page: Int) {
        guard let token, !token.isEmpty else { return }
        if cursors.count >= 400 { cursors.removeAll() }
        cursors["\(cacheKey)|\(scope)|\(page)"] = token
    }

    func invalidate(pluginID: String) {
        cache = cache.filter { !$0.key.hasPrefix(pluginID) }
        genreCache = genreCache.filter { !$0.key.hasPrefix(pluginID) }
        cursors = cursors.filter { !$0.key.hasPrefix(pluginID) }
    }

    func clearAll() {
        cache.removeAll()
        genreCache.removeAll()
        cursors.removeAll()
    }
}

enum VBookUpstreamEngine {
    private static let detailDiagnosticLock = NSLock()
    private static var _lastDetailDiagnostic: String?

    private static func recordDetailDiagnostic(_ msg: String) {
        let trimmed = msg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        detailDiagnosticLock.lock()
        _lastDetailDiagnostic = trimmed
        detailDiagnosticLock.unlock()
    }

    static func clearDetailDiagnostic() {
        detailDiagnosticLock.lock()
        _lastDetailDiagnostic = nil
        detailDiagnosticLock.unlock()
    }

    static func takeLastDetailDiagnostic() -> String? {
        detailDiagnosticLock.lock()
        let val = _lastDetailDiagnostic
        _lastDetailDiagnostic = nil
        detailDiagnosticLock.unlock()
        return val
    }

    private static let comicPageDiagnosticLock = NSLock()
    private static var _lastComicPageDiagnostic: String?

    static func recordComicPageDiagnostic(_ msg: String?) {
        let trimmed = msg?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return }
        comicPageDiagnosticLock.lock()
        _lastComicPageDiagnostic = trimmed
        comicPageDiagnosticLock.unlock()
    }

    static func clearComicPageDiagnostic() {
        comicPageDiagnosticLock.lock()
        _lastComicPageDiagnostic = nil
        comicPageDiagnosticLock.unlock()
    }

    static func takeLastComicPageDiagnostic() -> String? {
        comicPageDiagnosticLock.lock()
        let val = _lastComicPageDiagnostic
        _lastComicPageDiagnostic = nil
        comicPageDiagnosticLock.unlock()
        return val
    }

    private static func isBogusChapterHref(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        return trimmed.isEmpty
            || lower == "#"
            || lower.hasPrefix("javascript:")
            || lower.hasPrefix("mailto:")
            || lower.hasPrefix("tel:")
            || lower.hasPrefix("about:")
            || lower.hasPrefix("blob:")
    }

    /// Rejects bogus schemes, bare `#`, trailing `#`, empty-fragment self-URLs (`bookURL` / `bookURL#`),
    /// and comment fragments for comic TOC entries, while keeping non-empty fragments (e.g. `bookURL#chapter-1`).
    static func shouldRejectComicChapterURL(_ resolvedURL: String, bookURL: String) -> Bool {
        let trimmed = resolvedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = trimmed.lowercased()
        if isBogusChapterHref(trimmed) || lower.hasPrefix("#") || lower.hasSuffix("#") {
            return true
        }
        let normBook = LiveMangaSourceEngine.normalizedChapterComparisonURL(bookURL)
        let normCandidate = LiveMangaSourceEngine.normalizedChapterComparisonURL(trimmed)
        if !normBook.isEmpty && normCandidate == normBook {
            if let hashIdx = trimmed.firstIndex(of: "#") {
                let fragment = String(trimmed[trimmed.index(after: hashIdx)...])
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if fragment.isEmpty {
                    return true
                }
                let lowerFrag = fragment.lowercased()
                if lowerFrag.contains("comment")
                    || lowerFrag.contains("cmt")
                    || lowerFrag.contains("respond")
                    || lowerFrag.contains("binhluan")
                    || lowerFrag.contains("disqus") {
                    return true
                }
                return false
            }
            return true
        }
        return false
    }

    private static func resolveVBookTOCRowURL(
        rawURL: String,
        rowHost: String?,
        tocPageURL: URL?,
        origin: URL?,
        pkgBaseHost: String,
        effectiveHost: String
    ) -> String {
        let rewrittenRowURL = VBookDomainOverrideRegistry.rewriteString(
            rawURL,
            originalBaseHost: pkgBaseHost,
            effectiveBaseHost: effectiveHost
        )
        let rowHostStr = rowHost.map {
            VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkgBaseHost, effectiveBaseHost: effectiveHost)
        }
        let rowOrigin = rowHostStr.flatMap(URL.init(string:)) ?? origin
        if rewrittenRowURL.hasPrefix("http://") || rewrittenRowURL.hasPrefix("https://") || rewrittenRowURL.contains("|") {
            return rewrittenRowURL
        }
        if rewrittenRowURL.hasPrefix("//") {
            return "\(rowOrigin?.scheme ?? tocPageURL?.scheme ?? "https"):\(rewrittenRowURL)"
        }
        if rowHostStr == nil && !rewrittenRowURL.contains("/") && !rewrittenRowURL.contains(".") {
            return rewrittenRowURL
        }
        if !rewrittenRowURL.hasPrefix("/") {
            let firstSeg = rewrittenRowURL.split(separator: "/", maxSplits: 1).first.map(String.init)?.lowercased() ?? ""
            let refHost = (rowOrigin?.host ?? tocPageURL?.host)?.lowercased() ?? ""
            let bareRefHost = refHost.hasPrefix("www.") ? String(refHost.dropFirst(4)) : refHost
            let isBareDomainPrefix = (!bareRefHost.isEmpty && (firstSeg == refHost || firstSeg == bareRefHost || firstSeg == "www.\(bareRefHost)"))
                || (firstSeg.contains(".") && rewrittenRowURL.contains("/") && !firstSeg.hasSuffix(".html") && !firstSeg.hasSuffix(".htm") && !firstSeg.hasSuffix(".php"))
            if isBareDomainPrefix {
                let sch = rowOrigin?.scheme ?? tocPageURL?.scheme ?? "https"
                return "\(sch)://\(rewrittenRowURL)"
            }
            if let tocPageURL,
               let rel = URL(string: rewrittenRowURL, relativeTo: tocPageURL)?.absoluteURL.absoluteString {
                return rel
            }
        }
        return DynamicAPIMapper.resolveAssetURL(rewrittenRowURL, baseURL: nil, fallbackOrigin: rowOrigin ?? tocPageURL) ?? rewrittenRowURL
    }

    private static func classifyVBookTOCRow(
        title: String,
        resolvedURL: String,
        bookURLObj: URL?,
        isComicWork: Bool,
        isAnimeWork: Bool
    ) -> LiveMangaSourceEngine.ChapterLinkClassification {
        let trimmedURL = resolvedURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let lowerURL = trimmedURL.lowercased()
        let isHTTP = lowerURL.hasPrefix("http://") || lowerURL.hasPrefix("https://")
        if isHTTP {
            let encoded = trimmedURL.contains(" ")
                ? (trimmedURL.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed) ?? trimmedURL)
                : trimmedURL
            if let urlObj = URL(string: encoded) {
                let hasNonEmptyFragment: Bool = {
                    guard let hashIdx = trimmedURL.firstIndex(of: "#") else { return false }
                    return !trimmedURL[trimmedURL.index(after: hashIdx)...]
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                        .isEmpty
                }()
                let detailForCheck: URL? = (isComicWork && !hasNonEmptyFragment) ? bookURLObj : nil
                return LiveMangaSourceEngine.classifyChapterLink(
                    rawHref: trimmedURL,
                    resolvedURL: urlObj,
                    rawTitle: title,
                    detailURL: detailForCheck,
                    isAnime: isAnimeWork,
                    isFallbackAll: false
                )
            }
        }
        let synthHref = isAnimeWork ? "https://vbook.local/watch/item" : "https://vbook.local/chapter/item"
        if let synthURL = URL(string: synthHref) {
            return LiveMangaSourceEngine.classifyChapterLink(
                rawHref: synthHref,
                resolvedURL: synthURL,
                rawTitle: title,
                detailURL: nil,
                isAnime: isAnimeWork,
                isFallbackAll: false
            )
        }
        return .primary
    }

    /// Two-pass TOC row filter shared across primary and WKWebView-retry loops:
    /// drops bogus/self/rejected rows before deduplication, defers `.cta` rows so they never poison
    /// `seenPrimaryKeys`, and promotes the first valid `.cta` row renamed to `"Oneshot"` (or `"Full / Tập 1"`
    /// for video/anime) only when zero real chapters were found.
    static func collectFilteredTOCRows(
        _ rawRows: [(title: String, rawURL: String, resolvedURL: String, section: String?, row: JSONValue)],
        bookURL: String,
        isComicWork: Bool,
        isAnimeWork: Bool = false,
        limit: Int = 3_500
    ) -> [(title: String, resolvedURL: String, section: String?, row: JSONValue)] {
        let normBookURL = LiveMangaSourceEngine.normalizedChapterComparisonURL(bookURL)
        let bookURLObj = URL(string: bookURL)
        var seenPrimaryKeys = Set<String>()
        var collectedPrimaryRows: [(title: String, resolvedURL: String, section: String?, row: JSONValue)] = []
        var ctaRows: [(title: String, resolvedURL: String, section: String?, row: JSONValue)] = []

        for entry in rawRows {
            let trimmedTitle = entry.title.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedRaw = entry.rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let trimmedResolved = entry.resolvedURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTitle.isEmpty,
                  !isBogusChapterHref(trimmedRaw),
                  !isBogusChapterHref(trimmedResolved) else { continue }
            if isComicWork && shouldRejectComicChapterURL(trimmedResolved, bookURL: bookURL) {
                continue
            }
            let verdict = classifyVBookTOCRow(
                title: trimmedTitle,
                resolvedURL: trimmedResolved,
                bookURLObj: bookURLObj,
                isComicWork: isComicWork,
                isAnimeWork: isAnimeWork
            )
            switch verdict {
            case .reject:
                continue
            case .cta:
                ctaRows.append((title: trimmedTitle, resolvedURL: trimmedResolved, section: entry.section, row: entry.row))
                continue
            case .primary:
                break
            }
            // Preserve #fragment and server/group label so multi-server episodes sharing base URL are kept intact
            let dedupeKey = (entry.section ?? "") + "|" + trimmedResolved.lowercased()
            guard seenPrimaryKeys.insert(dedupeKey).inserted else { continue }
            collectedPrimaryRows.append((title: trimmedTitle, resolvedURL: trimmedResolved, section: entry.section, row: entry.row))
            if collectedPrimaryRows.count >= limit { break }
        }

        if collectedPrimaryRows.isEmpty,
           let promoted = ctaRows.first(where: { cand in
               let u = cand.resolvedURL
               if isBogusChapterHref(u) || u.hasSuffix("#") { return false }
               if isComicWork && shouldRejectComicChapterURL(u, bookURL: bookURL) { return false }
               let lowerU = u.lowercased()
               if lowerU.hasPrefix("http://") || lowerU.hasPrefix("https://") {
                   let normCand = LiveMangaSourceEngine.normalizedChapterComparisonURL(u)
                   if !normBookURL.isEmpty && normCand == normBookURL {
                       if let hashIdx = u.firstIndex(of: "#") {
                           return !u[u.index(after: hashIdx)...].trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                       }
                       return false
                   }
               }
               return true
           }) {
            var promotedEntry = promoted
            promotedEntry.title = isAnimeWork ? "Full / Tập 1" : "Oneshot"
            collectedPrimaryRows.append(promotedEntry)
        }
        return collectedPrimaryRows
    }

    /// Safety fallback for `resolveComicPages`: when `chap.js` emits >= 3 sanitized URLs and the
    /// banner/placeholder heuristic drops 100% of them, keep `rawSanitized` instead of discarding the chapter.
    static func resolveFilteredComicPagesWithFallback(
        filtered: [String],
        rawSanitized: [String]
    ) -> (pages: [String], usedFallback: Bool, note: String?) {
        if filtered.isEmpty && rawSanitized.count >= 3 {
            return (
                rawSanitized,
                true,
                "Bộ lọc loại toàn bộ \(rawSanitized.count) ảnh — đã khôi phục danh sách gốc."
            )
        }
        if filtered.isEmpty && !rawSanitized.isEmpty {
            return (
                [],
                false,
                "0 ảnh sau khi lọc (đã loại \(rawSanitized.count) ảnh banner/biểu tượng)."
            )
        }
        if !filtered.isEmpty && filtered.count < rawSanitized.count {
            return (
                filtered,
                false,
                "Giữ \(filtered.count)/\(rawSanitized.count) ảnh sau khi lọc."
            )
        }
        return (filtered, false, nil)
    }

    private static func clearFastFetchCacheForHost(_ primaryHost: String?, effectiveHost: String) {
        VBookJSRuntime.clearFastFetchCache(forHost: primaryHost)
        if let effHost = URL(string: effectiveHost)?.host,
           !effHost.isEmpty,
           effHost.lowercased() != primaryHost?.lowercased() {
            VBookJSRuntime.clearFastFetchCache(forHost: effHost)
        }
    }

    private static func isJSONAPIEndpointURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        return host.hasPrefix("api.") || path.contains("/api/") || path.hasSuffix(".json")
    }

    private static func executeTOCRetryAfterWebView(
        pkg: LoadedVBookPackage,
        tocFile: String,
        pageFile: String?,
        finalURL: URL,
        bookURL: String,
        effectiveHost: String,
        zipURL: String,
        work: CatalogWork,
        updated: CatalogWork,
        source: SourceManifest,
        detailSkipMarkers: SourceSkipMarkerSpan?,
        isComicWork: Bool,
        isAnimeWork: Bool,
        priority: Bool = true
    ) async -> (chapters: [CatalogItem], allWavesSucceeded: Bool, firstError: String?) {
        var retryTocURLs: [String] = [finalURL.absoluteString]
        var firstError: String? = nil
        var allSucceeded = true
        if let pageFile {
            let retryPageRes = await VBookJSRuntime.executeScript(
                named: pageFile,
                in: pkg,
                arguments: [finalURL.absoluteString],
                overrideBaseHost: effectiveHost,
                priority: priority
            )
            if retryPageRes.ok, let arr = retryPageRes.dataJSON.array {
                let urls = arr.compactMap(\.string).filter { !$0.isEmpty }.map {
                    VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                }
                if !urls.isEmpty { retryTocURLs = Array(urls.prefix(40)) }
            } else if !retryPageRes.ok, let pErr = retryPageRes.error, !pErr.isEmpty, firstError == nil {
                firstError = pErr
            }
        }
        var retryBlocks: [(targetTOC: String, rows: [JSONValue])] = []
        var retryWaveStart = 0
        while retryWaveStart < retryTocURLs.count {
            let retryWaveEnd = min(retryWaveStart + 4, retryTocURLs.count)
            let retryWaveSlice = Array(retryWaveStart..<retryWaveEnd)
            retryWaveStart = retryWaveEnd
            let retryBatch = await withTaskGroup(of: (Int, String, Bool, [JSONValue], String?).self) { group in
                for pIdx in retryWaveSlice {
                    let targetTOC = retryTocURLs[pIdx]
                    group.addTask {
                        let retryRes = await VBookJSRuntime.executeScript(
                            named: tocFile,
                            in: pkg,
                            arguments: [targetTOC],
                            overrideBaseHost: effectiveHost,
                            priority: priority
                        )
                        return (pIdx, targetTOC, retryRes.ok, (retryRes.ok ? retryRes.dataJSON.array : nil) ?? [], retryRes.error)
                    }
                }
                var out: [(Int, String, Bool, [JSONValue], String?)] = []
                for await r in group { out.append(r) }
                return out
            }
            for entry in retryBatch.sorted(by: { $0.0 < $1.0 }) {
                if !entry.2 {
                    allSucceeded = false
                    if firstError == nil, let err = entry.4, !err.isEmpty {
                        firstError = err
                    }
                }
                retryBlocks.append((entry.1, entry.3))
            }
        }
        var rawRetryEntries: [(title: String, rawURL: String, resolvedURL: String, section: String?, row: JSONValue)] = []
        for block in retryBlocks {
            let tocPageURL = URL(string: block.targetTOC) ?? finalURL
            var currentSection: String? = nil
            for row in block.rows {
                if row["type"]?.string == "section" {
                    let secTitle = (row["name"]?.string ?? row["title"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                    if let secTitle, !secTitle.isEmpty { currentSection = secTitle }
                    continue
                }
                guard let chName = (row["name"]?.string ?? row["title"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !chName.isEmpty,
                      let rawURL = (row["url"]?.string ?? row["link"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !rawURL.isEmpty,
                      !isBogusChapterHref(rawURL) else { continue }
                let resolved = resolveVBookTOCRowURL(
                    rawURL: rawURL,
                    rowHost: row["host"]?.string,
                    tocPageURL: tocPageURL,
                    origin: finalURL,
                    pkgBaseHost: pkg.baseHost,
                    effectiveHost: effectiveHost
                )
                let rowGroup = row["group"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? row["server"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                    ?? currentSection
                rawRetryEntries.append((title: chName, rawURL: rawURL, resolvedURL: resolved, section: rowGroup, row: row))
            }
        }
        let collectedRetry = collectFilteredTOCRows(
            rawRetryEntries,
            bookURL: bookURL,
            isComicWork: isComicWork,
            isAnimeWork: isAnimeWork
        )
        let hasNumberedSiblings = isComicWork && collectedRetry.contains { entry in
            EpisodeNumberExtractor.extractExplicitNumber(fromTitle: entry.title, slug: entry.resolvedURL) != nil
        }
        var chapters: [CatalogItem] = []
        chapters.reserveCapacity(collectedRetry.count)
        for (idx, entry) in collectedRetry.enumerated() {
            let hash = String(StableHash.sha256Hex(of: "\(entry.section ?? "")|\(entry.resolvedURL)").prefix(10))
            let rowSkip = SourceSkipMarkerParser.parse(fromJSONValue: entry.row) ?? detailSkipMarkers
            let epNum: Int? = isComicWork
                ? EpisodeNumberExtractor.extract(
                    fromTitle: entry.title,
                    slug: entry.resolvedURL,
                    hasNumberedSiblings: hasNumberedSiblings,
                    totalCountInEdition: collectedRetry.count,
                    fallbackIndex: idx
                )
                : (idx + 1)
            chapters.append(CatalogItem(
                id: "\(work.id)-vb-retry-\(hash)-\(idx)",
                title: entry.title,
                subtitle: entry.section ?? source.name,
                kind: work.kind,
                symbol: work.kind.symbol,
                streamURL: nil,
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
                seriesID: work.id,
                seriesTitle: updated.title,
                episode: epNum,
                episodeTotal: collectedRetry.count,
                detailURL: "vbook://chap|\(zipURL)|\(entry.resolvedURL)",
                introStart: rowSkip?.introStart,
                introEnd: rowSkip?.introEnd,
                outroStart: rowSkip?.outroStart,
                outroEnd: rowSkip?.outroEnd
            ))
        }
        return (chapters, allSucceeded, firstError)
    }

    private static func originPrefix(for urlString: String) -> String? {
        guard let u = URL(string: urlString),
              let scheme = u.scheme, let host = u.host else { return nil }
        if let port = u.port {
            return "\(scheme)://\(host):\(port)"
        }
        return "\(scheme)://\(host)"
    }

    private static func registerImageHostHeaders(_ urls: [String], refererBase: String) {
        CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
            imageURLs: urls,
            refererBase: refererBase,
            userAgent: LiveMangaSourceEngine.browserUA
        )
    }

    private static func cacheKey(for pkg: LoadedVBookPackage, effectiveHost: String) -> String {
        "\(pkg.pluginID)|\(effectiveHost.lowercased())"
    }

    private static func cachedOrFetchedGenres(for pkg: LoadedVBookPackage, effectiveHost: String) async -> [SourceGenre] {
        let cKey = cacheKey(for: pkg, effectiveHost: effectiveHost)
        if let cached = await VBookHomeTabCache.shared.cachedGenres(for: cKey) {
            return cached
        }
        guard let genreFile = pkg.manifest.script["genre"] else { return [] }
        let res = await VBookJSRuntime.executeScript(named: genreFile, in: pkg, overrideBaseHost: effectiveHost)
        guard res.ok, let arr = res.dataJSON.array else { return [] }
        let mapped: [SourceGenre] = arr.compactMap { row in
            guard let title = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
            let script = row["script"]?.string ?? "gen.js"
            let rawInput = row["input"]?.string ?? ""
            let input = VBookDomainOverrideRegistry.rewriteString(rawInput, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            return SourceGenre(id: "\(script)|\(input)", name: title, slug: "\(script)|\(input)")
        }
        if !mapped.isEmpty {
            await VBookHomeTabCache.shared.storeGenres(mapped, for: cKey)
        }
        return mapped
    }

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        genre: SourceGenre?
    ) async -> CatalogPageResult {
        let rawScriptURL = (config["scriptURL"]?.string ?? config["pluginZipURL"]?.string ?? config["url"]?.string ?? "").lowercased()
        if config["nuvioScript"]?.bool == true || rawScriptURL.hasSuffix(".js") {
            return CatalogPageResult(
                items: [],
                hasNextPage: false,
                nextPage: page,
                error: "Plugin Nuvio (.js) là trình tìm luồng phát (stream resolver) — hãy dùng kèm Stremio Addon (manifest.json) để duyệt danh mục phim."
            )
        }
        if MinoTruyenNativeEngine.isMinoTruyenConfig(config) {
            return await MinoTruyenNativeEngine.fetchCatalogPage(
                upstreamID: upstreamID,
                config: config,
                sort: sort,
                page: page,
                genre: genre,
                includeNSFW: config["nsfw"]?.bool == true || config["isNSFW"]?.bool == true
            )
        }
        guard let zipURL = config["pluginZipURL"]?.string ?? config["url"]?.string,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được gói plugin vBook (.zip).")
        }

        let effectiveHost = VBookDomainOverrideRegistry.shared.resolveAndSync(
            zipURL: zipURL,
            upstreamID: upstreamID,
            config: config,
            pkg: pkg
        )
        let cKey = cacheKey(for: pkg, effectiveHost: effectiveHost)
        let origin = URL(string: effectiveHost)
        let kind = MediaKind.parseFlexible(config["defaultKind"]?.string ?? "") ?? pkg.mediaKind

        // 1) Strict per-plugin Genre script if genre selected (NEVER cross-contaminate hosts or silently dump home page!)
        if let genre, !genre.name.isEmpty {
            let pluginGenres = await cachedOrFetchedGenres(for: pkg, effectiveHost: effectiveHost)
            var matchedScript: String? = nil
            var matchedInput: String? = nil

            let directParts = genre.slug.split(separator: "|", maxSplits: 1).map(String.init)
            if directParts.count == 2 {
                let sFile = directParts[0]
                let iArg = VBookDomainOverrideRegistry.rewriteString(
                    directParts[1],
                    originalBaseHost: pkg.baseHost,
                    effectiveBaseHost: effectiveHost
                )
                let belongsToHost: Bool = {
                    if pluginGenres.contains(where: { $0.slug == genre.slug || $0.slug == "\(sFile)|\(iArg)" }) {
                        return true
                    }
                    if let u = URL(string: iArg), let h = u.host?.lowercased(), let baseH = origin?.host?.lowercased() {
                        return h == baseH || h.hasSuffix("." + baseH) || baseH.hasSuffix("." + h)
                    }
                    return pkg.manifest.script["genre"] == nil
                }()
                if belongsToHost {
                    matchedScript = sFile
                    matchedInput = iArg
                }
            }
            if matchedScript == nil {
                if let matched = pluginGenres.first(where: { GenreSlugHelper.matches($0, selected: genre) }) {
                    let parts = matched.slug.split(separator: "|", maxSplits: 1).map(String.init)
                    if parts.count == 2 {
                        matchedScript = parts[0]
                        matchedInput = parts[1]
                    }
                }
            }
            guard let scriptFile = matchedScript, let inputArg = matchedInput else {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: nil)
            }
            let scope = "genre|\(scriptFile)|\(inputArg)"
            let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(cacheKey: cKey, scope: scope, page: page - 1) {
                prevCursor
            } else {
                page <= 1 ? "" : "\(page)"
            }
            var res = await VBookJSRuntime.executeScript(named: scriptFile, in: pkg, arguments: [inputArg, pageArg], overrideBaseHost: effectiveHost)
            var items = stampDetailScheme(mapBookList(res.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
            if page <= 1 && res.ok && items.isEmpty {
                let retryOne = await VBookJSRuntime.executeScript(named: scriptFile, in: pkg, arguments: [inputArg, "1"], overrideBaseHost: effectiveHost)
                let retryItems = stampDetailScheme(mapBookList(retryOne.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
                if !retryItems.isEmpty || (!res.ok && retryOne.ok) {
                    res = retryOne
                    items = retryItems
                }
            }
            await VBookHomeTabCache.shared.storeCursor(res.data2, cacheKey: cKey, scope: scope, page: page)
            if !items.isEmpty {
                registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
            }
            return CatalogPageResult(items: items, hasNextPage: (res.data2?.isEmpty == false) && !items.isEmpty, nextPage: page + 1, error: res.ok ? nil : res.error)
        }

        // 2) Explore script only when neither home.js nor gen.js is available (otherwise home/gen handle pagination cleanly)
        if page == 1,
           pkg.manifest.script["home"] == nil,
           pkg.manifest.script["gen"] == nil,
           let exploreFile = pkg.manifest.script["explore"] {
            let res = await VBookJSRuntime.executeScript(named: exploreFile, in: pkg, overrideBaseHost: effectiveHost)
            if res.ok, let sections = res.dataJSON.array {
                var all: [CatalogItem] = []
                for sec in sections {
                    if let itemsVal = sec["items"] {
                        all.append(contentsOf: stampDetailScheme(mapBookList(itemsVal, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL))
                    }
                }
                if !all.isEmpty {
                    registerImageHostHeaders(all.compactMap(\.coverURL), refererBase: effectiveHost)
                    return CatalogPageResult(items: all, hasNextPage: false, nextPage: 2, error: nil)
                }
            }
        }

        // 3) Home tabs (10-min cached per plugin+domain so pages 2+ skip re-running home.js!) -> pick tab matching sort
        var homeError: String? = nil
        if let homeFile = pkg.manifest.script["home"] {
            let tabs: [JSONValue]?
            if let cached = await VBookHomeTabCache.shared.tabs(for: cKey), !cached.isEmpty {
                tabs = cached
            } else {
                let homeRes = await VBookJSRuntime.executeScript(named: homeFile, in: pkg, overrideBaseHost: effectiveHost)
                if homeRes.ok, let fresh = homeRes.dataJSON.array, !fresh.isEmpty {
                    await VBookHomeTabCache.shared.store(fresh, for: cKey)
                    tabs = fresh
                } else {
                    homeError = homeRes.error
                    tabs = nil
                }
            }
            if let tabs, !tabs.isEmpty {
                let chosenTab: JSONValue = {
                    if sort == .popular, let pop = tabs.first(where: {
                        let t = ($0["title"]?.string ?? "").lowercased()
                        return t.contains("hot") || t.contains("phổ biến") || t.contains("xem nhiều") || t.contains("đề cử") || t.contains("popular")
                    }) {
                        return pop
                    }
                    if sort == .latest, let lat = tabs.first(where: {
                        let t = ($0["title"]?.string ?? "").lowercased()
                        return t.contains("mới") || t.contains("cập nhật") || t.contains("latest")
                    }) {
                        return lat
                    }
                    return tabs[0]
                }()
                let tabScript = chosenTab["script"]?.string ?? "gen.js"
                let rawTabInput = chosenTab["input"]?.string ?? ""
                let tabInput = VBookDomainOverrideRegistry.rewriteString(rawTabInput, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                let scope = "home|\(tabScript)|\(tabInput)"
                let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(cacheKey: cKey, scope: scope, page: page - 1) {
                    prevCursor
                } else {
                    page <= 1 ? "" : "\(page)"
                }
                var listRes = await VBookJSRuntime.executeScript(named: tabScript, in: pkg, arguments: [tabInput, pageArg], overrideBaseHost: effectiveHost)
                var items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
                if page <= 1 && listRes.ok && items.isEmpty {
                    let retryOne = await VBookJSRuntime.executeScript(named: tabScript, in: pkg, arguments: [tabInput, "1"], overrideBaseHost: effectiveHost)
                    let retryItems = stampDetailScheme(mapBookList(retryOne.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
                    if !retryItems.isEmpty || (!listRes.ok && retryOne.ok) {
                        listRes = retryOne
                        items = retryItems
                    }
                }
                await VBookHomeTabCache.shared.storeCursor(listRes.data2, cacheKey: cKey, scope: scope, page: page)
                if !items.isEmpty {
                    registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
                }
                return CatalogPageResult(
                    items: items,
                    hasNextPage: (listRes.data2?.isEmpty == false) && !items.isEmpty,
                    nextPage: page + 1,
                    error: items.isEmpty ? listRes.error : nil
                )
            }
        }

        // 4) Direct gen.js fallback
        if pkg.scripts["gen.js"] != nil {
            let scope = "gen"
            let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(cacheKey: cKey, scope: scope, page: page - 1) {
                prevCursor
            } else {
                page <= 1 ? "" : "\(page)"
            }
            var listRes = await VBookJSRuntime.executeScript(named: "gen.js", in: pkg, arguments: ["", pageArg], overrideBaseHost: effectiveHost)
            var items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
            if page <= 1 && listRes.ok && items.isEmpty {
                let retryOne = await VBookJSRuntime.executeScript(named: "gen.js", in: pkg, arguments: ["", "1"], overrideBaseHost: effectiveHost)
                let retryItems = stampDetailScheme(mapBookList(retryOne.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
                if !retryItems.isEmpty || (!listRes.ok && retryOne.ok) {
                    listRes = retryOne
                    items = retryItems
                }
            }
            await VBookHomeTabCache.shared.storeCursor(listRes.data2, cacheKey: cKey, scope: scope, page: page)
            if !items.isEmpty {
                registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
            }
            return CatalogPageResult(items: items, hasNextPage: (listRes.data2?.isEmpty == false) && !items.isEmpty, nextPage: page + 1, error: listRes.error)
        }

        return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: homeError ?? "Plugin vBook chưa khai báo home/explore.")
    }

    static func search(upstreamID: String, config: JSONValue, query: String, page: Int = 1) async -> (items: [CatalogItem], error: String?) {
        if MinoTruyenNativeEngine.isMinoTruyenConfig(config) {
            return await MinoTruyenNativeEngine.search(
                upstreamID: upstreamID,
                config: config,
                query: query,
                page: page,
                includeNSFW: config["nsfw"]?.bool == true || config["isNSFW"]?.bool == true
            )
        }
        guard let zipURL = config["pluginZipURL"]?.string ?? config["url"]?.string,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL),
              let searchFile = pkg.manifest.script["search"] else {
            return ([], nil)
        }
        let effectiveHost = VBookDomainOverrideRegistry.shared.resolveAndSync(
            zipURL: zipURL,
            upstreamID: upstreamID,
            config: config,
            pkg: pkg
        )
        let res = await VBookJSRuntime.executeScript(named: searchFile, in: pkg, arguments: [query, "\(page)"], overrideBaseHost: effectiveHost)
        let searchKind = MediaKind.parseFlexible(config["defaultKind"]?.string ?? "") ?? pkg.mediaKind
        let items = stampDetailScheme(mapBookList(res.dataJSON, upstreamID: "\(upstreamID)-s", pkg: pkg, origin: URL(string: effectiveHost), effectiveHost: effectiveHost, defaultKind: searchKind), zipURL: zipURL)
        if !items.isEmpty {
            registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
        }
        return (items, res.ok ? nil : res.error)
    }

    static func fetchGenres(config: JSONValue) async -> [SourceGenre] {
        if MinoTruyenNativeEngine.isMinoTruyenConfig(config) {
            return await MinoTruyenNativeEngine.fetchGenres(config: config)
        }
        guard let zipURL = config["pluginZipURL"]?.string ?? config["url"]?.string,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else {
            return []
        }
        let effectiveHost = VBookDomainOverrideRegistry.shared.resolveAndSync(
            zipURL: zipURL,
            upstreamID: nil,
            config: config,
            pkg: pkg
        )
        return await cachedOrFetchedGenres(for: pkg, effectiveHost: effectiveHost)
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        clearDetailDiagnostic()
        // Format: vbook://detail|<zipURL>|<bookURL>
        let stripped = String(detailSchemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "detail" else {
            recordDetailDiagnostic("Liên kết chi tiết vBook không hợp lệ.")
            return nil
        }
        let zipURL = parts[1]
        let rawBookURL = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        if !rawBookURL.isEmpty,
           (MinoTruyenNativeEngine.isMinoTruyenHost(rawBookURL) || MinoTruyenNativeEngine.isMinoTruyenPluginZipURL(zipURL)),
           let nativeWork = await MinoTruyenNativeEngine.fetchWorkDetail(work: work, rawTarget: rawBookURL, source: source) {
            return nativeWork
        }
        guard !rawBookURL.isEmpty,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else {
            recordDetailDiagnostic("Không tải được gói plugin vBook.")
            return nil
        }

        // Sync any source-level domain override stored in `source.upstreams` before executing detail/page/toc
        var matchedUpstreamOverride: String? = nil
        for up in source.upstreams where up.kind == .vbookJS {
            let upZip = up.config["pluginZipURL"]?.string ?? up.config["url"]?.string ?? ""
            if VBookRepoParser.normalizeGitHubZipURL(upZip) == VBookRepoParser.normalizeGitHubZipURL(zipURL) {
                matchedUpstreamOverride = VBookDomainOverrideRegistry.shared.resolveAndSync(
                    zipURL: zipURL,
                    upstreamID: up.id,
                    config: up.config,
                    pkg: pkg
                )
                break
            }
        }
        let effectiveHost = VBookDomainOverrideRegistry.shared.effectiveBaseHost(
            for: pkg,
            zipURL: zipURL,
            explicitOverride: matchedUpstreamOverride
        )
        let bookURL = VBookDomainOverrideRegistry.rewriteString(
            rawBookURL,
            originalBaseHost: pkg.baseHost,
            effectiveBaseHost: effectiveHost
        )
        let origin = URL(string: effectiveHost)

        var updated = work
        var detailSkipMarkers: SourceSkipMarkerSpan? = nil
        let detailFile = pkg.manifest.script["detail"]
        let pageFile = pkg.manifest.script["page"]
        let tocFile = pkg.manifest.script["toc"]

        let isForeground = (Task.currentPriority > .utility)
        // Parallelize independent `detail.js` with `page.js` (or direct `toc.js([bookURL])` when `page.js` is absent)
        async let detailResultTask: VBookJSResult? = {
            guard let detailFile else { return nil }
            return await VBookJSRuntime.executeScript(named: detailFile, in: pkg, arguments: [bookURL], overrideBaseHost: effectiveHost, timeoutSeconds: 18.0, priority: isForeground)
        }()
        async let pageResultTask: VBookJSResult? = {
            guard let pageFile else { return nil }
            return await VBookJSRuntime.executeScript(named: pageFile, in: pkg, arguments: [bookURL], overrideBaseHost: effectiveHost, timeoutSeconds: 18.0, priority: isForeground)
        }()
        async let directTocResultTask: VBookJSResult? = {
            guard pageFile == nil, let tocFile else { return nil }
            return await VBookJSRuntime.executeScript(named: tocFile, in: pkg, arguments: [bookURL], overrideBaseHost: effectiveHost, timeoutSeconds: 18.0, priority: isForeground)
        }()

        let detResOpt = await detailResultTask
        let pageResOpt = await pageResultTask
        let directTocResOpt = await directTocResultTask

        if let detRes = detResOpt {
            if detRes.ok, case .object(let obj) = detRes.dataJSON {
                detailSkipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: detRes.dataJSON)
                let detailRaw = obj["detail"]?.string
                let parsedBlock = EditorialMetadataSanitizer.parseStructuredMetadataBlock(detailRaw)

                if let name = EditorialMetadataSanitizer.cleanText(obj["name"]?.string) {
                    updated.title = name
                }
                if let author = EditorialMetadataSanitizer.cleanText(obj["author"]?.string) ?? parsedBlock.author {
                    updated.author = author
                }
                if let director = EditorialMetadataSanitizer.cleanText(obj["director"]?.string) ?? parsedBlock.director {
                    updated.director = director
                }
                var rawCastInputs: [String] = []
                for ck in ["cast", "casts", "actors"] {
                    if let arr = obj[ck]?.array {
                        for el in arr {
                            if let s = (el.string ?? el["name"]?.string), !s.isEmpty { rawCastInputs.append(s) }
                        }
                    } else if let s = obj[ck]?.string, !s.isEmpty {
                        rawCastInputs.append(s)
                    }
                }
                let mergedCast = EditorialMetadataSanitizer.cleanPersonList(rawCastInputs + parsedBlock.cast)
                if !mergedCast.isEmpty {
                    updated.cast = mergedCast
                }
                if let desc = obj["description"]?.string, !desc.isEmpty {
                    updated.synopsis = EditorialMetadataSanitizer.cleanText(desc, preserveNewlines: true)
                        ?? DynamicAPIMapper.cleanHTMLText(desc)
                        ?? desc
                }
                if let cover = obj["cover"]?.string {
                    let rewrittenCover = VBookDomainOverrideRegistry.rewriteString(cover, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                    if let resolved = DynamicAPIMapper.resolveAssetURL(rewrittenCover, baseURL: nil, fallbackOrigin: URL(string: bookURL) ?? origin) {
                        updated.coverURL = resolved
                        registerImageHostHeaders([resolved], refererBase: effectiveHost)
                    }
                }
                if let rawBg = obj["backdrop"]?.string ?? obj["banner"]?.string {
                    let rewrittenBg = VBookDomainOverrideRegistry.rewriteString(rawBg, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                    let resolvedBg = DynamicAPIMapper.resolveAssetURL(rewrittenBg, baseURL: nil, fallbackOrigin: URL(string: bookURL) ?? origin)
                    updated.backdropURL = EditorialMetadataSanitizer.distinctBackdropURL(resolvedBg, coverURL: updated.coverURL)
                } else {
                    updated.backdropURL = EditorialMetadataSanitizer.distinctBackdropURL(updated.backdropURL, coverURL: updated.coverURL)
                }
                if let explicitStatus = EditorialMetadataSanitizer.compactStatusBadge(obj["status"]?.string) ?? parsedBlock.status {
                    updated.status = explicitStatus
                } else if let ongoing = obj["ongoing"]?.bool {
                    updated.status = ongoing ? "Đang ra" : "Hoàn thành"
                }
                if let yr = EditorialMetadataSanitizer.normalizeYear(obj["year"]?.stringified) ?? parsedBlock.year {
                    updated.year = yr
                }
                if let rt = EditorialMetadataSanitizer.normalizeRating(obj["rating"]?.double) ?? parsedBlock.rating {
                    updated.rating = rt
                }
                var rawGenres: [String] = []
                if let genres = (obj["genres"]?.array ?? obj["tags"]?.array) {
                    rawGenres.append(contentsOf: genres.compactMap { $0["title"]?.string ?? $0["name"]?.string ?? $0.string })
                }
                rawGenres.append(contentsOf: parsedBlock.genres)
                let cleanGenres = EditorialMetadataSanitizer.cleanGenres(rawGenres)
                if !cleanGenres.isEmpty {
                    updated.genres = cleanGenres
                }

                let polishedSub = EditorialMetadataSanitizer.polishedSubtitle(
                    rawSubtitle: detailRaw ?? updated.subtitle,
                    title: updated.title,
                    synopsis: updated.synopsis,
                    originTitle: parsedBlock.originTitle,
                    director: updated.director,
                    author: updated.author,
                    status: updated.status,
                    year: updated.year,
                    genres: updated.genres
                )
                if !polishedSub.isEmpty {
                    updated.subtitle = polishedSub
                }
            }
        }

        // Resolve TOC pages (`page.js` optional -> `toc.js`) in bounded parallel waves of 4
        var tocURLs = [bookURL]
        if let pageRes = pageResOpt, pageRes.ok, let arr = pageRes.dataJSON.array {
            let urls = arr.compactMap(\.string).filter { !$0.isEmpty }.map {
                VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            }
            if !urls.isEmpty { tocURLs = Array(urls.prefix(40)) }
        }

        var chapters: [CatalogItem] = []
        var allTocWavesSucceeded = true
        var firstTocError: String? = nil
        var tocSawChallengeOrBlocked = (detResOpt?.sawChallengeOrBlocked == true) || (pageResOpt?.sawChallengeOrBlocked == true)
        let isComicWork = (work.kind == .manga || pkg.manifest.metadata.type?.lowercased() == "comic")
        let isAnimeWork = (work.kind == .cinema || work.kind == .shortFilm || work.kind == .shorts)

        if let tocFile {
            var pageResults: [(pageIdx: Int, targetTOC: String, ok: Bool, rows: [JSONValue])] = []
            if let directTocRes = directTocResOpt {
                if directTocRes.sawChallengeOrBlocked {
                    tocSawChallengeOrBlocked = true
                }
                if !directTocRes.ok, let err = directTocRes.error, !err.isEmpty {
                    firstTocError = err
                }
                pageResults = [(0, bookURL, directTocRes.ok, (directTocRes.ok ? directTocRes.dataJSON.array : nil) ?? [])]
            } else {
                pageResults.reserveCapacity(tocURLs.count)

                var waveStart = 0
                while waveStart < tocURLs.count {
                    let waveEnd = min(waveStart + 4, tocURLs.count)
                    let waveSlice = Array(waveStart..<waveEnd)
                    waveStart = waveEnd
                    let batch = await withTaskGroup(of: (Int, String, Bool, [JSONValue], String?, Bool).self) { group in
                        for pIdx in waveSlice {
                            let targetTOC = tocURLs[pIdx]
                            group.addTask {
                                let tocRes = await VBookJSRuntime.executeScript(
                                    named: tocFile,
                                    in: pkg,
                                    arguments: [targetTOC],
                                    overrideBaseHost: effectiveHost,
                                    timeoutSeconds: 18.0,
                                    priority: isForeground
                                )
                                return (pIdx, targetTOC, tocRes.ok, (tocRes.ok ? tocRes.dataJSON.array : nil) ?? [], tocRes.error, tocRes.sawChallengeOrBlocked)
                            }
                        }
                        var out: [(Int, String, Bool, [JSONValue], String?, Bool)] = []
                        for await r in group { out.append(r) }
                        return out
                    }
                    for r in batch {
                        if r.5 {
                            tocSawChallengeOrBlocked = true
                        }
                        if !r.2, firstTocError == nil, let err = r.4, !err.isEmpty {
                            firstTocError = err
                        }
                        pageResults.append((r.0, r.1, r.2, r.3))
                    }
                }
                pageResults.sort { $0.pageIdx < $1.pageIdx }
            }
            allTocWavesSucceeded = pageResults.allSatisfy(\.ok)

            var rawPrimaryEntries: [(title: String, rawURL: String, resolvedURL: String, section: String?, row: JSONValue)] = []
            for pageBlock in pageResults {
                let tocPageURL = URL(string: pageBlock.targetTOC)
                var currentSection: String? = nil
                for row in pageBlock.rows {
                    if row["type"]?.string == "section" {
                        let secTitle = (row["name"]?.string ?? row["title"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let secTitle, !secTitle.isEmpty { currentSection = secTitle }
                        continue
                    }
                    guard let chName = (row["name"]?.string ?? row["title"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !chName.isEmpty,
                          let rawURL = (row["url"]?.string ?? row["link"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !rawURL.isEmpty,
                          !isBogusChapterHref(rawURL) else { continue }
                    let resolvedURL = resolveVBookTOCRowURL(
                        rawURL: rawURL,
                        rowHost: row["host"]?.string,
                        tocPageURL: tocPageURL,
                        origin: origin,
                        pkgBaseHost: pkg.baseHost,
                        effectiveHost: effectiveHost
                    )
                    let rowGroup = row["group"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? row["server"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                        ?? currentSection
                    rawPrimaryEntries.append((title: chName, rawURL: rawURL, resolvedURL: resolvedURL, section: rowGroup, row: row))
                }
            }
            let collectedPrimaryRows = collectFilteredTOCRows(
                rawPrimaryEntries,
                bookURL: bookURL,
                isComicWork: isComicWork,
                isAnimeWork: isAnimeWork
            )

            let hasNumberedSiblings = collectedPrimaryRows.contains { entry in
                EpisodeNumberExtractor.extractExplicitNumber(fromTitle: entry.title, slug: entry.resolvedURL) != nil
            }
            for (chIdx, entry) in collectedPrimaryRows.enumerated() {
                let extractedEp = EpisodeNumberExtractor.extract(
                    fromTitle: entry.title,
                    slug: entry.resolvedURL,
                    hasNumberedSiblings: hasNumberedSiblings,
                    totalCountInEdition: collectedPrimaryRows.count,
                    fallbackIndex: chIdx
                )
                let rowSkip = SourceSkipMarkerParser.parse(fromJSONValue: entry.row) ?? detailSkipMarkers
                let hash = String(StableHash.sha256Hex(of: "\(entry.section ?? "")|\(entry.resolvedURL)").prefix(10))
                let chapScheme = "vbook://chap|\(zipURL)|\(entry.resolvedURL)"
                chapters.append(CatalogItem(
                    id: "\(work.id)-vb-\(hash)-\(chIdx)",
                    title: entry.title,
                    subtitle: entry.section ?? source.name,
                    kind: work.kind,
                    symbol: work.kind.symbol,
                    streamURL: nil,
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
                    seriesID: work.id,
                    seriesTitle: updated.title,
                    episode: extractedEp,
                    episodeTotal: collectedPrimaryRows.count,
                    detailURL: chapScheme,
                    introStart: rowSkip?.introStart,
                    introEnd: rowSkip?.introEnd,
                    outroStart: rowSkip?.outroStart,
                    outroEnd: rowSkip?.outroEnd
                ))
            }
        }

        // For multi-chapter comics when `toc.js` returns `[]` (e.g. site changed TOC class names), NEVER synthesize a fake chapter
        // pointing to `bookURL`! Instead fetch the detail HTML and extract real chapter links via `LiveMangaSourceEngine.parseWPMangaChapters`.
        if chapters.isEmpty && isComicWork,
           let detailPageURL = URL(string: bookURL),
           let detailScheme = detailPageURL.scheme?.lowercased(),
           (detailScheme == "http" || detailScheme == "https"),
           !isJSONAPIEndpointURL(detailPageURL),
           !SharedDeadHostCache.shared.isDeadHost(detailPageURL.host) {
            let refererHeader = effectiveHost.isEmpty
                ? bookURL
                : (effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/"))
            var detailHTML = ""
            var finalDetailURL = detailPageURL
            var needWebView = false
            var fallbackNetworkFailed = false

            var req = URLRequest(url: detailPageURL)
            req.timeoutInterval = 10
            req.setValue(refererHeader, forHTTPHeaderField: "Referer")
            MeineFastCDN.applyFastTransport(to: &req)
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(
                    WebViewCookieBridge.syncedUserAgent(forHost: detailPageURL.host) ?? LiveMangaSourceEngine.browserUA,
                    forHTTPHeaderField: "User-Agent"
                )
            }
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                if let http = resp as? HTTPURLResponse {
                    SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? detailPageURL.host)
                    let cfMitigated = (http.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased().contains("challenge")
                    if (200..<300).contains(http.statusCode),
                       let decoded = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8),
                       !decoded.isEmpty {
                        if cfMitigated || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: decoded, title: "") {
                            needWebView = true
                        } else {
                            detailHTML = decoded
                            finalDetailURL = http.url ?? detailPageURL
                        }
                    } else if http.statusCode == 403 || http.statusCode == 503 || cfMitigated {
                        needWebView = true
                    }
                }
            } catch {
                fallbackNetworkFailed = true
                SharedDeadHostCache.shared.recordTransportError(error, for: detailPageURL)
            }

            if !detailHTML.isEmpty {
                let parsed = LiveMangaSourceEngine.parseWPMangaChapters(
                    from: detailHTML,
                    baseURL: finalDetailURL,
                    work: updated,
                    isAnime: false,
                    allowWholePageFallback: true
                )
                if !parsed.isEmpty {
                    chapters = parsed.enumerated().compactMap { idx, item in
                        guard let rawDet = item.detailURL else { return nil }
                        let chapTarget = rawDet.hasPrefix("wpmanga://chapter|")
                            ? String(rawDet.dropFirst("wpmanga://chapter|".count))
                            : rawDet
                        let hash = String(StableHash.sha256Hex(of: chapTarget).prefix(10))
                        var mapped = item
                        mapped.id = "\(work.id)-vb-html-\(hash)-\(idx)"
                        mapped.subtitle = source.name
                        mapped.detailURL = "vbook://chap|\(zipURL)|\(chapTarget)"
                        return mapped
                    }
                }
            }

            if chapters.isEmpty && !fallbackNetworkFailed && (needWebView || tocSawChallengeOrBlocked) {
                if tocSawChallengeOrBlocked || needWebView {
                    await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: detailPageURL.host)
                }
                switch await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                    url: detailPageURL,
                    referer: refererHeader,
                    timeout: 9.5
                ) {
                case .html(let rendered, let finalURL):
                    if tocSawChallengeOrBlocked && chapters.isEmpty && !Task.isCancelled, let tocFile {
                        clearFastFetchCacheForHost(finalURL.host ?? detailPageURL.host, effectiveHost: effectiveHost)
                        let retryOutcome = await executeTOCRetryAfterWebView(
                            pkg: pkg,
                            tocFile: tocFile,
                            pageFile: pageFile,
                            finalURL: finalURL,
                            bookURL: bookURL,
                            effectiveHost: effectiveHost,
                            zipURL: zipURL,
                            work: work,
                            updated: updated,
                            source: source,
                            detailSkipMarkers: detailSkipMarkers,
                            isComicWork: true,
                            isAnimeWork: false,
                            priority: isForeground
                        )
                        if !retryOutcome.allWavesSucceeded { allTocWavesSucceeded = false }
                        if firstTocError == nil, let err = retryOutcome.firstError { firstTocError = err }
                        if !retryOutcome.chapters.isEmpty { chapters = retryOutcome.chapters }
                    }
                    if chapters.isEmpty && !rendered.isEmpty {
                        let parsed = LiveMangaSourceEngine.parseWPMangaChapters(
                            from: rendered,
                            baseURL: finalURL,
                            work: updated,
                            isAnime: false,
                            allowWholePageFallback: true
                        )
                        if !parsed.isEmpty {
                            chapters = parsed.enumerated().compactMap { idx, item in
                                guard let rawDet = item.detailURL else { return nil }
                                let chapTarget = rawDet.hasPrefix("wpmanga://chapter|")
                                    ? String(rawDet.dropFirst("wpmanga://chapter|".count))
                                    : rawDet
                                let hash = String(StableHash.sha256Hex(of: chapTarget).prefix(10))
                                var mapped = item
                                mapped.id = "\(work.id)-vb-wv-\(hash)-\(idx)"
                                mapped.subtitle = source.name
                                mapped.detailURL = "vbook://chap|\(zipURL)|\(chapTarget)"
                                return mapped
                            }
                        }
                    }
                    if chapters.isEmpty && !tocSawChallengeOrBlocked && !Task.isCancelled, let tocFile {
                        clearFastFetchCacheForHost(finalURL.host ?? detailPageURL.host, effectiveHost: effectiveHost)
                        let retryOutcome = await executeTOCRetryAfterWebView(
                            pkg: pkg,
                            tocFile: tocFile,
                            pageFile: pageFile,
                            finalURL: finalURL,
                            bookURL: bookURL,
                            effectiveHost: effectiveHost,
                            zipURL: zipURL,
                            work: work,
                            updated: updated,
                            source: source,
                            detailSkipMarkers: detailSkipMarkers,
                            isComicWork: true,
                            isAnimeWork: false,
                            priority: isForeground
                        )
                        if !retryOutcome.allWavesSucceeded { allTocWavesSucceeded = false }
                        if firstTocError == nil, let err = retryOutcome.firstError { firstTocError = err }
                        if !retryOutcome.chapters.isEmpty { chapters = retryOutcome.chapters }
                    }
                case .needsInteractiveChallenge:
                    if firstTocError == nil {
                        firstTocError = "Trang đang yêu cầu xác minh truy cập (Cloudflare). Hãy mở WebView để xác minh."
                    }
                case .failed(let msg):
                    if firstTocError == nil && !msg.isEmpty {
                        firstTocError = msg
                    }
                }
            }
        }

        // 2-stage recovery for non-comic works (video/anime/shorts/novel, e.g. hhpanda.st behind Cloudflare) when TOC is empty:
        // Stage 1: warm detail page via headless WKWebView (minting & syncing fresh cookies + activeUserAgent), clear fast cache, and re-run toc.js once.
        // Stage 2: if toc.js still returns 0 rows on cinema/shorts, scrape episode anchors directly from rendered HTML via parseWPMangaChapters(isAnime: true).
        if chapters.isEmpty && !isComicWork,
           let detailPageURL = URL(string: bookURL),
           !isJSONAPIEndpointURL(detailPageURL),
           !SharedDeadHostCache.shared.isDeadHost(detailPageURL.host) {
            let refererHeader = effectiveHost.isEmpty
                ? bookURL
                : (effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/"))
            await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: detailPageURL.host)
            if case .html(let rendered, let finalURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                url: detailPageURL,
                referer: refererHeader,
                timeout: 9.5
            ), !rendered.isEmpty {
                VBookJSRuntime.clearFastFetchCache()
                if let tocFile = pkg.manifest.script["toc"] {
                    let retryOutcome = await executeTOCRetryAfterWebView(
                        pkg: pkg,
                        tocFile: tocFile,
                        pageFile: pageFile,
                        finalURL: finalURL,
                        bookURL: bookURL,
                        effectiveHost: effectiveHost,
                        zipURL: zipURL,
                        work: work,
                        updated: updated,
                        source: source,
                        detailSkipMarkers: detailSkipMarkers,
                        isComicWork: false,
                        isAnimeWork: isAnimeWork,
                        priority: isForeground
                    )
                    if !retryOutcome.allWavesSucceeded { allTocWavesSucceeded = false }
                    if firstTocError == nil, let err = retryOutcome.firstError { firstTocError = err }
                    if !retryOutcome.chapters.isEmpty { chapters = retryOutcome.chapters }
                }
                if chapters.isEmpty && (work.kind == .cinema || work.kind == .shorts) {
                    let parsed = LiveMangaSourceEngine.parseWPMangaChapters(
                        from: rendered,
                        baseURL: finalURL,
                        work: updated,
                        isAnime: true,
                        allowWholePageFallback: true
                    )
                    if !parsed.isEmpty {
                        chapters = parsed.enumerated().compactMap { idx, item in
                            guard let rawDet = item.detailURL else { return nil }
                            let chapTarget = Self.stripWPMangaPrefix(rawDet)
                            let hash = String(StableHash.sha256Hex(of: chapTarget).prefix(10))
                            var mapped = item
                            mapped.id = "\(work.id)-vb-vidwv-\(hash)-\(idx)"
                            mapped.subtitle = source.name
                            mapped.kind = work.kind
                            mapped.detailURL = "vbook://chap|\(zipURL)|\(chapTarget)"
                            return mapped
                        }
                    }
                }
            }
        }

        // Single-track movie / undeclared-TOC one-shot synthesis ONLY when `chap` exists and either:
        // - the plugin genuinely declares NO `toc` script at all, OR
        // - video media (`cinema` / `shortFilm` / `shorts`) where `toc.js` succeeded with 0 rows after recovery.
        // Never synthesize a fake `bookURL` chapter for comics, novels, or audio when `toc.js` exists and returned `[]`.
        let isVideoWork = (work.kind == .cinema || work.kind == .shortFilm || work.kind == .shorts)
        if chapters.isEmpty,
           pkg.manifest.script["chap"] != nil,
           (pkg.manifest.script["toc"] == nil || (isVideoWork && allTocWavesSucceeded)) {
            let hash = String(StableHash.sha256Hex(of: bookURL).prefix(10))
            let singleTitle = isVideoWork ? "Full / Tập 1" : updated.title
            chapters.append(CatalogItem(
                id: "\(work.id)-vb-single-\(hash)",
                title: singleTitle,
                subtitle: source.name,
                kind: work.kind,
                symbol: work.kind.symbol,
                streamURL: nil,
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
                seriesID: work.id,
                seriesTitle: updated.title,
                episode: 1,
                detailURL: "vbook://chap|\(zipURL)|\(bookURL)",
                introStart: detailSkipMarkers?.introStart,
                introEnd: detailSkipMarkers?.introEnd,
                outroStart: detailSkipMarkers?.outroStart,
                outroEnd: detailSkipMarkers?.outroEnd
            ))
        }

        guard !chapters.isEmpty else {
            if let err = firstTocError ?? pageResOpt?.error ?? detResOpt?.error, !err.isEmpty {
                recordDetailDiagnostic(err)
            } else if pkg.manifest.script["toc"] != nil {
                recordDetailDiagnostic("Nguồn không trả về danh sách chương/tập (có thể bị chặn Cloudflare hoặc đổi cấu trúc).")
            } else {
                recordDetailDiagnostic("Plugin không trả về nội dung chương/tập.")
            }
            return nil
        }
        updated.episodes = chapters
        return updated
    }

    static let vbookImageScriptSchemePrefix = "vbook-img://"

    static func isVBookImageScriptURL(_ urlString: String) -> Bool {
        urlString.hasPrefix(vbookImageScriptSchemePrefix)
    }

    static func makeVBookImageScriptURL(zipURL: String, scriptName: String, input: String, effectiveHost: String) -> String? {
        let payload: [String: String] = [
            "zip": zipURL,
            "script": scriptName,
            "input": input,
            "host": effectiveHost
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return vbookImageScriptSchemePrefix + b64
    }

    private final class VBookImageDecodeCoalescer: @unchecked Sendable {
        static let shared = VBookImageDecodeCoalescer()
        private let lock = NSLock()
        private var inFlight: [String: (token: UUID, task: Task<Data?, Never>)] = [:]
        private let cache: NSCache<NSString, NSData> = {
            let c = NSCache<NSString, NSData>()
            c.countLimit = 48
            c.totalCostLimit = 32 * 1024 * 1024
            return c
        }()

        func decode(_ key: String, work: @escaping @Sendable () async -> Data?) async -> Data? {
            if let hit = cache.object(forKey: key as NSString) {
                return hit as Data
            }
            let task: Task<Data?, Never> = lock.withLock {
                if let existing = inFlight[key] {
                    return existing.task
                }
                let token = UUID()
                let created = Task<Data?, Never> {
                    let result = await work()
                    if let result, !result.isEmpty {
                        self.cache.setObject(result as NSData, forKey: key as NSString, cost: result.count)
                    }
                    self.lock.withLock {
                        if self.inFlight[key]?.token == token {
                            self.inFlight.removeValue(forKey: key)
                        }
                    }
                    return result
                }
                inFlight[key] = (token, created)
                return created
            }
            return await task.value
        }
    }

    static func decodeVBookImageScriptURL(_ urlString: String) async -> Data? {
        guard isVBookImageScriptURL(urlString) else { return nil }
        return await VBookImageDecodeCoalescer.shared.decode(urlString) {
            let encoded = String(urlString.dropFirst(vbookImageScriptSchemePrefix.count))
            guard let jsonData = VBookJSRuntime.decodeFlexibleBase64(encoded),
                  let dict = (try? JSONSerialization.jsonObject(with: jsonData)) as? [String: String],
                  let zipURL = dict["zip"], !zipURL.isEmpty,
                  let scriptName = dict["script"], !scriptName.isEmpty,
                  let input = dict["input"], !input.isEmpty,
                  let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else {
                return nil
            }
            let host = dict["host"] ?? ""
            let res = await VBookJSRuntime.executeScript(
                named: scriptName,
                in: pkg,
                arguments: [input],
                overrideBaseHost: host.isEmpty ? nil : host,
                timeoutSeconds: 10.0,
                priority: true
            )
            guard res.ok else { return nil }
            var b64 = (res.dataJSON.string ?? res.dataJSON["data"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !b64.isEmpty else { return nil }
            if b64.lowercased().hasPrefix("data:image/"), let comma = b64.firstIndex(of: ",") {
                b64 = String(b64[b64.index(after: comma)...])
            }
            return VBookJSRuntime.decodeFlexibleBase64(b64)
        }
    }

    /// Extracts a clean HTTP(S), `data:image/`, or `vbook-img://` image URL from a vBook comic page entry
    /// (preserving `#meine_ct_drm=` while stripping `#script=...` fragments and trailing space-delimited DRM JSON payloads).
    static func sanitizeVBookImageURL(_ raw: String, fallbackOrigin: URL?) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased().hasPrefix("data:image/") {
            return trimmed.count > 256 ? trimmed : nil
        }
        if isVBookImageScriptURL(trimmed) {
            return trimmed
        }
        let (withoutCTDRM, ctDRMToken) = CuuTruyenDRMDescrambler.splitURLAndDRM(trimmed)
        let noFragment = withoutCTDRM.components(separatedBy: "#").first ?? withoutCTDRM
        let cleanToken: String = {
            if let rx = trailingJSONBracketRegex,
               let m = rx.firstMatch(in: noFragment, range: NSRange(noFragment.startIndex..., in: noFragment)),
               let spaceJSON = Range(m.range, in: noFragment) {
                return String(noFragment[..<spaceJSON.lowerBound])
            }
            if noFragment.contains(" "),
               let firstToken = noFragment.components(separatedBy: .whitespacesAndNewlines).first,
               firstToken.lowercased().hasPrefix("http") {
                return firstToken
            }
            return noFragment
        }()
        guard let resolved = DynamicAPIMapper.resolveAssetURL(cleanToken, baseURL: nil, fallbackOrigin: fallbackOrigin) else {
            return nil
        }
        let upgraded = MangaImageURLUpgrader.upgrade(resolved).primaryURL
        return CuuTruyenDRMDescrambler.attachDRM(ctDRMToken, to: upgraded)
    }

    private static let trailingJSONBracketRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\s+[\[\{]"#)
    private static let cuuTruyenChapterIDRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"/chapters/(\d+)"#)

    /// Resolves comic page URLs from `vbook://chap|<zipURL>|<chapURL>`
    static func resolveComicPages(detailSchemeURL: String) async -> [String] {
        clearComicPageDiagnostic()
        if detailSchemeURL.hasPrefix("vbook://chap|") {
            let parts = String(detailSchemeURL.dropFirst("vbook://".count))
                .split(separator: "|", maxSplits: 2)
                .map(String.init)
            if parts.count == 3 {
                let fastZip = parts[1]
                let fastChap = Self.stripWPMangaPrefix(parts[2]).trimmingCharacters(in: .whitespacesAndNewlines)
                if !fastChap.isEmpty,
                   (MinoTruyenNativeEngine.isMinoTruyenHost(fastChap) || MinoTruyenNativeEngine.isMinoTruyenPluginZipURL(fastZip)) {
                    let nativePages = await MinoTruyenNativeEngine.resolveChapterPages(rawTarget: fastChap)
                    if !nativePages.isEmpty {
                        return nativePages
                    }
                    if let diag = MangaChapterPageResolver.takeLastDiagnostic() {
                        recordComicPageDiagnostic(diag)
                    }
                }
            }
        }
        guard let (pkg, zipURL, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL) else {
            recordComicPageDiagnostic("Liên kết chương vBook không hợp lệ hoặc không tải được plugin.")
            return []
        }
        guard let chapFile = pkg.manifest.script["chap"] else {
            recordComicPageDiagnostic("Plugin \(pkg.manifest.metadata.name) thiếu script chap.js.")
            return []
        }

        var nativeCuuTruyenDiag: String? = nil
        let lowerChap = chapURL.lowercased()
        if (lowerChap.contains("cuutruyen") || pkg.baseHost.lowercased().contains("cuutruyen")),
           let rx = cuuTruyenChapterIDRegex,
           let m = rx.firstMatch(in: chapURL, range: NSRange(chapURL.startIndex..., in: chapURL)),
           let idRange = Range(m.range(at: 1), in: chapURL) {
            let chapID = String(chapURL[idRange])
            let apiBase = (effectiveHost.isEmpty ? "https://cuutruyen.net" : effectiveHost).trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v2"
            let ctItem = CatalogItem(
                id: "vbook-ct-\(chapID)",
                title: "Chapter \(chapID)",
                subtitle: pkg.manifest.metadata.name,
                kind: .manga,
                symbol: MediaKind.manga.symbol,
                streamURL: nil,
                coverURL: nil,
                detailURL: "cuutruyen://chapter|\(apiBase)|\(chapID)"
            )
            let nativePages = await MangaChapterPageResolver.resolvePages(for: ctItem)
            if !nativePages.isEmpty {
                return nativePages
            }
            nativeCuuTruyenDiag = MangaChapterPageResolver.takeLastDiagnostic()
        }

        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL], overrideBaseHost: effectiveHost, timeoutSeconds: 12.0, priority: true)
        let httpPageURLObj: URL? = {
            guard let u = URL(string: chapURL),
                  let scheme = u.scheme?.lowercased(),
                  (scheme == "http" || scheme == "https"),
                  u.host?.isEmpty == false else { return nil }
            return u
        }()
        let origin = httpPageURLObj.flatMap { URL(string: originPrefix(for: $0.absoluteString) ?? "") } ?? URL(string: effectiveHost)
        let originReferer: String? = {
            if !effectiveHost.isEmpty {
                return effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
            }
            if let u = httpPageURLObj, let pref = originPrefix(for: u.absoluteString) {
                return pref + "/"
            }
            return nil
        }()
        let fullChapterReferer: String? = httpPageURLObj?.absoluteString ?? originReferer

        func registerEntryHeaders(
            for pageURL: String,
            entry: JSONValue,
            requiresNoReferer: Bool,
            explicitHosts: inout Set<String>
        ) {
            guard let host = URL(string: CuuTruyenDRMDescrambler.splitURLAndDRM(pageURL).cleanURL)?.host?.lowercased() else { return }
            if let hdrs = entry["headers"]?.object, !hdrs.isEmpty {
                var hDict: [String: String] = [:]
                for (k, v) in hdrs {
                    if let s = v.stringified, !s.isEmpty { hDict[k] = s }
                }
                if !hDict.isEmpty {
                    CloudHTTPAuthRegistry.shared.register(host: host, headers: hDict)
                    explicitHosts.insert(host)
                }
            } else if requiresNoReferer {
                CloudHTTPAuthRegistry.shared.register(
                    host: host,
                    headers: ["User-Agent": LiveMangaSourceEngine.browserUA]
                )
                explicitHosts.insert(host)
            }
        }

        func parseChapResult(_ scriptRes: VBookJSResult) -> (pages: [String], explicitHosts: Set<String>, note: String?) {
            var filtered: [String] = []
            var rawSanitized: [String] = []
            var rawEntries: [(url: String, entry: JSONValue, requiresNoReferer: Bool)] = []
            var hosts: Set<String> = []
            guard scriptRes.ok else {
                let err = scriptRes.error?.trimmingCharacters(in: .whitespacesAndNewlines)
                return ([], hosts, (err?.isEmpty == false) ? err : "chap.js trả về lỗi.")
            }
            if let arr = scriptRes.dataJSON.array {
                let imageKeys = ["link", "url", "src", "data", "image"]
                for entry in arr {
                    var candidateLinks: [String] = []
                    if let s = entry.string, !s.isEmpty {
                        candidateLinks.append(s)
                    } else {
                        for ik in imageKeys {
                            if let s = entry[ik]?.string, !s.isEmpty {
                                candidateLinks.append(s)
                                break
                            }
                        }
                        if let fallbacks = entry["fallback"]?.array {
                            for fb in fallbacks {
                                if let fbStr = (fb.string ?? fb["url"]?.string ?? fb["link"]?.string), !fbStr.isEmpty {
                                    candidateLinks.append(fbStr)
                                }
                            }
                        }
                    }

                    if let scriptName = entry["script"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !scriptName.isEmpty,
                       let primaryInput = candidateLinks.first {
                        let rewrittenInput = VBookDomainOverrideRegistry.rewriteString(
                            primaryInput,
                            originalBaseHost: pkg.baseHost,
                            effectiveBaseHost: effectiveHost
                        )
                        if let lazyURL = makeVBookImageScriptURL(
                            zipURL: zipURL,
                            scriptName: scriptName,
                            input: rewrittenInput,
                            effectiveHost: effectiveHost
                        ) {
                            filtered.append(lazyURL)
                            rawSanitized.append(lazyURL)
                            if let hdrs = entry["headers"]?.object, !hdrs.isEmpty,
                               let rawHTTP = sanitizeVBookImageURL(rewrittenInput, fallbackOrigin: httpPageURLObj ?? origin),
                               let host = URL(string: rawHTTP)?.host?.lowercased() {
                                var hDict: [String: String] = [:]
                                for (k, v) in hdrs {
                                    if let s = v.stringified, !s.isEmpty { hDict[k] = s }
                                }
                                if !hDict.isEmpty {
                                    CloudHTTPAuthRegistry.shared.register(host: host, headers: hDict)
                                    hosts.insert(host)
                                }
                            }
                            continue
                        }
                    }

                    var chosenURL: String? = nil
                    var chosenRequiresNoReferer = false
                    var firstSanitized: String? = nil
                    var firstSanitizedRequiresNoReferer = false
                    var backupURLs: [String] = []
                    for cand in candidateLinks {
                        guard let resolved = sanitizeVBookImageURL(cand, fallbackOrigin: httpPageURLObj ?? origin) else { continue }
                        let noRef = cand.lowercased().contains("referrerpolicy=no-referrer")
                        if firstSanitized == nil {
                            firstSanitized = resolved
                            firstSanitizedRequiresNoReferer = noRef
                        }
                        if !MangaChapterPageResolver.isBannerOrPlaceholderImageURL(resolved) {
                            if chosenURL == nil {
                                chosenURL = resolved
                                chosenRequiresNoReferer = noRef
                            } else if resolved != chosenURL && !backupURLs.contains(resolved) {
                                backupURLs.append(resolved)
                            }
                        }
                    }
                    let drmToken = entry["drm_data"]?.string ?? entry["drmData"]?.string
                    if var rawFirst = firstSanitized {
                        if let drm = drmToken, !drm.isEmpty {
                            rawFirst = CuuTruyenDRMDescrambler.attachDRM(drm, to: rawFirst)
                        }
                        rawSanitized.append(rawFirst)
                        rawEntries.append((url: rawFirst, entry: entry, requiresNoReferer: firstSanitizedRequiresNoReferer))
                    }
                    guard var finalPageURL = chosenURL else { continue }
                    if let drm = drmToken, !drm.isEmpty {
                        finalPageURL = CuuTruyenDRMDescrambler.attachDRM(drm, to: finalPageURL)
                    }
                    filtered.append(finalPageURL)
                    registerEntryHeaders(for: finalPageURL, entry: entry, requiresNoReferer: chosenRequiresNoReferer, explicitHosts: &hosts)
                    if !backupURLs.isEmpty {
                        MangaImageFallbackRegistry.shared.register(primary: finalPageURL, fallbacks: backupURLs)
                        for fb in backupURLs {
                            registerEntryHeaders(for: fb, entry: entry, requiresNoReferer: chosenRequiresNoReferer, explicitHosts: &hosts)
                        }
                        if entry["headers"]?.object == nil && !chosenRequiresNoReferer {
                            let httpBackups = backupURLs.filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
                            if !httpBackups.isEmpty {
                                registerImageHostHeaders(httpBackups, refererBase: fullChapterReferer ?? effectiveHost)
                            }
                        }
                    }
                }
                let fallback = Self.resolveFilteredComicPagesWithFallback(filtered: filtered, rawSanitized: rawSanitized)
                if fallback.usedFallback {
                    for item in rawEntries {
                        registerEntryHeaders(for: item.url, entry: item.entry, requiresNoReferer: item.requiresNoReferer, explicitHosts: &hosts)
                    }
                }
                return (fallback.pages, hosts, fallback.note)
            } else if let htmlOrText = scriptRes.dataJSON.string, !htmlOrText.isEmpty, let targetPageURL = httpPageURLObj ?? origin {
                let doc = HTMLParser.parse(htmlOrText, baseURL: targetPageURL)
                let extracted = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: targetPageURL, selector: "", rawHTML: htmlOrText)
                return (extracted, hosts, extracted.isEmpty ? "0 ảnh sau khi lọc" : nil)
            }
            return ([], hosts, "chap.js trả về dữ liệu trống")
        }

        let initialParsed = parseChapResult(res)
        var out: [String] = initialParsed.pages
        var explicitHeaderHosts: Set<String> = initialParsed.explicitHosts
        var chapDiagnosticNote: String? = initialParsed.note

        let isDuaLeo = lowerChap.contains("dualeotruyen")
        let isJSONChapURL = httpPageURLObj.map { isJSONAPIEndpointURL($0) } ?? false

        // Fallback & `<canvas>` / DuaLeo V12 upgrade: when `chap.js` returns <= 2 pages (e.g. only 1-2 credit banners around `<canvas>` pages), inspect chapter HTML
        var fetchedHTML: String? = nil
        var fallbackHTTPStatus: Int? = nil
        var fallbackNetworkError: String? = nil
        var fallbackSawChallenge = false
        if !isJSONChapURL && ((isDuaLeo && out.count < 3) || out.count <= 2),
           let pageURL = httpPageURLObj,
           !SharedDeadHostCache.shared.isDeadHost(pageURL.host) {
            var req = URLRequest(url: pageURL)
            req.timeoutInterval = 7.5
            if let originReferer {
                req.setValue(originReferer, forHTTPHeaderField: "Referer")
            }
            MeineFastCDN.applyFastTransport(to: &req)
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(
                    WebViewCookieBridge.syncedUserAgent(forHost: pageURL.host) ?? LiveMangaSourceEngine.browserUA,
                    forHTTPHeaderField: "User-Agent"
                )
            }
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                if let http = resp as? HTTPURLResponse {
                    fallbackHTTPStatus = http.statusCode
                    SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? pageURL.host)
                    let html = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) ?? ""
                    fetchedHTML = html
                    let resolvedPageURL = http.url ?? pageURL
                    let cfMitigated = (http.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased().contains("challenge")
                    if http.statusCode == 403 || http.statusCode == 503 || cfMitigated {
                        fallbackSawChallenge = true
                    } else if (200..<300).contains(http.statusCode), !html.isEmpty {
                        if HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: html, title: "") {
                            fallbackSawChallenge = true
                        }
                        let minUpgradeCount = out.isEmpty ? 1 : max(3, out.count + 1)
                        if isDuaLeo {
                            let v12Pages = DuaLeoV10Decoder.extractPages(fromHTML: html, pageURL: resolvedPageURL)
                            if v12Pages.count >= minUpgradeCount {
                                out = v12Pages
                            }
                        }
                        if (isDuaLeo && out.count < 3) || out.count <= 2 {
                            let detailed = MangaChapterPageResolver.extractHTMLChapterImagesDetailed(html: html, pageURL: resolvedPageURL)
                            if detailed.pages.count >= minUpgradeCount {
                                out = detailed.pages
                            }
                        }
                        if out.isEmpty {
                            let doc = HTMLParser.parse(html, baseURL: resolvedPageURL)
                            let scraped = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: resolvedPageURL, selector: "", rawHTML: html)
                            if scraped.count > out.count {
                                out = scraped
                            }
                        }
                    }
                }
            } catch {
                SharedDeadHostCache.shared.recordTransportError(error, for: pageURL)
                fallbackNetworkError = error.localizedDescription
            }
        }

        // Escalate to offscreen WKWebView whenever `out.isEmpty` or `<= 2` pages with `<canvas>` / DuaLeo / WebKit JS challenge
        var triedWebView = false
        var wvFilteredAllCount = 0
        if !isJSONChapURL
            && fallbackNetworkError == nil
            && fallbackHTTPStatus != 429
            && ((isDuaLeo && out.count < 3) || out.count <= 2),
           let pageURL = httpPageURLObj,
           !SharedDeadHostCache.shared.isDeadHost(pageURL.host) {
            let lowerHTML = (fetchedHTML ?? "").lowercased()
            let hasDynamicOrCanvasMarkers = lowerHTML.contains("<canvas")
                || lowerHTML.contains("__v7")
                || lowerHTML.contains("data-sv1")
                || lowerHTML.contains("cf-browser-verification")
                || lowerHTML.contains("just a moment")
            let needsWebView = out.isEmpty
                || isDuaLeo
                || hasDynamicOrCanvasMarkers
                || res.sawChallengeOrBlocked
                || fallbackSawChallenge
            if needsWebView {
                triedWebView = true
                if res.sawChallengeOrBlocked || fallbackSawChallenge {
                    await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: pageURL.host)
                }
                let minUpgradeCount = out.isEmpty ? 1 : max(3, out.count + 1)
                let rawWVPages = await HeadlessWebViewFetcher.shared.extractChapterImagesViaWebView(
                    url: pageURL,
                    referer: fullChapterReferer,
                    timeout: 10.0
                )
                let wvPages = rawWVPages.filter { !MangaChapterPageResolver.isBannerOrPlaceholderImageURL($0) }
                if wvPages.isEmpty && !rawWVPages.isEmpty {
                    wvFilteredAllCount = rawWVPages.count
                }
                if wvPages.count >= minUpgradeCount {
                    out = wvPages
                } else if wvPages.isEmpty && res.sawChallengeOrBlocked && !Task.isCancelled {
                    // WKWebView may have just cleared Cloudflare cookies for an API-backed comic plugin; clear fast cache & re-run chap.js once.
                    clearFastFetchCacheForHost(pageURL.host, effectiveHost: effectiveHost)
                    let retryRes = await VBookJSRuntime.executeScript(
                        named: chapFile,
                        in: pkg,
                        arguments: [chapURL],
                        overrideBaseHost: effectiveHost,
                        timeoutSeconds: 10.0,
                        priority: true
                    )
                    let retryParsed = parseChapResult(retryRes)
                    if retryParsed.pages.count > out.count {
                        out = retryParsed.pages
                        explicitHeaderHosts.formUnion(retryParsed.explicitHosts)
                    } else if let retryNote = retryParsed.note, !retryNote.isEmpty {
                        chapDiagnosticNote = retryNote
                    }
                }
            }
        }

        if !out.isEmpty {
            let unauthed = explicitHeaderHosts.isEmpty
                ? out
                : out.filter { urlStr in
                    guard !urlStr.lowercased().hasPrefix("data:"), !isVBookImageScriptURL(urlStr),
                          let host = URL(string: CuuTruyenDRMDescrambler.splitURLAndDRM(urlStr).cleanURL)?.host?.lowercased() else { return false }
                    return !explicitHeaderHosts.contains(host)
                }
            let httpOnly = unauthed.filter { $0.hasPrefix("http://") || $0.hasPrefix("https://") }
            if !httpOnly.isEmpty {
                registerImageHostHeaders(httpOnly, refererBase: fullChapterReferer ?? effectiveHost)
            }
            return out
        }

        var diagParts: [String] = []
        if let err = res.error?.trimmingCharacters(in: .whitespacesAndNewlines), !err.isEmpty {
            diagParts.append(err)
        } else if let note = chapDiagnosticNote?.trimmingCharacters(in: .whitespacesAndNewlines), !note.isEmpty {
            diagParts.append(note)
        } else if res.ok && res.dataJSON.array?.isEmpty == true {
            diagParts.append("0 ảnh sau khi lọc")
        }
        if let status = fallbackHTTPStatus, !(200..<300).contains(status),
           !diagParts.contains(where: { $0.contains("HTTP \(status)") }) {
            diagParts.append("HTTP \(status)")
        } else if diagParts.isEmpty, let netErr = fallbackNetworkError, !netErr.isEmpty {
            diagParts.append(netErr)
        }
        if (res.sawChallengeOrBlocked || fallbackSawChallenge),
           !diagParts.contains(where: { $0.localizedCaseInsensitiveContains("cloudflare") }) {
            diagParts.append("Cloudflare / Yêu cầu xác minh")
        }
        if triedWebView {
            if wvFilteredAllCount > 0 {
                diagParts.append("WKWebView: 0 ảnh sau khi lọc (loại \(wvFilteredAllCount))")
            } else {
                diagParts.append("WKWebView không thấy ảnh")
            }
        }
        if diagParts.isEmpty, let ctDiag = nativeCuuTruyenDiag, !ctDiag.isEmpty {
            diagParts.append(ctDiag)
        }
        if diagParts.isEmpty {
            diagParts.append("Không tìm thấy ảnh trang chương.")
        }
        recordComicPageDiagnostic(diagParts.joined(separator: " · "))
        return []
    }

    /// Detailed novel chapter resolver surfacing plugin/decrypt errors to `NovelReaderView` instead of generic `"Chương trống"`.
    static func resolveNovelChapterDetailed(detailSchemeURL: String) async -> (title: String?, body: String?, error: String?) {
        guard let (pkg, _, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL) else {
            return (nil, nil, "Không tải được gói plugin vBook cho chương này.")
        }
        guard let chapFile = pkg.manifest.script["chap"] else {
            return (nil, nil, "Plugin \(pkg.manifest.metadata.name) không khai báo script chap.js.")
        }

        func extractNovelResult(from res: VBookJSResult) -> (title: String?, body: String?, error: String?) {
            guard res.ok else {
                return (nil, nil, res.error ?? "Plugin trả về lỗi khi tải chương.")
            }
            let rawHTML: String? = {
                if let s = res.dataJSON.string, !s.isEmpty { return s }
                if let obj = res.dataJSON.object {
                    if let textStr = obj["content"]?.string ?? obj["text"]?.string ?? obj["data"]?.string ?? obj["html"]?.string, !textStr.isEmpty {
                        return textStr
                    }
                    if let arr = (obj["images"]?.array ?? obj["data"]?.array), !arr.isEmpty {
                        let urls = arr.compactMap { $0.string ?? $0["url"]?.string ?? $0["src"]?.string ?? $0["link"]?.string }
                        if !urls.isEmpty {
                            return urls.map { "<p><img src=\"\($0)\" /></p>" }.joined(separator: "\n")
                        }
                    }
                }
                if let arr = res.dataJSON.array, !arr.isEmpty {
                    let strings = arr.compactMap { item -> String? in
                        if let s = item.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
                        if let o = item.object,
                           let u = (o["url"]?.string ?? o["src"]?.string ?? o["link"]?.string ?? o["content"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !u.isEmpty {
                            return u
                        }
                        return nil
                    }
                    if !strings.isEmpty {
                        let originURL = URL(string: chapURL) ?? URL(string: effectiveHost)
                        var resolvedImgs: [String] = []
                        let looksLikeImages = strings.allSatisfy { s in
                            let low = s.lowercased()
                            return low.hasPrefix("http://") || low.hasPrefix("https://") || low.hasPrefix("//")
                                || low.range(of: #"\.(?:jpg|jpeg|png|webp|gif|avif)(?:\?|$)"#, options: .regularExpression) != nil
                        }
                        if looksLikeImages {
                            for rawImg in strings {
                                if let cleanImg = sanitizeVBookImageURL(rawImg, fallbackOrigin: originURL) {
                                    resolvedImgs.append(cleanImg)
                                }
                            }
                            if !resolvedImgs.isEmpty {
                                registerImageHostHeaders(resolvedImgs, refererBase: chapURL.hasPrefix("http") ? chapURL : effectiveHost)
                                return resolvedImgs.map { "<p><img src=\"\($0)\" /></p>" }.joined(separator: "\n")
                            }
                        }
                        return strings.joined(separator: "\n<br/>\n")
                    }
                }
                return nil
            }()
            let extractedTitle = res.data2 ?? res.dataJSON["title"]?.string ?? res.dataJSON["name"]?.string
            guard let rawHTML, !rawHTML.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return (extractedTitle, nil, "Nguồn trả về nội dung chương rỗng (có thể chương VIP hoặc yêu cầu đăng nhập trên Web).")
            }
            let cleanText = formatNovelHTMLPreservingParagraphs(rawHTML)
            guard !cleanText.isEmpty else {
                return (extractedTitle, nil, "Không trích xuất được văn bản từ dữ liệu chương.")
            }
            return (extractedTitle, cleanText, nil)
        }

        let res = await VBookJSRuntime.executeScript(
            named: chapFile,
            in: pkg,
            arguments: [chapURL],
            overrideBaseHost: effectiveHost,
            timeoutSeconds: 16.0,
            priority: true
        )
        var parsed = extractNovelResult(from: res)
        if parsed.body != nil || Task.isCancelled {
            return parsed
        }

        // Single headless WKWebView warm-up + `chap.js` retry (mirroring `resolvePlayableTrackDetailed`)
        // when `chap.js` failed, hit 403/503/challenge, or returned empty text.
        let chapterPageURL: URL? = {
            let trimmed = chapURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseOrigin = URL(string: effectiveHost.isEmpty ? pkg.baseHost : effectiveHost)
            let resolvedStr: String
            if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
                resolvedStr = trimmed
            } else if let baseOrigin, let abs = URL(string: trimmed, relativeTo: baseOrigin)?.absoluteURL.absoluteString {
                resolvedStr = abs
            } else {
                resolvedStr = trimmed
            }
            let candidate = URL(string: resolvedStr)
                ?? resolvedStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
            guard let u = candidate,
                  let scheme = u.scheme?.lowercased(),
                  (scheme == "https" || scheme == "http"),
                  u.host?.isEmpty == false else { return nil }
            return u
        }()

        if let pageURL = chapterPageURL, !SharedDeadHostCache.shared.isDeadHost(pageURL.host) {
            let refererHeader = effectiveHost.isEmpty
                ? pageURL.absoluteString
                : (effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/"))
            if res.sawChallengeOrBlocked {
                WebViewCookieBridge.purgeClearanceCookies(forHost: pageURL.host)
            }
            var needsInteractive = false
            switch await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: pageURL, referer: refererHeader, timeout: 6.5) {
            case .html, .failed:
                break
            case .needsInteractiveChallenge:
                needsInteractive = true
            }
            if needsInteractive {
                return (parsed.title, nil, "Trang đang yêu cầu xác minh truy cập (Cloudflare). Hãy mở trên Web để xác minh.")
            }
            if !Task.isCancelled {
                VBookJSRuntime.clearFastFetchCache(forHost: pageURL.host)
                let retryRes = await VBookJSRuntime.executeScript(
                    named: chapFile,
                    in: pkg,
                    arguments: [chapURL],
                    overrideBaseHost: effectiveHost,
                    timeoutSeconds: 14.0,
                    priority: true
                )
                let retryParsed = extractNovelResult(from: retryRes)
                if retryParsed.body != nil {
                    return retryParsed
                }
                if let retryErr = retryParsed.error, !retryErr.isEmpty {
                    parsed = retryParsed
                }
            }
        }
        return parsed
    }

    /// Resolves novel chapter text from `vbook://chap|<zipURL>|<chapURL>` while preserving clean paragraph breaks (`<p>`, `<br>`, `<div>`).
    static func resolveNovelChapter(detailSchemeURL: String) async -> (title: String?, body: String)? {
        let detailed = await resolveNovelChapterDetailed(detailSchemeURL: detailSchemeURL)
        guard let body = detailed.body, !body.isEmpty else { return nil }
        return (detailed.title, body)
    }

    private static let novelStripNonContentTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<(?:script|style|noscript|iframe)\b[^>]*>.*?</(?:script|style|noscript|iframe)>"#
    )
    private static let novelInlineImgTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<img\b[^>]*?\b(?:data-src|src)\s*=\s*["'](https?://[^"'\s>]+)["'][^>]*>"#
    )
    private static let novelBreakTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?i)<br\s*/?>"#)
    private static let novelHorizontalRuleRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?i)<hr\s*/?>"#)
    private static let novelCloseBlockTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)</(?:p|div|li|h[1-6]|blockquote|tr|section|article|pre)>"#
    )
    private static let novelOpenBlockTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)<(?:p|div|tr|section|article|pre)\b[^>]*>"#
    )
    private static let novelTableCellTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?i)</?td\b[^>]*>"#)
    private static let novelStripRemainingTagRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"(?is)</?[a-z!/][^>]*>"#)

    private static func replacingRegex(_ rx: NSRegularExpression?, in text: String, with template: String) -> String {
        guard let rx, !text.isEmpty else { return text }
        let ns = text as NSString
        return rx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: template)
    }

    static func formatNovelHTMLPreservingParagraphs(_ rawHTML: String) -> String {
        var s = replacingRegex(novelStripNonContentTagRegex, in: rawHTML, with: "")
        s = replacingRegex(novelInlineImgTagRegex, in: s, with: "\n[MEINE_IMG]$1\n")
        s = replacingRegex(novelBreakTagRegex, in: s, with: "\n")
        s = replacingRegex(novelHorizontalRuleRegex, in: s, with: "\n\n")
        s = replacingRegex(novelCloseBlockTagRegex, in: s, with: "\n\n")
        s = replacingRegex(novelOpenBlockTagRegex, in: s, with: "\n")
        s = replacingRegex(novelTableCellTagRegex, in: s, with: " ")
        s = replacingRegex(novelStripRemainingTagRegex, in: s, with: "")
        s = MediaFolderGrouper.decodeHTMLEntities(s)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let paragraphs = s
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        if !paragraphs.isEmpty {
            return paragraphs.joined(separator: "\n\n")
        }
        return HTMLParser.parse(rawHTML).text()
    }

    struct VBookWebPlayerCandidate: Equatable, Hashable, Sendable {
        let title: String
        let url: String?
        let html: String?
        let baseURL: String?
        let headers: [String: String]
        let isExplicitWebView: Bool

        var suppressionKey: String {
            url ?? baseURL ?? title
        }
    }

    struct VBookResolvedTrack: Sendable {
        let streamURL: String?
        let headers: [String: String]
        let mirrors: [String]
        let mirrorHeaders: [String: [String: String]]
        let subtitles: [(label: String, url: String)]
        let webCandidates: [VBookWebPlayerCandidate]
        let prefersWebView: Bool
        let skipMarkers: SourceSkipMarkerSpan?

        init(
            streamURL: String?,
            headers: [String: String],
            mirrors: [String],
            mirrorHeaders: [String: [String: String]] = [:],
            subtitles: [(label: String, url: String)] = [],
            webCandidates: [VBookWebPlayerCandidate],
            prefersWebView: Bool,
            skipMarkers: SourceSkipMarkerSpan? = nil
        ) {
            self.streamURL = streamURL
            self.headers = headers
            self.mirrors = mirrors
            self.mirrorHeaders = mirrorHeaders
            self.subtitles = subtitles
            self.webCandidates = webCandidates
            self.prefersWebView = prefersWebView
            self.skipMarkers = skipMarkers
        }
    }

    static func unwrapDoubleM3U8ProxyAndPlayerURL(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        // 1) Unwrap 2048AI duplicate `/api/v1/m3u8/proxy?path=api%2Fv1%2Fm3u8%2Fproxy%3Fpath%3D...`
        for _ in 0..<2 {
            if let r = s.range(of: "/m3u8/proxy?path=", options: .caseInsensitive) {
                let tail = String(s[r.upperBound...])
                let decodedTail = tail.removingPercentEncoding ?? tail
                if let innerRange = decodedTail.range(of: "m3u8/proxy?path=", options: .caseInsensitive) {
                    let innerPath = String(decodedTail[innerRange.upperBound...])
                    s = String(s[..<r.upperBound]) + innerPath
                    continue
                }
            }
            break
        }
        // 2) Iteratively unwrap M3U8 proxy wrappers (`proxy.*`, `/m3u8?url=`, `/m3u8-proxy?url=`) and HTML player wrappers (`player.*`, `/player/?url=`)
        for _ in 0..<4 {
            guard let u = URL(string: s),
                  let comps = URLComponents(url: u, resolvingAgainstBaseURL: false) else {
                break
            }
            let hostLow = (u.host ?? "").lowercased()
            let pathLow = u.path.lowercased()
            let isProxyOrPlayerWrapper = hostLow.hasPrefix("player.")
                || hostLow.hasPrefix("proxy.")
                || pathLow.contains("/player")
                || pathLow == "/m3u8"
                || pathLow.hasSuffix("/m3u8")
                || pathLow.contains("/m3u8-proxy")
                || pathLow.contains("/m3u8/proxy")
            guard isProxyOrPlayerWrapper,
                  let rawInner = comps.queryItems?.first(where: { ["url", "src", "path"].contains($0.name.lowercased()) })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !rawInner.isEmpty else {
                break
            }
            let inner = (rawInner.lowercased().hasPrefix("http%3a") || rawInner.lowercased().hasPrefix("https%3a"))
                ? (rawInner.removingPercentEncoding ?? rawInner)
                : rawInner
            let innerLow = inner.lowercased()
            guard innerLow.hasPrefix("https://") || innerLow.hasPrefix("http://") else {
                break
            }
            if innerLow.contains(".m3u8") || innerLow.contains("/player") || innerLow.contains("/m3u8") {
                s = inner
                continue
            }
            break
        }
        return s
    }

    private static func cleanTrackURL(_ raw: String, effectiveHost: String = "") -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("@url:") {
            s = String(s.dropFirst("@url:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("`") && s.hasSuffix("`") && s.count >= 2 {
                s = String(s.dropFirst().dropLast())
            }
        }
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        if s.hasPrefix("//") {
            s = "https:" + s
        } else if s.hasPrefix("/") && !s.hasPrefix("//") && !effectiveHost.isEmpty {
            s = LoadedVBookPackage.originOnly(effectiveHost) + s
        }
        return unwrapDoubleM3U8ProxyAndPlayerURL(s)
    }

    private static func isDirectPlayableMediaURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        let noQuery = lower.components(separatedBy: "?").first?.components(separatedBy: "#").first ?? lower
        if noQuery.contains("/player") || noQuery.contains("/embed") || noQuery.hasSuffix(".html") || noQuery.hasSuffix(".htm") {
            return false
        }
        let mediaExts = [".m3u8", ".mp4", ".m4v", ".mov", ".mp3", ".m4a", ".aac", ".flac", ".ogg", ".opus", ".wav", ".webm", ".ts", ".mpd"]
        if mediaExts.contains(where: { noQuery.hasSuffix($0) }) { return true }
        if lower.contains("/m3u8/proxy") || lower.contains("/hls/") || lower.contains("format=m3u8") || lower.contains("type=m3u8")
            || lower.contains("mime=video") || lower.contains("mime=audio")
            || lower.contains("googlevideo.com/videoplayback") {
            return true
        }
        return false
    }

    private static func isKnownWebEmbedHost(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        let markers = [
            "youtube.com/embed", "youtube-nocookie.com/embed", "youtu.be/",
            "player.vimeo.com", "dailymotion.com/embed", "dailymotion.com/player", "geo.dailymotion.com/player", "ok.ru/videoembed",
            "streamfree.", "vidsrc.", "2embed.", "multiembed.", "embedsoap.",
            "filemoon.", "dood.", "d000d.", "streamtape.", "voe.sx", "mixdrop.",
            "hydrax.", "abyss.to", "short.ink", "playhydrax."
        ]
        if markers.contains(where: { lower.contains($0) }) { return true }
        return false
    }

    private static func extractInlineM3U8Content(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#EXTM3U") {
            return trimmed
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("data:") && (lower.contains("mpegurl") || lower.contains("m3u8")),
           let comma = trimmed.firstIndex(of: ",") {
            let meta = lower[..<comma]
            let payload = String(trimmed[trimmed.index(after: comma)...])
            if meta.contains(";base64"),
               let d = VBookJSRuntime.decodeFlexibleBase64(payload),
               let text = String(data: d, encoding: .utf8),
               text.contains("#EXTM3U") {
                return text
            }
            if let decoded = payload.removingPercentEncoding, decoded.contains("#EXTM3U") {
                return decoded
            }
        }
        return nil
    }

    static let trackSchemePrefix = "vbook://track|"

    static func isTrackScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.hasPrefix(trackSchemePrefix)
    }

    private static func makeLazyTrackScheme(zipURL: String, effectiveHost: String, track: JSONValue) -> String? {
        guard let data = try? JSONEncoder().encode(track), !data.isEmpty else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return "\(trackSchemePrefix)\(zipURL)|\(effectiveHost)|\(b64)"
    }

    private static func unpackTrackScheme(_ schemeURL: String) async -> (LoadedVBookPackage, String, String, JSONValue)? {
        guard schemeURL.hasPrefix(trackSchemePrefix) else { return nil }
        let stripped = String(schemeURL.dropFirst(trackSchemePrefix.count))
        let parts = stripped.split(separator: "|", maxSplits: 2, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 3, !parts[0].isEmpty, !parts[2].isEmpty else { return nil }
        let zipURL = parts[0]
        guard let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL),
              let jsonData = VBookJSRuntime.decodeFlexibleBase64(parts[2]),
              let trackJSON = JSONValue.decodeFast(from: jsonData) else {
            return nil
        }
        let registryHost = VBookDomainOverrideRegistry.shared.effectiveBaseHost(for: pkg, zipURL: zipURL)
        let savedHost = parts[1].trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveHost: String = {
            if !registryHost.isEmpty { return registryHost }
            if !savedHost.isEmpty { return RuntimeDomainRedirectRegistry.shared.rewriteURLString(savedHost) }
            return ""
        }()
        return (pkg, zipURL, effectiveHost, trackJSON)
    }

    /// Resolves a lazy `vbook://track|<zipURL>|<effectiveHost>|<base64(trackJSON)>` backup mirror on demand
    /// when the user switches servers or auto-failover triggers.
    static func resolveTrack(_ trackSchemeURL: String) async -> VBookResolvedTrack? {
        if isTrackScheme(trackSchemeURL) {
            guard let (pkg, zipURL, effectiveHost, trackJSON) = await unpackTrackScheme(trackSchemeURL) else {
                return nil
            }
            let initialSkip = SourceSkipMarkerParser.parse(fromJSONValue: trackJSON)
            return await resolveTracksCore(
                pkg: pkg,
                zipURL: zipURL,
                effectiveHost: effectiveHost,
                tracks: [trackJSON],
                initialSkipMarkers: initialSkip
            )
        }
        if trackSchemeURL.hasPrefix("vbook://chap|") {
            return await resolvePlayableTrackDetailed(detailSchemeURL: trackSchemeURL)
        }
        return nil
    }

    static func resolveTrack(trackSchemeURL: String) async -> VBookResolvedTrack? {
        await resolveTrack(trackSchemeURL)
    }

    static func resolveTrack(detailSchemeURL: String) async -> VBookResolvedTrack? {
        await resolveTrack(detailSchemeURL)
    }

    /// Full vBook video/audio resolver supporting `native` HLS/MP4, inline `#EXTM3U` / `data:` playlists,
    /// `webview`/`iframe` players (RoPhim, HHPanda, Bilibili TV), JSON-wrapped inline HTML embeds (Phim AI Hot),
    /// and lazy `vbook://track|...` backup mirror descriptors (avoiding serial 8-mirror `track.js` latency).
    static func resolvePlayableTrackDetailed(detailSchemeURL: String) async -> VBookResolvedTrack? {
        if isTrackScheme(detailSchemeURL) {
            return await resolveTrack(detailSchemeURL)
        }
        guard let (pkg, zipURL, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL) else {
            VaxUpstreamEngine.recordResolveDiagnostic("Không tải được gói plugin vBook")
            return nil
        }
        guard let chapFile = pkg.manifest.script["chap"] else {
            VaxUpstreamEngine.recordResolveDiagnostic("Plugin vBook thiếu tệp chap.js")
            return nil
        }

        func tracksFrom(_ res: VBookJSResult) -> [JSONValue] {
            guard res.ok else { return [] }
            if let arr = res.dataJSON.array { return arr.filter { $0 != .null } }
            if res.dataJSON != .null { return [res.dataJSON] }
            return []
        }

        // v5.46/v5.47 — `chap.js` of video plugins often fans out to several server APIs sequentially
        // (HHPanda: 4× `player.php` calls). Keep the budget tight and prioritize foreground execution.
        var chapRes = await VBookJSRuntime.executeScript(
            named: chapFile,
            in: pkg,
            arguments: [chapURL],
            overrideBaseHost: effectiveHost,
            timeoutSeconds: 12,
            priority: true
        )
        var tracks = tracksFrom(chapRes)
        var renderedEpisodeHTML: String? = nil
        var renderedEpisodeURL: URL? = nil
        var episodeNeedsInteractiveChallenge = false
        let episodePageURL: URL? = {
            let trimmed = chapURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let baseOrigin = URL(string: effectiveHost.isEmpty ? pkg.baseHost : effectiveHost)
            let resolvedStr: String
            if trimmed.lowercased().hasPrefix("http://") || trimmed.lowercased().hasPrefix("https://") {
                resolvedStr = trimmed
            } else if let baseOrigin, let abs = URL(string: trimmed, relativeTo: baseOrigin)?.absoluteURL.absoluteString {
                resolvedStr = abs
            } else {
                resolvedStr = trimmed
            }
            let candidate = URL(string: resolvedStr)
                ?? resolvedStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:))
            guard let u = candidate,
                  let scheme = u.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  u.host?.isEmpty == false else { return nil }
            return u
        }()
        let refererForEpisode: String = effectiveHost.isEmpty
            ? (episodePageURL?.absoluteString ?? chapURL)
            : (effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/"))

        // Stage 2 — only warm the episode page in a headless WKWebView and retry `chap.js` when `chap.js`
        // actually observed HTTP 403/503 or a challenge (avoiding wasted 20s waterfalls on plain empty responses).
        let chapErrLow = (chapRes.error ?? "").lowercased()
        let chapHitBlockedOrChallenge = chapRes.sawChallengeOrBlocked
            || chapErrLow.contains("403")
            || chapErrLow.contains("503")
            || chapErrLow.contains("cloudflare")
            || chapErrLow.contains("challenge")
        if tracks.isEmpty, chapHitBlockedOrChallenge, !Task.isCancelled, let pageURL = episodePageURL {
            if !chapRes.ok, let err = chapRes.error, !err.isEmpty {
                VaxUpstreamEngine.recordResolveDiagnostic("chap.js: \(err)")
            }
            switch await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: pageURL, referer: refererForEpisode, timeout: 6.0) {
            case .html(let rendered, let finalURL):
                if !rendered.isEmpty {
                    renderedEpisodeHTML = rendered
                    renderedEpisodeURL = finalURL
                }
            case .needsInteractiveChallenge:
                episodeNeedsInteractiveChallenge = true
            case .failed:
                break
            }
            if !Task.isCancelled, !episodeNeedsInteractiveChallenge {
                VBookJSRuntime.clearFastFetchCache()
                chapRes = await VBookJSRuntime.executeScript(
                    named: chapFile,
                    in: pkg,
                    arguments: [chapURL],
                    overrideBaseHost: effectiveHost,
                    timeoutSeconds: 14,
                    priority: true
                )
                tracks = tracksFrom(chapRes)
                if tracks.isEmpty, !chapRes.ok, let err = chapRes.error, !err.isEmpty {
                    VaxUpstreamEngine.recordResolveDiagnostic("chap.js: \(err)")
                }
            }
        }

        // Stage 3 — inspect rendered episode HTML for `<audio>` / `<audio><source>` tracks first,
        // then player `<iframe>` sources (Halim/WordPress themes inject them after AJAX).
        if tracks.isEmpty, let html = renderedEpisodeHTML {
            let basePage = renderedEpisodeURL ?? episodePageURL
            let audioSrcs = extractEpisodeAudioSources(from: html, pageURL: basePage)
            for (i, src) in audioSrcs.prefix(4).enumerated() {
                tracks.append(.object([
                    "title": .string(audioSrcs.count > 1 ? "Audio \(i + 1)" : "Âm thanh trang nguồn"),
                    "data": .string(src),
                    "type": .string("audio")
                ]))
            }
            let srcs = extractEpisodePlayerIframes(from: html, pageURL: basePage)
            for (i, src) in srcs.prefix(4).enumerated() {
                tracks.append(.object([
                    "title": .string(srcs.count > 1 ? "Server \(i + 1)" : "Trình phát trang nguồn"),
                    "data": .string(src),
                    "type": .string("webview")
                ]))
            }
        }

        // Stage 3b (v5.47) — Direct HHPanda `player.php` recovery if `chap.js` timed out or returned empty.
        if tracks.isEmpty, !Task.isCancelled, let pageURL = renderedEpisodeURL ?? episodePageURL,
           (pageURL.host?.lowercased().contains("hhpanda") == true) {
            let directTracks = await recoverHHPandaPlayerTracks(pageURL: pageURL, html: renderedEpisodeHTML)
            if !directTracks.isEmpty {
                tracks = directTracks
            }
        }

        guard !tracks.isEmpty else {
            // Stage 4 (terminal) — never dead-end a playable web episode: open the episode page itself
            // in Meine's Web player (also where the user can complete an interactive Cloudflare check).
            guard let pageURL = episodePageURL,
                  episodeNeedsInteractiveChallenge || looksLikePlayableEpisodePage(renderedEpisodeHTML, url: pageURL) else {
                if !chapRes.ok, let err = chapRes.error, !err.isEmpty {
                    VaxUpstreamEngine.recordResolveDiagnostic("chap.js lỗi: \(err)")
                } else {
                    VaxUpstreamEngine.recordResolveDiagnostic("Plugin vBook không tìm thấy nguồn phát cho tập này")
                }
                return nil
            }
            let hdrs: [String: String] = ["Referer": refererForEpisode]
            return VBookResolvedTrack(
                streamURL: nil,
                headers: hdrs,
                mirrors: [],
                mirrorHeaders: [:],
                subtitles: [],
                webCandidates: [VBookWebPlayerCandidate(
                    title: episodeNeedsInteractiveChallenge ? "Trang tập (cần xác minh)" : "Trang tập phim",
                    url: pageURL.absoluteString,
                    html: nil,
                    baseURL: effectiveHost.isEmpty ? nil : effectiveHost,
                    headers: hdrs,
                    isExplicitWebView: true
                )],
                prefersWebView: true,
                skipMarkers: nil
            )
        }

        let chapSkip = chapRes.ok ? SourceSkipMarkerParser.parse(fromJSONValue: chapRes.dataJSON) : nil
        let resolved = await resolveTracksCore(
            pkg: pkg,
            zipURL: zipURL,
            effectiveHost: effectiveHost,
            tracks: tracks,
            initialSkipMarkers: chapSkip
        )
        if resolved == nil {
            VaxUpstreamEngine.recordResolveDiagnostic("Các server trả về từ plugin vBook đều trống hoặc không hợp lệ")
        }
        return resolved
    }

    private static let hhpandaPostIDRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:data-post-id|data-id|post_id)\s*[:=]\s*["']?(\d{2,10})["']?"#,
        options: []
    )
    private static let hhpandaTapRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(tap-[a-z0-9_-]+?)(?:-sv(\d+))?(?:\.html|/|$)"#,
        options: []
    )
    private static let hhpandaStreamfreeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"https?://(?:www\.)?(?:streamfree|streamfreevip|strmfree)\.[a-z0-9.-]+/embed/(?:v|vt)/[A-Za-z0-9_-]{4,}"#,
        options: [.caseInsensitive]
    )

    /// Direct fallback for `hhpanda.*` episode pages when `chap.js` fails or times out: queries `player.php`
    /// directly across `pro`, `tiktik`, `vip4kv2`, `vip4k` and returns `streamfree.vip` tracks for native resolution.
    private static func recoverHHPandaPlayerTracks(pageURL: URL, html: String?) async -> [JSONValue] {
        guard let host = pageURL.host, !host.isEmpty else { return [] }
        let scheme = pageURL.scheme ?? "https"

        var postID: String? = URLComponents(url: pageURL, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name == "pid" || $0.name == "post_id" })?
            .value
        if (postID?.isEmpty != false), let html, let re = hhpandaPostIDRegex {
            let ns = html as NSString
            if let m = re.firstMatch(in: html, range: NSRange(location: 0, length: min(ns.length, 250_000))),
               m.numberOfRanges > 1 {
                postID = ns.substring(with: m.range(at: 1))
            }
        }
        guard let pid = postID, !pid.isEmpty else { return [] }

        var chapterSt = "tap-1"
        var sv = "1"
        if let re = hhpandaTapRegex {
            let path = pageURL.path
            let ns = path as NSString
            if let m = re.firstMatch(in: path, range: NSRange(location: 0, length: ns.length)) {
                if m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound {
                    chapterSt = ns.substring(with: m.range(at: 1))
                }
                if m.numberOfRanges > 2 && m.range(at: 2).location != NSNotFound {
                    sv = ns.substring(with: m.range(at: 2))
                }
            }
        }

        let ua = WebViewCookieBridge.syncedUserAgent(forHost: host) ?? LiveMangaSourceEngine.browserUA
        let serverTypes: [(type: String, title: String)] = [
            ("pro", "1080P V2"),
            ("tiktik", "1080P V1"),
            ("vip4kv2", "4K V2"),
            ("vip4k", "4K V1")
        ]
        let refererURL = pageURL.absoluteString
        let originReferer = "\(scheme)://\(host)/"
        let hits: [(idx: Int, title: String, sfURL: String)] = await withTaskGroup(of: (Int, String, String)?.self) { group in
            for (idx, entry) in serverTypes.enumerated() {
                let serverType = entry.type
                let serverTitle = entry.title
                let apiStr = "\(scheme)://\(host)/player/player.php?action=dox_ajax_player&post_id=\(pid)&chapter_st=\(chapterSt)&type=\(serverType)&sv=\(sv)"
                guard let apiURL = URL(string: apiStr) else { continue }
                group.addTask {
                    if Task.isCancelled { return nil }
                    var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.5)
                    req.setValue(ua, forHTTPHeaderField: "User-Agent")
                    req.setValue(refererURL, forHTTPHeaderField: "Referer")
                    MeineFastCDN.applyFastTransport(to: &req)
                    CloudHTTPAuthRegistry.shared.apply(to: &req)

                    guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                          let http = resp as? HTTPURLResponse,
                          (200..<300).contains(http.statusCode),
                          let body = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                          !body.isEmpty,
                          let re = hhpandaStreamfreeRegex else { return nil }

                    let ns = body as NSString
                    guard let m = re.firstMatch(in: body, range: NSRange(location: 0, length: ns.length)) else { return nil }
                    let sfURL = ns.substring(with: m.range)
                    guard StreamfreeStreamEngine.isValidStreamfreeEmbedURL(sfURL) else { return nil }
                    return (idx, serverTitle, sfURL)
                }
            }
            var collected: [(Int, String, String)] = []
            for await hit in group {
                if let hit { collected.append(hit) }
            }
            return collected.sorted { $0.0 < $1.0 }
        }

        var out: [JSONValue] = []
        var seen = Set<String>()
        for hit in hits where seen.insert(hit.sfURL).inserted {
            out.append(.object([
                "title": .string(hit.title),
                "data": .string(hit.sfURL),
                "type": .string("webview"),
                "headers": .object(["Referer": .string(originReferer)])
            ]))
        }
        return out
    }

    private static let episodeIframeSrcRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<iframe\b[^>]*?\b(?:data-src|src)\s*=\s*["']([^"']+)["']"#,
        options: []
    )

    /// Extracts the site's own player `<iframe>` sources from a rendered episode page (skipping ads, socials & blank frames).
    static func extractEpisodePlayerIframes(from html: String, pageURL: URL?) -> [String] {
        guard let re = episodeIframeSrcRegex else { return [] }
        let ns = html as NSString
        var out: [String] = []
        let blockedTokens = [
            "facebook.com/plugins/like", "facebook.com/plugins/page", "googletagmanager", "doubleclick",
            "googlesyndication", "google.com/recaptcha", "challenges.cloudflare", "hcaptcha", "disqus",
            "about:blank", "javascript:", "/ads", "banner", "popads", "adsterra", "whitetrafsa", "exoclick",
            "trafficjunky", "juicyads", "tsyndicate", "magsrv", "realsrv", "bet88", "8xbet", "fb88",
            "kubet", "jun88", "new88", "789bet", "shbet", "f8bet", "go88", "sunwin", "1xbet", "okvip"
        ]
        for m in re.matches(in: html, range: NSRange(location: 0, length: ns.length)) where m.numberOfRanges > 1 {
            var raw = ns.substring(with: m.range(at: 1))
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .replacingOccurrences(of: "&amp;", with: "&")
            guard !raw.isEmpty else { continue }
            if raw.hasPrefix("//") { raw = "https:" + raw }
            if !raw.lowercased().hasPrefix("http"), let base = pageURL,
               let abs = URL(string: raw, relativeTo: base)?.absoluteURL.absoluteString {
                raw = abs
            }
            let low = raw.lowercased()
            guard low.hasPrefix("https://") || low.hasPrefix("http://") else { continue }
            if blockedTokens.contains(where: { low.contains($0) }) { continue }
            if low.contains("not-found") { continue }
            if StreamfreeStreamEngine.isEmptyIDStreamfreeURL(raw) { continue }
            if !out.contains(raw) { out.append(raw) }
        }
        return out
    }

    /// Extracts `<audio src>` and `<audio><source src>` URLs from rendered episode HTML for Stage 3 audio recovery.
    private static func extractEpisodeAudioSources(from html: String, pageURL: URL?) -> [String] {
        let lower = html.lowercased()
        guard lower.contains("<audio") else { return [] }
        let doc = HTMLParser.parse(html, baseURL: pageURL)
        var out: [String] = []
        for node in doc.select("audio[src], audio[data-src], audio source[src], audio source[data-src]") {
            let candidates = [node.attr("src"), node.attr("data-src")]
            for rawVal in candidates {
                var raw = rawVal.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "&amp;", with: "&")
                guard !raw.isEmpty else { continue }
                if raw.hasPrefix("//") { raw = "https:" + raw }
                if !raw.lowercased().hasPrefix("http"), let base = pageURL,
                   let abs = URL(string: raw, relativeTo: base)?.absoluteURL.absoluteString {
                    raw = abs
                }
                let low = raw.lowercased()
                guard low.hasPrefix("https://") || low.hasPrefix("http://") else { continue }
                if !out.contains(raw) { out.append(raw) }
            }
        }
        return out
    }

    /// Only fall back to opening the raw episode page when it is clearly an HTML watch page (never a JSON/API endpoint).
    static func looksLikePlayableEpisodePage(_ html: String?, url: URL) -> Bool {
        let path = url.path.lowercased()
        if path.contains("/api/") || path.hasSuffix(".json") || (path.hasSuffix(".php") && (url.query ?? "").contains("action=")) {
            return false
        }
        guard let html, !html.isEmpty else { return false }
        let low = html.prefix(400_000).lowercased()
        return low.contains("<iframe") || low.contains("<video") || low.contains("<audio") || low.contains("jwplayer") || low.contains("id=\"player")
            || low.contains("class=\"player") || low.contains("artplayer") || low.contains("plyr")
            || low.contains("halim-player") || low.contains("dox_ajax_player") || low.contains("halim-ajax-list-server")
            || low.contains("player.php")
    }

    private static let rejectedVBookSubtitleKinds: Set<String> = [
        "thumbnails", "thumbnail", "chapters", "chapter", "metadata", "sprites", "sprite"
    ]

    private static let dailymotionVideoIDRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:geo\.)?dailymotion\.com/(?:player/[^?#]*\?(?:[^#]*&)?video=|embed/video/|video/)([A-Za-z0-9]+)"#,
        options: [.caseInsensitive]
    )

    static func resolveDailymotionMetadataHLS(from rawURL: String) async -> String? {
        guard rawURL.lowercased().contains("dailymotion.com"),
              let rx = dailymotionVideoIDRegex else { return nil }
        let ns = rawURL as NSString
        guard let m = rx.firstMatch(in: rawURL, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        let vid = ns.substring(with: m.range(at: 1))
        guard !vid.isEmpty,
              let metaURL = URL(string: "https://www.dailymotion.com/player/metadata/video/\(vid)") else { return nil }
        var req = URLRequest(url: metaURL)
        req.timeoutInterval = 6.0
        req.setValue("https://www.dailymotion.com/", forHTTPHeaderField: "Referer")
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let root = JSONValue.decodeFast(from: data),
              let qualities = root["qualities"]?.object else { return nil }
        for tier in ["auto", "1080", "720", "480", "380"] {
            if let arr = qualities[tier]?.array {
                for entry in arr {
                    if let u = entry["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                       u.lowercased().hasPrefix("http") {
                        return u
                    }
                }
            }
        }
        return nil
    }

    private static func resolveTracksCore(
        pkg: LoadedVBookPackage,
        zipURL: String,
        effectiveHost: String,
        tracks: [JSONValue],
        initialSkipMarkers: SourceSkipMarkerSpan?
    ) async -> VBookResolvedTrack? {
        let trackFile = pkg.manifest.script["track"]
        var resolvedURLs: [String] = []
        var mirrorHeaders: [String: [String: String]] = [:]
        var subtitles: [(label: String, url: String)] = []
        var webCandidates: [VBookWebPlayerCandidate] = []
        var firstHeaders: [String: String] = [:]
        var skipMarkers: SourceSkipMarkerSpan? = initialSkipMarkers
        var lazyBackupMirrors: [String] = []

        func firstTrackString(in val: JSONValue, keys: [String]) -> String? {
            for k in keys {
                if let s = val[k]?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    return s
                }
            }
            return nil
        }

        func sanitizeStreamHeaders(_ hdrs: [String: String], forStreamURL rawStreamURL: String) -> [String: String] {
            guard let host = URL(string: rawStreamURL)?.host,
                  CloudHTTPAuthRegistry.requiresNoRefererHost(host) else {
                return hdrs
            }
            var filtered = hdrs
            for k in Array(filtered.keys) where k.caseInsensitiveCompare("Referer") == .orderedSame || k.caseInsensitiveCompare("Origin") == .orderedSame {
                filtered.removeValue(forKey: k)
            }
            return filtered
        }

        func extractHeaders(from obj: [String: JSONValue]) -> [String: String] {
            var out: [String: String] = [:]
            let hasExplicitHeadersObject = (obj["headers"]?.object != nil)
            if let hdrs = obj["headers"]?.object {
                for (k, v) in hdrs {
                    if let s = v.stringified, !s.isEmpty {
                        if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                           s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                            continue
                        }
                        out[k] = VBookDomainOverrideRegistry.rewriteString(s, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                    }
                }
            }
            if !hasExplicitHeadersObject {
                if out["Referer"] == nil, let host = obj["host"]?.string, host.hasPrefix("http") {
                    let rwHost = VBookDomainOverrideRegistry.rewriteString(host, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                    out["Referer"] = rwHost.hasSuffix("/") ? rwHost : (rwHost + "/")
                } else if out["Referer"] == nil, !effectiveHost.isEmpty {
                    out["Referer"] = effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
                }
            }
            return out
        }

        func synthesizeDemuxedAudioMasterPlaylistIfPresent(videoStream: String, obj: [String: JSONValue]) -> String? {
            let cleanVideo = cleanTrackURL(videoStream, effectiveHost: effectiveHost)
            guard cleanVideo.lowercased().hasPrefix("http://") || cleanVideo.lowercased().hasPrefix("https://"),
                  isDirectPlayableMediaURL(cleanVideo),
                  cleanVideo.lowercased().contains(".m3u8") else {
                return nil
            }
            struct AudioRendition {
                let url: String
                let name: String
                let lang: String
                let isPreferredDefault: Bool
            }
            var renditions: [AudioRendition] = []
            var seenAudioURLs = Set<String>()

            func ingestAudioNode(_ node: JSONValue) {
                switch node {
                case .string(let s):
                    let cu = cleanTrackURL(s, effectiveHost: effectiveHost)
                    guard cu.lowercased().hasPrefix("http"), seenAudioURLs.insert(cu).inserted else { return }
                    renditions.append(AudioRendition(url: cu, name: "Âm thanh gốc", lang: "und", isPreferredDefault: false))
                case .object(let d):
                    let rawU = d["url"]?.string ?? d["file"]?.string ?? d["src"]?.string ?? d["data"]?.string ?? ""
                    let cu = cleanTrackURL(rawU, effectiveHost: effectiveHost)
                    guard cu.lowercased().hasPrefix("http"), seenAudioURLs.insert(cu).inserted else { return }
                    let rawLang = (d["lang"]?.string ?? d["language"]?.string ?? d["code"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    let langLow = rawLang.lowercased()
                    let rawName = (d["title"]?.string ?? d["label"]?.string ?? d["name"]?.string ?? rawLang).trimmingCharacters(in: .whitespacesAndNewlines)
                    let cleanName = (rawName.isEmpty ? "Track \(renditions.count + 1)" : rawName)
                        .replacingOccurrences(of: "\"", with: "'")
                    let cleanLang = (rawLang.isEmpty ? "und" : rawLang)
                        .replacingOccurrences(of: "\"", with: "")
                    let isVi = langLow.hasPrefix("vi") || cleanName.lowercased().contains("việt") || cleanName.lowercased().contains("viet")
                    let declaredDefault = (d["default"]?.bool == true)
                    renditions.append(AudioRendition(url: cu, name: cleanName, lang: cleanLang, isPreferredDefault: isVi || declaredDefault))
                case .array(let arr):
                    for item in arr { ingestAudioNode(item) }
                default:
                    break
                }
            }

            if let single = obj["audio"] { ingestAudioNode(single) }
            if let multi = obj["audios"] { ingestAudioNode(multi) }
            guard !renditions.isEmpty else { return nil }

            let defaultIndex = renditions.firstIndex(where: { $0.isPreferredDefault }) ?? 0
            var lines: [String] = ["#EXTM3U", "#EXT-X-VERSION:4"]
            for (idx, r) in renditions.enumerated() {
                let defFlag = (idx == defaultIndex) ? "YES" : "NO"
                lines.append("#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"aud\",NAME=\"\(r.name)\",LANGUAGE=\"\(r.lang)\",DEFAULT=\(defFlag),AUTOSELECT=YES,URI=\"\(r.url)\"")
            }
            lines.append("#EXT-X-STREAM-INF:BANDWIDTH=2800000,AUDIO=\"aud\"")
            lines.append(cleanVideo)
            return lines.joined(separator: "\n")
        }

        func extractSubtitles(from obj: [String: JSONValue]) {
            let subUrlKeys = ["file", "url", "src", "subUrl", "vtt", "srt"]
            let containerKeys = ["subtitles", "subs", "captions", "tracks", "subtitle", "sub", "subUrl", "vtt", "srt"]

            func isSpriteImage(_ lowerURL: String) -> Bool {
                let pathOnly = lowerURL.components(separatedBy: "?").first ?? lowerURL
                return pathOnly.hasSuffix(".jpg")
                    || pathOnly.hasSuffix(".jpeg")
                    || pathOnly.hasSuffix(".png")
                    || pathOnly.hasSuffix(".webp")
                    || pathOnly.hasSuffix(".gif")
            }

            func appendSubtitle(rawURL: String, labelHint: String?, kindHint: String?) {
                if let k = kindHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   !k.isEmpty,
                   (rejectedVBookSubtitleKinds.contains(k) || k.contains("thumbnail") || k.contains("sprite")) {
                    return
                }
                let cleanSub = cleanTrackURL(rawURL, effectiveHost: effectiveHost)
                let lowerSub = cleanSub.lowercased()
                guard lowerSub.hasPrefix("http://") || lowerSub.hasPrefix("https://") else { return }
                guard !isSpriteImage(lowerSub) else { return }
                let label = (labelHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty) ?? "Phụ đề"
                if !subtitles.contains(where: { $0.url == cleanSub }) {
                    subtitles.append((label: label, url: cleanSub))
                }
            }

            func parseSubNode(_ node: JSONValue, fallbackLabel: String? = nil) {
                switch node {
                case .string(let s):
                    let trimmed = s.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        appendSubtitle(rawURL: trimmed, labelHint: fallbackLabel, kindHint: nil)
                    }
                case .object(let dict):
                    let kindVal = dict["kind"]?.string ?? dict["type"]?.string
                    var pickedURL = ""
                    for uk in subUrlKeys {
                        if let u = dict[uk]?.string, !u.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            pickedURL = u
                            break
                        }
                    }
                    if !pickedURL.isEmpty {
                        let lbl = dict["label"]?.string ?? dict["title"]?.string ?? dict["name"]?.string
                        let lang = dict["lang"]?.string ?? dict["language"]?.string ?? dict["srclang"]?.string
                        appendSubtitle(rawURL: pickedURL, labelHint: lbl ?? lang ?? fallbackLabel, kindHint: kindVal)
                    } else {
                        for (langKey, subVal) in dict {
                            parseSubNode(subVal, fallbackLabel: langKey)
                        }
                    }
                case .array(let arr):
                    for el in arr {
                        parseSubNode(el, fallbackLabel: fallbackLabel)
                    }
                default:
                    break
                }
            }

            for key in containerKeys {
                if let val = obj[key] {
                    parseSubNode(val)
                }
            }
        }

        func appendWebCandidate(_ cand: VBookWebPlayerCandidate) {
            if !webCandidates.contains(where: { $0.url == cand.url && $0.html == cand.html }) {
                webCandidates.append(cand)
            }
        }

        func registerHeaders(_ rawHdrs: [String: String], for streamURL: String) {
            let hdrs = sanitizeStreamHeaders(rawHdrs, forStreamURL: streamURL)
            guard !hdrs.isEmpty else { return }
            mirrorHeaders[streamURL] = hdrs
            let prefix = originPrefix(for: streamURL) ?? streamURL
            CloudHTTPAuthRegistry.shared.register(urlPrefix: prefix, headers: hdrs)
            if prefix != streamURL {
                CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL, headers: hdrs)
            }
        }

        func mergeWithLazyMirrors(_ immediateMirrors: [String], excluding primaryURL: String?) -> [String] {
            var merged: [String] = []
            var seen = Set<String>()
            if let primaryURL, !primaryURL.isEmpty {
                seen.insert(primaryURL)
            }
            for m in immediateMirrors where !m.isEmpty && seen.insert(m).inserted {
                merged.append(m)
            }
            for lazyM in lazyBackupMirrors where !lazyM.isEmpty && seen.insert(lazyM).inserted {
                merged.append(lazyM)
            }
            return merged
        }

        func recordResolved(rawData: String, headers: [String: String], declaredType: String?, hostHint: String?, title: String, fromTrackScriptFailure: Bool = false) async {
            // 1) Inline `#EXTM3U` or `data:application/vnd.apple.mpegurl;base64,...` playlist directly returned by script
            if let inlineM3U8 = extractInlineM3U8Content(rawData) {
                if skipMarkers == nil {
                    skipMarkers = SourceSkipMarkerParser.parseHLSDateRanges(inlineM3U8)
                }
                let fallbackHost = effectiveHost.isEmpty ? "https://localhost/" : (effectiveHost + "/")
                let baseStr = hostHint ?? headers["Referer"] ?? fallbackHost
                let baseURL = URL(string: baseStr) ?? URL(string: "https://localhost/")!
                if let localURL = await LocalHLSProxyServer.shared.registerInlinePlaylist(
                    m3u8Text: inlineM3U8,
                    baseURL: baseURL,
                    headers: headers
                ) {
                    let s = localURL.absoluteString
                    if resolvedURLs.isEmpty && !headers.isEmpty { firstHeaders = headers }
                    registerHeaders(headers, for: s)
                    if !resolvedURLs.contains(s) { resolvedURLs.append(s) }
                    return
                }
            }

            let trimmed = cleanTrackURL(rawData, effectiveHost: effectiveHost)
            guard !trimmed.isEmpty else { return }
            let lowerType = (declaredType ?? "").lowercased()
            let fallbackBase: String? = effectiveHost.isEmpty ? nil : (effectiveHost + "/")
            let base = hostHint ?? headers["Referer"] ?? fallbackBase

            // 2) JSON-wrapped inline HTML/embed payload (e.g. Phim AI Hot: JSON.stringify({ data: "<iframe...>", host, embed }))
            if trimmed.hasPrefix("{"), let parsedVal = JSONValue.decodeFast(from: Data(trimmed.utf8)), case .object(let parsed) = parsedVal {
                if skipMarkers == nil {
                    skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: parsedVal)
                }
                extractSubtitles(from: parsed)
                let html = parsed["data"]?.string ?? parsed["html"]?.string
                let embed = parsed["embed"]?.string.map { cleanTrackURL($0, effectiveHost: effectiveHost) }
                    ?? parsed["url"]?.string.map { cleanTrackURL($0, effectiveHost: effectiveHost) }
                let jsonHost = parsed["host"]?.string ?? base
                if let embed, isDirectPlayableMediaURL(embed) && (html == nil || html!.isEmpty) {
                    let effHdrs = sanitizeStreamHeaders(headers, forStreamURL: embed)
                    if resolvedURLs.isEmpty && !effHdrs.isEmpty { firstHeaders = effHdrs }
                    registerHeaders(effHdrs, for: embed)
                    if !resolvedURLs.contains(embed) { resolvedURLs.append(embed) }
                    return
                }
                if (html != nil && !html!.isEmpty) || (embed != nil && embed!.hasPrefix("http")) {
                    appendWebCandidate(VBookWebPlayerCandidate(
                        title: title,
                        url: embed,
                        html: html,
                        baseURL: jsonHost,
                        headers: headers,
                        isExplicitWebView: true
                    ))
                    return
                }
            }

            // 3) Raw inline HTML (<iframe ...>, <video ...>, <audio ...>, or <script ...>)
            let trimmedLow = trimmed.lowercased()
            if trimmed.hasPrefix("<") && (trimmedLow.contains("<iframe") || trimmedLow.contains("<video") || trimmedLow.contains("<audio") || trimmedLow.contains("<script")) {
                appendWebCandidate(VBookWebPlayerCandidate(
                    title: title,
                    url: nil,
                    html: trimmed,
                    baseURL: base,
                    headers: headers,
                    isExplicitWebView: true
                ))
                return
            }

            let rewrittenURL = VBookDomainOverrideRegistry.rewriteString(trimmed, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            guard rewrittenURL.hasPrefix("http://") || rewrittenURL.hasPrefix("https://") else { return }
            if StreamfreeStreamEngine.isEmptyIDStreamfreeURL(rewrittenURL) {
                return
            }

            // 4) Unwrap Dailymotion player/embed (`geo.dailymotion.com/player/...?video=<id>`) natively before WebView fallback (HHHTQ!)
            if rewrittenURL.lowercased().contains("dailymotion.com/"),
               let dmHLS = await Self.resolveDailymotionMetadataHLS(from: rewrittenURL) {
                let dmHdrs = ["Referer": "https://www.dailymotion.com/", "User-Agent": LiveMangaSourceEngine.browserUA]
                if resolvedURLs.isEmpty { firstHeaders = dmHdrs }
                registerHeaders(dmHdrs, for: dmHLS)
                if !resolvedURLs.contains(dmHLS) { resolvedURLs.append(dmHLS) }
                return
            }

            let pluginTypeLower = (pkg.manifest.metadata.type ?? "").lowercased()
            let isAudioPlugin = ["audio", "music", "podcast", "radio", "novel_audio", "audiobook", "asmr"].contains(pluginTypeLower)
            let isAudioDeclaredType = ["audio", "mp3", "aac", "flac", "m4a", "ogg", "opus", "wav"].contains(lowerType)
            let isExplicitWV = (lowerType == "webview" || lowerType == "web" || lowerType == "iframe") || isKnownWebEmbedHost(rewrittenURL)
            let rewrittenLow = rewrittenURL.lowercased()
            let noQueryLower = rewrittenLow.components(separatedBy: "?").first?.components(separatedBy: "#").first ?? rewrittenLow
            let contentTypeLow = headers.first(where: { $0.key.lowercased() == "content-type" })?.value.lowercased() ?? ""
            let hasMediaContentType = contentTypeLow.hasPrefix("audio/") || contentTypeLow.hasPrefix("video/") || contentTypeLow.contains("mpegurl")
            let isRawHTMLPageURL = noQueryLower.hasSuffix(".html") || noQueryLower.hasSuffix(".htm")
                || noQueryLower.hasSuffix(".asp") || noQueryLower.hasSuffix(".aspx") || noQueryLower.hasSuffix(".jsp")
                || (noQueryLower.hasSuffix(".php") && (!isAudioDeclaredType || fromTrackScriptFailure))
            let unsafeFallbackURL = !isDirectPlayableMediaURL(rewrittenURL) && !hasMediaContentType
                && (isRawHTMLPageURL || (fromTrackScriptFailure && isAudioPlugin))
            let isNativeDeclared = !unsafeFallbackURL && (lowerType == "native" || lowerType == "hls" || lowerType == "mp4" || isAudioDeclaredType || (isAudioPlugin && !isExplicitWV))
            if isExplicitWV || (!isDirectPlayableMediaURL(rewrittenURL) && !isNativeDeclared) {
                appendWebCandidate(VBookWebPlayerCandidate(
                    title: title,
                    url: rewrittenURL,
                    html: nil,
                    baseURL: base,
                    headers: headers,
                    isExplicitWebView: isExplicitWV
                ))
                return
            }
            let effectiveHeaders = sanitizeStreamHeaders(headers, forStreamURL: rewrittenURL)
            if resolvedURLs.isEmpty && !effectiveHeaders.isEmpty {
                firstHeaders = effectiveHeaders
            }
            registerHeaders(effectiveHeaders, for: rewrittenURL)
            if !resolvedURLs.contains(rewrittenURL) {
                resolvedURLs.append(rewrittenURL)
            }
        }

        func serializeTrackParam(_ v: JSONValue?) -> String? {
            guard let v else { return nil }
            if let s = v.stringified { return s }
            if case .null = v { return nil }
            if let data = try? JSONEncoder().encode(v), let s = String(data: data, encoding: .utf8) {
                return s
            }
            return nil
        }

        let pluginTypeLowerForBatch = (pkg.manifest.metadata.type ?? "").lowercased()
        let isAudioPluginForBatch = ["audio", "music", "podcast", "radio", "novel_audio", "audiobook", "asmr"].contains(pluginTypeLowerForBatch)

        func resultHasNativePlayableStream(_ res: VBookJSResult, fallbackType: String?) -> Bool {
            guard res.ok else { return false }
            func checkCandidate(_ raw: String?, declaredType: String?) -> Bool {
                guard let raw else { return false }
                if extractInlineM3U8Content(raw) != nil { return true }
                let cleaned = cleanTrackURL(raw, effectiveHost: effectiveHost)
                guard !cleaned.isEmpty, cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") else { return false }
                let lt = (declaredType ?? "").lowercased()
                if lt == "webview" || lt == "web" || lt == "iframe" || isKnownWebEmbedHost(cleaned) { return false }
                if isDirectPlayableMediaURL(cleaned) { return true }
                let noQ = cleaned.lowercased().components(separatedBy: "?").first?.components(separatedBy: "#").first ?? cleaned.lowercased()
                if noQ.hasSuffix(".html") || noQ.hasSuffix(".htm") || noQ.hasSuffix(".php") { return false }
                return lt == "native" || lt == "hls" || lt == "mp4" || ["audio", "mp3", "aac", "flac", "m4a", "ogg", "opus", "wav"].contains(lt) || isAudioPluginForBatch
            }
            if case .object(let obj) = res.dataJSON {
                if checkCandidate(firstTrackString(in: res.dataJSON, keys: ["data", "url", "file", "src", "link", "embed"]), declaredType: obj["type"]?.string ?? fallbackType) {
                    return true
                }
                if let nested = obj["data"]?.array ?? obj["tracks"]?.array ?? obj["sources"]?.array {
                    for item in nested {
                        let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src", "link", "embed"])
                        if checkCandidate(s, declaredType: item["type"]?.string ?? obj["type"]?.string ?? fallbackType) { return true }
                    }
                }
            } else if let arr = res.dataJSON.array {
                for item in arr {
                    let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src", "link", "embed"])
                    if checkCandidate(s, declaredType: item["type"]?.string ?? fallbackType) { return true }
                }
            } else if let s = res.dataJSON.string {
                return checkCandidate(s, declaredType: fallbackType)
            }
            return false
        }

        func resultHasAnyPayload(_ res: VBookJSResult) -> Bool {
            guard res.ok else { return false }
            if case .object(let obj) = res.dataJSON {
                if firstTrackString(in: res.dataJSON, keys: ["data", "url", "file", "src", "link", "embed"]) != nil { return true }
                if let nested = obj["data"]?.array ?? obj["tracks"]?.array ?? obj["sources"]?.array, !nested.isEmpty { return true }
            } else if let arr = res.dataJSON.array, !arr.isEmpty {
                return true
            } else if let s = res.dataJSON.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return true
            }
            return false
        }

        let candidateTracks = Array(tracks.prefix(8))
        let batchSize = 4
        var batchStart = 0
        while batchStart < candidateTracks.count && resolvedURLs.isEmpty {
            let batchEnd = min(batchStart + batchSize, candidateTracks.count)
            let batchSlice = Array(candidateTracks[batchStart..<batchEnd].enumerated())

            // Execute `track.js` concurrently across the batch and return as soon as the lowest-index
            // or first native playable track resolves, cancelling slower remaining `track.js` tasks.
            var precomputedResults: [Int: VBookJSResult] = [:]
            var dispatchedOffsets = Set<Int>()
            var didEarlyBreakBatch = false
            if let trackFile {
                let scriptInputs: [(offset: Int, arg: String, trType: String?)] = batchSlice.compactMap { offset, tr in
                    let directTrackURL = firstTrackString(in: tr, keys: ["url", "file", "src", "link", "embed", "data"]) ?? tr.string ?? ""
                    let trackData = serializeTrackParam(tr["data"]) ?? tr.stringified ?? directTrackURL
                    let trimmed = trackData.trimmingCharacters(in: .whitespacesAndNewlines)
                    return trimmed.isEmpty ? nil : (offset, trackData, tr["type"]?.string)
                }
                dispatchedOffsets = Set(scriptInputs.map(\.offset))
                if scriptInputs.count == 1 {
                    let only = scriptInputs[0]
                    precomputedResults[only.offset] = await VBookJSRuntime.executeScript(
                        named: trackFile,
                        in: pkg,
                        arguments: [only.arg],
                        overrideBaseHost: effectiveHost,
                        priority: true
                    )
                } else if scriptInputs.count > 1 {
                    let lowestOffset = scriptInputs[0].offset
                    let typeByOffset = Dictionary(uniqueKeysWithValues: scriptInputs.map { ($0.offset, $0.trType) })
                    let raceOutcome: ([Int: VBookJSResult], Bool) = await withTaskGroup(of: (Int, VBookJSResult).self) { group in
                        for item in scriptInputs {
                            group.addTask {
                                let res = await VBookJSRuntime.executeScript(
                                    named: trackFile,
                                    in: pkg,
                                    arguments: [item.arg],
                                    overrideBaseHost: effectiveHost,
                                    priority: true
                                )
                                return (item.offset, res)
                            }
                        }
                        var map: [Int: VBookJSResult] = [:]
                        var brokeEarly = false
                        for await (off, res) in group {
                            map[off] = res
                            let isNativeHit = resultHasNativePlayableStream(res, fallbackType: typeByOffset[off] ?? nil)
                            let isLowestHit = (off == lowestOffset) && resultHasAnyPayload(res)
                            if isNativeHit || isLowestHit {
                                brokeEarly = true
                                group.cancelAll()
                                break
                            }
                        }
                        return (map, brokeEarly)
                    }
                    precomputedResults = raceOutcome.0
                    didEarlyBreakBatch = raceOutcome.1
                }
            }

            var resolvedAtGlobalIndex: Int? = nil
            for (offset, tr) in batchSlice {
                let idx = batchStart + offset
                if didEarlyBreakBatch && dispatchedOffsets.contains(offset) && precomputedResults[offset] == nil {
                    if let lazyScheme = makeLazyTrackScheme(zipURL: zipURL, effectiveHost: effectiveHost, track: tr) {
                        lazyBackupMirrors.append(lazyScheme)
                    }
                    continue
                }
                if skipMarkers == nil {
                    skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: tr)
                }
                if let trObj = tr.object { extractSubtitles(from: trObj) }
                let trackTitle = (tr["title"]?.string ?? tr["name"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
                let serverLabel = (trackTitle?.isEmpty == false) ? trackTitle! : "Server \(idx + 1)"
                let directTrackURL = firstTrackString(in: tr, keys: ["url", "file", "src", "link", "embed", "data"]) ?? tr.string ?? ""
                let trackData = serializeTrackParam(tr["data"]) ?? tr.stringified ?? directTrackURL
                let trType = tr["type"]?.string
                guard !trackData.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

                var handledByTrackScript = false
                if let trRes = precomputedResults[offset], trRes.ok {
                    if skipMarkers == nil {
                        skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: trRes.dataJSON)
                    }
                    if case .object(let obj) = trRes.dataJSON {
                        extractSubtitles(from: obj)
                        let hdrs = extractHeaders(from: obj)
                        let hostHint = obj["host"]?.string
                        if let stream = firstTrackString(in: trRes.dataJSON, keys: ["data", "url", "file", "src", "link", "embed"]) {
                            let effectiveStream = synthesizeDemuxedAudioMasterPlaylistIfPresent(videoStream: stream, obj: obj) ?? stream
                            await recordResolved(rawData: effectiveStream, headers: hdrs, declaredType: obj["type"]?.string ?? trType, hostHint: hostHint, title: serverLabel)
                            handledByTrackScript = true
                        } else if let nestedArr = obj["data"]?.array ?? obj["tracks"]?.array ?? obj["sources"]?.array {
                            for (nIdx, item) in nestedArr.enumerated() {
                                if skipMarkers == nil {
                                    skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: item)
                                }
                                if let itemObj = item.object { extractSubtitles(from: itemObj) }
                                let itemHdrs = item.object.map(extractHeaders) ?? hdrs
                                let nTitle = item["title"]?.string ?? "\(serverLabel) #\(nIdx + 1)"
                                if let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src", "link", "embed"]) {
                                    let effectiveS = item.object.flatMap { synthesizeDemuxedAudioMasterPlaylistIfPresent(videoStream: s, obj: $0) } ?? s
                                    await recordResolved(rawData: effectiveS, headers: itemHdrs.isEmpty ? hdrs : itemHdrs, declaredType: item["type"]?.string ?? obj["type"]?.string, hostHint: item["host"]?.string ?? hostHint, title: nTitle)
                                    handledByTrackScript = true
                                }
                            }
                        }
                    } else if let arr = trRes.dataJSON.array {
                        for (nIdx, item) in arr.enumerated() {
                            if skipMarkers == nil {
                                skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: item)
                            }
                            if let itemObj = item.object { extractSubtitles(from: itemObj) }
                            let hdrs = item.object.map(extractHeaders) ?? [:]
                            let nTitle = item["title"]?.string ?? "\(serverLabel) #\(nIdx + 1)"
                            if let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src", "link", "embed"]) {
                                let effectiveS = item.object.flatMap { synthesizeDemuxedAudioMasterPlaylistIfPresent(videoStream: s, obj: $0) } ?? s
                                await recordResolved(rawData: effectiveS, headers: hdrs, declaredType: item["type"]?.string ?? trType, hostHint: item["host"]?.string, title: nTitle)
                                handledByTrackScript = true
                            }
                        }
                    } else if let stream = trRes.dataJSON.string {
                        let fallbackHdr = effectiveHost.isEmpty ? [:] : ["Referer": effectiveHost + "/"]
                        await recordResolved(rawData: stream, headers: fallbackHdr, declaredType: trType, hostHint: nil, title: serverLabel)
                        handledByTrackScript = true
                    }
                }

                if !handledByTrackScript && !directTrackURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    let hdrs = tr.object.map(extractHeaders) ?? (effectiveHost.isEmpty ? [:] : ["Referer": effectiveHost + "/"])
                    await recordResolved(
                        rawData: directTrackURL,
                        headers: hdrs,
                        declaredType: trType,
                        hostHint: tr["host"]?.string,
                        title: serverLabel,
                        fromTrackScriptFailure: trackFile != nil
                    )
                }

                if resolvedAtGlobalIndex == nil && !resolvedURLs.isEmpty {
                    resolvedAtGlobalIndex = idx
                }
            }

            if resolvedAtGlobalIndex != nil || (didEarlyBreakBatch && !webCandidates.isEmpty) {
                if batchEnd < candidateTracks.count {
                    for remTrack in candidateTracks[batchEnd...] {
                        if let lazyScheme = makeLazyTrackScheme(zipURL: zipURL, effectiveHost: effectiveHost, track: remTrack) {
                            lazyBackupMirrors.append(lazyScheme)
                        }
                    }
                }
                break
            }
            batchStart = batchEnd
        }

        // If native streams exist, return immediately (with lazy backup mirrors, webCandidates, mirrorHeaders, subtitles & skipMarkers preserved).
        if let first = resolvedURLs.first {
            let primaryHdrs = mirrorHeaders[first] ?? firstHeaders
            return VBookResolvedTrack(
                streamURL: first,
                headers: primaryHdrs,
                mirrors: mergeWithLazyMirrors(Array(resolvedURLs.dropFirst()), excluding: first),
                mirrorHeaders: mirrorHeaders,
                subtitles: subtitles,
                webCandidates: webCandidates,
                prefersWebView: false,
                skipMarkers: skipMarkers
            )
        }

        guard !webCandidates.isEmpty else { return nil }

        func extractCandidateInspectableURL(_ cand: VBookWebPlayerCandidate) -> String? {
            if let u = cand.url?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty {
                let cleaned = cleanTrackURL(u, effectiveHost: effectiveHost)
                if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") {
                    return VBookDomainOverrideRegistry.rewriteString(cleaned, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                }
            }
            if let html = cand.html, !html.isEmpty {
                let baseOrigin = cand.baseURL.flatMap(URL.init(string:)) ?? URL(string: effectiveHost)
                let doc = HTMLParser.parse(html, baseURL: baseOrigin)
                if let node = doc.selectFirst("iframe[src], iframe[data-src], video[src], video source[src], audio[src], audio[data-src], audio source[src]") {
                    let rawSrc = [node.attr("src"), node.attr("data-src")]
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .first { !$0.isEmpty } ?? ""
                    if !rawSrc.isEmpty {
                        let cleaned = cleanTrackURL(rawSrc, effectiveHost: effectiveHost)
                        if cleaned.hasPrefix("http://") || cleaned.hasPrefix("https://") {
                            return VBookDomainOverrideRegistry.rewriteString(cleaned, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                        }
                        if let baseOrigin, let resolved = DynamicAPIMapper.resolveAssetURL(cleaned, baseURL: nil, fallbackOrigin: baseOrigin) {
                            return resolved
                        }
                    }
                }
            }
            return nil
        }

        // H1.6 Pre-WebView Native Embed Unwrapper: BEFORE `isExplicitWebView` short-circuits to `prefersWebView: true`,
        // check 0ms inline HTML decryption + direct `.mp4`/`.m3u8` URLs first, then probe Google Drive, known embed hosts
        // (Streamfree, YouTube, Abyss/Hydrax, StreamVSMov, StreamC, OK.ru), and `UniversalNativeStreamDecryptor` in parallel!
        var attemptedStreamfreeIDs = Set<String>()
        var seenProbeURLs = Set<String>()
        var probeItems: [(urlString: String, baseHdrs: [String: String])] = []

        for cand in webCandidates.prefix(6) {
            var baseHdrs = cand.headers
            if baseHdrs["Referer"] == nil && baseHdrs["referer"] == nil {
                if let b = cand.baseURL, !b.isEmpty {
                    baseHdrs["Referer"] = b.hasSuffix("/") ? b : (b + "/")
                } else if !effectiveHost.isEmpty {
                    baseHdrs["Referer"] = effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
                }
            }

            // 0) 0ms inline HTML stream decryption (P.A.C.K.E.R, Hunter, MacCMS `player_aaaa`, CryptoJS AES, JWPlayer/Hls.js)
            if let html = cand.html, !html.isEmpty {
                let baseOrigin = cand.baseURL.flatMap(URL.init(string:)) ?? URL(string: effectiveHost)
                if let inlineDecrypted = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(html, pageURL: baseOrigin),
                   !inlineDecrypted.streamURL.isEmpty,
                   !LiveMangaSourceEngine.isBlockedSentinelStreamURL(inlineDecrypted.streamURL) {
                    var inlineHdrs = baseHdrs
                    if inlineHdrs["User-Agent"] == nil && inlineHdrs["user-agent"] == nil {
                        inlineHdrs["User-Agent"] = LiveMangaSourceEngine.browserUA
                    }
                    for sub in inlineDecrypted.subtitles where !sub.url.isEmpty {
                        if !subtitles.contains(where: { $0.url == sub.url }) {
                            subtitles.append((label: sub.label.isEmpty ? "Phụ đề" : sub.label, url: sub.url))
                        }
                    }
                    registerHeaders(inlineHdrs, for: inlineDecrypted.streamURL)
                    return VBookResolvedTrack(
                        streamURL: inlineDecrypted.streamURL,
                        headers: inlineHdrs,
                        mirrors: mergeWithLazyMirrors([], excluding: inlineDecrypted.streamURL),
                        mirrorHeaders: mirrorHeaders,
                        subtitles: subtitles,
                        webCandidates: webCandidates,
                        prefersWebView: false,
                        skipMarkers: skipMarkers
                    )
                }
            }

            guard let urlString = extractCandidateInspectableURL(cand) else { continue }
            guard seenProbeURLs.insert(urlString).inserted else { continue }
            if let sfInfo = StreamfreeStreamEngine.extractVideoID(from: urlString) {
                if !attemptedStreamfreeIDs.insert(sfInfo.id).inserted {
                    continue
                }
            }

            // 1) 0ms direct `.mp4` or `.m3u8` URL wrapped in `type: "webview"` or `<iframe src="...">`
            if isDirectPlayableMediaURL(urlString), !LiveMangaSourceEngine.isBlockedSentinelStreamURL(urlString) {
                var directHdrs = baseHdrs
                if directHdrs["User-Agent"] == nil && directHdrs["user-agent"] == nil {
                    directHdrs["User-Agent"] = LiveMangaSourceEngine.browserUA
                }
                registerHeaders(directHdrs, for: urlString)
                return VBookResolvedTrack(
                    streamURL: urlString,
                    headers: directHdrs,
                    mirrors: mergeWithLazyMirrors([], excluding: urlString),
                    mirrorHeaders: mirrorHeaders,
                    subtitles: subtitles,
                    webCandidates: webCandidates,
                    prefersWebView: false,
                    skipMarkers: skipMarkers
                )
            }

            probeItems.append((urlString: urlString, baseHdrs: baseHdrs))
        }

        if !probeItems.isEmpty {
            struct ProbeSubtitle: Sendable {
                let label: String
                let url: String
            }
            struct ProbeWin: Sendable {
                let streamURL: String
                let headers: [String: String]
                let extraMirrors: [String]
                let subtitles: [ProbeSubtitle]
                let skipMarkers: SourceSkipMarkerSpan?
            }

            let currentSkipMarkers = skipMarkers
            let parallelWin: ProbeWin? = await withTaskGroup(of: ProbeWin?.self) { group in
                for item in probeItems {
                    let urlString = item.urlString
                    let baseHdrs = item.baseHdrs
                    group.addTask {
                        if Task.isCancelled { return nil }

                        // 2) Google Drive `/file/d/<id>/preview`, `/view`, `docs.google.com/...` -> Native DrivePlaybackResolver / DrivePublicResolver
                        if let fileID = DrivePublicResolver.extractFileID(from: urlString), !fileID.isEmpty {
                            let rk = DrivePublicResolver.resourceKey(from: urlString)
                            var driveHdrs = baseHdrs
                            driveHdrs["Referer"] = "https://drive.google.com/"
                            if driveHdrs["User-Agent"] == nil && driveHdrs["user-agent"] == nil {
                                driveHdrs["User-Agent"] = LiveMangaSourceEngine.browserUA
                            }
                            if let fast = await DrivePlaybackResolver.shared.resolveFastVideoStreams(fileID: fileID, resourceKey: rk),
                               let best = fast.bestFastOption {
                                if let reqCookie = best.requiredCookieHeader, !reqCookie.isEmpty {
                                    driveHdrs["Cookie"] = reqCookie
                                }
                                let primaryStr = best.url.absoluteString
                                let extraMirrors = fast.options.map(\.url.absoluteString).filter { $0 != primaryStr }
                                return ProbeWin(
                                    streamURL: primaryStr,
                                    headers: driveHdrs,
                                    extraMirrors: extraMirrors,
                                    subtitles: [],
                                    skipMarkers: currentSkipMarkers
                                )
                            }
                            if Task.isCancelled { return nil }
                            if let dlURL = DrivePublicResolver.directDownload(fileID: fileID, resourceKey: rk) ?? URL(string: urlString) {
                                let direct = await DrivePublicResolver.resolveDirectPlayableURL(for: dlURL, playIntent: true)
                                if direct.errorMessage == nil {
                                    return ProbeWin(
                                        streamURL: direct.url.absoluteString,
                                        headers: driveHdrs,
                                        extraMirrors: [],
                                        subtitles: [],
                                        skipMarkers: currentSkipMarkers
                                    )
                                }
                            }
                        }
                        if Task.isCancelled { return nil }

                        // 3) Known native embed extractors (Streamfree, YouTube, Abyss/Hydrax, StreamVSMov, StreamC, OK.ru)
                        if let known = await VaxUpstreamEngine.resolveKnownEmbedHostIfMatched(urlString, headers: baseHdrs, skipMarkers: currentSkipMarkers),
                           !known.streamURL.isEmpty,
                           !LiveMangaSourceEngine.isBlockedSentinelStreamURL(known.streamURL) {
                            var mergedHdrs = baseHdrs
                            for (k, v) in known.headers where !v.isEmpty {
                                mergedHdrs[k] = v
                            }
                            let subs = known.subtitles.filter { !$0.url.isEmpty }.map {
                                ProbeSubtitle(label: $0.label.isEmpty ? "Phụ đề" : $0.label, url: $0.url)
                            }
                            return ProbeWin(
                                streamURL: known.streamURL,
                                headers: mergedHdrs,
                                extraMirrors: [],
                                subtitles: subs,
                                skipMarkers: known.skipMarkers ?? currentSkipMarkers
                            )
                        }
                        if Task.isCancelled { return nil }

                        // 4) Universal Native Stream Decryptor (<300ms HTTP + P.A.C.K.E.R, Hunter, MacCMS `player_aaaa`, CryptoJS AES, JWPlayer/Hls.js, 1-hop nested iframe)
                        // Guard against pure WebKit MSE/EME hosts so we never stall on un-unwrapable embeds.
                        if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(urlString),
                           !StreamfreeStreamEngine.isStreamfreeURL(urlString),
                           AbyssHydraxStreamEngine.extractSlug(from: urlString) == nil,
                           let unwrapped = await UniversalNativeStreamDecryptor.shared.unwrapEmbedURL(urlString, headers: baseHdrs, skipKnownHostCheck: true),
                           !unwrapped.streamURL.isEmpty,
                           !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.streamURL) {
                            var mergedHdrs = baseHdrs
                            for (k, v) in unwrapped.headers where !v.isEmpty {
                                mergedHdrs[k] = v
                            }
                            let subs = unwrapped.subtitles.filter { !$0.url.isEmpty }.map {
                                ProbeSubtitle(label: $0.label.isEmpty ? "Phụ đề" : $0.label, url: $0.url)
                            }
                            return ProbeWin(
                                streamURL: unwrapped.streamURL,
                                headers: mergedHdrs,
                                extraMirrors: [],
                                subtitles: subs,
                                skipMarkers: currentSkipMarkers
                            )
                        }
                        return nil
                    }
                }
                for await win in group {
                    if let win {
                        group.cancelAll()
                        return win
                    }
                }
                return nil
            }

            if let win = parallelWin {
                registerHeaders(win.headers, for: win.streamURL)
                for m in win.extraMirrors {
                    registerHeaders(win.headers, for: m)
                }
                for sub in win.subtitles where !sub.url.isEmpty {
                    if !subtitles.contains(where: { $0.url == sub.url }) {
                        subtitles.append((label: sub.label, url: sub.url))
                    }
                }
                return VBookResolvedTrack(
                    streamURL: win.streamURL,
                    headers: win.headers,
                    mirrors: mergeWithLazyMirrors(win.extraMirrors, excluding: win.streamURL),
                    mirrorHeaders: mirrorHeaders,
                    subtitles: subtitles,
                    webCandidates: webCandidates,
                    prefersWebView: false,
                    skipMarkers: win.skipMarkers
                )
            }
        }

        if webCandidates.contains(where: \.isExplicitWebView) {
            return VBookResolvedTrack(
                streamURL: nil,
                headers: webCandidates.first?.headers ?? [:],
                mirrors: mergeWithLazyMirrors([], excluding: nil),
                mirrorHeaders: mirrorHeaders,
                subtitles: subtitles,
                webCandidates: webCandidates,
                prefersWebView: true,
                skipMarkers: skipMarkers
            )
        }

        // Untyped embed URLs: sniff a clean `.m3u8`/`.mp4` on up to 2 candidates; if none sniff, fall back cleanly to inline WebView Player.
        for cand in webCandidates.prefix(2) {
            guard let urlStr = cand.url, let embedURL = URL(string: urlStr) else { continue }
            if let sniffed = await VaxUpstreamEngine.sniffPlayableMedia(
                embedURL: embedURL,
                headers: cand.headers,
                timeoutSeconds: 4.8
            ) {
                let hdrs = sniffed.headers.isEmpty ? cand.headers : sniffed.headers
                registerHeaders(hdrs, for: sniffed.streamURL)
                return VBookResolvedTrack(
                    streamURL: sniffed.streamURL,
                    headers: hdrs,
                    mirrors: mergeWithLazyMirrors([], excluding: sniffed.streamURL),
                    mirrorHeaders: mirrorHeaders,
                    subtitles: subtitles,
                    webCandidates: webCandidates,
                    prefersWebView: false,
                    skipMarkers: skipMarkers
                )
            }
        }

        return VBookResolvedTrack(
            streamURL: nil,
            headers: webCandidates.first?.headers ?? [:],
            mirrors: mergeWithLazyMirrors([], excluding: nil),
            mirrorHeaders: mirrorHeaders,
            subtitles: subtitles,
            webCandidates: webCandidates,
            prefersWebView: true,
            skipMarkers: skipMarkers
        )
    }

    /// Legacy tuple adapter (used by AudioPlayerView) returning a native playable URL when available.
    static func resolvePlayableTrack(detailSchemeURL: String) async -> (streamURL: String, headers: [String: String], mirrors: [String])? {
        guard let detailed = await resolvePlayableTrackDetailed(detailSchemeURL: detailSchemeURL),
              let first = detailed.streamURL else { return nil }
        return (first, detailed.headers, detailed.mirrors)
    }

    static func stripWPMangaPrefix(_ raw: String) -> String {
        if raw.hasPrefix("wpmanga://anime-ep|") {
            return String(raw.dropFirst("wpmanga://anime-ep|".count))
        }
        if raw.hasPrefix("wpmanga://chapter|") {
            return String(raw.dropFirst("wpmanga://chapter|".count))
        }
        return raw
    }

    private static func unpackChapScheme(_ schemeURL: String) async -> (LoadedVBookPackage, String, String, String)? {
        guard schemeURL.hasPrefix("vbook://") else { return nil }
        let stripped = String(schemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "chap" else { return nil }
        let zipURL = parts[1]
        guard let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else { return nil }
        let effectiveHost = VBookDomainOverrideRegistry.shared.effectiveBaseHost(for: pkg, zipURL: zipURL)
        let cleanedChapTarget = Self.stripWPMangaPrefix(parts[2])
        let rewrittenChapURL = VBookDomainOverrideRegistry.rewriteString(
            cleanedChapTarget,
            originalBaseHost: pkg.baseHost,
            effectiveBaseHost: effectiveHost
        )
        return (pkg, zipURL, rewrittenChapURL, effectiveHost)
    }

    private static func mapBookList(
        _ val: JSONValue,
        upstreamID: String,
        pkg: LoadedVBookPackage,
        origin: URL?,
        effectiveHost: String,
        defaultKind: MediaKind
    ) -> [CatalogItem] {
        guard let arr = val.array else { return [] }
        var out: [CatalogItem] = []
        out.reserveCapacity(arr.count)

        for (idx, row) in arr.enumerated() {
            guard let rawName = (row["name"]?.string ?? row["title"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty,
                  let rawLink = (row["link"]?.string ?? row["url"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !rawLink.isEmpty else {
                continue
            }
            let name = EditorialMetadataSanitizer.cleanText(rawName) ?? rawName
            let rewrittenLink = VBookDomainOverrideRegistry.rewriteString(rawLink, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            let rowHostStr = row["host"]?.string.map {
                VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            }
            let rowOrigin = rowHostStr.flatMap(URL.init(string:)) ?? origin
            let resolvedLink = DynamicAPIMapper.resolveAssetURL(rewrittenLink, baseURL: nil, fallbackOrigin: rowOrigin) ?? rewrittenLink
            let rawCover = row["cover"]?.string?.components(separatedBy: "#").first.map {
                VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            }
            let resolvedCover = DynamicAPIMapper.resolveAssetURL(rawCover, baseURL: nil, fallbackOrigin: rowOrigin)
            let rawBackdrop = (row["backdrop"]?.string ?? row["banner"]?.string)?.components(separatedBy: "#").first.map {
                VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
            }
            let resolvedBackdropRaw = DynamicAPIMapper.resolveAssetURL(rawBackdrop, baseURL: nil, fallbackOrigin: rowOrigin)
            let resolvedBackdrop = EditorialMetadataSanitizer.distinctBackdropURL(resolvedBackdropRaw, coverURL: resolvedCover)

            let itemKind: MediaKind = {
                if row["type"]?.string?.lowercased() == "short" { return .shorts }
                return defaultKind
            }()

            let rawDesc = row["description"]?.string
            let rawDetail = row["detail"]?.string
            let parsedMeta = EditorialMetadataSanitizer.parseStructuredMetadataBlock(rawDetail ?? rawDesc)

            let cleanSynopsis = EditorialMetadataSanitizer.cleanText(rawDesc, preserveNewlines: true)
            let rowAuthor = EditorialMetadataSanitizer.cleanText(row["author"]?.string) ?? parsedMeta.author
            let rowDirector = EditorialMetadataSanitizer.cleanText(row["director"]?.string) ?? parsedMeta.director
            var rawCastInputs: [String] = []
            for ck in ["cast", "casts", "actors"] {
                if let arrCast = row[ck]?.array {
                    for el in arrCast {
                        if let s = (el.string ?? el["name"]?.string), !s.isEmpty { rawCastInputs.append(s) }
                    }
                } else if let s = row[ck]?.string, !s.isEmpty {
                    rawCastInputs.append(s)
                }
            }
            let rowCast = EditorialMetadataSanitizer.cleanPersonList(rawCastInputs + parsedMeta.cast)

            let rawRowGenres: [String] = (row["genres"]?.array ?? row["tags"]?.array ?? []).compactMap {
                $0.string ?? $0["title"]?.string ?? $0["name"]?.string
            }
            let rowGenres = EditorialMetadataSanitizer.cleanGenres(rawRowGenres + parsedMeta.genres)
            let rowStatus = EditorialMetadataSanitizer.compactStatusBadge(row["status"]?.string) ?? parsedMeta.status
            let rowYear = EditorialMetadataSanitizer.normalizeYear(row["year"]?.stringified) ?? parsedMeta.year
            let rowRating = EditorialMetadataSanitizer.normalizeRating(row["rating"]?.double) ?? parsedMeta.rating
            let rowBadge = EditorialMetadataSanitizer.compactStatusBadge(row["tag"]?.string ?? row["badge"]?.string)

            let polishedSub = EditorialMetadataSanitizer.polishedSubtitle(
                rawSubtitle: rawDetail ?? rawDesc,
                title: name,
                synopsis: cleanSynopsis,
                originTitle: parsedMeta.originTitle,
                director: rowDirector,
                author: rowAuthor,
                status: rowStatus ?? rowBadge,
                year: rowYear,
                genres: rowGenres
            )
            let finalSubtitle = polishedSub.isEmpty ? pkg.manifest.metadata.name : polishedSub
            let rowSkip = SourceSkipMarkerParser.parse(fromJSONValue: row)

            let hash = String(StableHash.sha256Hex(of: resolvedLink).prefix(10))
            let trimmedSeriesID = "\(upstreamID)-\(hash)".trimmingCharacters(in: .whitespacesAndNewlines)
            out.append(CatalogItem(
                id: "\(upstreamID)-vb-\(hash)-\(idx)",
                title: name,
                subtitle: finalSubtitle,
                kind: itemKind,
                symbol: itemKind.symbol,
                streamURL: nil,
                coverURL: resolvedCover,
                backdropURL: resolvedBackdrop,
                synopsis: cleanSynopsis,
                year: rowYear,
                status: rowStatus,
                director: rowDirector,
                author: rowAuthor,
                cast: rowCast,
                genres: rowGenres,
                rating: rowRating,
                badge: rowBadge,
                seriesID: trimmedSeriesID,
                seriesTitle: name,
                detailURL: resolvedLink,
                introStart: rowSkip?.introStart,
                introEnd: rowSkip?.introEnd,
                outroStart: rowSkip?.outroStart,
                outroEnd: rowSkip?.outroEnd
            ))
        }
        return out
    }

    /// Stamps `vbook://detail|<zipURL>|<bookURL>` on items returned by a vBook upstream so WorkDetailView routes directly into VBookUpstreamEngine.
    static func stampDetailScheme(_ items: [CatalogItem], zipURL: String) -> [CatalogItem] {
        items.map { item in
            var copy = item
            if let raw = item.detailURL, !raw.hasPrefix("vbook://") {
                copy.detailURL = "vbook://detail|\(zipURL)|\(raw)"
            }
            return copy
        }
    }
}
