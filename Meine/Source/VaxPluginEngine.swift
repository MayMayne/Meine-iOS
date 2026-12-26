import AVFoundation
import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore
import Security
import UIKit
import UniformTypeIdentifiers
import WebKit

// MARK: - Meine Plugin Ecosystem Bridge (4 Paste-Link Repositories: Novel, Movie, Anime, Short + Legacy Vax Compat)

enum VaxRepoCategory: String, Codable, Sendable, CaseIterable {
    case novel
    case movie
    case anime
    case short
    case tv
    case videoClips = "video_clips"

    var displayTitle: String {
        switch self {
        case .novel: return "Meine Tiểu thuyết"
        case .movie: return "Meine Phim"
        case .anime: return "Meine Anime"
        case .short: return "Meine Short"
        case .tv: return "Meine Truyền Hình & IPTV"
        case .videoClips: return "Meine Video Clip & Livestream"
        }
    }

    var eyebrow: String {
        switch self {
        case .novel: return "MEINE · TIỂU THUYẾT"
        case .movie: return "MEINE · PHIM LẺ & BỘ"
        case .anime: return "MEINE · ANIME & DONGHUA"
        case .short: return "MEINE · PHIM NGẮN LƯỚT DỌC"
        case .tv: return "MEINE · TRUYỀN HÌNH & IPTV"
        case .videoClips: return "MEINE · VIDEO CLIP & LIVESTREAM"
        }
    }

    var accentHex: String {
        switch self {
        case .novel: return "#D97706"
        case .movie: return "#2563EB"
        case .anime: return "#7C3AED"
        case .short: return "#E11D48"
        case .tv: return "#10B981"
        case .videoClips: return "#0EA5E9"
        }
    }

    var symbol: String {
        switch self {
        case .novel: return "book.closed.fill"
        case .movie: return "film.stack.fill"
        case .anime: return "sparkles.tv.fill"
        case .short: return "play.rectangle.on.rectangle.fill"
        case .tv: return "tv.fill"
        case .videoClips: return "play.tv.fill"
        }
    }

    /// All video/anime/short/tv/videoClips JS plugins live in `sources/meine/movie/` so zero JS duplication is needed.
    var defaultRawBaseURL: String {
        switch self {
        case .novel:
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/novel"
        case .movie, .anime, .short, .tv, .videoClips:
            return "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie"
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
    var file: String        // e.g. "truyenfull_plugin.js" or "bluphim_plugin.js" or plugin.zip URL
    var baseUrl: String?
    var iconUrl: String?
    var author: String?
    var description: String?
    var isNSFW: Bool?
    var kind: String? = nil
    var pluginZipURL: String? = nil
    var m3uUrl: String? = nil
    var epgUrl: String? = nil

    var effectiveNSFW: Bool {
        if let explicit = isNSFW, explicit { return true }
        let hay = "\(key) \(name) \(baseUrl ?? "") \(description ?? "")".lowercased()
        let tokens = [
            "4kav", "18+", "hentai", "truyện sex", "truyen sex", "người lớn",
            "91porna", "vlxx", "jav", "viet69", "sextoico", "stripchat",
            "xpink", "2048ai", "asmr18", "asmrgay", "phim sex"
        ]
        return tokens.contains(where: { hay.contains($0) })
    }

    var isIPTVM3UEntry: Bool {
        kind?.lowercased() == "iptvm3u"
            || type.uppercased() == "IPTV_M3U"
            || m3uUrl?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
    }

    var isVBookJSEntry: Bool {
        if kind?.lowercased() == "vbookjs" { return true }
        if let z = pluginZipURL?.trimmingCharacters(in: .whitespacesAndNewlines), !z.isEmpty { return true }
        return file.lowercased().hasSuffix(".zip")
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
        case "VIDEO", "CLIP", "VIDEO_CLIP", "LIVESTREAM": return "Video / Clip"
        case "IPTV", "IPTV_M3U", "IPTVM3U": return "Truyền hình / IPTV"
        default: return categoryLabelFallback
        }
    }

    private var categoryLabelFallback: String {
        isVBookJSEntry ? "Video / Clip" : "Phim"
    }

    var badgeText: String {
        switch type.uppercased() {
        case "NOVEL": return "NOVEL"
        case "ANIME": return "ANIME"
        case "SHORTFILM", "SHORT": return "SHORT"
        case "VIDEO", "CLIP", "VIDEO_CLIP", "LIVESTREAM": return "CLIP"
        case "IPTV", "IPTV_M3U", "IPTVM3U": return "LIVE"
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
        if isIPTVM3UEntry {
            let effectiveURL = (m3uUrl?.isEmpty == false ? m3uUrl! : (baseUrl?.isEmpty == false ? baseUrl! : file))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            var cfg: [String: JSONValue] = [
                "url": .string(effectiveURL),
                "m3uURL": .string(effectiveURL),
                "name": .string(name)
            ]
            if let epgUrl, !epgUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                cfg["epgURL"] = .string(epgUrl.trimmingCharacters(in: .whitespacesAndNewlines))
            }
            if let description, !description.isEmpty {
                cfg["description"] = .string(description)
            }
            if let iconUrl, !iconUrl.isEmpty {
                cfg["iconURL"] = .string(iconUrl)
            }
            return UpstreamDescriptor(
                id: "iptv.m3u.\(key)",
                kind: .iptvM3U,
                config: .object(cfg),
                name: name,
                category: "IPTV M3U",
                isNSFW: effectiveNSFW,
                enabled: true
            )
        }
        if isVBookJSEntry {
            let rawZip = (pluginZipURL?.isEmpty == false ? pluginZipURL! : file).trimmingCharacters(in: .whitespacesAndNewlines)
            let zipURL = VBookRepoParser.normalizeGitHubZipURL(rawZip)
            let resolvedKind = resolvedMediaKind(category: category)
            let pluginType = resolvedKind == .shorts ? "short" : "video"
            var cfg: [String: JSONValue] = [
                "key": .string(key),
                "pluginZipURL": .string(zipURL),
                "pluginName": .string(name),
                "pluginType": .string(pluginType),
                "category": .string(category.rawValue),
                "version": .string(version),
                "nsfw": .bool(effectiveNSFW),
                "defaultKind": .string(resolvedKind.rawValue)
            ]
            if let baseUrl, !baseUrl.isEmpty {
                cfg["sourceURL"] = .string(baseUrl)
                cfg["baseURL"] = .string(baseUrl)
            }
            if let description, !description.isEmpty {
                cfg["description"] = .string(description)
            }
            if let iconUrl, !iconUrl.isEmpty {
                cfg["iconURL"] = .string(iconUrl)
            }
            let slug = String(StableHash.sha256Hex(of: "\(zipURL)|\(baseUrl ?? "")|\(name)").prefix(10))
            return UpstreamDescriptor(
                id: "vbook-\(slug)",
                kind: .vbookJS,
                config: .object(cfg),
                name: name,
                category: categoryLabel,
                isNSFW: effectiveNSFW,
                enabled: true
            )
        }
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

// MARK: - Meine Repository Parser (Supports Split Repos: Novel, Movie, Anime, Short, TV, VideoClips + Legacy Vax Compat)

enum VaxRepoParser {
    static let defaultNovelRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/novel.json"
    static let defaultMovieRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie.json"
    static let defaultAnimeRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/anime.json"
    static let defaultShortRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/short.json"
    static let defaultTVRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/tv.json"
    static let defaultVideoClipsRepoURL = "https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/video_clips.json"

    static func isVaxRepoURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return false }
        if lower.contains("/sources/catalog/") || lower.contains("keiyoushi-meine.json") {
            return false
        }
        if lower.hasPrefix("meine-vax://") { return true }
        if lower == "meine://novel" || lower == "meine://movie" || lower == "meine://anime" || lower == "meine://short" || lower == "meine://tv" || lower == "meine://clips" || lower == "meine://video_clips"
            || lower.hasPrefix("meine://novel/") || lower.hasPrefix("meine://movie/")
            || lower.hasPrefix("meine://anime/") || lower.hasPrefix("meine://short/")
            || lower.hasPrefix("meine://tv/") || lower.hasPrefix("meine://clips/") || lower.hasPrefix("meine://video_clips/") {
            return true
        }
        if lower.contains("/sources/meine/novel.json")
            || lower.contains("/sources/meine/movie.json")
            || lower.contains("/sources/meine/anime.json")
            || lower.contains("/sources/meine/short.json")
            || lower.contains("/sources/meine/tv.json")
            || lower.contains("/sources/meine/video_clips.json")
            || lower.contains("/sources/vax/novel.json")
            || lower.contains("/sources/vax/movie.json")
            || lower.contains("/sources/vax/anime.json")
            || lower.contains("/sources/vax/short.json")
            || lower.contains("/sources/vax/tv.json")
            || lower.contains("/sources/vax/video_clips.json") {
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
        if lower == "meine-vax://novel" || lower.hasPrefix("meine-vax://novel/") || lower == "meine://novel" || lower.hasPrefix("meine://novel/") {
            return defaultNovelRepoURL
        }
        if lower == "meine-vax://movie" || lower.hasPrefix("meine-vax://movie/") || lower == "meine://movie" || lower.hasPrefix("meine://movie/") {
            return defaultMovieRepoURL
        }
        if lower == "meine-vax://anime" || lower.hasPrefix("meine-vax://anime/") || lower == "meine://anime" || lower.hasPrefix("meine://anime/") {
            return defaultAnimeRepoURL
        }
        if lower == "meine-vax://short" || lower.hasPrefix("meine-vax://short/") || lower == "meine://short" || lower.hasPrefix("meine://short/") {
            return defaultShortRepoURL
        }
        if lower == "meine-vax://tv" || lower.hasPrefix("meine-vax://tv/") || lower == "meine://tv" || lower.hasPrefix("meine://tv/") {
            return defaultTVRepoURL
        }
        if lower == "meine-vax://video_clips" || lower.hasPrefix("meine-vax://video_clips/") || lower == "meine://clips" || lower.hasPrefix("meine://clips/") || lower == "meine://video_clips" || lower.hasPrefix("meine://video_clips/") {
            return defaultVideoClipsRepoURL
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

        // Format A: `meine.repo.v1` or legacy `meine.vax.repo.v1` manifest JSON (Novel / Movie / Anime / Short / TV / VideoClips)
        if let obj = root.object,
           let pluginsArr = obj["plugins"]?.array,
           !pluginsArr.isEmpty {
            let schema = obj["schema"]?.string ?? ""
            let lowerSchema = schema.lowercased()
            // Do NOT swallow music repos (`meine.music.repo.v1`)!
            if lowerSchema.hasPrefix("meine.music") || (obj["category"]?.string ?? "").lowercased() == "music" {
                return nil
            }
            let catRaw = (obj["category"]?.string ?? "").lowercased()
            let lowerURL = repoURL.lowercased()
            let inferredCat: VaxRepoCategory = {
                if let exact = VaxRepoCategory(rawValue: catRaw) { return exact }
                if lowerURL.contains("video_clips") || catRaw == "clips" || catRaw == "videoclips" { return .videoClips }
                if lowerURL.contains("novel") { return .novel }
                if lowerURL.contains("anime") { return .anime }
                if lowerURL.contains("short") { return .short }
                if lowerURL.contains("/tv.json") || catRaw == "tv" || catRaw == "iptv" { return .tv }
                return .movie
            }()
            let looksLikeRepo = lowerSchema.hasPrefix("meine.repo")
                || lowerSchema.hasPrefix("meine.vax")
                || pluginsArr.contains(where: {
                    let k = ($0["kind"]?.string ?? "").lowercased()
                    let f = ($0["file"]?.string ?? "").lowercased()
                    return (f.hasSuffix(".js") || f.hasSuffix(".zip") || k == "iptvm3u" || k == "vbookjs")
                        && $0["key"]?.string != nil && $0["engine"]?.string == nil
                })
            guard looksLikeRepo else { return nil }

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
                case .tv: return "IPTV"
                case .videoClips: return "VIDEO"
                case .movie: return "MOVIE"
                }
            }()

            var entries: [VaxPluginEntry] = []
            entries.reserveCapacity(pluginsArr.count)
            for row in pluginsArr {
                guard let key = row["key"]?.string, !key.isEmpty else { continue }
                let m3u = row["m3uUrl"]?.string ?? row["m3uURL"]?.string
                let zip = row["pluginZipURL"]?.string ?? row["pluginZipUrl"]?.string ?? row["zip"]?.string
                let urlFallback = row["url"]?.string
                let file = row["file"]?.string ?? zip ?? m3u ?? urlFallback ?? ""
                guard !file.isEmpty else { continue }
                let id = row["id"]?.string ?? key
                let rawName = row["name"]?.string ?? key
                let cleanName = rawName
                    .replacingOccurrences(of: "VAX ", with: "Meine ")
                    .replacingOccurrences(of: "Vax ", with: "Meine ")
                let version = row["version"]?.string ?? row["version"]?.int.map(String.init) ?? "1.0"
                let type = row["type"]?.string ?? defaultPluginType
                entries.append(VaxPluginEntry(
                    key: key,
                    id: id,
                    name: cleanName,
                    version: version,
                    type: type,
                    file: file,
                    baseUrl: row["baseUrl"]?.string ?? urlFallback,
                    iconUrl: row["iconUrl"]?.string,
                    author: row["author"]?.string,
                    description: row["description"]?.string,
                    isNSFW: row["isNSFW"]?.bool,
                    kind: row["kind"]?.string,
                    pluginZipURL: zip,
                    m3uUrl: m3u,
                    epgUrl: row["epgUrl"]?.string ?? row["epgURL"]?.string
                ))
            }
            guard !entries.isEmpty else { return nil }
            let rawRepoName = obj["name"]?.string ?? inferredCat.displayTitle
            let cleanRepoName = rawRepoName
                .replacingOccurrences(of: "Vax ", with: "Meine ")
                .replacingOccurrences(of: "VAX ", with: "Meine ")
            return VaxRepoIndex(
                schema: schema.isEmpty ? "meine.repo.v1" : schema,
                category: inferredCat,
                name: cleanRepoName,
                description: obj["description"]?.string ?? "",
                repoURL: repoURL,
                rawBaseURL: effectiveBase,
                plugins: entries
            )
        }

        // Format B: Direct Cloudflare Worker / GitHub directory array listing (only when URL is workers.dev legacy repo)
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
                    author: "Meine",
                    description: nil,
                    isNSFW: nil
                ))
            }
            guard !entries.isEmpty else { return nil }
            return VaxRepoIndex(
                schema: "meine.repo.worker.v1",
                category: inferredCat,
                name: inferredCat.displayTitle,
                description: "Danh sách plugin mở rộng cho Meine",
                repoURL: repoURL,
                rawBaseURL: baseDir,
                plugins: entries
            )
        }

        return nil
    }

    static func fetchRepoIndex(from rawURL: String) async throws -> VaxRepoIndex {
        let resolvedURLStr = normalizedIndexURL(from: rawURL)
        let candidates = MeineFastCDN.edgeAcceleratedURLs(for: resolvedURLStr, preferOrigin: false)
        guard !candidates.isEmpty else {
            throw URLError(.badURL)
        }
        var lastError: Error = URLError(.cannotParseResponse)
        for cand in candidates {
            guard let url = URL(string: cand) else { continue }
            var req = URLRequest(url: url)
            req.timeoutInterval = 14
            if (url.host ?? "").lowercased().contains("vaxplugin") {
                req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
            } else {
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            }
            req.setValue("application/json, */*", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                if (200..<300).contains(code),
                   let parsed = parseRepoIndex(data: data, repoURL: resolvedURLStr) {
                    return parsed
                }
            } catch {
                lastError = error
            }
        }
        throw lastError
    }
}

// MARK: - JavaScriptCore Full Meine Plugin Runtime Bridge (Bounded Pool, `_$` MiniJQ, `BASE64`, `AesDecrypt`, `AES-GCM`, Pipe & `vax.local` Unwrap)

struct VaxHTTPReqSpec: Sendable {
    let url: String
    let method: String
    let headers: [String: String]
    let body: String?
    let timeout: TimeInterval
    let followRedirects: Bool
    let noCookie: Bool
    let responseType: String

    /// Unwraps legacy `vax.local` local-proxy URLs (`/fetch?url=`, `/proxy?url=`, `/p?d=`, `/px?d=`, `/hls/master?v=&a=`).
    static func unwrapVaxLocal(_ raw: String) -> (url: String, headers: [String: String], method: String?, body: String?, isDashHLS: Bool, dashParams: [String: String]) {
        let cleaned = raw.replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleaned.lowercased().contains("vax.local/"),
              let comps = URLComponents(string: cleaned) else {
            return (cleaned, [:], nil, nil, false, [:])
        }
        let path = comps.path.lowercased()
        let qItems = comps.queryItems ?? []
        func qVal(_ name: String) -> String? {
            qItems.first(where: { $0.name.lowercased() == name.lowercased() })?.value
        }

        if path.hasPrefix("/fetch") || path.hasPrefix("/proxy") {
            let target = (qVal("url") ?? qVal("u") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var hdrs: [String: String] = [:]
            if let r = qVal("referer"), !r.isEmpty { hdrs["Referer"] = r }
            if let o = qVal("origin"), !o.isEmpty { hdrs["Origin"] = o }
            if let ua = qVal("ua") ?? qVal("user-agent"), !ua.isEmpty { hdrs["User-Agent"] = ua }
            if let hRaw = qVal("headers") ?? qVal("h"), !hRaw.isEmpty,
               let hData = hRaw.data(using: .utf8),
               let hObj = JSONValue.decodeFast(from: hData)?.object {
                for (k, v) in hObj {
                    if let s = v.stringified, !s.isEmpty { hdrs[k] = s }
                }
            }
            return (target.isEmpty ? cleaned : target, hdrs, qVal("method")?.uppercased(), qVal("body"), false, [:])
        }
        if path.hasPrefix("/p") || path.hasPrefix("/px") {
            if let d = qVal("d"), !d.isEmpty {
                var norm = d.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
                let rem = norm.count % 4
                if rem > 0 { norm += String(repeating: "=", count: 4 - rem) }
                if let data = Data(base64Encoded: norm, options: [.ignoreUnknownCharacters]),
                   let obj = JSONValue.decodeFast(from: data)?.object {
                    let target = (obj["url"]?.string ?? obj["u"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                    var hdrs: [String: String] = [:]
                    if let hObj = (obj["headers"]?.object ?? obj["h"]?.object) {
                        for (k, v) in hObj {
                            if let s = v.stringified, !s.isEmpty { hdrs[k] = s }
                        }
                    }
                    let method = (obj["method"]?.string ?? obj["m"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
                    let bodyStr: String? = {
                        if let b = obj["body"] ?? obj["b"] ?? obj["data"] {
                            if let s = b.string { return s }
                            if let encoded = try? JSONEncoder().encode(b), let s = String(data: encoded, encoding: .utf8) {
                                return s
                            }
                        }
                        return nil
                    }()
                    if !target.isEmpty {
                        return (target, hdrs, method, bodyStr, false, [:])
                    }
                }
            }
        }
        if path.hasPrefix("/hls/master") {
            var params: [String: String] = [:]
            for item in qItems {
                if let v = item.value, !v.isEmpty { params[item.name] = v }
            }
            let primary = params["v"] ?? params["a"] ?? cleaned
            return (primary, [:], nil, nil, true, params)
        }
        return (cleaned, [:], nil, nil, false, [:])
    }

    /// Parses full pipe-annotated plugin URLs (`url|header:{...}|data:...`, `url|Authorization:Bearer ...`, `url|Referer=...&User-Agent=...`).
    static func parsePipeSpec(_ raw: String) -> (url: String, headers: [String: String], dataSend: String) {
        let cleaned = raw.replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        guard let pipeIdx = cleaned.firstIndex(of: "|") else {
            let unwrapped = unwrapVaxLocal(cleaned)
            return (unwrapped.url, unwrapped.headers, "")
        }
        let basePart = String(cleaned[..<pipeIdx]).trimmingCharacters(in: .whitespacesAndNewlines)
        let suffix = String(cleaned[cleaned.index(after: pipeIdx)...])
        guard !basePart.isEmpty else {
            return (cleaned, [:], "")
        }

        let unwrapped = unwrapVaxLocal(basePart)
        var extractedHeaders = unwrapped.headers
        var extractedData = ""
        var recognizedPipeSegment = false

        func setHeaderCI(_ k: String, _ v: String) {
            let lk = k.lowercased()
            if let existing = extractedHeaders.keys.first(where: { $0.lowercased() == lk }) {
                extractedHeaders.removeValue(forKey: existing)
            }
            extractedHeaders[k] = v
        }

        let nonHeaderPipeTags: Set<String> = ["audio", "data", "sv", "server", "native", "web", "ytvip", "sub", "subtitle", "track", "quality"]

        for rawSeg in suffix.split(separator: "|", omittingEmptySubsequences: true) {
            let seg = String(rawSeg).trimmingCharacters(in: .whitespacesAndNewlines)
            let lowSeg = seg.lowercased()
            if lowSeg.hasPrefix("data:") {
                extractedData = String(seg.dropFirst(5))
                recognizedPipeSegment = true
            } else if lowSeg.hasPrefix("header:") {
                let hPayload = String(seg.dropFirst(7)).trimmingCharacters(in: .whitespacesAndNewlines)
                recognizedPipeSegment = true
                if hPayload.hasPrefix("{"), let data = hPayload.data(using: .utf8),
                   let obj = JSONValue.decodeFast(from: data)?.object {
                    for (k, v) in obj {
                        if let s = v.stringified, !s.isEmpty { setHeaderCI(k, s) }
                    }
                } else if hPayload.contains("\n") || (hPayload.contains(":") && !hPayload.contains("=")) {
                    let normalized = hPayload.replacingOccurrences(of: "\\r\\n", with: "\n").replacingOccurrences(of: "\\n", with: "\n")
                    for line in normalized.components(separatedBy: CharacterSet.newlines) {
                        let t = line.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let colon = t.firstIndex(of: ":") else { continue }
                        let k = String(t[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let v = String(t[t.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        if !k.isEmpty && !v.isEmpty { setHeaderCI(k, v) }
                    }
                } else {
                    for pair in hPayload.split(separator: "&") {
                        guard let eq = pair.firstIndex(of: "=") else { continue }
                        let k = String(pair[..<eq]).removingPercentEncoding ?? String(pair[..<eq])
                        let v = String(pair[pair.index(after: eq)...]).removingPercentEncoding ?? String(pair[pair.index(after: eq)...])
                        if !k.isEmpty && !v.isEmpty { setHeaderCI(k, v) }
                    }
                }
            } else if let colon = seg.firstIndex(of: ":"),
                      !lowSeg.hasPrefix("http:"),
                      !lowSeg.hasPrefix("https:"),
                      !seg[..<colon].contains("=") {
                let rawKey = String(seg[..<colon]).trimmingCharacters(in: .whitespacesAndNewlines)
                let rawVal = String(seg[seg.index(after: colon)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                if nonHeaderPipeTags.contains(rawKey.lowercased()) {
                    recognizedPipeSegment = true
                } else if !rawKey.isEmpty,
                          rawKey.first?.isLetter == true,
                          rawKey.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }),
                          !rawVal.isEmpty {
                    setHeaderCI(rawKey, rawVal)
                    recognizedPipeSegment = true
                }
            } else if seg.contains("=") {
                var matchedAny = false
                for pair in seg.split(separator: "&") {
                    guard let eq = pair.firstIndex(of: "=") else { continue }
                    let rawKey = String(pair[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
                    let rawVal = String(pair[pair.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !rawKey.isEmpty,
                          rawKey.allSatisfy({ $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }) else {
                        continue
                    }
                    let decodedVal = rawVal.removingPercentEncoding ?? rawVal
                    if !decodedVal.isEmpty {
                        setHeaderCI(rawKey, decodedVal)
                        matchedAny = true
                    }
                }
                if matchedAny { recognizedPipeSegment = true }
            }
        }

        if !recognizedPipeSegment {
            return (cleaned, [:], "")
        }
        return (unwrapped.url, extractedHeaders, extractedData)
    }

    /// Splits pipe-header syntax (`https://cdn.example/x.m3u8|Referer=...&User-Agent=...`) into clean URL + decoded headers.
    static func parsePipeHeaders(_ raw: String) -> (url: String, headers: [String: String]) {
        let spec = parsePipeSpec(raw)
        return (spec.url, spec.headers)
    }

    static func resolveRelativeURL(_ raw: String, baseOrigin: String?) -> String {
        let trimmed = raw.replacingOccurrences(of: "\\/", with: "/").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") { return trimmed }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("http://") || lower.hasPrefix("https://") { return trimmed }
        if trimmed.hasPrefix("//") { return "https:\(trimmed)" }
        guard let baseOrigin, !baseOrigin.isEmpty, let baseURL = URL(string: baseOrigin),
              let resolved = URL(string: trimmed, relativeTo: baseURL)?.absoluteURL else {
            return trimmed
        }
        return resolved.absoluteString
    }

    static func isVaxPseudoHeader(_ name: String) -> Bool {
        switch name.lowercased() {
        case "sniffer", "custom-js", "block-redirects", "block-ads", "background-webview", "auto-click":
            return true
        default:
            return false
        }
    }

    private static func boolOption(_ val: Any?) -> Bool? {
        if let b = val as? Bool { return b }
        if let n = val as? NSNumber { return n.boolValue }
        if let s = (val as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() {
            if s == "true" || s == "1" || s == "yes" { return true }
            if s == "false" || s == "0" || s == "no" { return false }
        }
        return nil
    }

    private static func formURLEncode(_ dict: [String: Any]) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+?#")
        return dict.compactMap { k, v -> String? in
            if v is NSNull { return nil }
            let ek = k.addingPercentEncoding(withAllowedCharacters: allowed) ?? k
            let vs = (v as? String) ?? String(describing: v)
            let ev = vs.addingPercentEncoding(withAllowedCharacters: allowed) ?? vs
            return "\(ek)=\(ev)"
        }.joined(separator: "&")
    }

    init(url: String, options: [String: Any]?, baseOrigin: String? = nil, defaultHeaders: [String: String] = [:]) {
        let unwrappedDirect = Self.unwrapVaxLocal(url.split(separator: "|", maxSplits: 1).first.map(String.init) ?? url)
        let pipeParsed = Self.parsePipeSpec(url)
        self.url = Self.resolveRelativeURL(pipeParsed.url, baseOrigin: baseOrigin)
        let optMethod = (options?["method"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if let m = unwrappedDirect.method, !m.isEmpty, (optMethod == nil || optMethod == "GET") {
            self.method = m
        } else {
            self.method = (optMethod?.isEmpty == false ? optMethod! : "GET")
        }

        // Host-scope sensitive manifest default headers (`API-KEY`, `Authorization`, `X-*`) while never leaking origin browser UAs onto shared Vax workers!
        var parsedHeaders: [String: String] = [:]
        let targetHost = URL(string: self.url)?.host?.lowercased()
        let originHost = baseOrigin.flatMap { URL(string: $0)?.host?.lowercased() }
        let isSharedVaxWorker: Bool = {
            guard let t = targetHost else { return false }
            return t.hasSuffix(".workers.dev") || t.contains("alokillgtv") || t.contains("vaxplugin")
        }()
        let sameOrTrustedAPI: Bool = {
            guard let t = targetHost else { return false }
            if isSharedVaxWorker || t.contains("xemplay") { return true }
            guard let o = originHost else { return true }
            if t == o || t.hasSuffix(".\(o)") || o.hasSuffix(".\(t)") { return true }
            return SafeRedirectDelegate.RegistrableDomain.isSameSite(t, o)
        }()
        for (k, v) in defaultHeaders where !k.isEmpty && !v.isEmpty && !Self.isVaxPseudoHeader(k) {
            let lk = k.lowercased()
            if isSharedVaxWorker && (lk == "user-agent" || lk == "referer" || lk == "origin") {
                continue
            }
            let isSensitive = lk == "api-key" || lk == "x-api-key" || lk == "authorization" || lk == "cookie"
            if !isSensitive || sameOrTrustedAPI {
                parsedHeaders[k] = v
            }
        }
        func setCaseInsensitive(_ k: String, _ v: String) {
            guard !Self.isVaxPseudoHeader(k) else { return }
            let lk = k.lowercased()
            if let existing = parsedHeaders.keys.first(where: { $0.lowercased() == lk }) {
                parsedHeaders.removeValue(forKey: existing)
            }
            parsedHeaders[k] = v
        }
        for (k, v) in pipeParsed.headers where !k.isEmpty && !v.isEmpty {
            setCaseInsensitive(k, v)
        }
        if let referer = options?["referer"] as? String, !referer.isEmpty,
           !isSharedVaxWorker,
           !parsedHeaders.keys.contains(where: { $0.lowercased() == "referer" }) {
            setCaseInsensitive("Referer", referer)
        }
        if let rawHdrs = options?["headers"] as? [String: Any] {
            for (k, v) in rawHdrs {
                if v is NSNull { continue }
                let strVal = (v as? String) ?? String(describing: v)
                if !strVal.isEmpty { setCaseInsensitive(k, strVal) }
            }
        }
        self.headers = parsedHeaders

        let contentTypeLower = parsedHeaders.first(where: { $0.key.lowercased() == "content-type" })?.value.lowercased() ?? ""
        let rawPayloadObj: Any? = {
            for key in ["body", "data", "form"] {
                if let val = options?[key], !(val is NSNull) { return val }
            }
            return nil
        }()
        if let s = rawPayloadObj as? String {
            self.body = s
        } else if let dict = rawPayloadObj as? [String: Any],
                  contentTypeLower.contains("x-www-form-urlencoded") || options?["form"] != nil {
            self.body = Self.formURLEncode(dict)
        } else if let obj = rawPayloadObj, JSONSerialization.isValidJSONObject(obj),
                  let encoded = try? JSONSerialization.data(withJSONObject: obj),
                  let s = String(data: encoded, encoding: .utf8) {
            self.body = s
        } else if let ub = unwrappedDirect.body, !ub.isEmpty {
            self.body = ub
        } else if !pipeParsed.dataSend.isEmpty, self.method != "GET", self.method != "HEAD" {
            self.body = pipeParsed.dataSend
        } else {
            self.body = nil
        }

        if let tNum = options?["timeout"] as? NSNumber {
            let v = tNum.doubleValue
            let sec = v > 120 ? (v / 1000.0) : v
            self.timeout = min(max(1.2, sec), 16.0)
        } else {
            self.timeout = 8.5
        }

        let explicitNoRedirect = (Self.boolOption(options?["noRedirect"]) == true)
            || (Self.boolOption(options?["followRedirects"]) == false)
            || (Self.boolOption(options?["followRedirect"]) == false)
            || ((options?["redirect"] as? String)?.lowercased() == "manual")
            || ((options?["maxRedirects"] as? NSNumber)?.intValue == 0)
        self.followRedirects = !explicitNoRedirect
        self.noCookie = (Self.boolOption(options?["noCookie"]) == true)
            || ((options?["credentials"] as? String)?.lowercased() == "omit")
        self.responseType = ((options?["responseType"] as? String) ?? "text").lowercased()
    }
}

struct VaxHTTPResData: Sendable {
    let isSuccessful: Bool
    let statusCode: Int
    let body: String
    let headers: [String: String]
    let setCookies: [String]
    let finalURL: String

    static let empty = VaxHTTPResData(isSuccessful: false, statusCode: 0, body: "", headers: [:], setCookies: [], finalURL: "")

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
            "setCookies": setCookies,
            "cookies": setCookies,
            "finalUrl": finalURL,
            "url": finalURL
        ]
    }
}

/// Lock-protected response box preventing data races if `sem.wait(timeout:)` fires before `URLSessionDataTask` completes.
private final class VaxHTTPResponseBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _statusCode: Int = 0
    private var _body: String = ""
    private var _headers: [String: String] = [:]
    private var _setCookies: [String] = []
    private var _finalURL: String = ""
    private var _ok: Bool = false

    func store(statusCode: Int, body: String, headers: [String: String], setCookies: [String] = [], finalURL: String, ok: Bool) {
        lock.lock()
        _statusCode = statusCode
        _body = body
        _headers = headers
        _setCookies = setCookies
        _finalURL = finalURL
        _ok = ok
        lock.unlock()
    }

    func snapshot() -> VaxHTTPResData {
        lock.lock()
        defer { lock.unlock() }
        return VaxHTTPResData(
            isSuccessful: _ok,
            statusCode: _statusCode,
            body: _body,
            headers: _headers,
            setCookies: _setCookies,
            finalURL: _finalURL
        )
    }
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

/// Cooperative thread-safe cancellation token linking Swift `Task` cancellation into synchronous `VaxJSRuntime` HTTP/CF waits.
final class VaxCancellationToken: @unchecked Sendable {
    private let lock = NSLock()
    private var _isCancelled = false
    private var nextID: Int = 1
    private var handlers: [Int: () -> Void] = [:]

    var isCancelled: Bool {
        lock.withLock { _isCancelled }
    }

    @discardableResult
    func register(task: URLSessionTask, semaphore: DispatchSemaphore) -> Int {
        onCancel { [weak task] in
            task?.cancel()
            semaphore.signal()
        }
    }

    @discardableResult
    func onCancel(_ handler: @escaping () -> Void) -> Int {
        lock.lock()
        if _isCancelled {
            lock.unlock()
            handler()
            return 0
        }
        let id = nextID
        nextID &+= 1
        handlers[id] = handler
        lock.unlock()
        return id
    }

    func unregister(_ id: Int) {
        guard id != 0 else { return }
        lock.lock()
        handlers.removeValue(forKey: id)
        lock.unlock()
    }

    func cancel() {
        lock.lock()
        guard !_isCancelled else {
            lock.unlock()
            return
        }
        _isCancelled = true
        let toRun = Array(handlers.values)
        handlers.removeAll()
        lock.unlock()
        for fn in toRun { fn() }
    }
}

/// 15-second bounded in-memory GET cache (<= 1.5 MB/body, <= 16 entries) shared by `performSyncHTTP`,
/// `fetchHTTPTextDetailed`, and `fetchEmbedPageOrDetectDirectMedia` for status-200 non-streaming text responses.
private final class VaxShortGETCache: @unchecked Sendable {
    static let shared = VaxShortGETCache()
    private struct Entry {
        let body: String
        let contentType: String
        let finalURL: String
        let storedAt: Date
    }
    private let lock = NSLock()
    private var entries: [String: Entry] = [:]
    private let ttl: TimeInterval = 15.0
    private let maxEntries = 16
    private static let maxBodyBytes = 1_572_864

    static func cacheKey(url: String, noCookie: Bool, cookieHeader: String?) -> String {
        let trimmedCookie = (cookieHeader ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let digest = trimmedCookie.isEmpty ? "" : String(StableHash.sha256Hex(of: trimmedCookie).prefix(12))
        return "\(url)|\(noCookie ? 1 : 0)|\(digest)"
    }

    static func isCacheableResponse(url: String, contentType: String, body: String) -> Bool {
        let lowURL = url.lowercased()
        let noQuery = lowURL.components(separatedBy: "?").first ?? lowURL
        if noQuery.hasSuffix(".m3u8") || noQuery.hasSuffix(".mpd") || noQuery.hasSuffix(".ts")
            || noQuery.hasSuffix(".m4s") || noQuery.hasSuffix(".mp4") || noQuery.hasSuffix(".mp3")
            || noQuery.hasSuffix(".m4a") || noQuery.hasSuffix(".webm") || noQuery.hasSuffix(".mkv") {
            return false
        }
        let lowCT = contentType.lowercased()
        if lowCT.hasPrefix("video/") || lowCT.hasPrefix("audio/") || lowCT.hasPrefix("image/")
            || lowCT.contains("mpegurl") || lowCT.contains("dash+xml") || lowCT.contains("octet-stream")
            || lowCT.contains("event-stream") {
            return false
        }
        if body.isEmpty || body.utf8.count > maxBodyBytes { return false }
        if body.prefix(64).trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") {
            return false
        }
        return true
    }

    func get(_ key: String) -> (body: String, contentType: String, finalURL: String)? {
        let now = Date()
        return lock.withLock {
            guard let hit = entries[key] else { return nil }
            if now.timeIntervalSince(hit.storedAt) >= ttl {
                entries.removeValue(forKey: key)
                return nil
            }
            return (hit.body, hit.contentType, hit.finalURL)
        }
    }

    func set(_ key: String, url: String, body: String, contentType: String, finalURL: String) {
        guard Self.isCacheableResponse(url: url, contentType: contentType, body: body) else { return }
        let now = Date()
        lock.withLock {
            entries = entries.filter { now.timeIntervalSince($0.value.storedAt) < ttl }
            if entries.count >= maxEntries,
               let oldest = entries.min(by: { $0.value.storedAt < $1.value.storedAt })?.key {
                entries.removeValue(forKey: oldest)
            }
            entries[key] = Entry(body: body, contentType: contentType, finalURL: finalURL, storedAt: now)
        }
    }

    func clearAll() {
        lock.withLock { entries.removeAll() }
    }
}

/// Per-context manifest metadata & exception box populated after script evaluation so `httpRequest` inherits host-scoped defaults and JS errors are surfaced.
private final class VaxContextMetaBox: @unchecked Sendable {
    private let lock = NSLock()
    private var _baseOrigin: String?
    private var _manifestHeaders: [String: String] = [:]
    private var _lastException: String?
    private var _cancellationToken: VaxCancellationToken?

    func update(baseOrigin: String?, headers: [String: String]) {
        lock.lock()
        _baseOrigin = baseOrigin
        _manifestHeaders = headers
        lock.unlock()
    }

    func snapshot() -> (baseOrigin: String?, headers: [String: String]) {
        lock.lock()
        defer { lock.unlock() }
        return (_baseOrigin, _manifestHeaders)
    }

    func setCancellationToken(_ token: VaxCancellationToken?) {
        lock.lock()
        _cancellationToken = token
        lock.unlock()
    }

    func cancellationToken() -> VaxCancellationToken? {
        lock.lock()
        defer { lock.unlock() }
        return _cancellationToken
    }

    func clearException() {
        lock.lock()
        _lastException = nil
        lock.unlock()
    }

    func recordException(_ msg: String) {
        let trimmed = msg.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        lock.lock()
        _lastException = String(trimmed.prefix(240))
        lock.unlock()
    }

    func lastException() -> String? {
        lock.lock()
        defer { lock.unlock() }
        return _lastException
    }
}

private final class VaxNoRedirectDelegate: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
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

// MARK: - Vax / Meine JS Plugin Domain Override Registry (User-Swapped Domains Beat `domain.json` & Hardcoded `BASEURL`)

final class VaxDomainOverrideRegistry: @unchecked Sendable {
    static let shared = VaxDomainOverrideRegistry()

    private static let persistenceKey = "meine.vax.domainOverrides.v1"

    private let lock = NSLock()
    private var overrideByKey: [String: String] = [:]
    private var overrideByScriptURL: [String: String] = [:]
    private var scriptURLByHash: [String: String] = [:]
    private var keyByScriptHash: [String: String] = [:]
    private var originalHostToOverride: [String: String] = [:]

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: Self.persistenceKey) {
            if let byKey = saved["byKey"] as? [String: String] {
                overrideByKey = byKey
            }
            if let byScript = saved["byScript"] as? [String: String] {
                overrideByScriptURL = byScript
            }
            if let hostMap = saved["hostMap"] as? [String: String] {
                originalHostToOverride = hostMap
            }
        }
    }

    private func persistLocked() {
        let payload: [String: Any] = [
            "byKey": overrideByKey,
            "byScript": overrideByScriptURL,
            "hostMap": originalHostToOverride
        ]
        UserDefaults.standard.set(payload, forKey: Self.persistenceKey)
    }

    static func sanitizeURL(_ raw: String?) -> String {
        LoadedVBookPackage.sanitizeSourceURL(raw)
    }

    private func canonicalScriptKey(_ raw: String?) -> String? {
        guard let raw else { return nil }
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        return clean.replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/")
    }

    private func registerHostMapping(originalURL: String?, overrideURL: String) {
        guard let origStr = originalURL,
              let origHost = URL(string: Self.sanitizeURL(origStr))?.host?.lowercased(),
              let overHost = URL(string: overrideURL)?.host?.lowercased(),
              !origHost.isEmpty, !overHost.isEmpty, origHost != overHost,
              !origHost.contains("github"), !origHost.contains("jsdelivr"), !origHost.contains("workers.dev") else {
            return
        }
        originalHostToOverride[origHost] = overrideURL
    }

    func recordScriptLoaded(code: String, scriptURL: String, pluginKey: String? = nil) {
        let h = String(StableHash.sha256Hex(of: code).prefix(24))
        lock.lock()
        if let sk = canonicalScriptKey(scriptURL) {
            scriptURLByHash[h] = sk
        }
        if let pk = pluginKey, !pk.isEmpty {
            keyByScriptHash[h] = pk.lowercased()
        }
        lock.unlock()
    }

    func recordDiscoveredOriginalURL(_ rawOriginal: String?, forScriptHash scriptHash: String) {
        lock.lock()
        defer { lock.unlock() }
        guard let ov = unlockedOverride(forScriptHash: scriptHash) else { return }
        let prevCount = originalHostToOverride.count
        registerHostMapping(originalURL: rawOriginal, overrideURL: ov)
        if originalHostToOverride.count != prevCount {
            persistLocked()
        }
    }

    func setOverride(_ rawOverride: String?, key: String?, scriptURL: String?, originalURL: String? = nil) {
        let rawSanitized = Self.sanitizeURL(rawOverride)
        let sanitized = rawSanitized.isEmpty ? "" : Self.sanitizeURL(RuntimeDomainRedirectRegistry.shared.rewriteURLString(rawSanitized))
        var changed = false
        lock.lock()
        let lowKey = key?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let sk = canonicalScriptKey(scriptURL)
        if sanitized.isEmpty {
            if let lowKey, !lowKey.isEmpty, overrideByKey.removeValue(forKey: lowKey) != nil { changed = true }
            if let sk, overrideByScriptURL.removeValue(forKey: sk) != nil { changed = true }
        } else {
            if let lowKey, !lowKey.isEmpty {
                if overrideByKey[lowKey] != sanitized { changed = true }
                overrideByKey[lowKey] = sanitized
            }
            if let sk {
                if overrideByScriptURL[sk] != sanitized { changed = true }
                overrideByScriptURL[sk] = sanitized
            }
            registerHostMapping(originalURL: originalURL, overrideURL: sanitized)
        }
        if changed { persistLocked() }
        lock.unlock()
        if !sanitized.isEmpty {
            SharedDeadHostCache.shared.clearHost(sanitized)
        }
        if changed {
            VaxJSRuntime.shared.evictAllPooledContexts()
            VaxUpstreamEngine.invalidateManifestAndStreamCaches()
        }
    }

    func syncFromConfig(_ config: JSONValue, key: String, scriptURL: String) -> String? {
        let userOv = Self.sanitizeURL(config["userOverrideURL"]?.string)
        let orig = config["originalBaseURL"]?.string ?? config["baseURL"]?.string
        if !userOv.isEmpty {
            setOverride(userOv, key: key, scriptURL: scriptURL, originalURL: orig)
            return userOv
        }
        return overrideURL(key: key, scriptURL: scriptURL)
    }

    private func unlockedOverride(forScriptHash scriptHash: String) -> String? {
        if let pk = keyByScriptHash[scriptHash], let hit = overrideByKey[pk], !hit.isEmpty { return hit }
        if let sk = scriptURLByHash[scriptHash], let hit = overrideByScriptURL[sk], !hit.isEmpty { return hit }
        if let sk = scriptURLByHash[scriptHash] {
            let fileName = (sk as NSString).lastPathComponent.lowercased()
            let inferredKey = fileName.replacingOccurrences(of: "_plugin.js", with: "").replacingOccurrences(of: ".js", with: "")
            if let hit = overrideByKey[inferredKey], !hit.isEmpty { return hit }
        }
        return nil
    }

    func overrideURL(forScript code: String) -> String? {
        let h = String(StableHash.sha256Hex(of: code).prefix(24))
        lock.lock()
        defer { lock.unlock() }
        return unlockedOverride(forScriptHash: h)
    }

    func overrideURL(key: String?, scriptURL: String?) -> String? {
        lock.lock()
        defer { lock.unlock() }
        if let k = key?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(), !k.isEmpty,
           let hit = overrideByKey[k], !hit.isEmpty {
            return hit
        }
        if let sk = canonicalScriptKey(scriptURL), let hit = overrideByScriptURL[sk], !hit.isEmpty {
            return hit
        }
        return nil
    }

    func isKnownOriginalHost(_ host: String?, forOverride overrideURL: String) -> Bool {
        guard let h = host?.lowercased(), !h.isEmpty else { return false }
        lock.lock()
        defer { lock.unlock() }
        if let mapped = originalHostToOverride[h], mapped.caseInsensitiveCompare(overrideURL) == .orderedSame {
            return true
        }
        for (origH, mapped) in originalHostToOverride where mapped.caseInsensitiveCompare(overrideURL) == .orderedSame {
            if h.hasSuffix("." + origH) { return true }
        }
        return false
    }

    func recordRuntimeHostRedirect(fromHost rawOldHost: String, toOrigin rawNewOrigin: String) {
        let oldHost = rawOldHost.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanOrigin = Self.sanitizeURL(rawNewOrigin)
        guard !oldHost.isEmpty,
              !cleanOrigin.isEmpty,
              let newHost = URL(string: cleanOrigin)?.host?.lowercased(),
              !newHost.isEmpty,
              oldHost != newHost,
              !oldHost.contains("github"),
              !oldHost.contains("jsdelivr"),
              !oldHost.contains("workers.dev") else {
            return
        }
        var changed = false
        lock.lock()
        if originalHostToOverride[oldHost] != cleanOrigin {
            originalHostToOverride[oldHost] = cleanOrigin
            changed = true
        }
        let bareOld = oldHost.hasPrefix("www.") ? String(oldHost.dropFirst(4)) : oldHost
        if bareOld != oldHost && originalHostToOverride[bareOld] != cleanOrigin {
            originalHostToOverride[bareOld] = cleanOrigin
            changed = true
        }
        for (k, existing) in overrideByKey {
            if let eh = URL(string: existing)?.host?.lowercased(), (eh == oldHost || eh == bareOld) {
                overrideByKey[k] = cleanOrigin
                changed = true
            }
        }
        for (sk, existing) in overrideByScriptURL {
            if let eh = URL(string: existing)?.host?.lowercased(), (eh == oldHost || eh == bareOld) {
                overrideByScriptURL[sk] = cleanOrigin
                changed = true
            }
        }
        if changed { persistLocked() }
        lock.unlock()
        SharedDeadHostCache.shared.clearHost(oldHost)
        SharedDeadHostCache.shared.clearHost(cleanOrigin)
        if changed {
            VaxJSRuntime.shared.evictAllPooledContexts()
            VaxUpstreamEngine.invalidateManifestAndStreamCaches()
        }
    }

    func rewriteURLString(_ rawURL: String) -> String {
        guard !rawURL.isEmpty,
              (rawURL.lowercased().hasPrefix("http://") || rawURL.lowercased().hasPrefix("https://")),
              var comps = URLComponents(string: rawURL),
              let host = comps.host?.lowercased() else {
            return rawURL
        }
        lock.lock()
        var targetOverride: String? = originalHostToOverride[host]
        var matchedOrigHost: String? = targetOverride != nil ? host : nil
        if targetOverride == nil {
            for (origH, ov) in originalHostToOverride where host.hasSuffix("." + origH) {
                targetOverride = ov
                matchedOrigHost = origH
                break
            }
        }
        lock.unlock()
        if targetOverride == nil,
           let runtimeMatch = RuntimeDomainRedirectRegistry.shared.lookupRedirect(forHost: host) {
            targetOverride = runtimeMatch.newOrigin
            matchedOrigHost = runtimeMatch.matchedOldHost
        }
        guard let targetOverride,
              let matchedOrigHost,
              let ovURL = URL(string: targetOverride),
              let ovHost = ovURL.host else {
            return rawURL
        }
        if host == matchedOrigHost || host == "www." + matchedOrigHost {
            comps.host = ovHost
        } else if host.hasSuffix("." + matchedOrigHost) {
            let subPrefix = host.dropLast(matchedOrigHost.count) // includes trailing "."
            let baseOvHost = ovHost.hasPrefix("www.") ? String(ovHost.dropFirst(4)) : ovHost
            comps.host = String(subPrefix) + baseOvHost
        }
        if let ovScheme = ovURL.scheme {
            comps.scheme = ovScheme
        }
        comps.port = ovURL.port
        return comps.string ?? rawURL
    }

    func clearAll() {
        lock.lock()
        overrideByKey.removeAll()
        overrideByScriptURL.removeAll()
        originalHostToOverride.removeAll()
        UserDefaults.standard.removeObject(forKey: Self.persistenceKey)
        lock.unlock()
        VaxUpstreamEngine.invalidateManifestAndStreamCaches()
    }
}

final class VaxJSRuntime: @unchecked Sendable {
    static let shared = VaxJSRuntime()

    /// Dedicated pool entry owning its own `JSVirtualMachine` + serial `DispatchQueue` + per-call-cleared `VaxDOMRegistry`.
    private final class PooledContextEntry: @unchecked Sendable {
        let key: String
        let queue: DispatchQueue
        var vm: JSVirtualMachine?
        var context: JSContext?
        let domRegistry: VaxDOMRegistry
        let metaBox: VaxContextMetaBox
        var lastUsedAt: Date
        var inFlightCount: Int = 0

        init(key: String, queue: DispatchQueue, vm: JSVirtualMachine, context: JSContext, domRegistry: VaxDOMRegistry, metaBox: VaxContextMetaBox) {
            self.key = key
            self.queue = queue
            self.vm = vm
            self.context = context
            self.domRegistry = domRegistry
            self.metaBox = metaBox
            self.lastUsedAt = Date()
        }

        func teardownOnQueue() {
            queue.async { [self] in
                self.domRegistry.clear()
                if let jsRef = self.context?.jsGlobalContextRef {
                    JSGarbageCollect(jsRef)
                }
                self.context = nil
                self.vm = nil
            }
        }
    }

    private let contextInitQueue = DispatchQueue(label: "app.meine.plugin.ctx.init", qos: .userInitiated, attributes: .concurrent)
    private let httpBatchQueue = DispatchQueue(label: "app.meine.plugin.http.batch", qos: .userInitiated, attributes: .concurrent)
    private static let buildStampDefaultsKey = "meine.vaxScriptCache.buildVersion"
    private let lock = NSLock()
    private var didCheckBuildStamp = false
    private var scriptCache: [String: (code: String, fetchedAt: Date)] = [:]
    private static let scriptTTLSeconds: TimeInterval = 300
    private var smallHTTPGETCache: [String: (body: String, headers: [String: String], ok: Bool, fetchedAt: Date)] = [:]
    private var inFlightMetadataWaiters: [String: DispatchGroup] = [:]
    private var inFlightContextInit: [String: DispatchGroup] = [:]
    private var contextPool: [String: [PooledContextEntry]] = [:]
    private var persistentKV: [String: [String: String]] = [:]
    private let kvFileURL: URL
    private let kvPersistQueue = DispatchQueue(label: "app.meine.plugin.kv.persist", qos: .utility)
    private var kvPersistWorkItem: DispatchWorkItem?
    private static let maxKVValueBytes = 256 * 1024
    private static let maxKVTotalBytes = 4 * 1024 * 1024
    private let diskDir: URL
    private let maxSlotsPerScript = 4
    private let maxPooledContexts = 24
    private let noRedirectDelegate = VaxNoRedirectDelegate()
    private let noRedirectLock = NSLock()
    private var _noRedirectSession: URLSession?
    private var noRedirectSession: URLSession {
        noRedirectLock.withLock {
            if let existing = _noRedirectSession { return existing }
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 10
            cfg.timeoutIntervalForResource = 16
            cfg.httpMaximumConnectionsPerHost = 12
            cfg.waitsForConnectivity = false
            cfg.urlCache = nil
            cfg.httpCookieStorage = HTTPCookieStorage.shared
            cfg.httpShouldSetCookies = true
            cfg.httpCookieAcceptPolicy = .always
            MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
            let created = URLSession(configuration: cfg, delegate: noRedirectDelegate, delegateQueue: nil)
            _noRedirectSession = created
            return created
        }
    }

    private static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    private init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        diskDir = caches.appendingPathComponent("Meine/VaxPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: diskDir, withIntermediateDirectories: true)
        kvFileURL = diskDir.appendingPathComponent("kv.json", isDirectory: false)
        if let data = try? Data(contentsOf: kvFileURL),
           data.count <= Self.maxKVTotalBytes,
           let decoded = (try? JSONSerialization.jsonObject(with: data)) as? [String: [String: String]] {
            persistentKV = decoded
        }

        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.evictAllPooledContexts()
        }
        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            if didEnterBackground || tier >= .throttled {
                self?.evictAllPooledContexts()
            }
        }
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            guard let self else { return }
            let old = self.noRedirectLock.withLock { () -> URLSession? in
                let prev = self._noRedirectSession
                self._noRedirectSession = nil
                return prev
            }
            MeineNetwork.retireSessionGracefully(old)
        }
    }

    private func scheduleKVPersistLocked() {
        kvPersistWorkItem?.cancel()
        let item = DispatchWorkItem { [weak self] in
            self?.flushKVToDisk()
        }
        kvPersistWorkItem = item
        kvPersistQueue.asyncAfter(deadline: .now() + 1.0, execute: item)
    }

    private func flushKVToDisk() {
        let snapshot: [String: [String: String]] = lock.withLock {
            var out: [String: [String: String]] = [:]
            var totalBytes = 0
            for (sKey, bag) in persistentKV {
                var cleanBag: [String: String] = [:]
                for (k, v) in bag {
                    let vBytes = v.utf8.count
                    guard vBytes <= Self.maxKVValueBytes else { continue }
                    let entryBytes = k.utf8.count + vBytes
                    if totalBytes + entryBytes > Self.maxKVTotalBytes { break }
                    cleanBag[k] = v
                    totalBytes += entryBytes
                }
                if !cleanBag.isEmpty { out[sKey] = cleanBag }
                if totalBytes >= Self.maxKVTotalBytes { break }
            }
            return out
        }
        if let data = try? JSONSerialization.data(withJSONObject: snapshot),
           data.count <= Self.maxKVTotalBytes {
            try? data.write(to: kvFileURL, options: .atomic)
        }
    }

    private func ensureBuildVersionFresh() {
        let needsPurge: Bool = lock.withLock {
            guard !didCheckBuildStamp else { return false }
            didCheckBuildStamp = true
            let currentBuild = (Bundle.main.infoDictionary?["CFBundleVersion"] as? String) ?? "0"
            let savedBuild = UserDefaults.standard.string(forKey: Self.buildStampDefaultsKey)
            if savedBuild != currentBuild {
                UserDefaults.standard.set(currentBuild, forKey: Self.buildStampDefaultsKey)
                return true
            }
            return false
        }
        if needsPurge {
            clearScriptCache(for: nil)
        }
    }

    private func retirePoolEntries(_ entries: [PooledContextEntry]) {
        for entry in entries {
            entry.teardownOnQueue()
        }
    }

    func evictAllPooledContexts() {
        let evicted: [PooledContextEntry] = lock.withLock {
            let all = contextPool.values.flatMap { $0 }
            contextPool.removeAll()
            return all
        }
        retirePoolEntries(evicted)
        VaxShortGETCache.shared.clearAll()
    }

    /// Clears short-lived HTTP GET responses and pooled JSContexts after WebView authentication/cookie sync.
    func clearHTTPAndContextCaches() {
        let evicted: [PooledContextEntry] = lock.withLock {
            smallHTTPGETCache.removeAll()
            let all = contextPool.values.flatMap { $0 }
            contextPool.removeAll()
            return all
        }
        retirePoolEntries(evicted)
        VaxShortGETCache.shared.clearAll()
        VaxUpstreamEngine.clearAuthChallenges()
    }

    /// Clears cached JS plugin scripts (RAM + disk + pooled JSContexts) so newly updated plugins load immediately.
    func clearScriptCache(for rawURL: String? = nil) {
        if let rawURL {
            let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            let localFile = diskPath(for: clean)
            let evicted: [PooledContextEntry] = lock.withLock {
                scriptCache.removeValue(forKey: clean)
                let all = contextPool.values.flatMap { $0 }
                contextPool.removeAll()
                return all
            }
            retirePoolEntries(evicted)
            try? FileManager.default.removeItem(at: localFile)
            return
        }
        let evicted: [PooledContextEntry] = lock.withLock {
            scriptCache.removeAll()
            smallHTTPGETCache.removeAll()
            let all = contextPool.values.flatMap { $0 }
            contextPool.removeAll()
            return all
        }
        retirePoolEntries(evicted)
        if let files = try? FileManager.default.contentsOfDirectory(at: diskDir, includingPropertiesForKeys: nil) {
            for f in files where ["js", "meta"].contains(f.pathExtension.lowercased()) {
                try? FileManager.default.removeItem(at: f)
            }
        }
    }

    private func diskPath(for scriptURL: String) -> URL {
        let hex = StableHash.sha256Hex(of: "v534|\(scriptURL)").prefix(20)
        return diskDir.appendingPathComponent("\(hex).js")
    }

    private func metadataDiskPath(for cacheKey: String) -> URL {
        let hex = StableHash.sha256Hex(of: "meta|\(cacheKey)").prefix(20)
        return diskDir.appendingPathComponent("\(hex).meta")
    }

    static func candidateScriptURLs(for rawURL: String) -> [String] {
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return [] }
        if clean.contains("/sources/vax/") {
            let meineURL = clean.replacingOccurrences(of: "/sources/vax/", with: "/sources/meine/")
            return [meineURL, clean]
        }
        if clean.contains("/sources/meine/") {
            let vaxURL = clean.replacingOccurrences(of: "/sources/meine/", with: "/sources/vax/")
            return [clean, vaxURL]
        }
        return [clean]
    }

    private func fetchScriptFromEdge(clean: String, localFile: URL, forceRefresh: Bool) async -> String? {
        let candidateURLs = MeineFastCDN.edgeAcceleratedURLs(for: clean, preferOrigin: forceRefresh)
        let validURLs = candidateURLs.compactMap(URL.init(string:))
        guard !validURLs.isEmpty else { return nil }

        let codeStr: String? = await withTaskGroup(of: String?.self) { group in
            for (idx, url) in validURLs.enumerated() {
                group.addTask {
                    if idx > 0 {
                        try? await Task.sleep(nanoseconds: UInt64(idx) * 350_000_000)
                        if Task.isCancelled { return nil }
                    }
                    var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.0)
                    if (url.host ?? "").lowercased().contains("vaxplugin") {
                        req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
                    } else {
                        req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
                    }
                    MeineFastCDN.applyFastTransport(to: &req)
                    if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                       (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                       let s = String(data: data, encoding: .utf8),
                       !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        return s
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

        if let codeStr {
            try? codeStr.write(to: localFile, atomically: true, encoding: .utf8)
            lock.withLock { scriptCache[clean] = (codeStr, Date()) }
            VaxDomainOverrideRegistry.shared.recordScriptLoaded(code: codeStr, scriptURL: clean)
            return codeStr
        }
        return nil
    }

    func loadScript(from rawURL: String, forceRefresh: Bool = false) async -> String? {
        ensureBuildVersionFresh()
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return nil }
        let now = Date()
        let localFile = diskPath(for: clean)
        let staleTTL: TimeInterval = 86_400

        if !forceRefresh,
           let hit = lock.withLock({ scriptCache[clean] }) {
            VaxDomainOverrideRegistry.shared.recordScriptLoaded(code: hit.code, scriptURL: clean)
            let age = now.timeIntervalSince(hit.fetchedAt)
            if age < Self.scriptTTLSeconds {
                return hit.code
            }
            if age < staleTTL {
                Task.detached(priority: .utility) { [weak self] in
                    _ = await self?.fetchScriptFromEdge(clean: clean, localFile: localFile, forceRefresh: false)
                }
                return hit.code
            }
        }
        if !forceRefresh,
           FileManager.default.fileExists(atPath: localFile.path),
           let attrs = try? FileManager.default.attributesOfItem(atPath: localFile.path),
           let mdate = attrs[.modificationDate] as? Date,
           let cachedStr = try? String(contentsOf: localFile, encoding: .utf8),
           !cachedStr.isEmpty {
            let age = now.timeIntervalSince(mdate)
            lock.withLock { scriptCache[clean] = (cachedStr, mdate) }
            VaxDomainOverrideRegistry.shared.recordScriptLoaded(code: cachedStr, scriptURL: clean)
            if age < Self.scriptTTLSeconds {
                return cachedStr
            }
            if age < staleTTL {
                Task.detached(priority: .utility) { [weak self] in
                    _ = await self?.fetchScriptFromEdge(clean: clean, localFile: localFile, forceRefresh: false)
                }
                return cachedStr
            }
        }

        if let fresh = await fetchScriptFromEdge(clean: clean, localFile: localFile, forceRefresh: forceRefresh) {
            return fresh
        }
        if let stale = try? String(contentsOf: localFile, encoding: .utf8), !stale.isEmpty {
            lock.withLock { scriptCache[clean] = (stale, Date()) }
            VaxDomainOverrideRegistry.shared.recordScriptLoaded(code: stale, scriptURL: clean)
            return stale
        }
        return nil
    }

    /// Canonicalizes cache keys for hot CDN config/helper JSONs & JS (strips `?time=Date.now()` / `?debug=` / `?v=` cache-busters).
    static func cacheableCDNMetadataKey(for urlStr: String) -> String? {
        let lower = urlStr.lowercased()
        if lower.contains("/jsonstore/domain.json")
            || lower.contains("/config.json")
            || lower.contains("/tv/data/channels.json")
            || lower.contains("/youtube/custom.js")
            || lower.contains("/yt_resolver.js")
            || lower.contains("/tv/game/list.txt")
            || lower.contains("/tv/index.html") {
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
    nonisolated func performSyncHTTP(spec: VaxHTTPReqSpec, cancelToken: VaxCancellationToken? = nil) -> VaxHTTPResData {
        let resolvedStr = VaxDomainOverrideRegistry.shared.rewriteURLString(spec.url)
        if cancelToken?.isCancelled == true {
            return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: resolvedStr)
        }
        guard !resolvedStr.isEmpty else { return .empty }
        let lowerResolved = resolvedStr.lowercased()
        guard lowerResolved.hasPrefix("http://") || lowerResolved.hasPrefix("https://"),
              !lowerResolved.contains("vax.local") else {
            return .empty
        }

        let cacheKey = Self.cacheableCDNMetadataKey(for: resolvedStr)
        let isDomainJSON = lowerResolved.contains("/jsonstore/domain.json") || lowerResolved.hasSuffix("/domain.json")
        let isCacheableMethod = spec.followRedirects && (spec.method == "GET" || (spec.method == "POST" && (spec.body?.isEmpty ?? true)))
        var ownedGroup: DispatchGroup? = nil
        if let cacheKey, isCacheableMethod {
            let metaFile = metadataDiskPath(for: cacheKey)
            let (cachedHit, existingGroup): ((body: String, headers: [String: String], ok: Bool, fetchedAt: Date)?, DispatchGroup?) = lock.withLock {
                if let hit = smallHTTPGETCache[cacheKey] {
                    if isDomainJSON && !hit.ok {
                        smallHTTPGETCache.removeValue(forKey: cacheKey)
                    } else {
                        let ttl: TimeInterval = hit.ok ? 1800 : 45
                        if Date().timeIntervalSince(hit.fetchedAt) < ttl {
                            return (hit, nil)
                        }
                    }
                }
                if FileManager.default.fileExists(atPath: metaFile.path),
                   let diskBody = try? String(contentsOf: metaFile, encoding: .utf8),
                   !diskBody.isEmpty {
                    // 0ms disk Stale-While-Revalidate hit for `domain.json` / `config.json` on cold launch!
                    let mdate = (try? FileManager.default.attributesOfItem(atPath: metaFile.path)[.modificationDate] as? Date) ?? Date()
                    let warm = (body: diskBody, headers: ["content-type": "application/json"], ok: true, fetchedAt: mdate)
                    smallHTTPGETCache[cacheKey] = warm
                    if Date().timeIntervalSince(mdate) >= 1800 {
                        let refreshSpec = VaxHTTPReqSpec(url: resolvedStr, options: ["timeout": 4000])
                        httpBatchQueue.async { [weak self] in
                            guard let self else { return }
                            _ = self.refreshMetadataToDisk(spec: refreshSpec, cacheKey: cacheKey, metaFile: metaFile)
                        }
                    }
                    return (warm, nil)
                }
                if let grp = inFlightMetadataWaiters[cacheKey] {
                    return (nil, grp)
                }
                let grp = DispatchGroup()
                grp.enter()
                inFlightMetadataWaiters[cacheKey] = grp
                ownedGroup = grp
                return (nil, nil)
            }
            if let hit = cachedHit {
                return hit.ok
                    ? VaxHTTPResData(isSuccessful: true, statusCode: 200, body: hit.body, headers: hit.headers, setCookies: [], finalURL: resolvedStr)
                    : .empty
            }
            if let existingGroup {
                if cancelToken?.isCancelled == true {
                    return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: resolvedStr)
                }
                _ = existingGroup.wait(timeout: .now() + min(spec.timeout, 4.0))
                if cancelToken?.isCancelled == true {
                    return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: resolvedStr)
                }
                let afterHit = lock.withLock { smallHTTPGETCache[cacheKey] }
                if let afterHit, (afterHit.ok || !isDomainJSON) {
                    return afterHit.ok
                        ? VaxHTTPResData(isSuccessful: true, statusCode: 200, body: afterHit.body, headers: afterHit.headers, setCookies: [], finalURL: resolvedStr)
                        : .empty
                }
            }
        }
        defer {
            if let cacheKey, let grp = ownedGroup {
                lock.withLock {
                    if inFlightMetadataWaiters[cacheKey] === grp {
                        inFlightMetadataWaiters.removeValue(forKey: cacheKey)
                    }
                }
                grp.leave()
            }
        }

        var candidateURLs: [String] = [resolvedStr]
        if let range = resolvedStr.range(of: "/Plugins/movie/", options: [.caseInsensitive]),
           lowerResolved.contains("workers.dev") {
            let suffix = String(resolvedStr[range.upperBound...])
            candidateURLs.insert("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/\(suffix)", at: 0)
            candidateURLs.append("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/\(suffix)")
        }

        let effectiveTimeout = isDomainJSON ? min(spec.timeout, 3.0) : min(spec.timeout, 5.5)

        for candidate in candidateURLs {
            if cancelToken?.isCancelled == true {
                return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: candidate)
            }
            guard let url = URL(string: candidate) else { continue }
            if SharedDeadHostCache.shared.isDeadHost(url.host) {
                continue
            }
            var req = URLRequest(url: url)
            req.httpMethod = spec.method
            req.timeoutInterval = effectiveTimeout
            req.httpShouldHandleCookies = !spec.noCookie
            var hasExplicitCookie = false
            var explicitUARaw: String? = nil
            for (k, v) in spec.headers where !VaxHTTPReqSpec.isVaxPseudoHeader(k) {
                let rewrittenVal = VaxDomainOverrideRegistry.shared.rewriteURLString(v)
                if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                   rewrittenVal.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                if k.caseInsensitiveCompare("Cookie") == .orderedSame,
                   !rewrittenVal.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    hasExplicitCookie = true
                }
                if k.caseInsensitiveCompare("User-Agent") == .orderedSame {
                    let trimmedUA = rewrittenVal.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmedUA.isEmpty { explicitUARaw = trimmedUA }
                }
                req.setValue(rewrittenVal, forHTTPHeaderField: k)
            }
            let hasExplicitNonDefaultUA: Bool = {
                guard let ua = explicitUARaw else { return false }
                return ua != Self.desktopUA && ua != LiveMangaSourceEngine.browserUA
            }()
            let hostLower = (url.host ?? "").lowercased()
            let isVaxWorker = hostLower.contains("vaxplugin") || hostLower.contains("alokillgtv")
            if hasExplicitCookie,
               let rawExplicitCookie = req.value(forHTTPHeaderField: "Cookie")?.trimmingCharacters(in: .whitespacesAndNewlines),
               !rawExplicitCookie.isEmpty {
                req.httpShouldHandleCookies = false
                var mergedCookie = rawExplicitCookie
                if !spec.noCookie && !isVaxWorker {
                    let alreadyHasCFClearance = rawExplicitCookie
                        .split(separator: ";")
                        .contains { part in
                            guard let eq = part.firstIndex(of: "=") else { return false }
                            let name = part[..<eq].trimmingCharacters(in: .whitespacesAndNewlines)
                            return name.caseInsensitiveCompare("cf_clearance") == .orderedSame
                        }
                    if !alreadyHasCFClearance,
                       let stored = HTTPCookieStorage.shared.cookies(for: url) {
                        let now = Date()
                        if let cfCookie = stored.first(where: {
                            $0.name.caseInsensitiveCompare("cf_clearance") == .orderedSame
                                && !$0.value.isEmpty
                                && ($0.expiresDate.map { $0 > now } ?? true)
                        }) {
                            let base = mergedCookie.trimmingCharacters(in: CharacterSet(charactersIn: "; "))
                            mergedCookie = base.isEmpty
                                ? "cf_clearance=\(cfCookie.value)"
                                : "\(base); cf_clearance=\(cfCookie.value)"
                        }
                    }
                }
                req.setValue(mergedCookie, forHTTPHeaderField: "Cookie")
            }
            if isVaxWorker {
                req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
            }
            if req.value(forHTTPHeaderField: "Accept") == nil {
                req.setValue("*/*", forHTTPHeaderField: "Accept")
            }
            MeineFastCDN.applyFastTransport(to: &req)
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
            if !spec.noCookie && !isVaxWorker {
                CloudHTTPAuthRegistry.shared.apply(to: &req)
            }
            if isVaxWorker {
                req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
            } else if !spec.noCookie,
                      !hasExplicitNonDefaultUA,
                      let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: hostLower),
                      !syncedUA.isEmpty {
                req.setValue(syncedUA, forHTTPHeaderField: "User-Agent")
            } else if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(Self.desktopUA, forHTTPHeaderField: "User-Agent")
            }
            if let ae = req.value(forHTTPHeaderField: "Accept-Encoding"),
               ae.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                req.setValue(nil, forHTTPHeaderField: "Accept-Encoding")
            }

            let shortGETKey: String? = (spec.method == "GET" && spec.followRedirects && spec.responseType == "text")
                ? VaxShortGETCache.cacheKey(url: candidate, noCookie: spec.noCookie, cookieHeader: req.value(forHTTPHeaderField: "Cookie"))
                : nil
            if let shortGETKey, let hit = VaxShortGETCache.shared.get(shortGETKey) {
                return VaxHTTPResData(
                    isSuccessful: true,
                    statusCode: 200,
                    body: hit.body,
                    headers: hit.contentType.isEmpty ? [:] : ["content-type": hit.contentType],
                    setCookies: [],
                    finalURL: hit.finalURL
                )
            }

            let box = VaxHTTPResponseBox()
            let sem = DispatchSemaphore(value: 0)
            let relayedViaWorker = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
            let session = spec.followRedirects ? MeineNetwork.apiSession : noRedirectSession
            let task = session.dataTask(with: req) { data, resp, err in
                if let err {
                    SharedDeadHostCache.shared.recordTransportError(err, for: url)
                } else if let host = url.host {
                    SharedDeadHostCache.shared.recordHealthyHost(host)
                }
                var statusCode = 0
                var finalURL = candidate
                var hdrMap: [String: String] = [:]
                var setCookies: [String] = []
                var ok = false
                if let http = resp as? HTTPURLResponse {
                    statusCode = http.statusCode
                    finalURL = relayedViaWorker ? candidate : (http.url?.absoluteString ?? candidate)
                    var stringHeaders: [String: String] = [:]
                    for (k, v) in http.allHeaderFields {
                        let keyStr = String(describing: k)
                        let valStr = String(describing: v)
                        stringHeaders[keyStr] = valStr
                        hdrMap[keyStr] = valStr
                        hdrMap[keyStr.lowercased()] = valStr
                    }
                    if let respURL = relayedViaWorker ? url : (http.url ?? URL(string: candidate)) {
                        let parsedCookies = HTTPCookie.cookies(withResponseHeaderFields: stringHeaders, for: respURL)
                        if !spec.noCookie && !parsedCookies.isEmpty {
                            HTTPCookieStorage.shared.setCookies(parsedCookies, for: respURL, mainDocumentURL: respURL)
                        }
                        if !parsedCookies.isEmpty {
                            setCookies = parsedCookies.map { "\($0.name)=\($0.value)" }
                        } else if !spec.noCookie,
                                  (spec.method == "POST" || finalURL != candidate),
                                  let stored = HTTPCookieStorage.shared.cookies(for: respURL),
                                  !stored.isEmpty {
                            setCookies = stored.map { "\($0.name)=\($0.value)" }
                        }
                    }
                    ok = (200..<300).contains(http.statusCode)
                }
                let bodyText: String
                if let data {
                    if spec.responseType == "base64" {
                        bodyText = data.base64EncodedString()
                    } else {
                        bodyText = TextEncodingDecoder.decode(data)
                            ?? String(data: data, encoding: .utf8)
                            ?? String(data: data, encoding: .isoLatin1)
                            ?? ""
                    }
                } else {
                    bodyText = ""
                }
                if !isVaxWorker && !WebViewCookieBridge.shouldSkipStaticRegistry(forHost: hostLower) {
                    if statusCode == 401 {
                        VaxUpstreamEngine.recordAuthChallenge(
                            host: hostLower,
                            statusCode: 401,
                            loginURL: nil,
                            message: "Nguồn yêu cầu đăng nhập tài khoản (HTTP 401)."
                        )
                    } else if ((statusCode == 403 || statusCode == 503) && HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: bodyText, title: ""))
                        || finalURL.lowercased().contains("/xac-minh.php") {
                        VaxUpstreamEngine.recordAuthChallenge(
                            host: hostLower,
                            statusCode: statusCode == 200 ? 403 : statusCode,
                            loginURL: nil,
                            message: "Nguồn yêu cầu xác minh truy cập trình duyệt (HTTP \(statusCode))."
                        )
                    }
                }
                box.store(statusCode: statusCode, body: bodyText, headers: hdrMap, setCookies: setCookies, finalURL: finalURL, ok: ok)
                sem.signal()
            }
            let taskRegID = cancelToken?.register(task: task, semaphore: sem)
            defer { if let taskRegID { cancelToken?.unregister(taskRegID) } }
            if cancelToken?.isCancelled == true {
                task.cancel()
                return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: candidate)
            }
            task.resume()
            if sem.wait(timeout: .now() + effectiveTimeout + 0.6) == .timedOut || cancelToken?.isCancelled == true {
                task.cancel()
                if cancelToken?.isCancelled == true {
                    return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: candidate)
                }
            }

            var snap = box.snapshot()
            let cfMitigated = (snap.headers["cf-mitigated"] ?? "").lowercased().contains("challenge")
            if !snap.isSuccessful,
               cancelToken?.isCancelled != true,
               spec.method == "GET",
               !isVaxWorker,
               (snap.statusCode == 403 || snap.statusCode == 503 || cfMitigated),
               let cfURL = URL(string: candidate),
               (cfMitigated || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: snap.body, title: "")) {
                let cfSem = DispatchSemaphore(value: 0)
                final class CFResBox: @unchecked Sendable {
                    private let lock = NSLock()
                    private var html: String?
                    private var finalURL: String?

                    func store(html: String, finalURL: String) {
                        lock.lock()
                        self.html = html
                        self.finalURL = finalURL
                        lock.unlock()
                    }

                    func snapshot() -> (html: String?, finalURL: String?) {
                        lock.lock()
                        defer { lock.unlock() }
                        return (html, finalURL)
                    }
                }
                let cfBox = CFResBox()
                let refHdr = req.value(forHTTPHeaderField: "Referer")
                let cfTask = Task.detached(priority: .userInitiated) {
                    await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: cfURL.host)
                    if case .html(let rendered, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                        url: cfURL,
                        referer: refHdr,
                        timeout: 4.8
                    ), !rendered.isEmpty,
                       !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rendered, title: "") {
                        cfBox.store(html: rendered, finalURL: navURL.absoluteString)
                    }
                    cfSem.signal()
                }
                let cfRegID = cancelToken?.onCancel {
                    cfTask.cancel()
                    cfSem.signal()
                }
                defer { if let cfRegID { cancelToken?.unregister(cfRegID) } }
                if cfSem.wait(timeout: .now() + 5.4) == .timedOut || cancelToken?.isCancelled == true {
                    cfTask.cancel()
                    if cancelToken?.isCancelled == true {
                        return VaxHTTPResData(isSuccessful: false, statusCode: 499, body: "", headers: [:], setCookies: [], finalURL: candidate)
                    }
                }
                let cfSnap = cfBox.snapshot()
                if let cfHTML = cfSnap.html, !cfHTML.isEmpty {
                    SharedDeadHostCache.shared.recordHealthyHost(cfURL.host)
                    VaxUpstreamEngine.clearAuthChallenge(forHost: cfURL.host)
                    snap = VaxHTTPResData(
                        isSuccessful: true,
                        statusCode: 200,
                        body: cfHTML,
                        headers: snap.headers,
                        setCookies: snap.setCookies,
                        finalURL: cfSnap.finalURL ?? snap.finalURL
                    )
                }
            }
            if snap.isSuccessful && !snap.body.isEmpty {
                if let shortGETKey, snap.statusCode == 200,
                   !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: snap.body, title: "") {
                    VaxShortGETCache.shared.set(
                        shortGETKey,
                        url: candidate,
                        body: snap.body,
                        contentType: snap.headers["content-type"] ?? "",
                        finalURL: snap.finalURL
                    )
                }
                if let cacheKey, isCacheableMethod {
                    lock.withLock {
                        smallHTTPGETCache[cacheKey] = (snap.body, snap.headers, true, Date())
                    }
                    try? snap.body.write(to: metadataDiskPath(for: cacheKey), atomically: true, encoding: .utf8)
                }
                return snap
            } else if candidate == candidateURLs.last {
                if let cacheKey, isCacheableMethod {
                    if isDomainJSON {
                        // NEVER cache failed (`ok == false`) responses for `domain.json`!
                        let metaFile = metadataDiskPath(for: cacheKey)
                        if FileManager.default.fileExists(atPath: metaFile.path),
                           let staleBody = try? String(contentsOf: metaFile, encoding: .utf8),
                           !staleBody.isEmpty {
                            return VaxHTTPResData(
                                isSuccessful: true,
                                statusCode: 200,
                                body: staleBody,
                                headers: ["content-type": "application/json"],
                                setCookies: [],
                                finalURL: resolvedStr
                            )
                        }
                    } else {
                        lock.withLock {
                            smallHTTPGETCache[cacheKey] = ("", [:], false, Date())
                        }
                    }
                }
                return snap
            }
        }
        return .empty
    }

    private nonisolated func refreshMetadataToDisk(spec: VaxHTTPReqSpec, cacheKey: String, metaFile: URL) -> Bool {
        guard let url = URL(string: spec.url) else { return false }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        let hostLower = (url.host ?? "").lowercased()
        let isVaxWorker = hostLower.contains("vaxplugin") || hostLower.contains("alokillgtv")
        req.setValue(isVaxWorker ? "VaxPlayer" : Self.desktopUA, forHTTPHeaderField: "User-Agent")
        MeineFastCDN.applyFastTransport(to: &req)
        let sem = DispatchSemaphore(value: 0)
        var ok = false
        let task = MeineNetwork.apiSession.dataTask(with: req) { [weak self] data, resp, _ in
            if let data,
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let text = String(data: data, encoding: .utf8),
               !text.isEmpty {
                try? text.write(to: metaFile, atomically: true, encoding: .utf8)
                self?.lock.withLock {
                    self?.smallHTTPGETCache[cacheKey] = (text, ["content-type": "application/json"], true, Date())
                }
                ok = true
            }
            sem.signal()
        }
        task.resume()
        _ = sem.wait(timeout: .now() + 4.5)
        return ok
    }

    nonisolated func performSyncHTTPBatch(specs: [VaxHTTPReqSpec], cancelToken: VaxCancellationToken? = nil) -> [VaxHTTPResData] {
        let bounded = Array(specs.prefix(32))
        guard !bounded.isEmpty, cancelToken?.isCancelled != true else { return [] }
        let slots = LockProtectedSlots(count: bounded.count)
        let concurrencyLimit = DispatchSemaphore(value: 10)
        let group = DispatchGroup()
        for (idx, reqSpec) in bounded.enumerated() {
            if cancelToken?.isCancelled == true { break }
            group.enter()
            httpBatchQueue.async {
                concurrencyLimit.wait()
                defer {
                    concurrencyLimit.signal()
                    group.leave()
                }
                if cancelToken?.isCancelled == true { return }
                let res = self.performSyncHTTP(spec: reqSpec, cancelToken: cancelToken)
                slots.set(idx, value: res)
            }
        }
        _ = group.wait(timeout: .now() + 14)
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

    // MARK: - Pooled Isolated `JSContext` Dispatch (Up to 3 Parallel Slots per Script + Cold-Init Coalescing + Per-Call `domRegistry.clear()`)

    private func poolKey(for script: String) -> String {
        let ov = VaxDomainOverrideRegistry.shared.overrideURL(forScript: script) ?? ""
        return String(StableHash.sha256Hex(of: "\(script)|\(ov)").prefix(24))
    }

    private func releasePoolEntry(_ entry: PooledContextEntry) {
        lock.withLock {
            entry.inFlightCount = max(0, entry.inFlightCount - 1)
            entry.lastUsedAt = Date()
        }
    }

    private func evictOldestIdleSlotLocked() -> PooledContextEntry? {
        var victimKey: String?
        var victimIdx: Int?
        var oldestDate = Date.distantFuture
        for (k, arr) in contextPool {
            for (i, slot) in arr.enumerated() where slot.inFlightCount == 0 {
                if slot.lastUsedAt < oldestDate {
                    oldestDate = slot.lastUsedAt
                    victimKey = k
                    victimIdx = i
                }
            }
        }
        if let vk = victimKey, let vi = victimIdx,
           var arr = contextPool[vk], arr.indices.contains(vi) {
            let removed = arr.remove(at: vi)
            if arr.isEmpty {
                contextPool.removeValue(forKey: vk)
            } else {
                contextPool[vk] = arr
            }
            return removed
        }
        return nil
    }

    private func acquireOrCreatePoolEntry(script: String, isForeground: Bool = true) -> PooledContextEntry? {
        let key = poolKey(for: script)
        let slotCap = isForeground ? maxSlotsPerScript : max(1, maxSlotsPerScript - 1)
        var ownedInitGroup: DispatchGroup? = nil

        for pass in 0..<2 {
            enum AcquireDecision {
                case picked(PooledContextEntry)
                case waitForColdInit(DispatchGroup)
                case createSlot
            }

            let decision: AcquireDecision = lock.withLock {
                let slots = contextPool[key] ?? []
                let eligible = isForeground ? slots[...] : slots.prefix(slotCap)
                if let idle = eligible.first(where: { $0.inFlightCount == 0 }) {
                    idle.inFlightCount += 1
                    idle.lastUsedAt = Date()
                    return .picked(idle)
                }
                if slots.isEmpty, pass == 0, let waiter = inFlightContextInit[key] {
                    return .waitForColdInit(waiter)
                }
                if slots.count < slotCap {
                    if slots.isEmpty && inFlightContextInit[key] == nil {
                        let grp = DispatchGroup()
                        grp.enter()
                        inFlightContextInit[key] = grp
                        ownedInitGroup = grp
                    }
                    return .createSlot
                }
                if let leastBusy = eligible.min(by: {
                    if $0.inFlightCount != $1.inFlightCount { return $0.inFlightCount < $1.inFlightCount }
                    return $0.lastUsedAt < $1.lastUsedAt
                }) {
                    leastBusy.inFlightCount += 1
                    leastBusy.lastUsedAt = Date()
                    return .picked(leastBusy)
                }
                return .createSlot
            }

            switch decision {
            case .picked(let entry):
                return entry
            case .waitForColdInit(let grp):
                _ = grp.wait(timeout: .now() + 6.0)
                continue
            case .createSlot:
                break
            }
            break
        }

        defer {
            if let grp = ownedInitGroup {
                lock.withLock {
                    if inFlightContextInit[key] === grp {
                        inFlightContextInit.removeValue(forKey: key)
                    }
                }
                grp.leave()
            }
        }

        // Create VM + Context + DOMRegistry outside lock (top-level script eval may fetch `domain.json`/`config.json` once;
        // concurrent cold callers wait on `inFlightContextInit[key]` so metadata is warmed once then slots 2..4 spin up in <3ms!)
        let slotTag = UUID().uuidString.prefix(4)
        let queue = DispatchQueue(label: "app.meine.plugin.ctx.\(key.prefix(8)).\(slotTag)", qos: .userInitiated)
        guard let vm = JSVirtualMachine() else { return nil }
        let domRegistry = VaxDOMRegistry()
        let metaBox = VaxContextMetaBox()
        guard let ctx = makePreparedContext(script: script, scriptKey: key, vm: vm, domRegistry: domRegistry, metaBox: metaBox) else {
            return nil
        }
        domRegistry.clear()
        let created = PooledContextEntry(key: key, queue: queue, vm: vm, context: ctx, domRegistry: domRegistry, metaBox: metaBox)
        created.inFlightCount = 1

        var retired: [PooledContextEntry] = []
        let chosen: PooledContextEntry = lock.withLock {
            var slots = contextPool[key] ?? []
            if slots.count >= slotCap,
               let leastBusy = (isForeground ? slots[...] : slots.prefix(slotCap)).min(by: {
                   if $0.inFlightCount != $1.inFlightCount { return $0.inFlightCount < $1.inFlightCount }
                   return $0.lastUsedAt < $1.lastUsedAt
               }) {
                leastBusy.inFlightCount += 1
                leastBusy.lastUsedAt = Date()
                retired.append(created)
                return leastBusy
            }
            let totalSlots = contextPool.values.reduce(0) { $0 + $1.count }
            if totalSlots >= maxPooledContexts, let evicted = evictOldestIdleSlotLocked() {
                retired.append(evicted)
            }
            slots.append(created)
            contextPool[key] = slots
            return created
        }
        retirePoolEntries(retired)
        return chosen
    }

    /// Returns the most recent JS exception message captured for `script` (used for diagnostics when a plugin returns empty/nil).
    func lastException(for script: String) -> String? {
        let key = poolKey(for: script)
        let slots = lock.withLock { contextPool[key] ?? [] }
        for slot in slots.sorted(by: { $0.lastUsedAt > $1.lastUsedAt }) {
            if let msg = slot.metaBox.lastException(), !msg.isEmpty {
                return msg
            }
        }
        return nil
    }

    /// Evaluates a plugin inside a least-busy pooled isolated `JSContext` slot and invokes `fn(args...)`.
    func invoke(script: String, fn: String, args: [String] = []) async -> String? {
        let token = VaxCancellationToken()
        let isForeground = (Task.currentPriority >= .medium)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if token.isCancelled {
                    cont.resume(returning: nil)
                    return
                }
                contextInitQueue.async {
                    if token.isCancelled {
                        cont.resume(returning: nil)
                        return
                    }
                    guard let entry = self.acquireOrCreatePoolEntry(script: script, isForeground: isForeground) else {
                        cont.resume(returning: nil)
                        return
                    }
                    entry.queue.async {
                        defer {
                            entry.metaBox.setCancellationToken(nil)
                            entry.domRegistry.clear()
                            self.releasePoolEntry(entry)
                        }
                        if token.isCancelled {
                            cont.resume(returning: nil)
                            return
                        }
                        guard let jsContext = entry.context else {
                            cont.resume(returning: nil)
                            return
                        }
                        entry.metaBox.setCancellationToken(token)
                        entry.metaBox.clearException()
                        let res = self.callFunction(in: jsContext, name: fn, args: args)
                        cont.resume(returning: token.isCancelled ? nil : res)
                    }
                }
            }
        } onCancel: {
            token.cancel()
        }
    }

    /// Invokes multiple calls sequentially inside a least-busy pooled isolated `JSContext` slot.
    func invokeSequence(script: String, steps: [(fn: String, args: [String])]) async -> [String?] {
        let token = VaxCancellationToken()
        let isForeground = (Task.currentPriority >= .medium)
        let emptyResult: [String?] = Array(repeating: nil, count: steps.count)
        final class SeqOnceBox: @unchecked Sendable {
            private let lock = NSLock()
            private var continuation: CheckedContinuation<[String?], Never>?
            private var resolved: [String?]?
            private var resumed = false

            func bind(_ cont: CheckedContinuation<[String?], Never>) -> Bool {
                let immediate: [String?]? = lock.withLock {
                    guard !resumed else { return nil }
                    if let val = resolved {
                        resolved = nil
                        resumed = true
                        return val
                    }
                    continuation = cont
                    return nil
                }
                if let immediate {
                    cont.resume(returning: immediate)
                    return false
                }
                return true
            }

            func resume(_ value: [String?]) {
                let cont: CheckedContinuation<[String?], Never>? = lock.withLock {
                    guard !resumed, resolved == nil else { return nil }
                    if let c = continuation {
                        continuation = nil
                        resumed = true
                        return c
                    }
                    resolved = value
                    return nil
                }
                cont?.resume(returning: value)
            }
        }
        let box = SeqOnceBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                guard box.bind(cont) else { return }
                if token.isCancelled {
                    box.resume(emptyResult)
                    return
                }
                contextInitQueue.async {
                    if token.isCancelled {
                        box.resume(emptyResult)
                        return
                    }
                    guard let entry = self.acquireOrCreatePoolEntry(script: script, isForeground: isForeground) else {
                        box.resume(emptyResult)
                        return
                    }
                    entry.queue.async {
                        defer {
                            entry.metaBox.setCancellationToken(nil)
                            entry.domRegistry.clear()
                            self.releasePoolEntry(entry)
                        }
                        if token.isCancelled {
                            box.resume(emptyResult)
                            return
                        }
                        guard let jsContext = entry.context else {
                            box.resume(emptyResult)
                            return
                        }
                        entry.metaBox.setCancellationToken(token)
                        entry.metaBox.clearException()
                        var out: [String?] = []
                        out.reserveCapacity(steps.count)
                        for step in steps {
                            if token.isCancelled {
                                box.resume(emptyResult)
                                return
                            }
                            out.append(self.callFunction(in: jsContext, name: step.fn, args: step.args))
                        }
                        box.resume(token.isCancelled ? emptyResult : out)
                    }
                }
            }
        } onCancel: {
            token.cancel()
            box.resume(emptyResult)
        }
    }

    /// Synchronous helper primarily for fast deterministic unit testing in `MeineTests`.
    nonisolated func evaluateSync(script: String, fn: String, args: [String] = []) -> String? {
        guard let vm = JSVirtualMachine() else { return nil }
        let domRegistry = VaxDOMRegistry()
        let metaBox = VaxContextMetaBox()
        let key = String(StableHash.sha256Hex(of: script).prefix(24))
        guard let ctx = makePreparedContext(script: script, scriptKey: key, vm: vm, domRegistry: domRegistry, metaBox: metaBox) else { return nil }
        defer { domRegistry.clear() }
        return callFunction(in: ctx, name: fn, args: args)
    }

    // MARK: - Native Crypto & Encoding Helpers (CommonCrypto AES-CBC, CryptoKit AES-GCM, OpenSSL EVP_BytesToKey)

    private static func jsOptionalString(_ val: JSValue?) -> String? {
        guard let val, !val.isUndefined, !val.isNull else { return nil }
        return val.toString()
    }

    static func decodeHex(_ hex: String) -> Data? {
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

    static func decodeBase64Flexible(_ raw: String) -> Data? {
        var norm = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = norm.count % 4
        if rem != 0 { norm += String(repeating: "=", count: 4 - rem) }
        return Data(base64Encoded: norm, options: [.ignoreUnknownCharacters])
    }

    private static func decodeKeyFlexible(_ raw: String) -> Data? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hex = decodeHex(trimmed), [16, 24, 32].contains(hex.count) { return hex }
        let utf8 = Data(trimmed.utf8)
        if let b64 = decodeBase64Flexible(trimmed), [16, 24, 32].contains(b64.count),
           (trimmed.contains("=") || trimmed.contains("+") || trimmed.contains("/") || ![16, 24, 32].contains(utf8.count)) {
            return b64
        }
        if [16, 24, 32].contains(utf8.count) { return utf8 }
        if let b64 = decodeBase64Flexible(trimmed), !b64.isEmpty {
            return [16, 24, 32].contains(b64.count) ? b64 : Data(SHA256.hash(data: b64))
        }
        return Data(SHA256.hash(data: utf8))
    }

    /// Ordered, deduplicated AES key candidates for authenticated AES-GCM decryption.
    /// Base64-decoded bytes (and `SHA256(b64Decoded)` when length isn't 16/24/32, e.g. `vicdnBase64("vicdn_cc_key") == "dmljZG5fY2Nfa2V5"`)
    /// are prioritized ahead of raw UTF-8 so 16-char base64 strings aren't misread as raw AES-128 keys!
    private static func candidateGCMKeys(for raw: String) -> [Data] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var out: [Data] = []
        var seen = Set<Data>()
        func add(_ d: Data) {
            if [16, 24, 32].contains(d.count), seen.insert(d).inserted {
                out.append(d)
            }
        }
        let b64 = decodeBase64Flexible(trimmed)
        if let b64, !b64.isEmpty {
            if [16, 24, 32].contains(b64.count) {
                add(b64)
            } else {
                add(Data(SHA256.hash(data: b64)))
            }
        }
        if let hex = decodeHex(trimmed), [16, 24, 32].contains(hex.count) {
            add(hex)
        }
        let utf8 = Data(trimmed.utf8)
        if [16, 24, 32].contains(utf8.count) {
            add(utf8)
        }
        add(Data(SHA256.hash(data: utf8)))
        if let b64, [16, 24, 32].contains(b64.count) {
            add(Data(SHA256.hash(data: b64)))
        }
        return out
    }

    /// Ordered, deduplicated GCM nonce candidates prioritizing exact 12-byte nonces.
    /// Recovers Latin-1 12-byte IVs when JS plugins (`vicdnHexBase64`) UTF-8 encode high bytes (`>= 0x80`) before Base64!
    private static func candidateGCMIVs(for ivStr: String) -> [Data] {
        let trimmed = ivStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var exact12: [Data] = []
        var longer: [Data] = []
        var seen = Set<Data>()
        func add(_ d: Data) {
            guard d.count >= 12, seen.insert(d).inserted else { return }
            if d.count == 12 { exact12.append(d) } else { longer.append(d) }
        }
        if let b64 = decodeBase64Flexible(trimmed), !b64.isEmpty {
            if b64.count == 12 {
                add(b64)
            } else if b64.count > 12 {
                if let utf8Str = String(data: b64, encoding: .utf8),
                   let latin1 = utf8Str.data(using: .isoLatin1),
                   latin1.count == 12 {
                    add(latin1)
                }
                add(b64)
            }
        }
        if let hex = decodeHex(trimmed), hex.count >= 12 {
            add(hex)
        }
        if let latin1 = trimmed.data(using: .isoLatin1), latin1.count == 12 {
            add(latin1)
        }
        let utf8 = Data(trimmed.utf8)
        if utf8.count >= 12 {
            add(utf8)
        }
        return exact12 + longer
    }

    static func decryptAesGcmRaw(
        keyData: Data,
        ivData: Data,
        ciphertextPlusTag: Data,
        aad: Data? = nil
    ) -> Data? {
        guard [16, 24, 32].contains(keyData.count),
              ivData.count >= 12,
              ciphertextPlusTag.count > 16 else {
            return nil
        }
        let ct = ciphertextPlusTag.prefix(ciphertextPlusTag.count - 16)
        let tag = ciphertextPlusTag.suffix(16)
        guard let nonce = try? AES.GCM.Nonce(data: ivData),
              let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag) else {
            return nil
        }
        let key = SymmetricKey(data: keyData)
        if let aad {
            return try? AES.GCM.open(box, using: key, authenticating: aad)
        }
        return try? AES.GCM.open(box, using: key)
    }

    /// Supports BOTH 2-arg `AesDecrypt(keyHex, combinedB64)` (leading 16-byte IV + ciphertext)
    /// AND 3-arg `AesDecrypt(keyHex, cipherB64, ivB64)` using CommonCrypto AES-CBC PKCS7.
    static func aesCBCDecrypt(keyHex: String, cipherB64: String, ivB64: String?) -> String {
        guard let keyData = decodeKeyFlexible(keyHex),
              let rawInput = decodeBase64Flexible(cipherB64), !rawInput.isEmpty else { return "" }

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
        return aesCBCRawDecrypt(keyData: keyData, ivData: ivData, ciphertext: ciphertext)
    }

    private static func aesCBCRawDecrypt(keyData: Data, ivData: Data, ciphertext: Data) -> String {
        guard [16, 24, 32].contains(keyData.count), ivData.count == kCCBlockSizeAES128, !ciphertext.isEmpty else { return "" }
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

    /// CryptoKit AES-GCM decryption supporting BOTH `(keyB64, ivB64, cipherPlusTagB64)` AND `(cipherPlusTagB64, keyStr, ivB64)`,
    /// including `vicdnBase64("vicdn_cc_key")` -> `SHA256` keys and `vicdnHexBase64(iv)` UTF-8-encoded Latin-1 nonces.
    static func aesGCMDecrypt(arg1: String, arg2: String, arg3: String) -> String {
        func tryDecrypt(cipherB64: String, keyStr: String, ivStr: String) -> String? {
            guard let combined = decodeBase64Flexible(cipherB64), combined.count > 16 else { return nil }
            let keys = candidateGCMKeys(for: keyStr)
            let ivs = candidateGCMIVs(for: ivStr)
            guard !keys.isEmpty, !ivs.isEmpty else { return nil }
            for keyData in keys {
                for ivData in ivs {
                    if let plain = decryptAesGcmRaw(keyData: keyData, ivData: ivData, ciphertextPlusTag: combined) {
                        return String(data: plain, encoding: .utf8) ?? String(data: plain, encoding: .isoLatin1)
                    }
                }
            }
            return nil
        }
        // Order A: `vicdn_plugin.js` / `tophim_plugin.js` / `zophim_plugin.js` (`keyB64, ivB64, cipherPlusTagB64`)
        if let res = tryDecrypt(cipherB64: arg3, keyStr: arg1, ivStr: arg2) { return res }
        // Order B: `(cipherPlusTagB64, keyStr, ivB64)`
        if let res = tryDecrypt(cipherB64: arg1, keyStr: arg2, ivStr: arg3) { return res }
        return ""
    }

    /// OpenSSL EVP_BytesToKey (MD5) + PBKDF2-HMAC-SHA512/SHA256 (999/1000 iter) + AES-256-CBC compatible with CryptoJS JSON (`{"ct"/"ciphertext", "iv", "s"/"salt"}`) AND `Salted__` base64!
    static func cryptoJSAesDecrypt(passphrase: String, payload: String) -> String {
        func evpDerive(pass: Data, salt: Data, totalBytes: Int) -> Data {
            var derived = Data()
            var prev = Data()
            while derived.count < totalBytes {
                var input = Data()
                input.append(prev)
                input.append(pass)
                input.append(salt)
                let digest = Data(Insecure.MD5.hash(data: input))
                derived.append(digest)
                prev = digest
            }
            return derived.prefix(totalBytes)
        }

        func pbkdf2Derive(pass: String, salt: Data, prf: CCPseudoRandomAlgorithm, iterations: UInt32, keyCount: Int = 32) -> Data? {
            guard !salt.isEmpty, keyCount > 0 else { return nil }
            let passUTF8 = Array(pass.utf8).map { Int8(bitPattern: $0) }
            var derived = [UInt8](repeating: 0, count: keyCount)
            let status: Int32 = salt.withUnsafeBytes { saltRaw in
                guard let saltBase = saltRaw.bindMemory(to: UInt8.self).baseAddress else { return Int32(kCCParamError) }
                if passUTF8.isEmpty {
                    return CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        nil,
                        0,
                        saltBase,
                        salt.count,
                        prf,
                        iterations,
                        &derived,
                        keyCount
                    )
                }
                return passUTF8.withUnsafeBufferPointer { passBuf in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passBuf.baseAddress,
                        passBuf.count,
                        saltBase,
                        salt.count,
                        prf,
                        iterations,
                        &derived,
                        keyCount
                    )
                }
            }
            guard status == kCCSuccess else { return nil }
            return Data(derived)
        }

        func isPlausiblePlaintext(_ text: String) -> Bool {
            guard !text.isEmpty else { return false }
            for scalar in text.unicodeScalars {
                let v = scalar.value
                if (v < 0x20 && v != 0x09 && v != 0x0A && v != 0x0D) || v == 0xFFFD {
                    return false
                }
            }
            return true
        }

        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        let passData = Data(passphrase.utf8)

        // Format A: CryptoJS JSON (`{"ct"/"ciphertext": "...", "iv"?: "...", "s"/"salt"?: "...", "iterations"?: 999}`)
        if trimmed.hasPrefix("{"), let d = trimmed.data(using: .utf8),
           let obj = JSONValue.decodeFast(from: d)?.object {
            let ctStr = obj["ct"]?.string ?? obj["ciphertext"]?.string ?? ""
            let ivStr = obj["iv"]?.string ?? ""
            let saltStr = obj["s"]?.string ?? obj["salt"]?.string ?? ""
            let declaredIter = obj["iterations"]?.int
            guard let ctData = decodeBase64Flexible(ctStr), !ctData.isEmpty else { return "" }
            if !ivStr.isEmpty {
                guard let ivData = decodeHex(ivStr) ?? decodeBase64Flexible(ivStr),
                      ivData.count == kCCBlockSizeAES128 else { return "" }
                if let saltData = decodeHex(saltStr) ?? decodeBase64Flexible(saltStr), !saltData.isEmpty {
                    // 1) If explicit iterations declared, try PBKDF2-SHA512 / SHA256 with that iteration count first
                    if let iter = declaredIter, iter > 0 {
                        for prf in [CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256)] {
                            if let k = pbkdf2Derive(pass: passphrase, salt: saltData, prf: prf, iterations: UInt32(iter)),
                               case let dec = aesCBCRawDecrypt(keyData: k, ivData: ivData, ciphertext: ctData),
                               isPlausiblePlaintext(dec) {
                                return dec
                            }
                        }
                    }
                    // 2) Standard CryptoJS OpenSSL MD5 EVP_BytesToKey
                    let evpKey = evpDerive(pass: passData, salt: saltData, totalBytes: 32)
                    let evpDec = aesCBCRawDecrypt(keyData: evpKey, ivData: ivData, ciphertext: ctData)
                    if isPlausiblePlaintext(evpDec) {
                        return evpDec
                    }
                    // 3) Modern CryptoJS PBKDF2 variants (baprang1.com / Phim Lồng Tiếng uses SHA512, 999 iterations, 256-bit key!)
                    let pbkdf2Attempts: [(CCPseudoRandomAlgorithm, UInt32)] = [
                        (CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 999),
                        (CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA512), 1000),
                        (CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 999),
                        (CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256), 1000),
                        (CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA1), 1000)
                    ]
                    for (prf, iters) in pbkdf2Attempts {
                        if let k = pbkdf2Derive(pass: passphrase, salt: saltData, prf: prf, iterations: iters) {
                            let dec = aesCBCRawDecrypt(keyData: k, ivData: ivData, ciphertext: ctData)
                            if isPlausiblePlaintext(dec) {
                                return dec
                            }
                        }
                    }
                    return evpDec
                }
                let keyData = decodeKeyFlexible(passphrase) ?? Data(SHA256.hash(data: passData))
                return aesCBCRawDecrypt(keyData: keyData, ivData: ivData, ciphertext: ctData)
            }
            if ctData.count > 16, ctData.prefix(8) == Data("Salted__".utf8) {
                let salt = ctData.subdata(in: 8..<16)
                let ct = ctData.subdata(in: 16..<ctData.count)
                let keyAndIV = evpDerive(pass: passData, salt: salt, totalBytes: 48)
                return aesCBCRawDecrypt(keyData: keyAndIV.prefix(32), ivData: keyAndIV.subdata(in: 32..<48), ciphertext: ct)
            }
            if let saltData = decodeHex(saltStr) ?? decodeBase64Flexible(saltStr), !saltData.isEmpty {
                let keyAndIV = evpDerive(pass: passData, salt: saltData, totalBytes: 48)
                return aesCBCRawDecrypt(keyData: keyAndIV.prefix(32), ivData: keyAndIV.subdata(in: 32..<48), ciphertext: ctData)
            }
            let keyData = decodeKeyFlexible(passphrase) ?? Data(SHA256.hash(data: passData))
            return aesCBCRawDecrypt(keyData: keyData, ivData: Data(repeating: 0, count: kCCBlockSizeAES128), ciphertext: ctData)
        }

        // Format B: OpenSSL `Salted__` Base64 string
        if let raw = decodeBase64Flexible(trimmed), raw.count > 16,
           raw.prefix(8) == Data("Salted__".utf8) {
            let salt = raw.subdata(in: 8..<16)
            let ct = raw.subdata(in: 16..<raw.count)
            let keyAndIV = evpDerive(pass: passData, salt: salt, totalBytes: 48)
            return aesCBCRawDecrypt(keyData: keyAndIV.prefix(32), ivData: keyAndIV.subdata(in: 32..<48), ciphertext: ct)
        }
        return ""
    }

    private func makePreparedContext(
        script: String,
        scriptKey: String,
        vm: JSVirtualMachine,
        domRegistry: VaxDOMRegistry,
        metaBox: VaxContextMetaBox
    ) -> JSContext? {
        guard let ctx = JSContext(virtualMachine: vm) else { return nil }
        ctx.exceptionHandler = { _, exc in
            if let msg = exc?.toString(), !msg.isEmpty {
                metaBox.recordException(msg)
            }
        }

        let recordExceptionBlock: @convention(block) (JSValue?) -> Void = { val in
            if let msg = Self.jsOptionalString(val), !msg.isEmpty {
                metaBox.recordException(msg)
            }
        }
        ctx.setObject(recordExceptionBlock, forKeyedSubscript: "__vaxRecordException" as NSString)

        let nativeLog: @convention(block) (JSValue?) -> Void = { _ in }
        ctx.setObject(nativeLog, forKeyedSubscript: "nativeLog" as NSString)

        let nativeHashBlock: @convention(block) (JSValue?, JSValue?) -> String = { algVal, b64Val in
            let alg = (Self.jsOptionalString(algVal) ?? "md5").lowercased()
            let data = Self.jsOptionalString(b64Val).flatMap(Self.decodeBase64Flexible) ?? Data()
            switch alg {
            case "sha1": return MusicCryptoBridge.sha1Hex(data)
            case "sha256": return MusicCryptoBridge.sha256Hex(data)
            default: return MusicCryptoBridge.md5Hex(data)
            }
        }
        let nativeHMACBlock: @convention(block) (JSValue?, JSValue?, JSValue?) -> String = { algVal, keyB64Val, dataB64Val in
            let alg = (Self.jsOptionalString(algVal) ?? "sha256").lowercased()
            let keyData = Self.jsOptionalString(keyB64Val).flatMap(Self.decodeBase64Flexible) ?? Data()
            let msgData = Self.jsOptionalString(dataB64Val).flatMap(Self.decodeBase64Flexible) ?? Data()
            return alg == "sha1"
                ? MusicCryptoBridge.hmacSHA1Hex(key: keyData, data: msgData)
                : MusicCryptoBridge.hmacSHA256Hex(key: keyData, data: msgData)
        }
        let nativeAESBlock: @convention(block) (Bool, JSValue?, JSValue?, JSValue?, JSValue?, JSValue?) -> String = { encrypt, inB64Val, keyB64Val, ivB64Val, modeVal, padVal in
            guard let input = Self.jsOptionalString(inB64Val).flatMap(Self.decodeBase64Flexible),
                  let key = Self.jsOptionalString(keyB64Val).flatMap(Self.decodeBase64Flexible) else { return "" }
            let iv = Self.jsOptionalString(ivB64Val).flatMap { $0.isEmpty ? nil : Self.decodeBase64Flexible($0) }
            let mode = Self.jsOptionalString(modeVal) ?? "CBC"
            let pad = Self.jsOptionalString(padVal) ?? "Pkcs7"
            guard let out = MusicCryptoBridge.aesCrypt(encrypt: encrypt, input: input, key: key, iv: iv, mode: mode, padding: pad) else {
                return ""
            }
            return out.base64EncodedString()
        }
        ctx.setObject(nativeHashBlock, forKeyedSubscript: "__vaxNativeHash" as NSString)
        ctx.setObject(nativeHMACBlock, forKeyedSubscript: "__vaxNativeHMAC" as NSString)
        ctx.setObject(nativeAESBlock, forKeyedSubscript: "__vaxNativeAES" as NSString)

        let nativeDESBlock: @convention(block) (Bool, JSValue?, JSValue?, JSValue?, JSValue?, JSValue?) -> String = { encrypt, inB64Val, keyB64Val, ivB64Val, modeVal, padVal in
            guard let input = Self.jsOptionalString(inB64Val).flatMap(Self.decodeBase64Flexible),
                  let key = Self.jsOptionalString(keyB64Val).flatMap(Self.decodeBase64Flexible) else { return "" }
            let iv = Self.jsOptionalString(ivB64Val).flatMap { $0.isEmpty ? nil : Self.decodeBase64Flexible($0) }
            let mode = Self.jsOptionalString(modeVal) ?? "CBC"
            let pad = Self.jsOptionalString(padVal) ?? "Pkcs7"
            guard let out = MusicCryptoBridge.desCrypt(encrypt: encrypt, input: input, key: key, iv: iv, mode: mode, padding: pad) else {
                return ""
            }
            return out.base64EncodedString()
        }
        ctx.setObject(nativeDESBlock, forKeyedSubscript: "__vaxNativeDES" as NSString)

        let randomBytesB64Block: @convention(block) (Int) -> String = { count in
            let clamped = max(0, min(count, 65_536))
            guard clamped > 0 else { return "" }
            var buf = [UInt8](repeating: 0, count: clamped)
            let status = SecRandomCopyBytes(kSecRandomDefault, clamped, &buf)
            guard status == errSecSuccess else {
                for i in 0..<clamped { buf[i] = UInt8.random(in: 0...255) }
                return Data(buf).base64EncodedString()
            }
            return Data(buf).base64EncodedString()
        }
        ctx.setObject(randomBytesB64Block, forKeyedSubscript: "__vaxRandomBytesB64" as NSString)

        let resolveStreamfreeBlock: @convention(block) (JSValue?, JSValue?) -> String = { urlVal, refVal in
            guard let sfURL = Self.jsOptionalString(urlVal), !sfURL.isEmpty else { return "" }
            let pageRef = Self.jsOptionalString(refVal)
            return StreamfreeStreamEngine.shared.resolveSyncJSON(embedURL: sfURL, referer: pageRef)
        }
        ctx.setObject(resolveStreamfreeBlock, forKeyedSubscript: "__vaxResolveStreamfree" as NSString)

        let httpReqBlock: @convention(block) (JSValue?, JSValue?) -> [String: Any] = { [weak self] urlVal, optsVal in
            guard let self else { return VaxHTTPResData.empty.jsDictionary }
            var urlStr = ""
            var opts: [String: Any]? = nil
            if let urlVal, !urlVal.isUndefined, !urlVal.isNull {
                if urlVal.isString {
                    urlStr = urlVal.toString() ?? ""
                    if let optsVal, !optsVal.isUndefined, !optsVal.isNull {
                        opts = optsVal.toDictionary() as? [String: Any]
                    }
                } else if let dict = urlVal.toDictionary() as? [String: Any] {
                    urlStr = (dict["url"] as? String) ?? ""
                    opts = dict
                }
            }
            guard !urlStr.isEmpty else { return VaxHTTPResData.empty.jsDictionary }
            let meta = metaBox.snapshot()
            let spec = VaxHTTPReqSpec(url: urlStr, options: opts, baseOrigin: meta.baseOrigin, defaultHeaders: meta.headers)
            return self.performSyncHTTP(spec: spec, cancelToken: metaBox.cancellationToken()).jsDictionary
        }
        ctx.setObject(httpReqBlock, forKeyedSubscript: "__vaxRawHttpRequest" as NSString)

        let fetchAllBlock: @convention(block) (JSValue?, JSValue?) -> [[String: Any]] = { [weak self] arrVal, optsVal in
            guard let self, let arrVal, !arrVal.isUndefined, !arrVal.isNull,
                  let rawArr = arrVal.toArray() else { return [] }
            let sharedOpts = (optsVal != nil && !optsVal!.isUndefined && !optsVal!.isNull)
                ? (optsVal!.toDictionary() as? [String: Any])
                : nil
            let sharedHeaders = sharedOpts?["headers"] as? [String: Any]
            let meta = metaBox.snapshot()
            var specs: [VaxHTTPReqSpec] = []
            specs.reserveCapacity(rawArr.count)
            for item in rawArr {
                if let s = item as? String {
                    specs.append(VaxHTTPReqSpec(url: s, options: sharedOpts, baseOrigin: meta.baseOrigin, defaultHeaders: meta.headers))
                } else if var dict = item as? [String: Any] {
                    if let sharedHeaders {
                        var merged = sharedHeaders
                        if let own = dict["headers"] as? [String: Any] {
                            for (k, v) in own { merged[k] = v }
                        }
                        dict["headers"] = merged
                    }
                    if dict["timeout"] == nil, let t = sharedOpts?["timeout"] { dict["timeout"] = t }
                    specs.append(VaxHTTPReqSpec(url: (dict["url"] as? String) ?? "", options: dict, baseOrigin: meta.baseOrigin, defaultHeaders: meta.headers))
                }
            }
            return self.performSyncHTTPBatch(specs: specs, cancelToken: metaBox.cancellationToken()).map(\.jsDictionary)
        }
        ctx.setObject(fetchAllBlock, forKeyedSubscript: "__vaxRawFetchAll" as NSString)

        let decodeHTMLBlock: @convention(block) (JSValue?) -> String = { rawVal in
            guard let raw = Self.jsOptionalString(rawVal), !raw.isEmpty else { return "" }
            return MediaFolderGrouper.decodeHTMLEntities(raw)
        }
        ctx.setObject(decodeHTMLBlock, forKeyedSubscript: "decodeHTMLtext" as NSString)

        // Latin-1 byte-preserving `atob`/`btoa`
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

        let aesGCMBlock: @convention(block) (JSValue?, JSValue?, JSValue?) -> String = { a1, a2, a3 in
            guard let s1 = Self.jsOptionalString(a1),
                  let s2 = Self.jsOptionalString(a2),
                  let s3 = Self.jsOptionalString(a3) else { return "" }
            return Self.aesGCMDecrypt(arg1: s1, arg2: s2, arg3: s3)
        }
        ctx.setObject(aesGCMBlock, forKeyedSubscript: "decryptAesGcm" as NSString)

        let cryptoJSDecryptBlock: @convention(block) (JSValue?, JSValue?) -> String = { passVal, payloadVal in
            guard let pass = Self.jsOptionalString(passVal),
                  let payloadVal, !payloadVal.isUndefined, !payloadVal.isNull else { return "" }
            let payload: String
            if payloadVal.isString {
                payload = payloadVal.toString() ?? ""
            } else if let dict = payloadVal.toDictionary() as? [String: Any],
                      let jsonData = try? JSONSerialization.data(withJSONObject: dict),
                      let jsonStr = String(data: jsonData, encoding: .utf8) {
                payload = jsonStr
            } else {
                payload = payloadVal.toString() ?? ""
            }
            guard !payload.isEmpty else { return "" }
            return Self.cryptoJSAesDecrypt(passphrase: pass, payload: payload)
        }
        ctx.setObject(cryptoJSDecryptBlock, forKeyedSubscript: "CryptoJSAesDecrypt" as NSString)

        // Persistent per-plugin KV store backing `localStorage` & `PluginStorage` across invocations (falling back to WebView-synced `WebOriginStorageRegistry`)
        let kvGet: @convention(block) (JSValue?) -> Any = { [weak self] kVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return NSNull() }
            if let hit = self.lock.withLock({ self.persistentKV[scriptKey]?[k] }) {
                return hit
            }
            if let baseStr = metaBox.snapshot().baseOrigin,
               let synced = WebOriginStorageRegistry.shared.value(forKey: k, originURL: baseStr) {
                return synced
            }
            return NSNull()
        }
        let kvSet: @convention(block) (JSValue?, JSValue?) -> Void = { [weak self] kVal, vVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return }
            let v = Self.jsOptionalString(vVal) ?? ""
            self.lock.withLock {
                var bag = self.persistentKV[scriptKey] ?? [:]
                let changed = (bag[k] != v)
                bag[k] = v
                if bag.count > 128 {
                    if let first = bag.keys.first { bag.removeValue(forKey: first) }
                }
                self.persistentKV[scriptKey] = bag
                if changed && v.utf8.count <= Self.maxKVValueBytes {
                    self.scheduleKVPersistLocked()
                }
            }
        }
        let kvRemove: @convention(block) (JSValue?) -> Void = { [weak self] kVal in
            guard let self, let k = Self.jsOptionalString(kVal) else { return }
            self.lock.withLock {
                if self.persistentKV[scriptKey]?.removeValue(forKey: k) != nil {
                    self.scheduleKVPersistLocked()
                }
            }
        }
        let kvClear: @convention(block) () -> Void = { [weak self] in
            guard let self else { return }
            self.lock.withLock {
                let hadEntries = !(self.persistentKV[scriptKey]?.isEmpty ?? true)
                self.persistentKV[scriptKey] = [:]
                if hadEntries {
                    self.scheduleKVPersistLocked()
                }
            }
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

        // Native HTMLParser bridge backing `_$(html)` MiniJQ AND `DOMParser` (handle registry cleared after every invoke!)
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
            return CSSSelectorEngine.matchesAny(node: node, rawSelector: sel)
        }
        let domText: @convention(block) (Int) -> String = { nodeID in
            guard let node = domRegistry.node(for: nodeID) else { return "" }
            if node.tagName == "script" || node.tagName == "style" {
                return node.rawDataText()
            }
            return node.text()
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
        let domAttrs: @convention(block) (Int) -> [[String: String]] = { nodeID in
            guard let node = domRegistry.node(for: nodeID) else { return [] }
            var seen = Set<String>()
            var out: [[String: String]] = []
            for (k, v) in node.attributes {
                if seen.insert(k.lowercased()).inserted {
                    out.append(["name": k, "value": v])
                }
            }
            return out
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
        ctx.setObject(domAttrs, forKeyedSubscript: "__domAttrs" as NSString)
        ctx.setObject(domRemove, forKeyedSubscript: "__domRemove" as NSString)
        ctx.setObject(domParent, forKeyedSubscript: "__domParent" as NSString)
        ctx.setObject(domChildren, forKeyedSubscript: "__domChildren" as NSString)
        ctx.setObject(domNext, forKeyedSubscript: "__domNext" as NSString)
        ctx.setObject(domPrev, forKeyedSubscript: "__domPrev" as NSString)
        let nativeGetCookie: @convention(block) (JSValue?) -> String = { keyVal in
            let raw = (Self.jsOptionalString(keyVal) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { return "" }
            if let u = URL(string: raw), u.scheme?.lowercased().hasPrefix("http") == true {
                var pairs: [String: String] = [:]
                var order: [String] = []
                if let regCookie = CloudHTTPAuthRegistry.shared.headers(for: u)["Cookie"] {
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
                if let cookies = HTTPCookieStorage.shared.cookies(for: u) {
                    for c in cookies where !c.name.isEmpty {
                        if pairs[c.name] == nil { order.append(c.name) }
                        pairs[c.name] = c.value
                    }
                }
                if !order.isEmpty {
                    return order.compactMap { k in pairs[k].map { "\(k)=\($0)" } }.joined(separator: "; ")
                }
            }
            if let baseStr = metaBox.snapshot().baseOrigin,
               let baseU = URL(string: baseStr) {
                if let scoped = HTTPCookieStorage.shared.cookies(for: baseU),
                   let scopedMatch = scoped.first(where: { $0.name == raw }) {
                    return scopedMatch.value
                }
                if let regCookie = CloudHTTPAuthRegistry.shared.headers(for: baseU)["Cookie"] {
                    for part in regCookie.split(separator: ";") {
                        let trimmed = part.trimmingCharacters(in: .whitespacesAndNewlines)
                        if let eq = trimmed.firstIndex(of: "=") {
                            let k = String(trimmed[..<eq]).trimmingCharacters(in: .whitespaces)
                            if k == raw {
                                return String(trimmed[trimmed.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
                            }
                        }
                    }
                }
            }
            if let all = HTTPCookieStorage.shared.cookies {
                if let match = all.first(where: { $0.name == raw }) {
                    return match.value
                }
            }
            return ""
        }
        let nativeSetCookie: @convention(block) (JSValue?, JSValue?) -> Void = { keyVal, valVal in
            let rawKey = (Self.jsOptionalString(keyVal) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let rawVal = (Self.jsOptionalString(valVal) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !rawKey.isEmpty else { return }
            if let u = URL(string: rawKey), u.scheme?.lowercased().hasPrefix("http") == true {
                let parsed = HTTPCookie.cookies(withResponseHeaderFields: ["Set-Cookie": rawVal], for: u)
                if !parsed.isEmpty {
                    HTTPCookieStorage.shared.setCookies(parsed, for: u, mainDocumentURL: u)
                } else if !rawVal.isEmpty {
                    var built: [HTTPCookie] = []
                    for part in rawVal.split(separator: ";") {
                        guard let eq = part.firstIndex(of: "=") else { continue }
                        let n = String(part[..<eq]).trimmingCharacters(in: .whitespacesAndNewlines)
                        let v = String(part[part.index(after: eq)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !n.isEmpty, let host = u.host else { continue }
                        if let c = HTTPCookie(properties: [.domain: host, .path: "/", .name: n, .value: v]) {
                            built.append(c)
                        }
                    }
                    if !built.isEmpty {
                        HTTPCookieStorage.shared.setCookies(built, for: u, mainDocumentURL: u)
                    }
                }
            } else if let baseStr = metaBox.snapshot().baseOrigin,
                      let baseU = URL(string: baseStr),
                      let host = baseU.host, !rawVal.isEmpty {
                if let c = HTTPCookie(properties: [.domain: host, .path: "/", .name: rawKey, .value: rawVal]) {
                    HTTPCookieStorage.shared.setCookies([c], for: baseU, mainDocumentURL: baseU)
                }
            }
        }
        let nativeToast: @convention(block) (JSValue?) -> Void = { msgVal in
            let msg = (Self.jsOptionalString(msgVal) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !msg.isEmpty else { return }
            let low = msg.lowercased()
            let looksAuth = low.contains("đăng nhập") || low.contains("login") || low.contains("cookie")
                || low.contains("xác thực") || low.contains("xác minh") || low.contains("cloudflare")
            if looksAuth,
               let baseStr = metaBox.snapshot().baseOrigin,
               let host = URL(string: baseStr)?.host?.lowercased(),
               !WebViewCookieBridge.shouldSkipStaticRegistry(forHost: host) {
                VaxUpstreamEngine.recordAuthChallenge(host: host, statusCode: 401, loginURL: nil, message: msg)
            }
        }
        ctx.setObject(nativeGetCookie, forKeyedSubscript: "__vaxNativeGetCookie" as NSString)
        ctx.setObject(nativeSetCookie, forKeyedSubscript: "__vaxNativeSetCookie" as NSString)
        ctx.setObject(nativeToast, forKeyedSubscript: "__vaxToast" as NSString)
        ctx.setObject(domTagName, forKeyedSubscript: "__domTagName" as NSString)

        let prelude = """
        var window = this;
        var self = this;
        var global = this;
        var FALSE = false;
        var TRUE = true;
        function log() { nativeLog([].slice.call(arguments).join(" ")); }
        function toast(m) { try { __vaxToast(m == null ? "" : String(m)); } catch (e) {} }
        var showToast = toast;
        var console = { log: log, warn: log, error: log, info: log, debug: log };
        var AppCrypto = { decryptAesGcm: decryptAesGcm, aesDecrypt: AesDecrypt };
        // v5.46 — native port of Vax's `AppCrypto.fetchDynamicConfig(workerURL, secret)`: the worker returns an
        // `{alg:"AES-GCM-256", encoding:"base64url", iv, ciphertext[, tag]}` envelope whose key is SHA-256(secret).
        // Returns the inner `data` object as a JSON string (what Vax plugins `JSON.parse`), or "" on failure.
        AppCrypto.fetchDynamicConfig = function(workerUrl, secret) {
          try {
            var r = httpRequest(String(workerUrl || ""), { headers: { "Accept": "application/json, text/plain, */*" } });
            var body = (r && typeof r.body === "string") ? r.body : "";
            if (!body) return "";
            var env = JSON.parse(body);
            var plain = "";
            if (env && env.ciphertext && env.iv) {
              var ct = String(env.ciphertext);
              if (env.tag) ct = btoa(atob(ct) + atob(String(env.tag)));
              var sec = String(secret || "");
              plain = decryptAesGcm(sha256(sec), String(env.iv), ct);
              if (!plain) plain = decryptAesGcm(sec, String(env.iv), ct);
            } else {
              plain = body;
            }
            if (!plain) return "";
            var obj = JSON.parse(plain);
            var data = (obj && obj.data && typeof obj.data === "object") ? obj.data : obj;
            return JSON.stringify(data);
          } catch (e) { return ""; }
        };
        AppCrypto.resolveStreamfree = function(sfurl, pageUrl) {
          try {
            return __vaxResolveStreamfree(String(sfurl || ""), String(pageUrl || ""));
          } catch (e) { return ""; }
        };
        var _vaCrypto = AppCrypto;
        function getparam(url, param) {
          var s = String(url || "");
          var p = String(param || "");
          if (!p) return "";
          try {
            var u = new URL(s, "https://example.com");
            var v = u.searchParams.get(p);
            if (v !== null) return v;
          } catch (e) {}
          var esc = p.replace(/[.*+?^${}()|[\\]\\\\]/g, "\\\\$&");
          var m = s.match(new RegExp("[?&]" + esc + "=([^&#]*)"));
          return m ? decodeURIComponent(m[1].replace(/\\+/g, " ")) : "";
        }
        var BASE64 = {
          encode: function(s) { return encodeBase64(s == null ? "" : String(s)); },
          decode: function(s) { return decodeBase64(s == null ? "" : String(s)); }
        };
        var Base64 = BASE64;
        var __vaxTimerNextId = 1;
        var __vaxTimerQueue = [];
        function setTimeout(fn) {
          var id = __vaxTimerNextId++;
          if (typeof fn === "function") {
            __vaxTimerQueue.push({ id: id, fn: fn, args: [].slice.call(arguments, 2) });
          }
          return id;
        }
        function clearTimeout(id) {
          __vaxTimerQueue = __vaxTimerQueue.filter(function(t) { return t.id !== id; });
        }
        function __vaxDrainTimers() {
          for (var iter = 0; iter < 32 && __vaxTimerQueue.length > 0; iter++) {
            var batch = __vaxTimerQueue.splice(0, __vaxTimerQueue.length);
            for (var i = 0; i < batch.length; i++) {
              try { batch[i].fn.apply(null, batch[i].args); } catch (e) {}
            }
          }
        }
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
        var PluginStorage = {
          get: function(k) { return localStorage.getItem(k); },
          set: function(k, v) { localStorage.setItem(k, v); },
          remove: function(k) { localStorage.removeItem(k); }
        };
        var sessionStorage = localStorage;
        var __vaxCookies = {};
        function getCookie(k) {
          var key = String(k || "");
          var nat = __vaxNativeGetCookie(key);
          if (nat) return nat;
          return __vaxCookies[key] || "";
        }
        function setCookie(k, v) {
          var key = String(k || "");
          var val = String(v || "");
          __vaxCookies[key] = val;
          __vaxNativeSetCookie(key, val);
        }
        function getSetCookie(url, headersOrOpts) {
          try {
            var target = String(url || "").trim();
            if (!target) return "";
            var opts = { method: "GET" };
            if (headersOrOpts && typeof headersOrOpts === "object") {
              if (headersOrOpts.headers || headersOrOpts.method || headersOrOpts.timeout) {
                opts = Object.assign({ method: "GET" }, headersOrOpts);
              } else {
                opts.headers = headersOrOpts;
              }
            }
            var r = httpRequest(target, opts);
            var list = (r && r.headers && typeof r.headers.getSetCookie === "function") ? r.headers.getSetCookie() : [];
            if (list.length === 0 && r && Array.isArray(r.setCookies)) list = r.setCookies;
            if (list.length > 0) return list.join("; ");
            return getCookie(target) || "";
          } catch (e) { return ""; }
        }
        if (typeof document === "undefined") {
          var document = {
            cookie: "",
            currentScript: null,
            head: { appendChild: function() {} },
            body: { appendChild: function() {} },
            getElementById: function() { return null; },
            querySelector: function() { return null; },
            querySelectorAll: function() { return []; },
            getElementsByTagName: function() { return []; },
            getElementsByClassName: function() { return []; },
            createElement: function() { return { style: {}, setAttribute: function() {}, getAttribute: function() { return null; }, appendChild: function() {} }; }
          };
        }
        function __vaxWrapHeaders(raw, setCookies) {
          var src = (raw && typeof raw === "object") ? raw : {};
          var low = {};
          var keys = Object.keys(src);
          for (var i = 0; i < keys.length; i++) {
            low[keys[i].toLowerCase()] = src[keys[i]];
          }
          var cookieList = Array.isArray(setCookies) ? setCookies.slice() : [];
          if (cookieList.length === 0 && low["set-cookie"]) {
            cookieList = [String(low["set-cookie"])];
          }
          var obj = Object.assign({}, src);
          Object.defineProperty(obj, "get", {
            enumerable: false,
            value: function(k) {
              var lk = String(k || "").toLowerCase();
              return (lk in low) ? low[lk] : null;
            }
          });
          Object.defineProperty(obj, "has", {
            enumerable: false,
            value: function(k) { return String(k || "").toLowerCase() in low; }
          });
          Object.defineProperty(obj, "getSetCookie", {
            enumerable: false,
            value: function() { return cookieList.slice(); }
          });
          if (typeof Proxy === "function") {
            return new Proxy(obj, {
              get: function(target, prop) {
                if (prop in target) return target[prop];
                if (typeof prop === "string") {
                  var lk = prop.toLowerCase();
                  if (lk in low) return low[lk];
                }
                return undefined;
              }
            });
          }
          return obj;
        }
        function __vaxWrapResponse(r) {
          if (!r || typeof r !== "object") return { isSuccessful: false, ok: false, statusCode: 0, status: 0, body: "", text: "", headers: __vaxWrapHeaders({}, []), setCookies: [], finalUrl: "", url: "" };
          var wrapped = __vaxWrapHeaders(r.headers, r.setCookies);
          r.headers = wrapped;
          r.responseHeaders = wrapped;
          return r;
        }
        function httpRequest(url, opts) {
          return __vaxWrapResponse(__vaxRawHttpRequest(url, opts));
        }
        function fetchAll(arr, opts) {
          var list = __vaxRawFetchAll(arr, opts) || [];
          for (var i = 0; i < list.length; i++) list[i] = __vaxWrapResponse(list[i]);
          return list;
        }
        function __vaxHexToB64(hex) {
          var s = String(hex || "").replace(/[^0-9a-fA-F]/g, "");
          var bin = "";
          for (var i = 0; i + 1 < s.length; i += 2) bin += String.fromCharCode(parseInt(s.substr(i, 2), 16));
          return btoa(bin);
        }
        function __vaxB64ToHex(b64) {
          var bin = atob(String(b64 || ""));
          var out = "";
          for (var i = 0; i < bin.length; i++) out += ("0" + (bin.charCodeAt(i) & 0xff).toString(16)).slice(-2);
          return out;
        }
        function __vaxWordArray(b64) {
          this._b64 = String(b64 || "");
          this._isWordArray = true;
        }
        __vaxWordArray.prototype.toString = function(enc) {
          if (enc === CryptoJS.enc.Base64) return this._b64;
          if (enc === CryptoJS.enc.Utf8) return decodeBase64(this._b64);
          if (enc === CryptoJS.enc.Latin1) return atob(this._b64);
          return __vaxB64ToHex(this._b64);
        };
        var CryptoJS = {
          enc: {
            Utf8: {
              parse: function(s) { return new __vaxWordArray(encodeBase64(String(s || ""))); },
              stringify: function(wa) { return wa && wa._b64 ? decodeBase64(wa._b64) : ""; }
            },
            Hex: {
              parse: function(h) { return new __vaxWordArray(__vaxHexToB64(h)); },
              stringify: function(wa) { return wa && wa._b64 ? __vaxB64ToHex(wa._b64) : ""; }
            },
            Base64: {
              parse: function(b) { return new __vaxWordArray(String(b || "")); },
              stringify: function(wa) { return wa && wa._b64 ? wa._b64 : ""; }
            },
            Latin1: {
              parse: function(s) { return new __vaxWordArray(btoa(String(s || ""))); },
              stringify: function(wa) { return wa && wa._b64 ? atob(wa._b64) : ""; }
            }
          },
          mode: { CBC: "CBC", ECB: "ECB" },
          pad: { Pkcs7: "Pkcs7", NoPadding: "NoPadding", ZeroPadding: "ZeroPadding" },
          MD5: function(v) {
            var b64 = (v && v._isWordArray) ? v._b64 : encodeBase64(String(v || ""));
            return new __vaxWordArray(__vaxHexToB64(__vaxNativeHash("md5", b64)));
          },
          SHA1: function(v) {
            var b64 = (v && v._isWordArray) ? v._b64 : encodeBase64(String(v || ""));
            return new __vaxWordArray(__vaxHexToB64(__vaxNativeHash("sha1", b64)));
          },
          SHA256: function(v) {
            var b64 = (v && v._isWordArray) ? v._b64 : encodeBase64(String(v || ""));
            return new __vaxWordArray(__vaxHexToB64(__vaxNativeHash("sha256", b64)));
          },
          HmacSHA1: function(msg, key) {
            var mb = (msg && msg._isWordArray) ? msg._b64 : encodeBase64(String(msg || ""));
            var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
            return new __vaxWordArray(__vaxHexToB64(__vaxNativeHMAC("sha1", kb, mb)));
          },
          HmacSHA256: function(msg, key) {
            var mb = (msg && msg._isWordArray) ? msg._b64 : encodeBase64(String(msg || ""));
            var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
            return new __vaxWordArray(__vaxHexToB64(__vaxNativeHMAC("sha256", kb, mb)));
          },
          AES: {
            encrypt: function(msg, key, cfg) {
              var mb = (msg && msg._isWordArray) ? msg._b64 : encodeBase64(String(msg || ""));
              var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
              var ivb = (cfg && cfg.iv) ? (cfg.iv._isWordArray ? cfg.iv._b64 : encodeBase64(String(cfg.iv))) : "";
              var mode = (cfg && cfg.mode) ? String(cfg.mode) : "CBC";
              var pad = (cfg && cfg.padding) ? String(cfg.padding) : "Pkcs7";
              var outB64 = __vaxNativeAES(true, mb, kb, ivb, mode, pad);
              var ct = new __vaxWordArray(outB64);
              return { ciphertext: ct, toString: function(fmt) { return fmt ? ct.toString(fmt) : outB64; } };
            },
            decrypt: function(cipher, key, cfg) {
              if (typeof key === "string" && (!cfg || !cfg.iv)) {
                var rawStr = (cipher && cipher.ciphertext && cipher.ciphertext._b64) ? cipher.ciphertext._b64 : String(cipher || "");
                var saltedOut = CryptoJSAesDecrypt(key, rawStr);
                if (saltedOut) return new __vaxWordArray(encodeBase64(saltedOut));
              }
              var cb = (cipher && cipher.ciphertext && cipher.ciphertext._b64)
                ? cipher.ciphertext._b64
                : ((cipher && cipher._isWordArray) ? cipher._b64 : String(cipher || ""));
              var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
              var ivb = (cfg && cfg.iv) ? (cfg.iv._isWordArray ? cfg.iv._b64 : encodeBase64(String(cfg.iv))) : "";
              var mode = (cfg && cfg.mode) ? String(cfg.mode) : "CBC";
              var pad = (cfg && cfg.padding) ? String(cfg.padding) : "Pkcs7";
              return new __vaxWordArray(__vaxNativeAES(false, cb, kb, ivb, mode, pad));
            }
          },
          DES: {
            encrypt: function(msg, key, cfg) {
              var mb = (msg && msg._isWordArray) ? msg._b64 : encodeBase64(String(msg || ""));
              var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
              var ivb = (cfg && cfg.iv) ? (cfg.iv._isWordArray ? cfg.iv._b64 : encodeBase64(String(cfg.iv))) : "";
              var mode = (cfg && cfg.mode) ? String(cfg.mode) : "CBC";
              var pad = (cfg && cfg.padding) ? String(cfg.padding) : "Pkcs7";
              var outB64 = __vaxNativeDES(true, mb, kb, ivb, mode, pad);
              var ct = new __vaxWordArray(outB64);
              return { ciphertext: ct, toString: function(fmt) { return fmt ? ct.toString(fmt) : outB64; } };
            },
            decrypt: function(cipher, key, cfg) {
              var cb = (cipher && cipher.ciphertext && cipher.ciphertext._b64)
                ? cipher.ciphertext._b64
                : ((cipher && cipher._isWordArray) ? cipher._b64 : String(cipher || ""));
              var kb = (key && key._isWordArray) ? key._b64 : encodeBase64(String(key || ""));
              var ivb = (cfg && cfg.iv) ? (cfg.iv._isWordArray ? cfg.iv._b64 : encodeBase64(String(cfg.iv))) : "";
              var mode = (cfg && cfg.mode) ? String(cfg.mode) : "CBC";
              var pad = (cfg && cfg.padding) ? String(cfg.padding) : "Pkcs7";
              return new __vaxWordArray(__vaxNativeDES(false, cb, kb, ivb, mode, pad));
            }
          }
        };
        if (typeof Buffer === "undefined") {
          var Buffer = {
            from: function(input, encoding) {
              var enc = String(encoding || "utf8").toLowerCase();
              var b64 = "";
              if (typeof input === "string") {
                if (enc === "base64") b64 = input;
                else if (enc === "hex") b64 = __vaxHexToB64(input);
                else if (enc === "latin1" || enc === "binary") b64 = btoa(input);
                else b64 = encodeBase64(input);
              } else if (input && input._b64) {
                b64 = input._b64;
              } else if (Array.isArray(input) || (input && typeof input.length === "number")) {
                var bin = "";
                for (var i = 0; i < input.length; i++) bin += String.fromCharCode(input[i] & 0xff);
                b64 = btoa(bin);
              }
              return {
                _b64: b64,
                toString: function(outEnc) {
                  var oe = String(outEnc || "utf8").toLowerCase();
                  if (oe === "base64") return b64;
                  if (oe === "hex") return __vaxB64ToHex(b64);
                  if (oe === "latin1" || oe === "binary") return atob(b64);
                  return decodeBase64(b64);
                }
              };
            },
            alloc: function(n, fill) {
              var arr = [];
              var v = Number(fill || 0) & 0xff;
              for (var i = 0; i < Number(n || 0); i++) arr.push(v);
              return Buffer.from(arr);
            },
            concat: function(list) {
              var bin = "";
              if (Array.isArray(list)) {
                for (var i = 0; i < list.length; i++) {
                  var b = Buffer.from(list[i]);
                  bin += atob(b._b64 || "");
                }
              }
              return Buffer.from(btoa(bin), "base64");
            },
            isBuffer: function(o) { return !!(o && typeof o._b64 === "string"); }
          };
        }
        if (typeof crypto === "undefined") {
          var crypto = {};
        }
        if (typeof crypto.getRandomValues !== "function") {
          crypto.getRandomValues = function(arr) {
            if (!arr || typeof arr.length !== "number") return arr;
            var byteLen = arr.byteLength || arr.length;
            var bin = atob(__vaxRandomBytesB64(byteLen));
            if (arr.buffer && typeof Uint8Array !== "undefined") {
              var view = new Uint8Array(arr.buffer, arr.byteOffset || 0, byteLen);
              for (var i = 0; i < view.length && i < bin.length; i++) view[i] = bin.charCodeAt(i) & 0xff;
            } else {
              for (var j = 0; j < arr.length && j < bin.length; j++) arr[j] = bin.charCodeAt(j) & 0xff;
            }
            return arr;
          };
        }
        if (typeof crypto.createDecipheriv !== "function") {
          crypto.createDecipheriv = function(algorithm, key, iv) {
            var alg = String(algorithm || "").toLowerCase();
            var keyBuf = Buffer.from(key);
            var ivBuf = iv ? Buffer.from(iv) : Buffer.from("", "base64");
            var chunksBin = "";
            var authTagBin = "";
            var autoPadding = true;
            function formatOut(outB64, outEnc) {
              if (!outEnc) return Buffer.from(outB64, "base64");
              return Buffer.from(outB64, "base64").toString(outEnc);
            }
            return {
              setAuthTag: function(tag) {
                authTagBin = atob(Buffer.from(tag)._b64 || "");
                return this;
              },
              setAutoPadding: function(v) {
                autoPadding = v !== false;
                return this;
              },
              update: function(data, inEnc, outEnc) {
                var b = (typeof data === "string") ? Buffer.from(data, inEnc || "utf8") : Buffer.from(data);
                chunksBin += atob(b._b64 || "");
                return outEnc ? "" : Buffer.from("", "base64");
              },
              final: function(outEnc) {
                var outB64 = "";
                if (alg.indexOf("gcm") !== -1) {
                  var combinedB64 = btoa(chunksBin + authTagBin);
                  var plain = decryptAesGcm(__vaxB64ToHex(keyBuf._b64), ivBuf._b64, combinedB64);
                  outB64 = encodeBase64(plain);
                } else if (alg.indexOf("des") !== -1) {
                  var dMode = alg.indexOf("ecb") !== -1 ? "ECB" : "CBC";
                  var dPad = autoPadding ? "Pkcs7" : "NoPadding";
                  outB64 = __vaxNativeDES(false, btoa(chunksBin), keyBuf._b64, ivBuf._b64, dMode, dPad);
                } else {
                  var aMode = alg.indexOf("ecb") !== -1 ? "ECB" : "CBC";
                  var aPad = autoPadding ? "Pkcs7" : "NoPadding";
                  outB64 = __vaxNativeAES(false, btoa(chunksBin), keyBuf._b64, ivBuf._b64, aMode, aPad);
                }
                chunksBin = "";
                return formatOut(outB64, outEnc);
              }
            };
          };
        }
        function fetch(url, opts) {
          var r = httpRequest(String(url || ""), opts || {});
          var bodyStr = (r && typeof r.body === "string") ? r.body : "";
          var statusNum = r ? (r.statusCode || 0) : 0;
          var okBool = !!(r && r.isSuccessful);
          var hdrs = (r && r.headers) ? r.headers : __vaxWrapHeaders({});
          var finalU = (r && r.finalUrl) ? r.finalUrl : String(url || "");
          var plain = {
            ok: okBool, isSuccessful: okBool, isSuccess: okBool,
            status: statusNum, statusCode: statusNum,
            url: finalU, finalUrl: finalU, body: bodyStr,
            headers: hdrs,
            setCookies: (r && r.setCookies) ? r.setCookies : [],
            text: function() { return bodyStr; },
            json: function() { return JSON.parse(bodyStr); }
          };
          // Non-recursive hybrid thenable: sync `.text()` works AND `await fetch()` resolves `plain` (which has NO `.then`)!
          var hybrid = Object.assign({}, plain);
          hybrid.then = function(onFulfilled, onRejected) {
            return Promise.resolve(plain).then(onFulfilled, onRejected);
          };
          return hybrid;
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
        function getparam(u, k) {
          try {
            var q = String(u || '').split('?')[1] || '';
            var parts = q.split('&');
            for (var i = 0; i < parts.length; i++) {
              var eq = parts[i].indexOf('=');
              var key = eq >= 0 ? decodeURIComponent(parts[i].slice(0, eq)) : decodeURIComponent(parts[i]);
              if (key === String(k || '')) {
                return eq >= 0 ? decodeURIComponent(parts[i].slice(eq + 1).replace(/\\+/g, ' ')) : '';
              }
            }
          } catch (e) {}
          return '';
        }
        function getParam(u, k) { return getparam(u, k); }
        function decodeHTMLtext(s) {
          return String(s || '')
            .replace(/&amp;/g, '&')
            .replace(/&quot;/g, '"')
            .replace(/&#39;|&apos;/g, "'")
            .replace(/&lt;/g, '<')
            .replace(/&gt;/g, '>')
            .replace(/&nbsp;/g, ' ')
            .replace(/&#(\\d+);/g, function(_, n) { return String.fromCharCode(parseInt(n, 10) || 32); })
            .replace(/&#x([0-9a-fA-F]+);/g, function(_, h) { return String.fromCharCode(parseInt(h, 16) || 32); });
        }
        function __VaxJQ(ids, prev) {
          this._ids = Array.isArray(ids) ? ids.filter(function(x){ return x > 0; }) : [];
          this.length = this._ids.length;
          if (prev) this._prev = prev;
          for (var i = 0; i < this._ids.length; i++) {
            this[i] = new __VaxDOMEl(this._ids[i]);
          }
        }
        Object.defineProperty(__VaxJQ.prototype, "elements", {
          get: function() { return this._ids.map(function(id){ return new __VaxJQ([id]); }); }
        });
        __VaxJQ.prototype.find = function(sel) {
          var out = [];
          var seen = {};
          for (var i = 0; i < this._ids.length; i++) {
            var hits = __domSelect(this._ids[i], String(sel || ""));
            for (var j = 0; j < hits.length; j++) {
              if (!seen[hits[j]]) { seen[hits[j]] = 1; out.push(hits[j]); }
            }
          }
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.select = __VaxJQ.prototype.find;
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
          if (typeof fn === "function") {
            for (var i = 0; i < this._ids.length; i++) {
              var w = new __VaxJQ([this._ids[i]]);
              var r = fn.call(w, i, w);
              if (r !== null && r !== undefined) out.push(r);
            }
          }
          Object.defineProperty(out, "get", {
            value: function(idx) { return arguments.length === 0 ? out : out[idx]; },
            enumerable: false, writable: true, configurable: true
          });
          Object.defineProperty(out, "toArray", {
            value: function() { return out.slice(); },
            enumerable: false, writable: true, configurable: true
          });
          return out;
        };
        __VaxJQ.prototype.toArray = function() {
          return this._ids.map(function(id){ return new __VaxDOMEl(id); });
        };
        __VaxJQ.prototype.first = function() { return new __VaxJQ(this._ids.length ? [this._ids[0]] : [], this); };
        __VaxJQ.prototype.last = function() { return new __VaxJQ(this._ids.length ? [this._ids[this._ids.length - 1]] : [], this); };
        __VaxJQ.prototype.eq = function(idx) {
          var i = idx < 0 ? this._ids.length + idx : idx;
          return new __VaxJQ((i >= 0 && i < this._ids.length) ? [this._ids[i]] : [], this);
        };
        __VaxJQ.prototype.slice = function(a, b) { return new __VaxJQ(this._ids.slice(a, b), this); };
        __VaxJQ.prototype.get = function(i) {
          if (i === undefined) return this._ids.map(function(id){ return new __VaxJQ([id]); });
          return this.eq(i);
        };
        __VaxJQ.prototype.attr = function(k) {
          if (!this._ids.length) return "";
          return __domAttr(this._ids[0], String(k || "")) || "";
        };
        __VaxJQ.prototype.prop = function(k) {
          if (!this._ids.length) return "";
          var sk = String(k || "").toLowerCase();
          if (sk === "tagname" || sk === "nodename") return (__domTagName(this._ids[0]) || "").toUpperCase();
          if (sk === "outerhtml") return __domOuter(this._ids[0]) || "";
          if (sk === "innerhtml") return __domInner(this._ids[0]) || "";
          if (sk === "textcontent" || sk === "innertext") return __domText(this._ids[0]) || "";
          if (sk === "checked" || sk === "disabled" || sk === "selected") {
            return (__domAttrs(this._ids[0]) || []).some(function(a){ return String(a.name || "").toLowerCase() === sk; });
          }
          return this.attr(k);
        };
        __VaxJQ.prototype.tagName = function() {
          return this._ids.length ? (__domTagName(this._ids[0]) || "").toLowerCase() : "";
        };
        __VaxJQ.prototype.data = function(k) { return this.attr("data-" + String(k || "")); };
        __VaxJQ.prototype.val = function() { return this.attr("value"); };
        __VaxJQ.prototype.text = function(sep) {
          if (!this._ids.length) return "";
          if (sep !== undefined) return this._ids.map(function(id){ return __domText(id) || ""; }).join(String(sep));
          return __domText(this._ids[0]) || "";
        };
        __VaxJQ.prototype.textAll = function(sep) {
          var s = (sep === undefined) ? " " : String(sep);
          return this._ids.map(function(id){ return __domText(id) || ""; }).join(s);
        };
        __VaxJQ.prototype.clone = function() {
          var cloned = [];
          for (var i = 0; i < this._ids.length; i++) {
            var oh = __domOuter(this._ids[i]) || "";
            if (oh) {
              var docId = __domParse(oh);
              var ch = __domChildren(docId);
              if (ch && ch.length) cloned.push(ch[0]);
              else cloned.push(docId);
            }
          }
          return new __VaxJQ(cloned, this);
        };
        __VaxJQ.prototype.end = function() {
          return this._prev || this;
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
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.children = function(sel) {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) {
            var ch = __domChildren(this._ids[i]);
            for (var j = 0; j < ch.length; j++) {
              if (!sel || __domMatches(ch[j], String(sel))) out.push(ch[j]);
            }
          }
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.siblings = function(sel) {
          var out = [], seen = {};
          for (var i = 0; i < this._ids.length; i++) {
            var selfId = this._ids[i];
            var p = __domParent(selfId);
            if (p > 0) {
              var ch = __domChildren(p);
              for (var j = 0; j < ch.length; j++) {
                var cid = ch[j];
                if (cid !== selfId && !seen[cid] && (!sel || __domMatches(cid, String(sel)))) {
                  seen[cid] = 1;
                  out.push(cid);
                }
              }
            }
          }
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.next = function(sel) {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) {
            var n = __domNext(this._ids[i]);
            if (n > 0 && (!sel || __domMatches(n, String(sel)))) out.push(n);
          }
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.prev = function(sel) {
          var out = [];
          for (var i = 0; i < this._ids.length; i++) {
            var p = __domPrev(this._ids[i]);
            if (p > 0 && (!sel || __domMatches(p, String(sel)))) out.push(p);
          }
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.filter = function(sel) {
          if (typeof sel === "function") {
            var keep = [];
            for (var i = 0; i < this._ids.length; i++) {
              var w = new __VaxJQ([this._ids[i]]);
              if (sel.call(w, i, w)) keep.push(this._ids[i]);
            }
            return new __VaxJQ(keep, this);
          }
          var s = String(sel || "");
          return new __VaxJQ(this._ids.filter(function(id){ return __domMatches(id, s); }), this);
        };
        __VaxJQ.prototype.not = function(sel) {
          if (typeof sel === "function") {
            var keep = [];
            for (var i = 0; i < this._ids.length; i++) {
              var w = new __VaxJQ([this._ids[i]]);
              if (!sel.call(w, i, w)) keep.push(this._ids[i]);
            }
            return new __VaxJQ(keep, this);
          }
          var s = String(sel || "");
          return new __VaxJQ(this._ids.filter(function(id){ return !__domMatches(id, s); }), this);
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
          return new __VaxJQ(out, this);
        };
        __VaxJQ.prototype.hasClass = function(cls) {
          var c = " " + this.attr("class").replace(/\\s+/g, " ") + " ";
          return c.indexOf(" " + String(cls || "").trim() + " ") >= 0;
        };
        __VaxJQ.prototype.is = function(sel) {
          if (!this._ids.length) return false;
          return __domMatches(this._ids[0], String(sel || ""));
        };
        function _$(input) {
          if (input instanceof __VaxJQ) return input;
          if (input instanceof __VaxDOMEl) return new __VaxJQ(input._id > 0 ? [input._id] : []);
          if (typeof input === "number") return new __VaxJQ(input > 0 ? [input] : []);
          if (typeof input === "string") {
            var rootId = __domParse(input);
            return new __VaxJQ(rootId > 0 ? [rootId] : []);
          }
          return new __VaxJQ([]);
        }
        var Html = { parse: function(h) { return _$(String(h || "")); } };
        var cheerio = {
          load: function(htmlStr) {
            var root = _$(String(htmlStr || ""));
            var fn = function(sel, ctx) {
              if (sel instanceof __VaxJQ) return sel;
              if (sel instanceof __VaxDOMEl) return new __VaxJQ(sel._id > 0 ? [sel._id] : []);
              if (typeof sel === "number") return new __VaxJQ(sel > 0 ? [sel] : []);
              if (typeof sel === "string") {
                var t = sel.trim();
                if (t.length >= 3 && t.charAt(0) === "<" && t.charAt(t.length - 1) === ">") return _$(t);
                if (ctx) return _$(ctx).find(sel);
                return root.find(sel);
              }
              return new __VaxJQ([]);
            };
            fn.html = function(el) { return el ? _$(el).outerHtml() : root.html(); };
            fn.text = function(el) { return el ? _$(el).text() : root.text(); };
            fn.root = function() { return root; };
            return fn;
          }
        };
        function __VaxDOMEl(id) { this._id = id; }
        __VaxDOMEl.prototype.querySelector = function(sel) {
          var hits = __domSelect(this._id, String(sel || ""));
          return hits.length ? new __VaxDOMEl(hits[0]) : null;
        };
        __VaxDOMEl.prototype.querySelectorAll = function(sel) {
          return __domSelect(this._id, String(sel || "")).map(function(id){ return new __VaxDOMEl(id); });
        };
        __VaxDOMEl.prototype.getElementById = function(id) {
          return id ? this.querySelector("#" + String(id)) : null;
        };
        __VaxDOMEl.prototype.getElementsByTagName = function(tag) {
          return tag ? this.querySelectorAll(String(tag)) : [];
        };
        __VaxDOMEl.prototype.getElementsByClassName = function(cls) {
          if (!cls) return [];
          var parts = String(cls).trim().split(/\\s+/).filter(Boolean);
          return parts.length ? this.querySelectorAll("." + parts.join(".")) : [];
        };
        __VaxDOMEl.prototype.matches = function(sel) {
          return sel ? !!__domMatches(this._id, String(sel)) : false;
        };
        __VaxDOMEl.prototype.closest = function(sel) {
          if (!sel) return null;
          var cur = this._id, depth = 0;
          while (cur > 0 && depth < 24) {
            if (__domMatches(cur, String(sel))) return new __VaxDOMEl(cur);
            cur = __domParent(cur);
            depth++;
          }
          return null;
        };
        __VaxDOMEl.prototype.getAttribute = function(k) {
          var key = String(k || "");
          if (!this.hasAttribute(key)) return null;
          return __domAttr(this._id, key);
        };
        __VaxDOMEl.prototype.hasAttribute = function(k) {
          var attrs = __domAttrs(this._id) || [];
          var lk = String(k || "").toLowerCase();
          for (var i = 0; i < attrs.length; i++) {
            if (String(attrs[i].name || "").toLowerCase() === lk) return true;
          }
          return false;
        };
        __VaxDOMEl.prototype.remove = function() { __domRemove(this._id); };
        Object.defineProperty(__VaxDOMEl.prototype, "id", { get: function() { return __domAttr(this._id, "id") || ""; } });
        Object.defineProperty(__VaxDOMEl.prototype, "className", { get: function() { return __domAttr(this._id, "class") || ""; } });
        Object.defineProperty(__VaxDOMEl.prototype, "href", { get: function() { return __domAttr(this._id, "href") || ""; } });
        Object.defineProperty(__VaxDOMEl.prototype, "src", { get: function() { return __domAttr(this._id, "src") || ""; } });
        Object.defineProperty(__VaxDOMEl.prototype, "value", { get: function() { return __domAttr(this._id, "value") || ""; } });
        Object.defineProperty(__VaxDOMEl.prototype, "attributes", { get: function() { return __domAttrs(this._id) || []; } });
        Object.defineProperty(__VaxDOMEl.prototype, "attribs", {
          get: function() {
            var attrs = __domAttrs(this._id) || [], map = {};
            for (var i = 0; i < attrs.length; i++) map[attrs[i].name] = attrs[i].value;
            return map;
          }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "dataset", {
          get: function() {
            var attrs = __domAttrs(this._id) || [], ds = {};
            for (var i = 0; i < attrs.length; i++) {
              var n = String(attrs[i].name || "");
              if (n.toLowerCase().indexOf("data-") === 0 && n.length > 5) {
                var camel = n.slice(5).toLowerCase().replace(/-([a-z0-9])/g, function(_, ch) { return ch.toUpperCase(); });
                ds[camel] = attrs[i].value;
              }
            }
            return ds;
          }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "classList", {
          get: function() {
            var cls = (__domAttr(this._id, "class") || "").split(/\\s+/).filter(Boolean);
            return {
              contains: function(c) { return cls.indexOf(String(c)) >= 0; },
              add: function() {},
              remove: function() {}
            };
          }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "textContent", { get: function() { return __domText(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "innerText", { get: function() { return __domText(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "innerHTML", { get: function() { return __domInner(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "outerHTML", { get: function() { return __domOuter(this._id); } });
        Object.defineProperty(__VaxDOMEl.prototype, "tagName", { get: function() { return (__domTagName(this._id) || "").toUpperCase(); } });
        Object.defineProperty(__VaxDOMEl.prototype, "nodeName", { get: function() { return (__domTagName(this._id) || "").toUpperCase(); } });
        Object.defineProperty(__VaxDOMEl.prototype, "parentElement", {
          get: function() { var p = __domParent(this._id); return p > 0 ? new __VaxDOMEl(p) : null; }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "parentNode", {
          get: function() { var p = __domParent(this._id); return p > 0 ? new __VaxDOMEl(p) : null; }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "children", { get: function() { return __domChildren(this._id).map(function(id){ return new __VaxDOMEl(id); }); } });
        Object.defineProperty(__VaxDOMEl.prototype, "childNodes", { get: function() { return __domChildren(this._id).map(function(id){ return new __VaxDOMEl(id); }); } });
        Object.defineProperty(__VaxDOMEl.prototype, "firstElementChild", {
          get: function() { var ch = __domChildren(this._id); return ch.length ? new __VaxDOMEl(ch[0]) : null; }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "lastElementChild", {
          get: function() { var ch = __domChildren(this._id); return ch.length ? new __VaxDOMEl(ch[ch.length - 1]) : null; }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "nextElementSibling", {
          get: function() { var n = __domNext(this._id); return n > 0 ? new __VaxDOMEl(n) : null; }
        });
        Object.defineProperty(__VaxDOMEl.prototype, "previousElementSibling", {
          get: function() { var p = __domPrev(this._id); return p > 0 ? new __VaxDOMEl(p) : null; }
        });
        function DOMParser() {}
        DOMParser.prototype.parseFromString = function(html) {
          var rootId = __domParse(String(html || ""));
          var doc = new __VaxDOMEl(rootId);
          doc.body = doc.querySelector("body") || doc;
          doc.head = doc.querySelector("head") || doc;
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
            }, function(err) {
              try { __vaxRecordException(err ? String(err.message || err) : "Promise rejected"); } catch (e) {}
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

        let rawScriptHash = String(StableHash.sha256Hex(of: script).prefix(24))
        let activeOverride = VaxDomainOverrideRegistry.shared.overrideURL(forScript: script)
        var effectiveScript = script
        if let activeOverride, !activeOverride.isEmpty {
            // Rewrite `const/let/var` AND bare `BASEURL = "https://old.host..."` / `HOST = "..."` before evaluation so ES6 `const`
            // and derived constants inherit the swapped domain without clobbering property assignments (`obj.BASEURL = ...`).
            let declPattern = #"(?:^|[;\r\n])\s*(?:(?:const|let|var)\s+)?(?:BASEURL|BASE_URL|HOST)\s*=\s*(['"])(https?://[^'"]+)\1"#
            if let rx = try? NSRegularExpression(pattern: declPattern) {
                let ns = effectiveScript as NSString
                let matches = rx.matches(in: effectiveScript, range: NSRange(location: 0, length: ns.length))
                for m in matches.reversed() where m.numberOfRanges >= 3 {
                    let oldLiteral = ns.substring(with: m.range(at: 2))
                    VaxDomainOverrideRegistry.shared.recordDiscoveredOriginalURL(oldLiteral, forScriptHash: rawScriptHash)
                    let hadTrailingSlash = oldLiteral.hasSuffix("/")
                    let replacementURL = hadTrailingSlash ? (activeOverride + "/") : activeOverride
                    if let r = Range(m.range(at: 2), in: effectiveScript) {
                        effectiveScript.replaceSubrange(r, with: replacementURL)
                    }
                }
            }
        }

        ctx.evaluateScript(effectiveScript)

        // Populate `metaBox` from `getManifest()` immediately so top-level & subsequent `httpRequest` inherit host-scoped headers & origin!
        var discoveredBase: String? = nil
        var mHdrs: [String: String] = [:]
        if let mStr = callFunction(in: ctx, name: "getManifest", args: []),
           let mData = mStr.data(using: .utf8),
           let mObj = JSONValue.decodeFast(from: mData)?.object {
            discoveredBase = mObj["BASEURL"]?.string ?? mObj["baseUrl"]?.string ?? mObj["imageReferer"]?.string
            if let hObj = mObj["headers"]?.object {
                for (k, v) in hObj {
                    if let s = v.stringified, !s.isEmpty { mHdrs[k] = s }
                }
            }
        }

        if let activeOverride, !activeOverride.isEmpty {
            if let discoveredBase {
                VaxDomainOverrideRegistry.shared.recordDiscoveredOriginalURL(discoveredBase, forScriptHash: rawScriptHash)
            }
            let overrideOrigin = LoadedVBookPackage.originOnly(activeOverride)
            var shouldRewriteBaseLink = false
            if let curBLVal = ctx.evaluateScript("typeof BASELINK === 'string' ? BASELINK : ''"),
               let curBL = Self.jsOptionalString(curBLVal),
               !curBL.isEmpty,
               let blHost = URL(string: curBL)?.host {
                // Only rewrite `BASELINK` when it points to the web domain (never overwrite `rophim_plugin.js`'s Worker `BASEAPI`!).
                shouldRewriteBaseLink = VaxDomainOverrideRegistry.shared.isKnownOriginalHost(blHost, forOverride: activeOverride)
            }
            if let ovJSONData = try? JSONSerialization.data(withJSONObject: [activeOverride, overrideOrigin]),
               let ovArrStr = String(data: ovJSONData, encoding: .utf8) {
                let patchJS = """
                (function(pair){
                  var __ov = pair[0], __ovOrigin = pair[1];
                  try { if (typeof BASEURL !== "undefined") BASEURL = __ov; } catch(e) {}
                  try { if (typeof BASE_URL !== "undefined") BASE_URL = __ov; } catch(e) {}
                  try { if (typeof HOST !== "undefined") HOST = __ovOrigin; } catch(e) {}
                  \(shouldRewriteBaseLink ? "try { if (typeof BASELINK !== 'undefined') BASELINK = __ov; } catch(e) {}" : "")
                  if (typeof getManifest === "function") {
                    var __origGetManifest = getManifest;
                    getManifest = function() {
                      var m = __origGetManifest.apply(this, arguments);
                      try {
                        var obj = (typeof m === "string") ? JSON.parse(m) : m;
                        if (obj && typeof obj === "object") {
                          obj.BASEURL = __ov;
                          if (obj.baseUrl !== undefined) obj.baseUrl = __ov;
                          if (obj.imageReferer !== undefined) obj.imageReferer = __ov + "/";
                          if (obj.headers && typeof obj.headers === "object") {
                            if (obj.headers.Referer !== undefined) obj.headers.Referer = __ov + "/";
                            if (obj.headers.referer !== undefined) obj.headers.referer = __ov + "/";
                            if (obj.headers.Origin !== undefined) obj.headers.Origin = __ovOrigin;
                            if (obj.headers.origin !== undefined) obj.headers.origin = __ovOrigin;
                          }
                          return (typeof m === "string") ? JSON.stringify(obj) : obj;
                        }
                      } catch(e) {}
                      return m;
                    };
                  }
                })(\(ovArrStr));
                """
                ctx.evaluateScript(patchJS)
                metaBox.clearException()
            }
            for hk in ["Referer", "referer", "Origin", "origin"] where mHdrs[hk] != nil {
                mHdrs[hk] = hk.lowercased() == "referer" ? (activeOverride + "/") : overrideOrigin
            }
            metaBox.update(baseOrigin: activeOverride, headers: mHdrs)
        } else {
            metaBox.update(baseOrigin: discoveredBase, headers: mHdrs)
        }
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
            ctx.evaluateScript("if (typeof __vaxDrainTimers === 'function') __vaxDrainTimers();")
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

// MARK: - Dedicated Tokenized Muted Ephemeral WKWebView Media Sniffer (Last-Resort Embed Fallback Only)

private final class VaxWeakScriptMessageHandler: NSObject, WKScriptMessageHandler {
    weak var target: WKScriptMessageHandler?
    init(target: WKScriptMessageHandler) { self.target = target }
    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        target?.userContentController(userContentController, didReceive: message)
    }
}

struct VaxSubtitleTrack: Hashable, Sendable {
    var url: String
    var lang: String
    var label: String
    var inlineContent: String?
}

struct VaxResolvedVideoStream: Sendable {
    var streamURL: String
    var headers: [String: String]
    var subtitles: [VaxSubtitleTrack]
    var mimeType: String? = nil
    var webCandidates: [VBookUpstreamEngine.VBookWebPlayerCandidate] = []
    var prefersWebView: Bool = false
    var skipMarkers: SourceSkipMarkerSpan? = nil
}

@MainActor
private final class VaxWebViewMediaSniffer: NSObject, WKScriptMessageHandler, WKNavigationDelegate, WKUIDelegate {
    static let shared = VaxWebViewMediaSniffer()

    private struct SniffResult: Sendable {
        var streamURL: String
        var headers: [String: String]
        var inlineM3U8: String?
        var baseURL: String?
    }

    private var activeWebView: WKWebView?
    private var continuation: CheckedContinuation<SniffResult?, Never>?
    private var activeReferer: String?
    private var activeUserAgent: String?
    private var hasBridgeCustomJS: Bool = false
    private var pendingPassiveCandidate: SniffResult?
    private var passiveGraceTask: Task<Void, Never>?
    private var challengeAbortTask: Task<Void, Never>?
    private var isResolvingCookies: Bool = false
    private var sniffToken: UInt64 = 0

    private override init() { super.init() }

    private static func activeKeyWindow() -> UIWindow? {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows
            .first(where: { $0.isKeyWindow })
            ?? UIApplication.shared.connectedScenes
                .compactMap { $0 as? UIWindowScene }
                .flatMap(\.windows)
                .first(where: { $0.isKeyWindow })
    }

    private static func shouldInjectCustomJSAtDocumentStart(_ js: String) -> Bool {
        let earlyHookTokens = [
            "window.fetch", "XMLHttpRequest", "createObjectURL", "crypto.subtle",
            "MediaSource", "Object.defineProperty"
        ]
        return earlyHookTokens.contains { js.contains($0) }
    }

    private static func scoreCandidate(_ res: SniffResult) -> Int {
        if let m3u8 = res.inlineM3U8, m3u8.contains("#EXTM3U") { return 100 }
        let low = res.streamURL.lowercased()
        if low.contains(".m3u8") { return 80 }
        if low.contains(".mp4") || low.contains(".mkv") { return 60 }
        return 40
    }

    private func finishSyncingCookies(with result: SniffResult?, expectedToken: UInt64) {
        guard expectedToken == sniffToken, continuation != nil else { return }
        guard let result, let wv = activeWebView else {
            finish(with: result, expectedToken: expectedToken)
            return
        }
        guard !isResolvingCookies else { return }
        isResolvingCookies = true
        challengeAbortTask?.cancel()
        challengeAbortTask = nil
        let store = wv.configuration.websiteDataStore.httpCookieStore
        Task { @MainActor [weak self] in
            let cookies = await store.allCookies()
            guard let self, expectedToken == self.sniffToken else { return }
            for c in cookies {
                HTTPCookieStorage.shared.setCookie(c)
            }
            var updated = result
            let targetStr = !result.streamURL.isEmpty ? result.streamURL : (result.baseURL ?? self.activeReferer ?? "")
            if let targetURL = URL(string: targetStr),
               let host = targetURL.host?.lowercased() {
                let matching = cookies.filter { c in
                    let dom = c.domain.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                    return !dom.isEmpty && (host == dom || host.hasSuffix(".\(dom)"))
                }
                if !matching.isEmpty,
                   !updated.headers.keys.contains(where: { $0.lowercased() == "cookie" }) {
                    updated.headers["Cookie"] = matching.map { "\($0.name)=\($0.value)" }.joined(separator: "; ")
                }
            }
            self.finish(with: updated, expectedToken: expectedToken)
        }
    }

    private func finish(with result: SniffResult?, expectedToken: UInt64? = nil) {
        if let expectedToken, expectedToken != sniffToken { return }
        passiveGraceTask?.cancel()
        passiveGraceTask = nil
        challengeAbortTask?.cancel()
        challengeAbortTask = nil
        pendingPassiveCandidate = nil
        hasBridgeCustomJS = false
        isResolvingCookies = false
        if let wv = activeWebView {
            wv.navigationDelegate = nil
            wv.uiDelegate = nil
            wv.stopLoading()
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vaxMediaHit")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vaxM3U8Hit")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "vaxLocalFetch")
            wv.configuration.userContentController.removeAllUserScripts()
            wv.configuration.userContentController.removeAllContentRuleLists()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
            activeWebView = nil
        }
        activeReferer = nil
        activeUserAgent = nil
        let cont = continuation
        continuation = nil
        cont?.resume(returning: result)
    }

    func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for navigationAction: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
        return nil
    }

    func webView(_ webView: WKWebView, decidePolicyFor navigationAction: WKNavigationAction, decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        if let u = navigationAction.request.url?.absoluteString.lowercased() {
            if u.contains("doubleclick.net") || u.contains("googlesyndication") || u.contains("popads") || u.contains("popcash") || u.contains("adsterra") || u.contains("exoclick") {
                decisionHandler(.cancel)
                return
            }
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        let code = (error as NSError).code
        if code == NSURLErrorCancelled { return }
        if let fallback = pendingPassiveCandidate {
            finishSyncingCookies(with: fallback, expectedToken: sniffToken)
        } else {
            lastSniffSawDeadOrChallengedPage = true
            finish(with: nil, expectedToken: sniffToken)
        }
    }

    private static func isStaticWAFBlock(html: String, title: String) -> Bool {
        let lowTitle = title.lowercased()
        let lowHTML = html.prefix(8_000).lowercased()
        return lowTitle.contains("attention required!")
            || lowTitle.contains("attention required")
            || lowTitle.contains("access denied")
            || lowHTML.contains("sorry, you have been blocked")
            || lowHTML.contains("you have been blocked")
            || (lowHTML.contains("attention required!") && lowHTML.contains("cloudflare"))
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        let expected = sniffToken
        Task { @MainActor [weak self, weak webView] in
            guard let self, let wv = webView, expected == self.sniffToken, !self.isResolvingCookies else { return }
            let title = (try? await wv.evaluateJavaScript("document.title || ''") as? String) ?? ""
            let html = (try? await wv.evaluateJavaScript("document.documentElement ? document.documentElement.outerHTML.slice(0, 8000) : ''") as? String) ?? ""
            guard expected == self.sniffToken, !self.isResolvingCookies else { return }
            let isStaticBlock = Self.isStaticWAFBlock(html: html, title: title)
            let isInteractive = !isStaticBlock && HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: html, title: title)
            if isStaticBlock || isInteractive {
                self.lastSniffSawDeadOrChallengedPage = true
                if isStaticBlock {
                    self.lastSniffSawStaticWAFBlock = true
                    self.lastSniffSawInteractiveChallenge = false
                } else {
                    self.lastSniffSawInteractiveChallenge = true
                }
                if let host = wv.url?.host?.lowercased(), !WebViewCookieBridge.shouldSkipStaticRegistry(forHost: host) {
                    VaxUpstreamEngine.recordAuthChallenge(
                        host: host,
                        statusCode: 403,
                        loginURL: nil,
                        message: isStaticBlock
                            ? "Máy chủ chặn truy cập tự động (WAF HTTP 403)."
                            : "Trình phát yêu cầu xác minh truy cập trình duyệt."
                    )
                }
                if isStaticBlock {
                    self.challengeAbortTask?.cancel()
                    self.challengeAbortTask = nil
                    if let fallback = self.pendingPassiveCandidate {
                        self.finishSyncingCookies(with: fallback, expectedToken: expected)
                    } else {
                        self.finish(with: nil, expectedToken: expected)
                    }
                } else if self.challengeAbortTask == nil {
                    self.challengeAbortTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 2_000_000_000)
                        guard let self, !Task.isCancelled, expected == self.sniffToken, !self.isResolvingCookies else { return }
                        if let fallback = self.pendingPassiveCandidate {
                            self.finishSyncingCookies(with: fallback, expectedToken: expected)
                        } else {
                            self.finish(with: nil, expectedToken: expected)
                        }
                    }
                }
            } else if self.challengeAbortTask != nil {
                // Auto-pass challenge resolved to the actual player page — cancel the grace abort.
                self.challengeAbortTask?.cancel()
                self.challengeAbortTask = nil
                self.lastSniffSawDeadOrChallengedPage = false
                self.lastSniffSawStaticWAFBlock = false
                self.lastSniffSawInteractiveChallenge = false
            }
        }
    }

    private(set) var lastSniffSawDeadOrChallengedPage: Bool = false
    private(set) var lastSniffSawStaticWAFBlock: Bool = false
    private(set) var lastSniffSawInteractiveChallenge: Bool = false

    private static var cachedSniffRuleList: WKContentRuleList?
    private static var didAttemptSniffRuleCompile = false
    private static let fastSniffRuleJSON = #"""
    [
      {"trigger":{"url-filter":".*","resource-type":["image","style-sheet","font"]},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*doubleclick\\.net/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*googlesyndication\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*google-analytics\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*googletagmanager\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*facebook\\.net/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*popads\\.net/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*popcash\\.net/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*adsterra\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*exoclick\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*juicyads\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*cloudflareinsights\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*mc\\.yandex\\.ru/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*hotjar\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*histats\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*acscdn\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*onclickperformance\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*adtng\\.com/"},"action":{"type":"block"}},
      {"trigger":{"url-filter":"^https?://[^/]*trafficjunky\\.net/"},"action":{"type":"block"}}
    ]
    """#

    private static func ensureFastSniffRuleList() async -> WKContentRuleList? {
        if let cachedSniffRuleList { return cachedSniffRuleList }
        guard !didAttemptSniffRuleCompile else { return nil }
        didAttemptSniffRuleCompile = true
        let compiled: WKContentRuleList? = await withCheckedContinuation { cont in
            WKContentRuleListStore.default().compileContentRuleList(
                forIdentifier: "meine.vax.sniffer.fast.v555.r2",
                encodedContentRuleList: fastSniffRuleJSON
            ) { list, _ in
                cont.resume(returning: list)
            }
        }
        cachedSniffRuleList = compiled
        return compiled
    }

    func sniff(
        embedURL: URL,
        headers: [String: String],
        customJS: String? = nil,
        timeoutSeconds: Double = 6.0
    ) async -> (streamURL: String, headers: [String: String])? {
        finish(with: nil)
        lastSniffSawDeadOrChallengedPage = false
        lastSniffSawStaticWAFBlock = false
        lastSniffSawInteractiveChallenge = false
        sniffToken &+= 1
        let myToken = sniffToken
        let trimmedCustomJS = customJS?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCustomJS = (trimmedCustomJS?.isEmpty == false) ? trimmedCustomJS : nil
        let usesBridge = effectiveCustomJS?.contains("SnifferBridge") == true
        let hasTurnstileHint = effectiveCustomJS?.range(of: "turnstile", options: .caseInsensitive) != nil
        let effectiveTimeout = (usesBridge || hasTurnstileHint)
            ? min(max(timeoutSeconds, 6.0), 9.0)
            : min(max(timeoutSeconds, 4.0), 9.0)
        self.hasBridgeCustomJS = usesBridge

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = true
        cfg.mediaTypesRequiringUserActionForPlayback = []
        if let ruleList = await Self.ensureFastSniffRuleList() {
            cfg.userContentController.add(ruleList)
        }
        guard myToken == sniffToken else { return nil }

        let hookJS = """
        (function(){
          var authSent = false;
          var seenPassive = {};
          var vaxFetchCbs = {};
          var vaxFetchSeq = 0;
          window.__vaxResolveLocalFetch = function(id, status, body, headersJson) {
            var cb = vaxFetchCbs[id];
            if (!cb) return;
            delete vaxFetchCbs[id];
            try {
              var hObj = headersJson ? JSON.parse(headersJson) : {};
              var resp = new Response(body || '', { status: status || 200, headers: hObj });
              cb.resolve(resp);
            } catch(e) {
              cb.resolve({ ok: (status >= 200 && status < 300), status: status || 0, text: function(){ return Promise.resolve(body || ''); }, json: function(){ return Promise.resolve(JSON.parse(body || '{}')); } });
            }
          };
          function cleanURL(u) {
            if (!u || typeof u !== 'string') return '';
            var s = u.replace(/\\\\\\//g, '/').trim();
            if (s.indexOf('//') === 0) s = 'https:' + s;
            return /^https?:\\/\\//i.test(s) ? s : '';
          }
          function isAdOrNoise(low) {
            return low.indexOf('doubleclick') >= 0
              || low.indexOf('googlesyndication') >= 0
              || low.indexOf('google-analytics') >= 0
              || low.indexOf('favicon') >= 0
              || low.indexOf('/manifest.json') >= 0
              || low.indexOf('manifest.webmanifest') >= 0;
          }
          function postURL(u, hdrsJson, isAuthoritative) {
            if (authSent) return;
            var s = cleanURL(u);
            if (!s) return;
            var low = s.toLowerCase();
            if (isAdOrNoise(low)) return;
            if (!isAuthoritative) {
              if (low.indexOf('blankvd.mp4') >= 0 || low.indexOf('example.com') >= 0 || /^https?:\\/\\/(www\\.)?google\\.com(\\/|$)/i.test(low)) return;
              if (seenPassive[s]) return;
              seenPassive[s] = true;
            } else {
              authSent = true;
            }
            try {
              window.webkit.messageHandlers.vaxMediaHit.postMessage({
                url: s,
                headersJson: hdrsJson || '',
                authoritative: !!isAuthoritative
              });
            } catch(e) {}
          }
          function postInlineM3U8(m3u8Text, baseUrl, hdrsJson, isAuthoritative) {
            if (authSent || !m3u8Text || String(m3u8Text).indexOf('#EXTM3U') < 0) return;
            if (isAuthoritative) authSent = true;
            try {
              window.webkit.messageHandlers.vaxM3U8Hit.postMessage({
                m3u8: String(m3u8Text),
                baseUrl: String(baseUrl || (window.location ? window.location.href : '')),
                headersJson: hdrsJson || '',
                authoritative: !!isAuthoritative
              });
            } catch(e) {}
          }
          function check(u) {
            if (authSent || !u || typeof u !== 'string') return;
            var s = cleanURL(u);
            if (!s) return;
            var low = s.toLowerCase();
            if (isAdOrNoise(low)) return;
            var noFrag = low.split('#')[0];
            if (/\\.(m3u8|mp4|mkv|mpd)(\\?|$)/i.test(noFrag)
                || noFrag.indexOf('/master.m3u8') >= 0
                || noFrag.indexOf('playlist.m3u8') >= 0
                || /\\/manifest\\.(m3u8|mpd)(\\?|$)/i.test(noFrag)
                || noFrag.indexOf('videoplayback') >= 0
                || noFrag.indexOf('mime=video') >= 0) {
              postURL(s, '', false);
            }
          }
          window.SnifferBridge = {
            play: function(url, hdrs) {
              var hs = (typeof hdrs === 'string') ? hdrs : (hdrs ? JSON.stringify(hdrs) : '');
              postURL(String(url || ''), hs, true);
            },
            playM3u8Content: function(m3u8Text, baseOrHdrs, hdrs) {
              if (authSent || !m3u8Text) return;
              var baseUrl = '';
              var hdrVal = hdrs;
              if (arguments.length === 2 || (typeof baseOrHdrs === 'object' && baseOrHdrs !== null) || (typeof baseOrHdrs === 'string' && baseOrHdrs.trim().charAt(0) === '{')) {
                hdrVal = baseOrHdrs;
                baseUrl = String(window.location ? window.location.href : '');
              } else {
                baseUrl = String(baseOrHdrs || (window.location ? window.location.href : ''));
              }
              var hs = (typeof hdrVal === 'string') ? hdrVal : (hdrVal ? JSON.stringify(hdrVal) : '');
              postInlineM3U8(m3u8Text, baseUrl, hs, true);
            },
            log: function() {},
            toast: function() {}
          };
          try {
            var origCreateObjURL = URL.createObjectURL;
            if (origCreateObjURL) {
              URL.createObjectURL = function(obj) {
                try {
                  if (obj && typeof Blob !== 'undefined' && obj instanceof Blob && obj.size > 20 && obj.size < 2097152) {
                    var t = String(obj.type || '').toLowerCase();
                    if (!t || t.indexOf('mpegurl') >= 0 || t.indexOf('text') >= 0 || t.indexOf('octet') >= 0) {
                      var fr = new FileReader();
                      fr.onload = function() {
                        try {
                          var txt = String(fr.result || '');
                          if (txt.trim().indexOf('#EXTM3U') === 0) {
                            postInlineM3U8(txt, window.location ? window.location.href : '', '', false);
                          }
                        } catch(e) {}
                      };
                      fr.readAsText(obj);
                    }
                  }
                } catch(e) {}
                return origCreateObjURL.apply(this, arguments);
              };
            }
          } catch(e) {}
          try {
            var origPlay = HTMLMediaElement.prototype.play;
            HTMLMediaElement.prototype.play = function() {
              try { this.muted = true; this.defaultMuted = true; this.volume = 0; } catch(e) {}
              try { if (this.currentSrc) check(this.currentSrc); if (this.src) check(this.src); } catch(e) {}
              return origPlay.apply(this, arguments);
            };
          } catch(e) {}
          try {
            var DummyAC = function() { this.state = 'suspended'; this.destination = {}; };
            DummyAC.prototype.resume = function() { return Promise.resolve(); };
            DummyAC.prototype.suspend = function() { return Promise.resolve(); };
            DummyAC.prototype.close = function() { return Promise.resolve(); };
            DummyAC.prototype.createGain = function() { return { gain: { value: 0 }, connect: function(){} }; };
            window.AudioContext = DummyAC;
            window.webkitAudioContext = DummyAC;
          } catch(e) {}
          document.addEventListener('play', function(ev) {
            try { if (ev.target) { ev.target.muted = true; ev.target.volume = 0; check(ev.target.currentSrc || ev.target.src); } } catch(e) {}
          }, true);
          document.addEventListener('loadstart', function(ev) {
            try { if (ev.target) { ev.target.muted = true; ev.target.volume = 0; check(ev.target.currentSrc || ev.target.src); } } catch(e) {}
          }, true);
          try {
            var origFetch = window.fetch;
            window.fetch = function(input, init) {
              var u = typeof input === 'string' ? input : (input && input.url);
              if (u && typeof u === 'string' && u.toLowerCase().indexOf('vax.local/') >= 0) {
                return new Promise(function(resolve, reject) {
                  var id = 'vf_' + (++vaxFetchSeq);
                  vaxFetchCbs[id] = { resolve: resolve, reject: reject };
                  var method = (init && init.method) ? String(init.method) : 'GET';
                  var hdrs = (init && init.headers) ? init.headers : {};
                  var body = (init && init.body) ? String(init.body) : '';
                  try {
                    window.webkit.messageHandlers.vaxLocalFetch.postMessage({
                      id: id, url: u, method: method, headers: hdrs, body: body
                    });
                  } catch(e) { reject(e); }
                });
              }
              try { check(u); } catch(e) {}
              var p = origFetch.apply(this, arguments);
              try {
                if (p && typeof p.then === 'function' && !authSent) {
                  p.then(function(resp) {
                    try {
                      if (!resp || authSent) return;
                      var ct = (resp.headers && resp.headers.get) ? String(resp.headers.get('content-type') || '').toLowerCase() : '';
                      if (ct.indexOf('mpegurl') >= 0) {
                        postURL(resp.url || u, '', false);
                      } else if (resp.clone && ct.indexOf('video/') < 0 && ct.indexOf('audio/') < 0 && ct.indexOf('image/') < 0) {
                        var cl = parseInt((resp.headers && resp.headers.get && resp.headers.get('content-length')) || '0', 10);
                        if (!cl || cl < 524288) {
                          resp.clone().text().then(function(txt) {
                            if (!authSent && typeof txt === 'string' && txt.length > 20 && txt.trim().indexOf('#EXTM3U') === 0) {
                              postURL(resp.url || u, '', false);
                            }
                          }).catch(function(){});
                        }
                      }
                    } catch(e) {}
                  }).catch(function(){});
                }
              } catch(e) {}
              return p;
            };
          } catch(e) {}
          try {
            var origOpen = XMLHttpRequest.prototype.open;
            XMLHttpRequest.prototype.open = function(m, u) {
              try { this.__vaxUrl = u; check(u); } catch(e) {}
              return origOpen.apply(this, arguments);
            };
            var origSend = XMLHttpRequest.prototype.send;
            XMLHttpRequest.prototype.send = function() {
              try {
                this.addEventListener('load', function() {
                  try {
                    if (authSent) return;
                    var ct = String(this.getResponseHeader('content-type') || '').toLowerCase();
                    if (ct.indexOf('mpegurl') >= 0) {
                      postURL(this.responseURL || this.__vaxUrl, '', false);
                    } else if (typeof this.responseText === 'string' && this.responseText.length > 20 && this.responseText.trim().indexOf('#EXTM3U') === 0) {
                      postURL(this.responseURL || this.__vaxUrl, '', false);
                    }
                  } catch(e) {}
                });
              } catch(e) {}
              return origSend.apply(this, arguments);
            };
          } catch(e) {}
          try {
            var desc = Object.getOwnPropertyDescriptor(HTMLMediaElement.prototype, 'src');
            if (desc && desc.set) {
              Object.defineProperty(HTMLMediaElement.prototype, 'src', {
                get: desc.get,
                set: function(v) {
                  try { this.muted = true; this.defaultMuted = true; this.volume = 0; check(v); } catch(e) {}
                  return desc.set.call(this, v);
                },
                configurable: true
              });
            }
          } catch(e) {}
          var autoClicked = false;
          setInterval(function() {
            try {
              var els = document.querySelectorAll('video, audio, source');
              for (var i = 0; i < els.length; i++) {
                if ('muted' in els[i]) { els[i].muted = true; els[i].volume = 0; }
                if (els[i].currentSrc) check(els[i].currentSrc);
                if (els[i].src) check(els[i].src);
              }
              var res = performance.getEntriesByType('resource') || [];
              for (var j = 0; j < res.length; j++) check(res[j].name);
              if (!authSent && !autoClicked && document.readyState !== 'loading') {
                var btn = document.querySelector('.jw-display-icon-container, .vjs-big-play-button, .plyr__control--overlaid, .play-btn, button[aria-label*="Play" i], #play-btn');
                if (btn && typeof btn.click === 'function') {
                  autoClicked = true;
                  try { btn.click(); } catch(e) {}
                }
              }
            } catch(e) {}
          }, 120);
        })();
        """
        cfg.userContentController.addUserScript(WKUserScript(source: hookJS, injectionTime: .atDocumentStart, forMainFrameOnly: false))
        if let effectiveCustomJS {
            let wrappedCustom = "try { \(effectiveCustomJS)\n } catch(e) { try { SnifferBridge.log(String(e)); } catch(_) {} }"
            let injectAt: WKUserScriptInjectionTime = Self.shouldInjectCustomJSAtDocumentStart(effectiveCustomJS)
                ? .atDocumentStart
                : .atDocumentEnd
            cfg.userContentController.addUserScript(WKUserScript(source: wrappedCustom, injectionTime: injectAt, forMainFrameOnly: false))
        }
        let weakHandler = VaxWeakScriptMessageHandler(target: self)
        cfg.userContentController.add(weakHandler, name: "vaxMediaHit")
        cfg.userContentController.add(weakHandler, name: "vaxM3U8Hit")
        cfg.userContentController.add(weakHandler, name: "vaxLocalFetch")

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 375, height: 667), configuration: cfg)
        MeineSecurityHardening.hardenWebView(wv)
        let ua = headers.first(where: { $0.key.lowercased() == "user-agent" })?.value ?? LiveMangaSourceEngine.browserUA
        wv.customUserAgent = ua
        wv.navigationDelegate = self
        wv.uiDelegate = self
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        wv.accessibilityElementsHidden = true
        wv.clipsToBounds = true
        if let win = Self.activeKeyWindow() {
            win.insertSubview(wv, at: 0)
        }
        self.activeWebView = wv
        self.activeReferer = headers.first(where: { $0.key.lowercased() == "referer" })?.value ?? embedURL.absoluteString
        self.activeUserAgent = ua

        var req = URLRequest(url: embedURL)
        req.timeoutInterval = effectiveTimeout
        for (k, v) in headers where !k.isEmpty && !v.isEmpty && k.lowercased() != "custom-js" && k.lowercased() != "sniffer" {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let rawRes: SniffResult? = await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                self.continuation = cont
                wv.load(req)
                Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(max(2.0, effectiveTimeout) * 1_000_000_000))
                    guard let self, myToken == self.sniffToken else { return }
                    if let fallback = self.pendingPassiveCandidate {
                        self.finishSyncingCookies(with: fallback, expectedToken: myToken)
                    } else {
                        self.finish(with: nil, expectedToken: myToken)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(with: nil, expectedToken: myToken)
            }
        }

        guard let rawRes else { return nil }
        if let inlineM3U8 = rawRes.inlineM3U8, inlineM3U8.contains("#EXTM3U") {
            let base = rawRes.baseURL.flatMap(URL.init(string:)) ?? embedURL
            if let inlineURL = MeineHLSResourceLoader.shared.registerInlinePlaylist(inlineM3U8, baseURL: base, headers: rawRes.headers) {
                return (inlineURL.absoluteString, rawRes.headers)
            }
            return nil
        }
        let unwrapped = VaxHTTPReqSpec.parsePipeSpec(rawRes.streamURL)
        guard !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.url) else { return nil }
        var merged = rawRes.headers
        for (k, v) in unwrapped.headers where !v.isEmpty {
            let lk = k.lowercased()
            if let existing = merged.keys.first(where: { $0.lowercased() == lk }) { merged.removeValue(forKey: existing) }
            merged[k] = v
        }
        return unwrapped.url.isEmpty ? nil : (unwrapped.url, merged)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        let currentToken = sniffToken

        if message.name == "vaxLocalFetch", let dict = message.body as? [String: Any],
           let reqID = dict["id"] as? String, let rawURL = dict["url"] as? String {
            let method = (dict["method"] as? String) ?? "GET"
            let rawHdrs = dict["headers"] as? [String: Any]
            let bodyStr = dict["body"] as? String
            var opts: [String: Any] = ["method": method]
            if let rawHdrs { opts["headers"] = rawHdrs }
            if let bodyStr, !bodyStr.isEmpty { opts["body"] = bodyStr }
            let spec = VaxHTTPReqSpec(url: rawURL, options: opts)
            Task.detached(priority: .userInitiated) { [weak self] in
                let res = VaxJSRuntime.shared.performSyncHTTP(spec: spec)
                let bodyJSON = (try? JSONEncoder().encode(res.body)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"\""
                let hdrJSON = (try? JSONSerialization.data(withJSONObject: res.headers)).flatMap { String(data: $0, encoding: .utf8) } ?? "{}"
                let hdrEsc = (try? JSONEncoder().encode(hdrJSON)).flatMap { String(data: $0, encoding: .utf8) } ?? "\"{}\""
                let js = "window.__vaxResolveLocalFetch && window.__vaxResolveLocalFetch(\"\(reqID)\", \(res.statusCode), \(bodyJSON), \(hdrEsc));"
                await MainActor.run {
                    guard let self, self.sniffToken == currentToken else { return }
                    self.activeWebView?.evaluateJavaScript(js, completionHandler: nil)
                }
            }
            return
        }

        let frameURL = message.frameInfo.request.url
        let effectiveRef: String? = {
            if let fURL = frameURL,
               let scheme = fURL.scheme?.lowercased(), (scheme == "http" || scheme == "https"),
               let host = fURL.host, !host.isEmpty,
               host.lowercased() != "about" {
                return fURL.absoluteString
            }
            return activeReferer
        }()
        var hdrs: [String: String] = ["User-Agent": activeUserAgent ?? LiveMangaSourceEngine.browserUA]
        if let ref = effectiveRef, !ref.isEmpty {
            hdrs["Referer"] = ref
            if let refURL = URL(string: ref), let scheme = refURL.scheme, let host = refURL.host {
                hdrs["Origin"] = "\(scheme)://\(host)"
            }
        }
        func setHeaderCI(_ k: String, _ v: String) {
            let lk = k.lowercased()
            if let existing = hdrs.keys.first(where: { $0.lowercased() == lk }) { hdrs.removeValue(forKey: existing) }
            hdrs[k] = v
        }
        func mergeHeadersPayload(_ raw: String?) {
            guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return }
            let low = trimmed.lowercased()
            if low.hasPrefix("http://") || low.hasPrefix("https://") {
                setHeaderCI("Referer", trimmed)
                if let u = URL(string: trimmed), let scheme = u.scheme, let host = u.host {
                    setHeaderCI("Origin", "\(scheme)://\(host)")
                }
                return
            }
            if let d = trimmed.data(using: .utf8),
               let obj = JSONValue.decodeFast(from: d)?.object {
                for (k, v) in obj where k.lowercased() != "custom-js" && k.lowercased() != "sniffer" {
                    if let s = v.stringified, !s.isEmpty { setHeaderCI(k, s) }
                }
            }
        }

        if message.name == "vaxM3U8Hit", let dict = message.body as? [String: Any],
           let m3u8 = dict["m3u8"] as? String, !m3u8.isEmpty {
            mergeHeadersPayload(dict["headersJson"] as? String)
            let isAuth = (dict["authoritative"] as? Bool) ?? true
            let res = SniffResult(streamURL: "", headers: hdrs, inlineM3U8: m3u8, baseURL: dict["baseUrl"] as? String)
            if isAuth || !hasBridgeCustomJS {
                finishSyncingCookies(with: res, expectedToken: currentToken)
            } else {
                pendingPassiveCandidate = res
            }
            return
        }

        if message.name == "vaxMediaHit" {
            let found: String
            let isAuthoritative: Bool
            if let dict = message.body as? [String: Any], let u = dict["url"] as? String, !u.isEmpty {
                found = u
                isAuthoritative = (dict["authoritative"] as? Bool) ?? false
                mergeHeadersPayload(dict["headersJson"] as? String)
            } else if let u = message.body as? String, !u.isEmpty {
                found = u
                isAuthoritative = false
            } else {
                return
            }

            if LiveMangaSourceEngine.isBlockedSentinelStreamURL(found) {
                if isAuthoritative {
                    if let fallback = pendingPassiveCandidate {
                        finishSyncingCookies(with: fallback, expectedToken: currentToken)
                    } else {
                        finish(with: nil, expectedToken: currentToken)
                    }
                }
                return
            }

            let candidate = SniffResult(streamURL: found, headers: hdrs, inlineM3U8: nil, baseURL: nil)
            if isAuthoritative || !hasBridgeCustomJS {
                finishSyncingCookies(with: candidate, expectedToken: currentToken)
            } else {
                if let existing = pendingPassiveCandidate {
                    if Self.scoreCandidate(candidate) > Self.scoreCandidate(existing) {
                        pendingPassiveCandidate = candidate
                    }
                } else {
                    pendingPassiveCandidate = candidate
                }
                if passiveGraceTask == nil {
                    passiveGraceTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: 550_000_000)
                        guard let self, currentToken == self.sniffToken, let best = self.pendingPassiveCandidate else { return }
                        self.finishSyncingCookies(with: best, expectedToken: currentToken)
                    }
                }
            }
        }
    }
}

/// Separate media-disabled `WKWebView` extractor strictly for Novel `isEmbed` + `readerElement` pages
/// so novel ads NEVER touch `AVAudioSession` or collide with video sniffing.
@MainActor
private final class VaxNovelWebViewExtractor: NSObject, WKNavigationDelegate {
    static let shared = VaxNovelWebViewExtractor()

    private var activeWebView: WKWebView?
    private var continuation: CheckedContinuation<String?, Never>?
    private var pollingTask: Task<Void, Never>?
    private var targetSelector: String = ""
    private var token: UInt64 = 0
    private var activeTokenFinished: Bool = false

    private override init() { super.init() }

    private func finish(with html: String?, expectedToken: UInt64? = nil) {
        if let expectedToken, expectedToken != token { return }
        activeTokenFinished = true
        pollingTask?.cancel()
        pollingTask = nil
        if let wv = activeWebView {
            wv.navigationDelegate = nil
            wv.stopLoading()
            wv.loadHTMLString("", baseURL: nil)
            wv.removeFromSuperview()
            activeWebView = nil
        }
        let cont = continuation
        continuation = nil
        cont?.resume(returning: html)
    }

    func extractReaderHTML(url: URL, selector: String, headers: [String: String], timeoutSeconds: Double = 9.0) async -> String? {
        finish(with: nil)
        token &+= 1
        let myToken = token
        activeTokenFinished = false
        targetSelector = selector

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .default()
        cfg.allowsInlineMediaPlayback = false
        cfg.mediaTypesRequiringUserActionForPlayback = .all

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 640), configuration: cfg)
        MeineSecurityHardening.hardenWebView(wv)
        wv.customUserAgent = headers["User-Agent"] ?? LiveMangaSourceEngine.browserUA
        wv.navigationDelegate = self
        wv.alpha = 0.01
        wv.isUserInteractionEnabled = false
        if let win = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: { $0.isKeyWindow }) {
            win.insertSubview(wv, at: 0)
        }
        activeWebView = wv

        var req = URLRequest(url: url)
        req.timeoutInterval = timeoutSeconds
        for (k, v) in headers where !k.isEmpty && !v.isEmpty {
            req.setValue(v, forHTTPHeaderField: k)
        }

        let safeSel = targetSelector
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        let probeJS = """
        (function(){
          var title = document.title || '';
          var sel = '\(safeSel)';
          var el = sel ? document.querySelector(sel) : null;
          if (!el) el = document.querySelector('#chapter-c, .chapter-c, .reading-content, .chapter-content, article');
          if (!el) return [title, ''];
          var clone = el.cloneNode(true);
          clone.querySelectorAll('script, style, ins, .ads, .adsbygoogle, iframe').forEach(function(n){ n.remove(); });
          return [title, clone.innerHTML || clone.textContent || ''];
        })();
        """

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                guard !Task.isCancelled, self.token == myToken, !self.activeTokenFinished else {
                    self.finish(with: nil, expectedToken: myToken)
                    cont.resume(returning: nil)
                    return
                }
                self.continuation = cont
                wv.load(req)
                self.pollingTask = Task { @MainActor [weak self] in
                    let deadline = Date().addingTimeInterval(max(3.5, timeoutSeconds))
                    while Date() < deadline && !Task.isCancelled {
                        try? await Task.compatSleep(milliseconds: 350)
                        guard let self, self.token == myToken, !self.activeTokenFinished else { return }
                        guard let currentWV = self.activeWebView else {
                            self.finish(with: nil, expectedToken: myToken)
                            return
                        }
                        if let arr = (try? await currentWV.evaluateJavaScript(probeJS)) as? [Any], arr.count >= 2 {
                            let pageTitle = (arr[0] as? String) ?? ""
                            let extracted = ((arr[1] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            if !extracted.isEmpty && !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: extracted, title: pageTitle) {
                                if let host = currentWV.url?.host {
                                    await WebViewCookieBridge.syncFromWebView(for: host)
                                }
                                self.finish(with: extracted, expectedToken: myToken)
                                return
                            }
                        }
                    }
                    self?.finish(with: nil, expectedToken: myToken)
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                self?.finish(with: nil, expectedToken: myToken)
            }
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        // Polling loop in `extractReaderHTML` handles multi-hop Cloudflare JS redirects cleanly without premature nil finish.
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === activeWebView else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        finish(with: nil, expectedToken: token)
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === activeWebView else { return }
        if (error as NSError).code == NSURLErrorCancelled { return }
        finish(with: nil, expectedToken: token)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        guard webView === activeWebView else { return }
        finish(with: nil, expectedToken: token)
    }
}

// MARK: - Native In-Process AbyssPlayer / Hydrax Stream Engine (AES-256-CTR + Sora Chunked MP4 + Direct-Path 64KB Decrypt)

final class AbyssHydraxStreamEngine: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let shared = AbyssHydraxStreamEngine()
    static let customScheme = "meine-abyss"

    let loaderQueue = DispatchQueue(label: "app.meine.abyss.loader", qos: .userInitiated)

    private static let desktopUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"
    private static let abyssReferer = "https://player.abyssplayer.com/"
    private static let abyssOrigin = "https://player.abyssplayer.com"
    private static let directEncryptedHeaderBytes: Int64 = 65_536
    private static let soraDefaultChunkSize: Int64 = 2_097_152

    private static let abyssHosts: [String] = [
        "abyssplayer.com",
        "abysscdn.com",
        "abyss.to",
        "playhydrax.com",
        "hydrax.net",
        "hydrax.to",
        "hydrax.com",
        "hydrax.is",
        "hydrax.cc",
        "short.icu",
        "short.ink"
    ]

    private struct SoraCandidate: Sendable {
        let resID: Int
        let size: Int64
        let md5ID: Int64
        let domains: [String]
        let chunkSize: Int64
    }

    private struct DirectCandidate: Sendable {
        let resID: Int
        let size: Int64
        let url: URL
        let filename: String
    }

    private enum SessionMode: Sendable {
        case sora(SoraCandidate)
        case direct(DirectCandidate, encryptedPrefix: Bool)
    }

    private final class SoraProgressiveChunk: @unchecked Sendable {
        private let lock = NSLock()
        private var buffer = Data()
        private var isFinished = false
        private var succeeded = false
        private var httpOK = false
        private var dataTask: URLSessionDataTask?
        private var waiters: [UUID: CheckedContinuation<Void, Never>] = [:]

        func setHTTPStatusOK(_ ok: Bool) {
            lock.withLock { httpOK = ok }
        }

        func isHTTPStatusOK() -> Bool {
            lock.withLock { httpOK }
        }

        func setTask(_ task: URLSessionDataTask?) {
            let shouldCancelNow: Bool = lock.withLock {
                if isFinished { return true }
                dataTask = task
                return false
            }
            if shouldCancelNow {
                task?.cancel()
            }
        }

        func append(_ chunk: Data) {
            guard !chunk.isEmpty else { return }
            let toResume: [CheckedContinuation<Void, Never>] = lock.withLock {
                guard !isFinished else { return [] }
                buffer.append(chunk)
                let list = Array(waiters.values)
                waiters.removeAll()
                return list
            }
            for cont in toResume { cont.resume() }
        }

        func finish(success: Bool) -> Data? {
            let (full, toResume): (Data?, [CheckedContinuation<Void, Never>]) = lock.withLock {
                guard !isFinished else { return (nil, []) }
                isFinished = true
                succeeded = success
                dataTask = nil
                let list = Array(waiters.values)
                waiters.removeAll()
                return (success ? buffer : nil, list)
            }
            for cont in toResume { cont.resume() }
            return full
        }

        func cancel() {
            let (taskToCancel, toResume): (URLSessionDataTask?, [CheckedContinuation<Void, Never>]) = lock.withLock {
                let t = dataTask
                dataTask = nil
                if !isFinished {
                    isFinished = true
                    succeeded = false
                }
                let list = Array(waiters.values)
                waiters.removeAll()
                return (t, list)
            }
            taskToCancel?.cancel()
            for cont in toResume { cont.resume() }
        }

        func currentStatus() -> (count: Int, isFinished: Bool, succeeded: Bool) {
            lock.withLock { (buffer.count, isFinished, succeeded) }
        }

        func headData(maxBytes: Int) -> Data {
            lock.withLock {
                let n = min(buffer.count, maxBytes)
                return n > 0 ? buffer.subdata(in: 0..<n) : Data()
            }
        }

        func slice(from offset: Int, maxCount: Int) -> (data: Data, isFinished: Bool, succeeded: Bool) {
            lock.withLock {
                if offset < buffer.count && maxCount > 0 {
                    let end = min(buffer.count, offset + maxCount)
                    return (buffer.subdata(in: offset..<end), isFinished, succeeded)
                }
                return (Data(), isFinished, succeeded)
            }
        }

        func finalDataIfSucceeded() -> Data? {
            lock.withLock { (isFinished && succeeded) ? buffer : nil }
        }

        func waitForMoreData(after knownCount: Int) async {
            let waiterID = UUID()
            await withTaskCancellationHandler {
                await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
                    let shouldResumeNow: Bool = lock.withLock {
                        if buffer.count > knownCount || isFinished || Task.isCancelled {
                            return true
                        }
                        waiters[waiterID] = cont
                        return false
                    }
                    if shouldResumeNow {
                        cont.resume()
                    }
                }
            } onCancel: {
                let cont: CheckedContinuation<Void, Never>? = lock.withLock {
                    waiters.removeValue(forKey: waiterID)
                }
                cont?.resume()
            }
        }
    }

    private final class WeakSessionBox: @unchecked Sendable {
        private let lock = NSLock()
        private weak var value: Session?

        func get() -> Session? {
            lock.withLock { value }
        }

        func set(_ session: Session?) {
            lock.withLock { value = session }
        }
    }

    private final class StreamTaskDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        struct Callbacks: Sendable {
            let onResponse: @Sendable (Int) -> URLSession.ResponseDisposition
            let onData: @Sendable (Data) -> Void
            let onComplete: @Sendable (Error?) -> Void
        }

        private let lock = NSLock()
        private var handlers: [Int: Callbacks] = [:]

        func register(taskID: Int, callbacks: Callbacks) {
            lock.withLock { handlers[taskID] = callbacks }
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let cb = lock.withLock { handlers[dataTask.taskIdentifier] }
            let disp = cb?.onResponse(status) ?? .cancel
            completionHandler(disp)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let cb = lock.withLock { handlers[dataTask.taskIdentifier] }
            cb?.onData(data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let cb = lock.withLock { handlers.removeValue(forKey: task.taskIdentifier) }
            cb?.onComplete(error)
        }
    }

    private final class Session: @unchecked Sendable {
        let token: String
        let slug: String
        let mode: SessionMode
        let totalSize: Int64
        let referer: String
        let origin: String
        let userAgent: String

        private let lock = NSLock()
        private var decryptedPrefix64K: Data?
        private var chunkCache: [Int: Data] = [:]
        private var chunkOrder: [Int] = []
        private var inFlightChunks: [Int: Task<Data?, Never>] = [:]
        private var inFlightProgressive: [Int: SoraProgressiveChunk] = [:]
        private var rangeCache: [Int64: Data] = [:]
        private var rangeOrder: [Int64] = []
        private let maxCachedChunks = 6
        private let maxCachedRanges = 4

        init(
            token: String,
            slug: String,
            mode: SessionMode,
            totalSize: Int64,
            referer: String,
            origin: String,
            userAgent: String,
            initialPrefix64K: Data? = nil,
            initialChunk0: Data? = nil,
            initialProgressiveChunk0: SoraProgressiveChunk? = nil
        ) {
            self.token = token
            self.slug = slug
            self.mode = mode
            self.totalSize = totalSize
            self.referer = referer
            self.origin = origin
            self.userAgent = userAgent
            self.decryptedPrefix64K = initialPrefix64K
            if let initialChunk0 {
                self.chunkCache[0] = initialChunk0
                self.chunkOrder = [0]
            } else if let initialProgressiveChunk0 {
                if let done = initialProgressiveChunk0.finalDataIfSucceeded() {
                    self.chunkCache[0] = done
                    self.chunkOrder = [0]
                } else {
                    self.inFlightProgressive[0] = initialProgressiveChunk0
                }
            }
        }

        func getPrefix64K() -> Data? {
            lock.withLock { decryptedPrefix64K }
        }

        func setPrefix64K(_ data: Data) {
            lock.withLock { decryptedPrefix64K = data }
        }

        func cachedChunk(_ part: Int) -> Data? {
            lock.withLock {
                guard let data = chunkCache[part] else { return nil }
                if let idx = chunkOrder.firstIndex(of: part) {
                    chunkOrder.remove(at: idx)
                    chunkOrder.append(part)
                }
                return data
            }
        }

        func storeChunk(_ part: Int, data: Data) {
            lock.withLock {
                chunkCache[part] = data
                if let idx = chunkOrder.firstIndex(of: part) {
                    chunkOrder.remove(at: idx)
                }
                chunkOrder.append(part)
                while chunkOrder.count > maxCachedChunks {
                    let evicted = chunkOrder.removeFirst()
                    chunkCache.removeValue(forKey: evicted)
                }
            }
        }

        func getOrCreateProgressiveChunk(_ part: Int) -> (chunk: SoraProgressiveChunk, isNew: Bool) {
            lock.withLock {
                if let existing = inFlightProgressive[part] {
                    return (existing, false)
                }
                let created = SoraProgressiveChunk()
                inFlightProgressive[part] = created
                return (created, true)
            }
        }

        func hasProgressiveChunk(_ part: Int) -> Bool {
            lock.withLock { inFlightProgressive[part] != nil }
        }

        func clearProgressiveChunk(_ part: Int, expected: SoraProgressiveChunk) {
            lock.withLock {
                if inFlightProgressive[part] === expected {
                    inFlightProgressive.removeValue(forKey: part)
                }
            }
        }

        func getOrStartChunkTask(_ part: Int, create: () -> Task<Data?, Never>) -> Task<Data?, Never> {
            lock.withLock {
                if let existing = inFlightChunks[part] {
                    return existing
                }
                let created = create()
                inFlightChunks[part] = created
                return created
            }
        }

        func clearInFlightChunk(_ part: Int) {
            lock.withLock {
                inFlightChunks.removeValue(forKey: part)
            }
        }

        func cachedRangeWindow(_ windowIndex: Int64) -> Data? {
            lock.withLock {
                guard let data = rangeCache[windowIndex] else { return nil }
                if let idx = rangeOrder.firstIndex(of: windowIndex) {
                    rangeOrder.remove(at: idx)
                    rangeOrder.append(windowIndex)
                }
                return data
            }
        }

        func storeRangeWindow(_ windowIndex: Int64, data: Data) {
            lock.withLock {
                rangeCache[windowIndex] = data
                if let idx = rangeOrder.firstIndex(of: windowIndex) {
                    rangeOrder.remove(at: idx)
                }
                rangeOrder.append(windowIndex)
                while rangeOrder.count > maxCachedRanges {
                    let evicted = rangeOrder.removeFirst()
                    rangeCache.removeValue(forKey: evicted)
                }
            }
        }

        func cancelInFlight() {
            let (tasks, progs): ([Task<Data?, Never>], [SoraProgressiveChunk]) = lock.withLock {
                let allTasks = Array(inFlightChunks.values)
                inFlightChunks.removeAll()
                let allProgs = Array(inFlightProgressive.values)
                inFlightProgressive.removeAll()
                return (allTasks, allProgs)
            }
            for t in tasks { t.cancel() }
            for p in progs { p.cancel() }
        }
    }

    private struct ResolvedSlugResult: Sendable {
        let token: String
        let streamURL: String
        let headers: [String: String]
        let mimeType: String
    }

    private static let slugCacheTTL: TimeInterval = 120.0

    private let sessionLock = NSLock()
    private var _mediaSession: URLSession?
    private let streamDelegate = StreamTaskDelegate()
    private var _streamSession: URLSession?
    private let stateLock = NSLock()
    private var sessions: [String: Session] = [:]
    private var sessionOrder: [String] = []
    private var resolvedBySlug: [String: (result: ResolvedSlugResult, expiresAt: Date)] = [:]
    private var inFlightBySlug: [String: Task<ResolvedSlugResult?, Never>] = [:]
    private var activeTasks: [ObjectIdentifier: (token: String, task: Task<Void, Never>)] = [:]
    private let maxSessions = 6

    private var mediaSession: URLSession {
        sessionLock.withLock {
            if let existing = _mediaSession { return existing }
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForRequest = 18
            cfg.timeoutIntervalForResource = 60
            cfg.httpMaximumConnectionsPerHost = 6
            cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
            let created = URLSession(configuration: cfg)
            _mediaSession = created
            return created
        }
    }

    private var streamSession: URLSession {
        sessionLock.withLock {
            if let existing = _streamSession { return existing }
            let streamCfg = URLSessionConfiguration.ephemeral
            streamCfg.timeoutIntervalForRequest = 18
            streamCfg.timeoutIntervalForResource = 90
            streamCfg.httpMaximumConnectionsPerHost = 6
            streamCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
            MeineNetworkRoutingManager.shared.applyProxy(to: streamCfg)
            let created = URLSession(configuration: streamCfg, delegate: self.streamDelegate, delegateQueue: nil)
            _streamSession = created
            return created
        }
    }

    private override init() {
        super.init()
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            guard let self else { return }
            let retired: [URLSession] = self.sessionLock.withLock {
                let old = [self._mediaSession, self._streamSession].compactMap { $0 }
                self._mediaSession = nil
                self._streamSession = nil
                return old
            }
            for s in retired { MeineNetwork.retireSessionGracefully(s) }
        }
    }

    func hasActiveSession(forURL url: URL) -> Bool {
        guard let tok = token(from: url) else { return false }
        return stateLock.withLock { sessions[tok] != nil }
    }

    static func isAbyssScheme(_ url: URL) -> Bool {
        url.scheme?.lowercased() == customScheme
    }

    static func makeAVURLAsset(for url: URL) -> AVURLAsset {
        let asset = AVURLAsset(url: url, options: nil)
        asset.resourceLoader.setDelegate(shared, queue: shared.loaderQueue)
        return asset
    }

    /// Streams a resolved `meine-abyss://` session (`.sora` chunked MP4 or `.direct` encrypted-prefix MP4)
    /// directly to `destination` for offline playback, returning total bytes written or `nil` on failure.
    func downloadToFile(
        url: URL,
        destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Int64? {
        guard Self.isAbyssScheme(url),
              let tok = token(from: url),
              let session = session(forToken: tok),
              session.totalSize > 0 else {
            return nil
        }

        let parentDir = destination.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: parentDir, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: destination)
        FileManager.default.createFile(atPath: destination.path, contents: nil)
        guard let fh = try? FileHandle(forWritingTo: destination) else {
            return nil
        }
        func cleanup() {
            try? fh.close()
            try? FileManager.default.removeItem(at: destination)
        }

        let totalSize = session.totalSize
        var cursor: Int64 = 0
        var lastReported = 0.0

        func report() {
            let ratio = 0.06 + (Double(cursor) / Double(max(1, totalSize))) * 0.90
            if ratio - lastReported >= 0.015 || cursor >= totalSize {
                lastReported = ratio
                onProgress(min(0.96, ratio))
            }
        }

        switch session.mode {
        case .sora(let cand):
            guard cand.chunkSize > 0 else { cleanup(); return nil }
            while cursor < totalSize {
                if Task.isCancelled { cleanup(); return nil }
                let part = Int(cursor / cand.chunkSize)
                var offsetInChunk = Int(cursor % cand.chunkSize)
                let expectedChunkLen = Int(min(cand.chunkSize, max(0, totalSize - Int64(part) * cand.chunkSize)))

                if let chunkData = session.cachedChunk(part) {
                    guard offsetInChunk < chunkData.count else { cleanup(); return nil }
                    prefetchProgressiveSoraChunk(session: session, cand: cand, partIndex: part + 1)
                    let slice = chunkData.subdata(in: offsetInChunk..<chunkData.count)
                    do { try fh.write(contentsOf: slice) } catch { cleanup(); return nil }
                    cursor += Int64(slice.count)
                    report()
                    continue
                }

                let prog = getOrStartProgressiveSoraChunk(session: session, cand: cand, partIndex: part)
                prefetchProgressiveSoraChunk(session: session, cand: cand, partIndex: part + 1)
                while offsetInChunk < expectedChunkLen {
                    if Task.isCancelled { cleanup(); return nil }
                    let snap = prog.slice(from: offsetInChunk, maxCount: min(expectedChunkLen - offsetInChunk, 524_288))
                    if !snap.data.isEmpty {
                        do { try fh.write(contentsOf: snap.data) } catch { cleanup(); return nil }
                        offsetInChunk += snap.data.count
                        cursor += Int64(snap.data.count)
                        report()
                    } else if snap.isFinished {
                        if !snap.succeeded || offsetInChunk < expectedChunkLen {
                            cleanup()
                            return nil
                        }
                        break
                    } else {
                        await prog.waitForMoreData(after: offsetInChunk)
                    }
                }
            }

        case .direct(let cand, let encryptedPrefix):
            _ = encryptedPrefix
            let windowSize: Int64 = 1_048_576
            while cursor < totalSize {
                if Task.isCancelled { cleanup(); return nil }
                if cursor < Self.directEncryptedHeaderBytes {
                    guard let prefix = session.getPrefix64K(), Int(cursor) < prefix.count else {
                        cleanup()
                        return nil
                    }
                    let startInt = Int(cursor)
                    let endInt = min(prefix.count, Int(min(totalSize, Self.directEncryptedHeaderBytes)))
                    guard startInt < endInt else { cleanup(); return nil }
                    let slice = prefix.subdata(in: startInt..<endInt)
                    do { try fh.write(contentsOf: slice) } catch { cleanup(); return nil }
                    cursor += Int64(slice.count)
                    report()
                    continue
                }
                let winIdx = cursor / windowSize
                let offsetInWin = Int(cursor % windowSize)
                guard let winData = await fetchDirectWindow(
                    session: session,
                    cand: cand,
                    windowIndex: winIdx,
                    windowSize: windowSize
                ), offsetInWin < winData.count else {
                    cleanup()
                    return nil
                }
                let remaining = totalSize - cursor
                let take = min(Int(remaining), winData.count - offsetInWin)
                guard take > 0 else { cleanup(); return nil }
                let slice = winData.subdata(in: offsetInWin..<(offsetInWin + take))
                do { try fh.write(contentsOf: slice) } catch { cleanup(); return nil }
                cursor += Int64(take)
                report()
            }
        }

        try? fh.close()
        return cursor > 0 ? cursor : nil
    }

    private static func isValidSlug(_ raw: String) -> Bool {
        guard raw.count >= 4 && raw.count <= 64 else { return false }
        for scalar in raw.unicodeScalars {
            let v = scalar.value
            let ok = (v >= 48 && v <= 57) // 0-9
                || (v >= 65 && v <= 90) // A-Z
                || (v >= 97 && v <= 122) // a-z
                || v == 45 || v == 95 // - _
            if !ok { return false }
        }
        return true
    }

    static func extractSlug(from urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              !host.isEmpty else {
            return nil
        }
        let matchesHost = abyssHosts.contains { h in
            host == h || host.hasSuffix(".\(h)")
        }
        guard matchesHost else { return nil }

        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name.lowercased() == "v" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
           isValidSlug(v) {
            return v
        }

        let reserved: Set<String> = [
            "e", "v", "embed", "watch", "player", "sora", "mp4",
            "assets", "cdn", "api", "js", "css", "sw", "index"
        ]
        let pathParts = url.pathComponents
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            .filter { !$0.isEmpty && !$0.contains(".") && !reserved.contains($0.lowercased()) }
        if let last = pathParts.last, isValidSlug(last) {
            return last
        }
        return nil
    }

    static func md5Hex(of data: Data) -> String {
        let digest = Insecure.MD5.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    /// Encodes a positive integer as raw decimal digit bytes `0..9` (NOT ASCII `'0'..'9'`),
    /// matching AbyssPlayer Service Worker `_0x51f393(size)` MD5 input!
    static func digitBytes(of number: Int64) -> Data {
        let s = String(number)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(s.count)
        for ch in s {
            if let d = ch.wholeNumberValue, d >= 0, d <= 9 {
                bytes.append(UInt8(d))
            }
        }
        return Data(bytes)
    }

    static func aes256CTR(key: Data, iv: Data, data: Data) -> Data? {
        guard key.count == kCCKeySizeAES256, iv.count == kCCBlockSizeAES128 else { return nil }
        if data.isEmpty { return Data() }
        var cryptor: CCCryptorRef?
        let createStatus = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { ivPtr in
                CCCryptorCreateWithMode(
                    CCOperation(kCCDecrypt),
                    CCMode(kCCModeCTR),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCPadding(ccNoPadding),
                    ivPtr.baseAddress,
                    keyPtr.baseAddress,
                    key.count,
                    nil,
                    0,
                    0,
                    CCModeOptions(kCCModeOptionCTR_BE),
                    &cryptor
                )
            }
        }
        guard createStatus == kCCSuccess, let cryptor else { return nil }
        defer { CCCryptorRelease(cryptor) }

        var out = Data(count: data.count + kCCBlockSizeAES128)
        var outMoved: Int = 0
        let updateStatus = out.withUnsafeMutableBytes { outPtr in
            data.withUnsafeBytes { inPtr in
                CCCryptorUpdate(
                    cryptor,
                    inPtr.baseAddress,
                    data.count,
                    outPtr.baseAddress,
                    outPtr.count,
                    &outMoved
                )
            }
        }
        guard updateStatus == kCCSuccess else { return nil }
        out.count = outMoved
        return out
    }

    static func decryptDatasPayload(base64Datas: String) -> (slug: String, md5ID: Int64, userID: String, media: [String: Any])? {
        var norm = base64Datas
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = norm.count % 4
        if rem > 0 { norm += String(repeating: "=", count: 4 - rem) }
        guard let rawOuter = Data(base64Encoded: norm),
              !rawOuter.isEmpty,
              let latin1Outer = String(data: rawOuter, encoding: .isoLatin1),
              let utf8Outer = latin1Outer.data(using: .utf8),
              let outerDict = (try? JSONSerialization.jsonObject(with: utf8Outer, options: [])) as? [String: Any] else {
            return nil
        }

        let slug = (outerDict["slug"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let md5ID: Int64 = {
            if let n = outerDict["md5_id"] as? NSNumber { return n.int64Value }
            if let s = outerDict["md5_id"] as? String, let v = Int64(s) { return v }
            return 0
        }()
        let userID: String = {
            if let s = outerDict["user_id"] as? String { return s }
            if let n = outerDict["user_id"] as? NSNumber { return String(n.int64Value) }
            return ""
        }()
        guard !slug.isEmpty, md5ID > 0, !userID.isEmpty,
              let mediaCipherStr = outerDict["media"] as? String,
              !mediaCipherStr.isEmpty else {
            return nil
        }

        let keyStr = "\(userID):\(slug):\(md5ID)"
        let keyHex = md5Hex(of: Data(keyStr.utf8))
        let key = Data(keyHex.utf8)
        let iv = Data(key.prefix(16))

        var cipherBytes: [UInt8] = []
        cipherBytes.reserveCapacity(mediaCipherStr.unicodeScalars.count)
        for scalar in mediaCipherStr.unicodeScalars {
            cipherBytes.append(UInt8(scalar.value & 0xFF))
        }
        guard let plainData = aes256CTR(key: key, iv: iv, data: Data(cipherBytes)),
              let mediaDict = (try? JSONSerialization.jsonObject(with: plainData, options: [])) as? [String: Any] else {
            return nil
        }
        return (slug, md5ID, userID, mediaDict)
    }

    static func soraChunkURL(
        domain: String,
        md5ID: Int64,
        resID: Int,
        size: Int64,
        chunkSize: Int64 = 2_097_152,
        partIndex: Int
    ) -> URL? {
        let cleanDomain = domain.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanDomain.isEmpty, md5ID > 0, size > 0, chunkSize > 0, partIndex >= 0 else { return nil }
        let plainPath = "/mp4/\(md5ID)/\(resID)/\(size)/\(chunkSize)/\(partIndex)"
        let keyHex = md5Hex(of: digitBytes(of: size))
        let key = Data(keyHex.utf8)
        let iv = Data(key.prefix(16))
        guard let encrypted = aes256CTR(key: key, iv: iv, data: Data(plainPath.utf8)) else { return nil }
        let b1 = encrypted.base64EncodedString().replacingOccurrences(of: "=", with: "")
        let b2 = Data(b1.utf8).base64EncodedString().replacingOccurrences(of: "=", with: "")
        return URL(string: "https://\(cleanDomain)/sora/\(size)/\(b2)")
    }

    static func looksLikeMP4Header(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        let head = data.prefix(min(data.count, 1024))
        for marker in [Data("ftyp".utf8), Data("moov".utf8), Data("mdat".utf8)] {
            if head.range(of: marker) != nil {
                return true
            }
        }
        return false
    }

    private static func extractDatasBase64(from html: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: #"datas\s*=\s*["']([A-Za-z0-9+/=_-]+)["']"#, options: []) else {
            return nil
        }
        let ns = html as NSString
        guard let m = re.firstMatch(in: html, options: [], range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 2 else {
            return nil
        }
        return ns.substring(with: m.range(at: 1))
    }

    private static func parseInt64(_ raw: Any?) -> Int64 {
        if let n = raw as? NSNumber { return n.int64Value }
        if let s = raw as? String, let v = Int64(s.trimmingCharacters(in: .whitespaces)) { return v }
        return 0
    }

    private static func parseInt(_ raw: Any?) -> Int {
        if let n = raw as? NSNumber { return n.intValue }
        if let s = raw as? String, let v = Int(s.trimmingCharacters(in: .whitespaces)) { return v }
        return 0
    }

    /// Resolves any AbyssPlayer / Hydrax / `short.icu` embed URL into a native `meine-abyss://stream/<token>.mp4` URL
    /// backed by in-process decryption & pre-warmed initial MP4 bytes (PiP-safe, hardware AVPlayer, instant start).
    func resolveStream(
        for rawURL: String,
        preferredHeaders: [String: String] = [:]
    ) async -> (streamURL: String, headers: [String: String], mimeType: String)? {
        guard let slug = Self.extractSlug(from: rawURL) else {
            return nil
        }

        // 120s slug cache hit (only if underlying session is still registered & active)
        if let cached: ResolvedSlugResult = stateLock.withLock({
            let now = Date()
            guard let entry = resolvedBySlug[slug] else { return nil }
            if entry.expiresAt <= now || sessions[entry.result.token] == nil {
                resolvedBySlug.removeValue(forKey: slug)
                return nil
            }
            return entry.result
        }) {
            return (cached.streamURL, cached.headers, cached.mimeType)
        }

        // In-flight coalescing per slug so concurrent callers/prewarms share a single resolution
        let task: Task<ResolvedSlugResult?, Never> = stateLock.withLock {
            if let existing = inFlightBySlug[slug] {
                return existing
            }
            let created = Task<ResolvedSlugResult?, Never> { [weak self] in
                guard let self else { return nil }
                let resolved = await self.performResolveStream(slug: slug, preferredHeaders: preferredHeaders)
                self.stateLock.withLock {
                    self.inFlightBySlug.removeValue(forKey: slug)
                    let now = Date()
                    if let resolved {
                        self.resolvedBySlug[slug] = (resolved, now.addingTimeInterval(Self.slugCacheTTL))
                        if self.resolvedBySlug.count > 24 {
                            self.resolvedBySlug = self.resolvedBySlug.filter { $0.value.expiresAt > now && self.sessions[$0.value.result.token] != nil }
                        }
                    }
                }
                return resolved
            }
            inFlightBySlug[slug] = created
            return created
        }

        guard let resolved = await task.value else { return nil }
        return (resolved.streamURL, resolved.headers, resolved.mimeType)
    }

    private func performResolveStream(
        slug: String,
        preferredHeaders: [String: String]
    ) async -> ResolvedSlugResult? {
        guard let pageURL = URL(string: "https://player.abyssplayer.com/\(slug)") else {
            return nil
        }

        let ua = preferredHeaders.first(where: { $0.key.lowercased() == "user-agent" })?.value ?? Self.desktopUA
        var pageReq = URLRequest(url: pageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
        pageReq.setValue(ua, forHTTPHeaderField: "User-Agent")
        pageReq.setValue(Self.abyssReferer, forHTTPHeaderField: "Referer")
        pageReq.setValue("text/html,application/xhtml+xml,*/*;q=0.8", forHTTPHeaderField: "Accept")
        MeineFastCDN.applyFastTransport(to: &pageReq)

        guard let (pageData, pageResp) = try? await mediaSession.data(for: pageReq),
              (200..<300).contains((pageResp as? HTTPURLResponse)?.statusCode ?? 0),
              let pageHTML = String(data: pageData, encoding: .utf8) ?? String(data: pageData, encoding: .isoLatin1),
              let b64Datas = Self.extractDatasBase64(from: pageHTML),
              let decoded = Self.decryptDatasPayload(base64Datas: b64Datas),
              let mp4 = decoded.media["mp4"] as? [String: Any],
              let rawSources = mp4["sources"] as? [[String: Any]],
              !rawSources.isEmpty else {
            return nil
        }

        let allDomains = (mp4["domains"] as? [String] ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        let h264Sources = rawSources.filter { src in
            let codec = (src["codec"] as? String ?? "").lowercased()
            return codec.isEmpty || codec.contains("h264") || codec.contains("avc")
        }
        let chosenPool = h264Sources.isEmpty ? rawSources : h264Sources
        let sortedSources = chosenPool.sorted { a, b in
            let ra = Self.parseInt(a["res_id"])
            let rb = Self.parseInt(b["res_id"])
            if ra != rb { return ra > rb }
            return Self.parseInt64(a["size"]) > Self.parseInt64(b["size"])
        }

        let streamHeaders: [String: String] = [
            "User-Agent": ua,
            "Referer": Self.abyssReferer,
            "Origin": Self.abyssOrigin
        ]

        struct SoraProbeWin: @unchecked Sendable {
            let dIdx: Int
            let domain: String
            let probeChunk: SoraProgressiveChunk
            let sessionBox: WeakSessionBox
        }

        for src in sortedSources.prefix(6) {
            let resID = Self.parseInt(src["res_id"])
            let size = Self.parseInt64(src["size"])
            guard size > 1024 else { continue }

            let directBase = (src["url"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let directPath = (src["path"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

            // Mode A: Direct-Path MP4 (first 64 KiB AES-256-CTR encrypted with filename MD5; rest raw MP4!)
            if !directBase.isEmpty, !directPath.isEmpty {
                let cleanBase = directBase.hasSuffix("/") ? String(directBase.dropLast()) : directBase
                let cleanPath = directPath.hasPrefix("/") ? String(directPath.dropFirst()) : directPath
                guard let fullURL = URL(string: "\(cleanBase)/\(cleanPath)") else { continue }
                let filename = cleanPath.split(separator: "/").last.map(String.init) ?? ""
                let probeEnd = min(Self.directEncryptedHeaderBytes - 1, size - 1)
                var req = URLRequest(url: fullURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
                req.setValue("bytes=0-\(probeEnd)", forHTTPHeaderField: "Range")
                req.setValue(ua, forHTTPHeaderField: "User-Agent")
                req.setValue(Self.abyssReferer, forHTTPHeaderField: "Referer")
                req.setValue(Self.abyssOrigin, forHTTPHeaderField: "Origin")

                guard let (probeData, probeResp) = try? await mediaSession.data(for: req),
                      let http = probeResp as? HTTPURLResponse,
                      (http.statusCode == 200 || http.statusCode == 206),
                      probeData.count >= 16 else {
                    continue
                }

                let prefixSlice = probeData.count > Int(Self.directEncryptedHeaderBytes)
                    ? probeData.prefix(Int(Self.directEncryptedHeaderBytes))
                    : probeData

                var finalPrefix = Data(prefixSlice)
                var encryptedPrefix = false
                if !Self.looksLikeMP4Header(finalPrefix), !filename.isEmpty {
                    let keyHex = Self.md5Hex(of: Data(filename.utf8))
                    let key = Data(keyHex.utf8)
                    let iv = Data(key.prefix(16))
                    if let dec = Self.aes256CTR(key: key, iv: iv, data: finalPrefix),
                       Self.looksLikeMP4Header(dec) {
                        finalPrefix = dec
                        encryptedPrefix = true
                    }
                }
                guard Self.looksLikeMP4Header(finalPrefix) else { continue }

                let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                let cand = DirectCandidate(resID: resID, size: size, url: fullURL, filename: filename)
                let session = Session(
                    token: token,
                    slug: decoded.slug,
                    mode: .direct(cand, encryptedPrefix: encryptedPrefix),
                    totalSize: size,
                    referer: Self.abyssReferer,
                    origin: Self.abyssOrigin,
                    userAgent: ua,
                    initialPrefix64K: finalPrefix
                )
                registerSession(session)
                return ResolvedSlugResult(
                    token: token,
                    streamURL: "\(Self.customScheme)://stream/\(token).mp4",
                    headers: streamHeaders,
                    mimeType: "video/mp4"
                )
            }

            // Mode B: Sora Chunked MP4 (2 MiB unencrypted MP4 chunks behind digit-MD5 encrypted path!)
            // Race top 3 candidate domains in parallel with `withTaskGroup` + 4.5s probe watchdog!
            guard !allDomains.isEmpty else { continue }
            let sub = (src["sub"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            var candidateDomains: [String] = []
            if !sub.isEmpty, let matched = allDomains.first(where: { $0.contains(sub) }) {
                candidateDomains.append(matched)
            }
            if candidateDomains.isEmpty {
                let idx = Int(abs(size) % Int64(allDomains.count))
                candidateDomains.append(allDomains[idx])
            }
            for dom in allDomains where !candidateDomains.contains(dom) {
                candidateDomains.append(dom)
            }

            let topDomains = Array(candidateDomains.prefix(3))
            let md5ID = decoded.md5ID
            let won: SoraProbeWin? = await withTaskGroup(of: SoraProbeWin?.self) { group in
                for (dIdx, probeDomain) in topDomains.enumerated() {
                    group.addTask { [self] in
                        guard let chunk0URL = Self.soraChunkURL(
                            domain: probeDomain,
                            md5ID: md5ID,
                            resID: resID,
                            size: size,
                            chunkSize: Self.soraDefaultChunkSize,
                            partIndex: 0
                        ) else {
                            return nil
                        }

                        let probeChunk = SoraProgressiveChunk()
                        let sessionBox = WeakSessionBox()
                        var req = URLRequest(url: chunk0URL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
                        req.setValue(ua, forHTTPHeaderField: "User-Agent")
                        req.setValue(Self.abyssReferer, forHTTPHeaderField: "Referer")
                        req.setValue(Self.abyssOrigin, forHTTPHeaderField: "Origin")

                        let dataTask = self.streamSession.dataTask(with: req)
                        self.streamDelegate.register(taskID: dataTask.taskIdentifier, callbacks: StreamTaskDelegate.Callbacks(
                            onResponse: { status in
                                let ok = (200..<300).contains(status)
                                probeChunk.setHTTPStatusOK(ok)
                                return ok ? .allow : .cancel
                            },
                            onData: { data in
                                probeChunk.append(data)
                            },
                            onComplete: { err in
                                let status = probeChunk.currentStatus()
                                let ok = (err == nil) && probeChunk.isHTTPStatusOK() && status.count > 0
                                if let full = probeChunk.finish(success: ok), ok {
                                    if let sess = sessionBox.get() {
                                        sess.storeChunk(0, data: full)
                                        sess.clearProgressiveChunk(0, expected: probeChunk)
                                    }
                                } else {
                                    sessionBox.get()?.clearProgressiveChunk(0, expected: probeChunk)
                                }
                            }
                        ))
                        probeChunk.setTask(dataTask)
                        dataTask.resume()

                        // Watchdog cancels slow/hung probe after 4.5s without blocking healthy streams
                        let probeWatchdog = Task.detached {
                            try? await Task.compatSleep(milliseconds: 4500)
                            if !Task.isCancelled {
                                probeChunk.cancel()
                            }
                        }
                        while true {
                            if Task.isCancelled {
                                probeWatchdog.cancel()
                                probeChunk.cancel()
                                return nil
                            }
                            let st = probeChunk.currentStatus()
                            if st.count >= 64 || st.isFinished { break }
                            await probeChunk.waitForMoreData(after: st.count)
                        }
                        probeWatchdog.cancel()

                        if Task.isCancelled {
                            probeChunk.cancel()
                            return nil
                        }
                        let head = probeChunk.headData(maxBytes: 1024)
                        guard head.count >= 16, Self.looksLikeMP4Header(head) else {
                            probeChunk.cancel()
                            return nil
                        }
                        return SoraProbeWin(dIdx: dIdx, domain: probeDomain, probeChunk: probeChunk, sessionBox: sessionBox)
                    }
                }
                var winner: SoraProbeWin? = nil
                for await res in group {
                    if let res {
                        if winner == nil {
                            winner = res
                            group.cancelAll()
                        } else {
                            res.probeChunk.cancel()
                        }
                    }
                }
                return winner
            }

            if let won {
                var orderedDomains = candidateDomains
                if won.dIdx > 0 && won.dIdx < orderedDomains.count {
                    orderedDomains.remove(at: won.dIdx)
                    orderedDomains.insert(won.domain, at: 0)
                }

                let token = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
                let cand = SoraCandidate(
                    resID: resID,
                    size: size,
                    md5ID: md5ID,
                    domains: orderedDomains,
                    chunkSize: Self.soraDefaultChunkSize
                )
                let session = Session(
                    token: token,
                    slug: decoded.slug,
                    mode: .sora(cand),
                    totalSize: size,
                    referer: Self.abyssReferer,
                    origin: Self.abyssOrigin,
                    userAgent: ua,
                    initialProgressiveChunk0: won.probeChunk
                )
                won.sessionBox.set(session)
                if let alreadyDone = won.probeChunk.finalDataIfSucceeded() {
                    session.storeChunk(0, data: alreadyDone)
                    session.clearProgressiveChunk(0, expected: won.probeChunk)
                }
                registerSession(session)
                return ResolvedSlugResult(
                    token: token,
                    streamURL: "\(Self.customScheme)://stream/\(token).mp4",
                    headers: streamHeaders,
                    mimeType: "video/mp4"
                )
            }
        }

        return nil
    }

    private func registerSession(_ session: Session) {
        stateLock.withLock {
            sessions[session.token] = session
            sessionOrder.removeAll { $0 == session.token }
            sessionOrder.append(session.token)
            while sessionOrder.count > maxSessions {
                let evictedToken = sessionOrder.removeFirst()
                if let old = sessions.removeValue(forKey: evictedToken) {
                    old.cancelInFlight()
                }
            }
        }
    }

    private func token(from url: URL?) -> String? {
        guard let url, Self.isAbyssScheme(url) else { return nil }
        let last = url.lastPathComponent
        if last.lowercased().hasSuffix(".mp4") {
            return String(last.dropLast(4))
        }
        return last.isEmpty ? nil : last
    }

    private func session(forToken token: String) -> Session? {
        stateLock.withLock { sessions[token] }
    }

    func cancelActiveTransfers(preservingURL: URL? = nil) {
        let keepToken = token(from: preservingURL)
        let toCancel: [Task<Void, Never>] = stateLock.withLock {
            var list: [Task<Void, Never>] = []
            for (k, entry) in activeTasks where entry.token != keepToken {
                list.append(entry.task)
                activeTasks.removeValue(forKey: k)
            }
            for (tok, sess) in sessions where tok != keepToken {
                sess.cancelInFlight()
            }
            return list
        }
        for t in toCancel { t.cancel() }
    }

    private func startProgressiveSoraDownload(
        into prog: SoraProgressiveChunk,
        session: Session,
        cand: SoraCandidate,
        partIndex: Int,
        domainIndex: Int,
        attempt: Int
    ) {
        guard !cand.domains.isEmpty else {
            _ = prog.finish(success: false)
            session.clearProgressiveChunk(partIndex, expected: prog)
            return
        }
        let safeDomainIndex = min(domainIndex, cand.domains.count - 1)
        let domain = cand.domains[safeDomainIndex]
        guard let chunkURL = Self.soraChunkURL(
            domain: domain,
            md5ID: cand.md5ID,
            resID: cand.resID,
            size: cand.size,
            chunkSize: cand.chunkSize,
            partIndex: partIndex
        ) else {
            _ = prog.finish(success: false)
            session.clearProgressiveChunk(partIndex, expected: prog)
            return
        }

        var req = URLRequest(url: chunkURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
        req.setValue(session.userAgent, forHTTPHeaderField: "User-Agent")
        req.setValue(session.referer, forHTTPHeaderField: "Referer")
        req.setValue(session.origin, forHTTPHeaderField: "Origin")

        prog.setHTTPStatusOK(false)
        let dataTask = streamSession.dataTask(with: req)
        streamDelegate.register(taskID: dataTask.taskIdentifier, callbacks: StreamTaskDelegate.Callbacks(
            onResponse: { status in
                let ok = (200..<300).contains(status)
                prog.setHTTPStatusOK(ok)
                return ok ? .allow : .cancel
            },
            onData: { data in
                prog.append(data)
            },
            onComplete: { [weak self] err in
                let st = prog.currentStatus()
                if err == nil && prog.isHTTPStatusOK() && st.count > 0 {
                    if let full = prog.finish(success: true) {
                        session.storeChunk(partIndex, data: full)
                    }
                    session.clearProgressiveChunk(partIndex, expected: prog)
                    return
                }
                // Retry transparently on alternate domain or second attempt if 0 bytes were delivered so far
                if let self, !st.isFinished, st.count == 0 {
                    if safeDomainIndex + 1 < cand.domains.count {
                        self.startProgressiveSoraDownload(
                            into: prog,
                            session: session,
                            cand: cand,
                            partIndex: partIndex,
                            domainIndex: safeDomainIndex + 1,
                            attempt: attempt
                        )
                        return
                    }
                    if attempt == 0 {
                        Task.detached(priority: .userInitiated) { [weak self] in
                            try? await Task.compatSleep(milliseconds: 220)
                            self?.startProgressiveSoraDownload(
                                into: prog,
                                session: session,
                                cand: cand,
                                partIndex: partIndex,
                                domainIndex: 0,
                                attempt: 1
                            )
                        }
                        return
                    }
                }
                _ = prog.finish(success: false)
                session.clearProgressiveChunk(partIndex, expected: prog)
            }
        ))
        prog.setTask(dataTask)
        dataTask.resume()
    }

    private func getOrStartProgressiveSoraChunk(session: Session, cand: SoraCandidate, partIndex: Int) -> SoraProgressiveChunk {
        let pair = session.getOrCreateProgressiveChunk(partIndex)
        if pair.isNew {
            startProgressiveSoraDownload(into: pair.chunk, session: session, cand: cand, partIndex: partIndex, domainIndex: 0, attempt: 0)
        }
        return pair.chunk
    }

    private func prefetchProgressiveSoraChunk(session: Session, cand: SoraCandidate, partIndex: Int) {
        guard Int64(partIndex) * cand.chunkSize < session.totalSize else { return }
        if session.cachedChunk(partIndex) != nil || session.hasProgressiveChunk(partIndex) { return }
        _ = getOrStartProgressiveSoraChunk(session: session, cand: cand, partIndex: partIndex)
    }

    private func fetchDirectWindow(
        session: Session,
        cand: DirectCandidate,
        windowIndex: Int64,
        windowSize: Int64
    ) async -> Data? {
        if let hit = session.cachedRangeWindow(windowIndex) {
            return hit
        }
        let winStart = windowIndex * windowSize
        guard winStart < cand.size else { return nil }
        let winEnd = min(winStart + windowSize - 1, cand.size - 1)
        for attempt in 0..<2 {
            var req = URLRequest(url: cand.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 18)
            req.setValue("bytes=\(winStart)-\(winEnd)", forHTTPHeaderField: "Range")
            req.setValue(session.userAgent, forHTTPHeaderField: "User-Agent")
            req.setValue(session.referer, forHTTPHeaderField: "Referer")
            req.setValue(session.origin, forHTTPHeaderField: "Origin")
            if let (data, resp) = try? await mediaSession.data(for: req),
               let http = resp as? HTTPURLResponse,
               (http.statusCode == 206 || http.statusCode == 200),
               !data.isEmpty {
                let effective: Data
                if http.statusCode == 200 && winStart > 0 {
                    let s = Int(winStart)
                    let e = min(data.count, Int(winEnd + 1))
                    guard s < e else { return nil }
                    effective = data.subdata(in: s..<e)
                } else {
                    effective = data
                }
                session.storeRangeWindow(windowIndex, data: effective)
                return effective
            }
            if attempt == 0 {
                try? await Task.compatSleep(milliseconds: 200)
            }
        }
        return nil
    }

    private func respondOnLoaderQueue(_ loadingRequest: AVAssetResourceLoadingRequest, data: Data) async -> Bool {
        await withCheckedContinuation { cont in
            self.loaderQueue.async {
                if loadingRequest.isCancelled {
                    cont.resume(returning: false)
                    return
                }
                loadingRequest.dataRequest?.respond(with: data)
                cont.resume(returning: true)
            }
        }
    }

    private func finishOnLoaderQueue(_ loadingRequest: AVAssetResourceLoadingRequest, error: Error? = nil) {
        self.loaderQueue.async {
            if loadingRequest.isCancelled { return }
            if let error {
                loadingRequest.finishLoading(with: error)
            } else {
                loadingRequest.finishLoading()
            }
        }
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url,
              Self.isAbyssScheme(url) else {
            return false
        }
        guard let tok = token(from: url),
              let session = session(forToken: tok) else {
            loadingRequest.finishLoading(with: URLError(.resourceUnavailable))
            return true
        }

        if let infoReq = loadingRequest.contentInformationRequest {
            infoReq.contentType = UTType.mpeg4Movie.identifier
            infoReq.contentLength = session.totalSize
            infoReq.isByteRangeAccessSupported = true
        }

        guard let dataReq = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let startOffset = dataReq.currentOffset > 0 ? dataReq.currentOffset : dataReq.requestedOffset
        let rawRequestedLen: Int64 = dataReq.requestsAllDataToEndOfResource
            ? max(0, session.totalSize - startOffset)
            : Int64(dataReq.requestedLength)
        let totalToServe = max(0, min(rawRequestedLen, session.totalSize - startOffset))

        if totalToServe <= 0 {
            loadingRequest.finishLoading()
            return true
        }

        let reqKey = ObjectIdentifier(loadingRequest)
        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.stateLock.withLock { _ = self.activeTasks.removeValue(forKey: reqKey) }
            }

            var cursor = startOffset
            var remaining = totalToServe

            switch session.mode {
            case .sora(let cand):
                while remaining > 0 {
                    if Task.isCancelled || loadingRequest.isCancelled { return }
                    let part = Int(cursor / cand.chunkSize)
                    var offsetInChunk = Int(cursor % cand.chunkSize)
                    let expectedChunkLen = Int(min(cand.chunkSize, max(0, session.totalSize - Int64(part) * cand.chunkSize)))

                    if let chunkData = session.cachedChunk(part) {
                        guard offsetInChunk < chunkData.count else {
                            self.finishOnLoaderQueue(loadingRequest, error: URLError(.cannotLoadFromNetwork))
                            return
                        }
                        if remaining > 65_536 || part > 0 {
                            self.prefetchProgressiveSoraChunk(session: session, cand: cand, partIndex: part + 1)
                        }
                        let take = min(Int(remaining), chunkData.count - offsetInChunk)
                        let slice = chunkData.subdata(in: offsetInChunk..<(offsetInChunk + take))
                        let ok = await self.respondOnLoaderQueue(loadingRequest, data: slice)
                        if !ok { return }
                        cursor += Int64(take)
                        remaining -= Int64(take)
                        continue
                    }

                    // Stream uncached Sora chunk packet-by-packet as CFNetwork delivers 16-64 KiB slices!
                    let prog = self.getOrStartProgressiveSoraChunk(session: session, cand: cand, partIndex: part)
                    if remaining > 262_144 || part > 0 {
                        self.prefetchProgressiveSoraChunk(session: session, cand: cand, partIndex: part + 1)
                    }

                    while remaining > 0 {
                        if Task.isCancelled || loadingRequest.isCancelled { return }
                        let maxForThisChunk = min(Int(remaining), max(0, expectedChunkLen - offsetInChunk))
                        if maxForThisChunk <= 0 { break }

                        let snap = prog.slice(from: offsetInChunk, maxCount: min(maxForThisChunk, 262_144))
                        if !snap.data.isEmpty {
                            let ok = await self.respondOnLoaderQueue(loadingRequest, data: snap.data)
                            if !ok { return }
                            let delivered = snap.data.count
                            cursor += Int64(delivered)
                            offsetInChunk += delivered
                            remaining -= Int64(delivered)
                            if offsetInChunk >= expectedChunkLen { break }
                        } else if snap.isFinished {
                            if !snap.succeeded || offsetInChunk < expectedChunkLen {
                                self.finishOnLoaderQueue(loadingRequest, error: URLError(.cannotLoadFromNetwork))
                                return
                            }
                            break
                        } else {
                            await prog.waitForMoreData(after: offsetInChunk)
                        }
                    }
                }
                self.finishOnLoaderQueue(loadingRequest)

            case .direct(let cand, let encryptedPrefix):
                let windowSize: Int64 = 1_048_576
                while remaining > 0 {
                    if Task.isCancelled || loadingRequest.isCancelled { return }
                    if cursor < Self.directEncryptedHeaderBytes {
                        guard let prefix = session.getPrefix64K(), Int(cursor) < prefix.count else {
                            self.finishOnLoaderQueue(loadingRequest, error: URLError(.cannotLoadFromNetwork))
                            return
                        }
                        let startInt = Int(cursor)
                        let take = min(Int(remaining), prefix.count - startInt)
                        let slice = prefix.subdata(in: startInt..<(startInt + take))
                        let ok = await self.respondOnLoaderQueue(loadingRequest, data: slice)
                        if !ok { return }
                        cursor += Int64(take)
                        remaining -= Int64(take)
                        _ = encryptedPrefix
                        continue
                    }

                    let winIdx = cursor / windowSize
                    let offsetInWin = Int(cursor % windowSize)
                    guard let winData = await self.fetchDirectWindow(
                        session: session,
                        cand: cand,
                        windowIndex: winIdx,
                        windowSize: windowSize
                    ), offsetInWin < winData.count else {
                        self.finishOnLoaderQueue(loadingRequest, error: URLError(.cannotLoadFromNetwork))
                        return
                    }

                    let take = min(Int(remaining), winData.count - offsetInWin)
                    let slice = winData.subdata(in: offsetInWin..<(offsetInWin + take))
                    let ok = await self.respondOnLoaderQueue(loadingRequest, data: slice)
                    if !ok { return }
                    cursor += Int64(take)
                    remaining -= Int64(take)
                }
                self.finishOnLoaderQueue(loadingRequest)
            }
        }

        stateLock.withLock {
            activeTasks[reqKey] = (token: tok, task: task)
        }
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let reqKey = ObjectIdentifier(loadingRequest)
        let cancelled = stateLock.withLock { activeTasks.removeValue(forKey: reqKey)?.task }
        cancelled?.cancel()
    }
}

// MARK: - Native Streamfree.vip Extractor & Local HLS Proxy Engine (HHPanda 1/2, YanHH3D — 1080P & 4K Native AVPlayer/VLCKit)

final class StreamfreeStreamEngine: @unchecked Sendable {
    static let shared = StreamfreeStreamEngine()

    static let mobileSafariUA = "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
    private static let handlerName = "meineSfExtract"
    private static let cacheTTL: TimeInterval = 120.0

    struct ResolvedStream: Sendable {
        let streamURL: String
        let headers: [String: String]
        let mimeType: String
    }

    private struct ExtractedPayload: Sendable {
        let m3u8: String
        let initData: Data?
        let checksumHex: String
        let title: String
    }

    private struct CacheEntry {
        let stream: ResolvedStream
        let expiresAt: Date
    }

    private static let embedPathRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"/(?:embed/(v|vt)|(e))/([A-Za-z0-9_-]{3,})"#,
        options: [.caseInsensitive]
    )

    private let lock = NSLock()
    private var cacheByKey: [String: CacheEntry] = [:]
    private var deadVideoIDsUntil: [String: Date] = [:]
    private var inFlightTasks: [String: Task<ResolvedStream?, Never>] = [:]

    private init() {}

    static func isStreamfreeURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased(), !host.isEmpty else { return false }
        return host.contains("streamfree.") || host.contains("streamfreevip.") || host.contains("strmfree.")
    }

    /// True when a Streamfree URL is a broken empty-ID stub such as `https://streamfree.vip/embed/v/` or `/embed/vt/`.
    static func isEmptyIDStreamfreeURL(_ raw: String) -> Bool {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isStreamfreeURL(trimmed), let url = URL(string: trimmed) else { return false }
        let normalizedPath = url.path.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return normalizedPath.isEmpty
            || normalizedPath == "embed"
            || normalizedPath == "embed/v"
            || normalizedPath == "embed/vt"
            || normalizedPath == "e"
    }

    /// Parses `/embed/(v|vt)/<videoId>` (or `/e/<videoId>`) and strictly rejects empty IDs (e.g. `https://streamfree.vip/embed/v/`).
    static func extractVideoID(from raw: String) -> (kind: String, id: String)? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard isStreamfreeURL(trimmed),
              !isEmptyIDStreamfreeURL(trimmed),
              let url = URL(string: trimmed),
              let re = embedPathRegex else { return nil }
        let path = url.path
        let ns = path as NSString
        guard let m = re.firstMatch(in: path, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges >= 4 else { return nil }
        let kind: String
        if m.range(at: 1).location != NSNotFound {
            kind = ns.substring(with: m.range(at: 1)).lowercased()
        } else if m.range(at: 2).location != NSNotFound {
            kind = ns.substring(with: m.range(at: 2)).lowercased()
        } else {
            return nil
        }
        let id = ns.substring(with: m.range(at: 3))
        guard !id.isEmpty else { return nil }
        return (kind, id)
    }

    static func isValidStreamfreeEmbedURL(_ raw: String) -> Bool {
        extractVideoID(from: raw) != nil
    }

    /// Swaps `/embed/vt/<id>` <-> `/embed/v/<id>` so if one CDN tier fails we can automatically try the mirror.
    static func alternateEmbedURL(for raw: String) -> String? {
        guard let info = extractVideoID(from: raw),
              info.kind == "v" || info.kind == "vt",
              var comps = URLComponents(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        let altKind = info.kind == "vt" ? "v" : "vt"
        comps.path = "/embed/\(altKind)/\(info.id)"
        return comps.url?.absoluteString
    }

    private static func normalizedRefererOrigin(from referer: String?) -> URL {
        if let raw = referer?.trimmingCharacters(in: .whitespacesAndNewlines),
           let u = URL(string: raw),
           let scheme = u.scheme?.lowercased(),
           (scheme == "https" || scheme == "http"),
           let host = u.host, !host.isEmpty,
           !host.lowercased().contains("streamfree"),
           !host.lowercased().contains("strmfree") {
            var comps = URLComponents()
            comps.scheme = scheme
            comps.host = host
            comps.port = u.port
            comps.path = "/"
            if let origin = comps.url { return origin }
        }
        return URL(string: "https://hhpanda.st/")!
    }

    /// Resolves a `streamfree.vip/embed/(v|vt)/<id>` URL into a 100% native loopback HLS playlist
    /// (`http://127.0.0.1:<port>/sf/<sid>/index.m3u8`) playable directly by `AVPlayer` and `VLCKit`.
    func resolveStream(for rawURL: String, referer: String? = nil) async -> ResolvedStream? {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let info = Self.extractVideoID(from: trimmed) else { return nil }
        // Both `/embed/v/<id>` and `/embed/vt/<id>` address the exact same video ID
        let cacheKey = info.id

        let quickState: (hit: ResolvedStream?, isDead: Bool) = lock.withLock {
            let now = Date()
            if let entry = cacheByKey[cacheKey], entry.expiresAt > now {
                return (entry.stream, false)
            }
            cacheByKey.removeValue(forKey: cacheKey)
            if let deadUntil = deadVideoIDsUntil[cacheKey] {
                if deadUntil > now { return (nil, true) }
                deadVideoIDsUntil.removeValue(forKey: cacheKey)
            }
            return (nil, false)
        }
        if let cached = quickState.hit { return cached }
        if quickState.isDead { return nil }

        let task: Task<ResolvedStream?, Never> = lock.withLock {
            if let existing = inFlightTasks[cacheKey] {
                return existing
            }
            let created = Task<ResolvedStream?, Never> { [weak self] in
                let result = await self?.performResolve(primaryURLString: trimmed, referer: referer)
                if let self {
                    self.lock.withLock {
                        self.inFlightTasks.removeValue(forKey: cacheKey)
                        let now = Date()
                        if let result {
                            self.deadVideoIDsUntil.removeValue(forKey: cacheKey)
                            self.cacheByKey[cacheKey] = CacheEntry(
                                stream: result,
                                expiresAt: now.addingTimeInterval(Self.cacheTTL)
                            )
                            if self.cacheByKey.count > 32 {
                                self.cacheByKey = self.cacheByKey.filter { $0.value.expiresAt > now }
                            }
                        } else {
                            self.deadVideoIDsUntil[cacheKey] = now.addingTimeInterval(18.0)
                            if self.deadVideoIDsUntil.count > 48 {
                                self.deadVideoIDsUntil = self.deadVideoIDsUntil.filter { $0.value > now }
                            }
                        }
                    }
                }
                return result
            }
            inFlightTasks[cacheKey] = created
            return created
        }
        return await task.value
    }

    /// Synchronous JS bridge backing `AppCrypto.resolveStreamfree(sfurl, pageUrl)` inside `VaxJSRuntime` and `VBookJSRuntime`.
    /// Never blocks the main thread; returns `{"m3u8Url": "...", "headers": {...}}` or `""`.
    func resolveSyncJSON(embedURL: String, referer: String?) -> String {
        guard !Thread.isMainThread,
              Self.isValidStreamfreeEmbedURL(embedURL) else { return "" }
        let sem = DispatchSemaphore(value: 0)
        final class ResultBox: @unchecked Sendable {
            private let l = NSLock()
            private var value: ResolvedStream?
            func set(_ v: ResolvedStream?) { l.withLock { value = v } }
            func get() -> ResolvedStream? { l.withLock { value } }
        }
        let box = ResultBox()
        let task = Task.detached(priority: .userInitiated) {
            let res = await StreamfreeStreamEngine.shared.resolveStream(for: embedURL, referer: referer)
            box.set(res)
            sem.signal()
        }
        if sem.wait(timeout: .now() + 12.0) == .timedOut {
            task.cancel()
            return ""
        }
        guard let resolved = box.get() else { return "" }
        let payload: [String: Any] = [
            "m3u8Url": resolved.streamURL,
            "headers": resolved.headers
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: payload),
              let json = String(data: data, encoding: .utf8) else { return "" }
        return json
    }

    private func performResolve(primaryURLString: String, referer: String?) async -> ResolvedStream? {
        let originURL = Self.normalizedRefererOrigin(from: referer)
        var candidates: [String] = []
        // Always prioritize `/embed/v/<id>` (`pro` tier) ahead of `/embed/vt/<id>` (`tiktik` tier),
        // because `/embed/vt/` frequently stalls in Vietnam while `/embed/v/` resolves immediately!
        if let info = Self.extractVideoID(from: primaryURLString),
           info.kind == "vt",
           let vTier = Self.alternateEmbedURL(for: primaryURLString) {
            candidates = [vTier, primaryURLString]
        } else {
            candidates = [primaryURLString]
            if let alt = Self.alternateEmbedURL(for: primaryURLString), alt != primaryURLString {
                candidates.append(alt)
            }
        }

        let validURLs = candidates.compactMap(URL.init(string:))
        guard !validURLs.isEmpty else { return nil }

        // Race `/embed/v/<id>` and `/embed/vt/<id>` with a 1.4s hedge instead of sequential 6.2s + 5.0s timeouts!
        let winner: ExtractedPayload? = await withTaskGroup(of: ExtractedPayload?.self) { group in
            for (idx, embedURL) in validURLs.enumerated() {
                group.addTask {
                    if idx > 0 {
                        try? await Task.compatSleep(milliseconds: 1400)
                        if Task.isCancelled { return nil }
                    }
                    let timeout = idx == 0 ? 6.2 : 5.0
                    let session = await MainActor.run { ExtractionSession() }
                    let extracted = await session.extract(embedURL: embedURL, refererOrigin: originURL, timeoutSeconds: timeout)
                    guard let extracted,
                          extracted.m3u8.contains("#EXTM3U"),
                          !StreamfreeSegmentDecoder.extractSegmentURLs(fromM3U8: extracted.m3u8).isEmpty else {
                        return nil
                    }
                    return extracted
                }
            }
            for await result in group {
                if let result {
                    group.cancelAll()
                    return result
                }
            }
            return nil
        }

        guard let extracted = winner else { return nil }

        if let localURL = await LocalHLSProxyServer.shared.registerStreamfreePlaylist(
            m3u8Text: extracted.m3u8,
            initSegment: extracted.initData,
            checksumHex: extracted.checksumHex,
            userAgent: Self.mobileSafariUA
        ) {
            let hdrs = ["User-Agent": Self.mobileSafariUA]
            Task.detached(priority: .utility) {
                await MeineHLSResourceLoader.shared.prewarmHLSStream(url: localURL, headers: hdrs)
            }
            return ResolvedStream(
                streamURL: localURL.absoluteString,
                headers: hdrs,
                mimeType: "application/vnd.apple.mpegurl"
            )
        }
        return nil
    }

    @MainActor
    private final class ExtractionSession: NSObject, WKScriptMessageHandler, WKNavigationDelegate {
        private var webView: WKWebView?
        private var continuation: CheckedContinuation<ExtractedPayload?, Never>?
        private var didFinish = false
        private var timeoutTask: Task<Void, Never>?

        private static var cachedRuleList: WKContentRuleList?
        private static var didAttemptRuleCompile = false
        private static let fastRuleJSON = #"""
        [
          {"trigger":{"url-filter":"cloudflareinsights\\.com"},"action":{"type":"block"}},
          {"trigger":{"url-filter":".*","resource-type":["style-sheet","image","font","media"]},"action":{"type":"block"}}
        ]
        """#

        private static func ensureFastRuleList() async -> WKContentRuleList? {
            if let cachedRuleList { return cachedRuleList }
            guard !didAttemptRuleCompile else { return nil }
            didAttemptRuleCompile = true
            return await withCheckedContinuation { cont in
                WKContentRuleListStore.default().compileContentRuleList(
                    forIdentifier: "meine.sf.fast.v554",
                    encodedContentRuleList: fastRuleJSON
                ) { list, _ in
                    cachedRuleList = list
                    cont.resume(returning: list)
                }
            }
        }

        private static let hookScript: String = #"""
        (function() {
          try {
            var host = (location && location.hostname || "").toLowerCase();
            if (host.indexOf("streamfree") === -1 && host.indexOf("strmfree") === -1) return;
            if (window.__meineSfHooked) return;
            window.__meineSfHooked = true;

            var posted = false;
            var errTimer = 0;

            function postResult(payload) {
              if (posted) return;
              posted = true;
              if (errTimer) { try { clearInterval(errTimer); } catch (e) {} errTimer = 0; }
              try {
                if (window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.meineSfExtract) {
                  window.webkit.messageHandlers.meineSfExtract.postMessage(payload);
                }
              } catch (e) {}
            }

            function bytesToB64(u8) {
              if (!u8 || !u8.length) return "";
              var chunks = [];
              for (var i = 0; i < u8.length; i += 0x8000) {
                chunks.push(String.fromCharCode.apply(null, u8.subarray(i, i + 0x8000)));
              }
              return btoa(chunks.join(""));
            }

            function bytesToHex(u8) {
              if (!u8 || !u8.length) return "";
              var out = "";
              for (var i = 0; i < u8.length; i++) {
                out += ("0" + (u8[i] & 0xff).toString(16)).slice(-2);
              }
              return out;
            }

            function decodeDataM3U8(uri) {
              var idx = uri.indexOf("base64,");
              if (idx === -1) return "";
              var b64 = uri.slice(idx + 7);
              var bin = atob(b64);
              if (typeof TextDecoder === "function") {
                var u8 = new Uint8Array(bin.length);
                for (var i = 0; i < bin.length; i++) u8[i] = bin.charCodeAt(i) & 0xff;
                return new TextDecoder("utf-8").decode(u8);
              }
              return bin;
            }

            async function extractFromSetup(cfg) {
              try {
                var pl = (cfg && Array.isArray(cfg.playlist) && cfg.playlist[0]) ? cfg.playlist[0] : null;
                var file = (pl && pl.file)
                  || (pl && Array.isArray(pl.sources) && pl.sources[0] && pl.sources[0].file)
                  || (cfg && cfg.file)
                  || "";
                var m3u8 = "";
                if (typeof file === "string" && file.length > 0) {
                  if (file.indexOf("data:") === 0 && file.indexOf("base64,") !== -1) {
                    m3u8 = decodeDataM3U8(file);
                  } else if (file.indexOf("#EXTM3U") !== -1) {
                    m3u8 = file;
                  } else if (/^(?:https?:|blob:)/i.test(file)) {
                    try {
                      var resp = await fetch(file);
                      m3u8 = await resp.text();
                    } catch (fe) {}
                  }
                }

                var fakeHls = { config: { drmSystems: { "url.streamingkeydelivery": {} } } };
                try {
                  if (cfg && cfg.hlsjsConfig && typeof cfg.hlsjsConfig.onHlsInit === "function") {
                    cfg.hlsjsConfig.onHlsInit(fakeHls);
                  }
                } catch (ie) {}

                var initU8 = fakeHls.config && fakeHls.config.initSegments && fakeHls.config.initSegments.default;
                var initB64 = initU8 ? bytesToB64(initU8 instanceof Uint8Array ? initU8 : new Uint8Array(initU8)) : "";

                try {
                  var rini = cfg && cfg.hlsjsConfig && cfg.hlsjsConfig.drmSystems
                    && cfg.hlsjsConfig.drmSystems["url.streamingkeydelivery"]
                    && cfg.hlsjsConfig.drmSystems["url.streamingkeydelivery"].rini;
                  if (typeof rini === "function") {
                    await rini(fakeHls, { frag: { decryptdata: null }, payload: new ArrayBuffer(0) });
                  }
                } catch (re) {}

                var cs = fakeHls.config && fakeHls.config.videoChecksum;
                var checksumHex = cs ? bytesToHex(cs instanceof Uint8Array ? cs : new Uint8Array(cs)) : "";
                if (!checksumHex && m3u8) {
                  var km = m3u8.match(/KEYID="(?:0x)?([0-9a-fA-F]{16,64})"/i);
                  if (km && km[1]) checksumHex = km[1].toLowerCase();
                }

                postResult({
                  ok: !!(m3u8 && m3u8.indexOf("#EXTM3U") !== -1),
                  m3u8: m3u8,
                  initB64: initB64,
                  checksumHex: checksumHex,
                  title: (document && document.title) || "",
                  embedUrl: location.href
                });
              } catch (ex) {
                postResult({ ok: false, error: String(ex && ex.message || ex || "setup_extract_failed") });
              }
            }

            var realJW = null;

            function buildWrapper(orig) {
              var fn = function(target) {
                var container = (typeof target === "string") ? document.getElementById(target) : (target || document.getElementById("hrm-player"));
                var stub = {
                  on: function() { return stub; },
                  once: function() { return stub; },
                  off: function() { return stub; },
                  play: function() { return stub; },
                  pause: function() { return stub; },
                  stop: function() { return stub; },
                  seek: function() { return stub; },
                  remove: function() { return stub; },
                  resize: function() { return stub; },
                  setVolume: function() { return stub; },
                  setMute: function() { return stub; },
                  setPlaybackRate: function() { return stub; },
                  getState: function() { return "idle"; },
                  getPosition: function() { return 0; },
                  getDuration: function() { return 0; },
                  getContainer: function() { return container || document.body; },
                  setup: function(cfg) {
                    Promise.resolve().then(function() { extractFromSetup(cfg); });
                    return stub;
                  }
                };
                return stub;
              };
              try {
                Object.defineProperties(fn, {
                  isHlsSupported: { get: function() { return false; }, set: function() {}, configurable: true },
                  isNativeHlsSupported: { get: function() { return true; }, set: function() {}, configurable: true },
                  version: { get: function() { return orig && orig.version || "8.36.0"; }, configurable: true },
                  api: { get: function() { return orig && orig.api || {}; }, configurable: true },
                  debug: {
                    get: function() { return !!(orig && orig.debug); },
                    set: function(v) { try { if (orig) orig.debug = !!v; } catch (e) {} },
                    configurable: true
                  }
                });
              } catch (e) {}
              return fn;
            }

            var wrappedJW = buildWrapper(null);

            Object.defineProperty(window, "jwplayer", {
              configurable: true,
              enumerable: true,
              get: function() { return wrappedJW || realJW; },
              set: function(v) {
                realJW = v;
                wrappedJW = (typeof v === "function") ? buildWrapper(v) : wrappedJW;
              }
            });

            function checkErrorNode() {
              if (posted) return;
              try {
                var el = document.getElementById("hrm-player");
                if (!el) return;
                var st = (el.getAttribute("data-state") || "").toLowerCase();
                if (st === "loading") return;
                var txt = (el.textContent || "").trim();
                if (txt.length > 0 && (/\(-[1-9]\)/.test(txt) || /not found|không tồn tại|video error|invalid video/i.test(txt))) {
                  postResult({ ok: false, error: txt.slice(0, 160) });
                }
              } catch (e) {}
            }

            errTimer = setInterval(checkErrorNode, 150);
          } catch (e) {}
        })();
        """#

        private static func activeKeyWindow() -> UIWindow? {
            let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            let foreground = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
            return foreground?.windows.first(where: \.isKeyWindow) ?? foreground?.windows.first
        }

        func extract(embedURL: URL, refererOrigin: URL, timeoutSeconds: Double) async -> ExtractedPayload? {
            let cfg = WKWebViewConfiguration()
            cfg.websiteDataStore = .default()
            cfg.allowsInlineMediaPlayback = true
            cfg.mediaTypesRequiringUserActionForPlayback = []
            cfg.defaultWebpagePreferences.allowsContentJavaScript = true
            if let ruleList = await Self.ensureFastRuleList() {
                cfg.userContentController.add(ruleList)
            }
            cfg.userContentController.addUserScript(
                WKUserScript(source: Self.hookScript, injectionTime: .atDocumentStart, forMainFrameOnly: false)
            )
            cfg.userContentController.add(VaxWeakScriptMessageHandler(target: self), name: StreamfreeStreamEngine.handlerName)

            let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 844), configuration: cfg)
            MeineSecurityHardening.hardenWebView(wv)
            wv.customUserAgent = StreamfreeStreamEngine.mobileSafariUA
            wv.navigationDelegate = self
            wv.alpha = 0.01
            wv.isUserInteractionEnabled = false
            wv.accessibilityElementsHidden = true
            wv.clipsToBounds = true
            if let win = Self.activeKeyWindow() {
                win.insertSubview(wv, at: 0)
            }
            self.webView = wv

            let escapedSrc = embedURL.absoluteString
                .replacingOccurrences(of: "&", with: "&amp;")
                .replacingOccurrences(of: "\"", with: "&quot;")
                .replacingOccurrences(of: "<", with: "&lt;")
                .replacingOccurrences(of: ">", with: "&gt;")
            let wrapperHTML = """
            <!DOCTYPE html>
            <html><head><meta charset="utf-8"><meta name="referrer" content="unsafe-url"></head>
            <body style="margin:0;padding:0;background:#000;">
            <iframe src="\(escapedSrc)" referrerpolicy="unsafe-url" allow="autoplay; encrypted-media; fullscreen" allowfullscreen style="width:100vw;height:100vh;border:0;"></iframe>
            </body></html>
            """

            return await withTaskCancellationHandler {
                await withCheckedContinuation { cont in
                    self.continuation = cont
                    wv.loadHTMLString(wrapperHTML, baseURL: refererOrigin)
                    self.timeoutTask = Task { @MainActor [weak self] in
                        try? await Task.sleep(nanoseconds: UInt64(max(2.0, timeoutSeconds) * 1_000_000_000))
                        self?.finish(with: nil)
                    }
                }
            } onCancel: {
                Task { @MainActor [weak self] in
                    self?.finish(with: nil)
                }
            }
        }

        func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
            guard message.name == StreamfreeStreamEngine.handlerName,
                  let dict = message.body as? [String: Any] else { return }
            let ok = (dict["ok"] as? Bool) ?? false
            let m3u8 = (dict["m3u8"] as? String) ?? ""
            guard ok, m3u8.contains("#EXTM3U") else {
                finish(with: nil)
                return
            }
            let initB64 = (dict["initB64"] as? String) ?? ""
            let initData = initB64.isEmpty ? nil : Data(base64Encoded: initB64)
            let checksumHex = (dict["checksumHex"] as? String) ?? ""
            let title = (dict["title"] as? String) ?? ""
            finish(with: ExtractedPayload(m3u8: m3u8, initData: initData, checksumHex: checksumHex, title: title))
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
            let nsErr = error as NSError
            if nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled { return }
            finish(with: nil)
        }

        private func finish(with payload: ExtractedPayload?) {
            guard !didFinish else { return }
            didFinish = true
            timeoutTask?.cancel()
            timeoutTask = nil

            let wv = webView
            webView = nil
            if let wv {
                wv.stopLoading()
                wv.navigationDelegate = nil
                wv.configuration.userContentController.removeScriptMessageHandler(forName: StreamfreeStreamEngine.handlerName)
                wv.configuration.userContentController.removeAllUserScripts()
                wv.loadHTMLString("", baseURL: nil)
                wv.removeFromSuperview()
            }

            let cont = continuation
            continuation = nil
            cont?.resume(returning: payload)
        }
    }
}

// MARK: - Universal Native Stream Decryptor (O(N) P.A.C.K.E.R, Hunter, MacCMS player_aaaa, CryptoJS AES-CBC, Direct HLS/MP4 Unwrapper)

final class UniversalNativeStreamDecryptor: @unchecked Sendable {
    static let shared = UniversalNativeStreamDecryptor()

    struct UnwrappedStream: Sendable {
        let streamURL: String
        let headers: [String: String]
        let subtitles: [(label: String, url: String)]
        let mimeType: String?
    }

    private struct CacheEntry {
        let stream: UnwrappedStream?
        let expiresAt: Date
    }

    private let lock = NSLock()
    private var cache: [String: CacheEntry] = [:]
    private var inFlight: [String: Task<UnwrappedStream?, Never>] = [:]
    private static let maxCacheEntries = 256
    private static let positiveTTL: TimeInterval = 240.0
    private static let negativeTTL: TimeInterval = 25.0

    private init() {
        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            if didEnterBackground || tier >= .critical {
                self?.lock.withLock {
                    self?.cache.removeAll(keepingCapacity: false)
                }
            }
        }
    }

    /// Pure WebKit MSE/EME embed hosts that cannot be unwrapped via plain HTTP HTML inspection.
    static func isMSEOnlyWebEmbedHost(_ rawURL: String) -> Bool {
        let low = rawURL.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let mseMarkers = [
            "vidsrc.", "2embed.", "multiembed.", "autoembed.",
            "short.ink", "short.icu"
        ]
        return mseMarkers.contains { low.contains($0) }
    }

    // MARK: 1. Single-Pass O(N) Dean Edwards P.A.C.K.E.R (`eval(function(p,a,c,k,e,d)...)`) Native Unpacker (<0.1ms)

    private static let maxPackerInputChars = 200_000

    private static let packerRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"eval\s*\(\s*function\s*\(\s*p\s*,\s*a\s*,\s*c\s*,\s*k\s*,\s*e\s*,\s*[dr]\s*\)\s*\{[\s\S]*?\}\s*\(\s*(['"])((?:\\.|(?!\1)[\s\S])*)\1\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*(['"])((?:\\.|(?!\5)[\s\S])*)\5\s*\.split\(\s*['"]\|['"]\s*\)"#,
        options: []
    )

    private static func unescapeJSStringLiteral(_ s: String) -> String {
        guard s.contains("\\") else { return s }
        var out = ""
        out.reserveCapacity(s.count)
        var iter = s.makeIterator()
        while let ch = iter.next() {
            if ch == "\\", let nxt = iter.next() {
                switch nxt {
                case "'": out.append("'")
                case "\"": out.append("\"")
                case "\\": out.append("\\")
                case "n": out.append("\n")
                case "r": out.append("\r")
                case "t": out.append("\t")
                case "/": out.append("/")
                default:
                    out.append("\\")
                    out.append(nxt)
                }
            } else {
                out.append(ch)
            }
        }
        return out
    }

    @inline(__always)
    private static func decodeBase62Token(_ bytes: ArraySlice<UInt8>, radix: Int) -> Int? {
        guard !bytes.isEmpty, radix >= 2, radix <= 62 else { return nil }
        var value = 0
        for b in bytes {
            let digit: Int
            if b >= 48 && b <= 57 {
                digit = Int(b - 48)
            } else if b >= 97 && b <= 122 {
                digit = Int(b - 97) + 10
            } else if b >= 65 && b <= 90 {
                digit = Int(b - 65) + 36
            } else {
                return nil
            }
            guard digit < radix else { return nil }
            let (mul, o1) = value.multipliedReportingOverflow(by: radix)
            if o1 { return nil }
            let (add, o2) = mul.addingReportingOverflow(digit)
            if o2 { return nil }
            value = add
        }
        return value
    }

    @inline(__always)
    private static func isASCIIWordByte(_ b: UInt8) -> Bool {
        (b >= 48 && b <= 57) || (b >= 65 && b <= 90) || (b >= 97 && b <= 122) || b == 95
    }

    static func unpackDeanEdwardsPacker(_ source: String) -> [String] {
        guard source.utf8.count <= maxPackerInputChars,
              source.contains("p,a,c,k,e,") || source.contains("p, a, c, k, e,"),
              let rx = packerRegex else { return [] }
        let ns = source as NSString
        guard ns.length <= maxPackerInputChars else { return [] }
        let matches = rx.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return [] }

        var results: [String] = []
        results.reserveCapacity(matches.count)
        for m in matches.prefix(8) where m.numberOfRanges >= 7 {
            let rawPayload = unescapeJSStringLiteral(ns.substring(with: m.range(at: 2)))
            let radix = Int(ns.substring(with: m.range(at: 3))) ?? 36
            let count = Int(ns.substring(with: m.range(at: 4))) ?? 0
            let rawSym = unescapeJSStringLiteral(ns.substring(with: m.range(at: 6)))
            guard radix >= 2, radix <= 62, count > 0 else { continue }
            let symbols = rawSym.components(separatedBy: "|")
            let symUTF8: [[UInt8]] = symbols.map { Array($0.utf8) }

            let inputBytes = Array(rawPayload.utf8)
            var outBytes: [UInt8] = []
            outBytes.reserveCapacity(inputBytes.count * 2)

            var i = 0
            let n = inputBytes.count
            while i < n {
                if isASCIIWordByte(inputBytes[i]) {
                    let start = i
                    while i < n && isASCIIWordByte(inputBytes[i]) { i += 1 }
                    let slice = inputBytes[start..<i]
                    if let idx = decodeBase62Token(slice, radix: radix),
                       idx < count,
                       idx < symUTF8.count,
                       !symUTF8[idx].isEmpty {
                        outBytes.append(contentsOf: symUTF8[idx])
                    } else {
                        outBytes.append(contentsOf: slice)
                    }
                } else {
                    outBytes.append(inputBytes[i])
                    i += 1
                }
            }
            if let unpacked = String(bytes: outBytes, encoding: .utf8), !unpacked.isEmpty {
                results.append(unpacked)
            }
        }
        return results
    }

    // MARK: 2. Native Hunter `(function(h,u,n,t,e,r)...)` Deobfuscator (<0.15ms)

    private static let hunterRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"function\s*\(\s*h\s*,\s*u\s*,\s*n\s*,\s*t\s*,\s*e\s*,\s*r\s*\)\s*\{[\s\S]*?\}\s*\(\s*["']([^"']+)["']\s*,\s*\d+\s*,\s*["']([^"']+)["']\s*,\s*(\d+)\s*,\s*(\d+)\s*,\s*\d+\s*\)"#,
        options: []
    )

    static func unpackHunterObfuscation(_ source: String) -> [String] {
        guard (source.contains("h,u,n,t,e,r") || source.contains("h, u, n, t, e, r")),
              let rx = hunterRegex else { return [] }
        let ns = source as NSString
        let matches = rx.matches(in: source, range: NSRange(location: 0, length: min(ns.length, 500_000)))
        guard !matches.isEmpty else { return [] }

        var results: [String] = []
        for m in matches.prefix(4) where m.numberOfRanges >= 5 {
            let encoded = ns.substring(with: m.range(at: 1))
            let charset = Array(ns.substring(with: m.range(at: 2)))
            let offset = Int(ns.substring(with: m.range(at: 3))) ?? 0
            let base = Int(ns.substring(with: m.range(at: 4))) ?? 0
            guard base >= 2, base < charset.count else { continue }

            let delimiter = charset[base]
            var digitMap: [Character: Int] = [:]
            for idx in 0..<base {
                digitMap[charset[idx]] = idx
            }

            var out = ""
            out.reserveCapacity(encoded.count / 2)
            for token in encoded.split(separator: delimiter) where !token.isEmpty {
                var val = 0
                var valid = true
                for ch in token {
                    guard let d = digitMap[ch] else { valid = false; break }
                    val = val * base + d
                }
                let code = val - offset
                if valid, code > 0, code < 0x110000, let scalar = UnicodeScalar(code) {
                    out.append(Character(scalar))
                }
            }
            if !out.isEmpty {
                results.append(out)
            }
        }
        return results
    }

    // MARK: 3. Native MacCMS `player_aaaa` / `player_data` Decryptor (`encrypt`: 0 plain, 1 unescape, 2 Base64+unescape)

    private static let macCMSRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:player_aaaa|player_data)\s*=\s*(\{[^\n;<]{10,8192}\})"#,
        options: []
    )

    private static func jsUnescape(_ raw: String) -> String {
        var s = raw
        if s.contains("%u") || s.contains("%U") {
            let pattern = #"%[uU]([0-9a-fA-F]{4})"#
            if let rx = try? NSRegularExpression(pattern: pattern) {
                let ns = s as NSString
                var out = ""
                var last = 0
                for m in rx.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
                    out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
                    let hex = ns.substring(with: m.range(at: 1))
                    if let cp = UInt32(hex, radix: 16), let sc = UnicodeScalar(cp) {
                        out.append(Character(sc))
                    }
                    last = m.range.location + m.range.length
                }
                out += ns.substring(from: last)
                s = out
            }
        }
        return s.removingPercentEncoding ?? s
    }

    static func extractMacCMSPlayerURL(_ html: String) -> String? {
        guard (html.contains("player_aaaa") || html.contains("player_data")),
              let rx = macCMSRegex else { return nil }
        let ns = html as NSString
        guard let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: min(ns.length, 400_000))),
              m.numberOfRanges >= 2 else { return nil }
        let jsonStr = ns.substring(with: m.range(at: 1))
        guard let data = jsonStr.data(using: .utf8),
              let obj = JSONValue.decodeFast(from: data)?.object,
              let rawURL = obj["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawURL.isEmpty else { return nil }
        let encMode = obj["encrypt"]?.int ?? Int(obj["encrypt"]?.string ?? "0") ?? 0
        var decoded = rawURL.replacingOccurrences(of: "\\/", with: "/")
        if encMode == 2 {
            if let b64 = VBookJSRuntime.decodeFlexibleBase64(decoded),
               let str = String(data: b64, encoding: .utf8) ?? String(data: b64, encoding: .isoLatin1) {
                decoded = jsUnescape(str)
            }
        } else if encMode == 1 {
            decoded = jsUnescape(decoded)
        }
        decoded = decoded.trimmingCharacters(in: .whitespacesAndNewlines)
        guard decoded.hasPrefix("http://") || decoded.hasPrefix("https://") else { return nil }
        return decoded
    }

    // MARK: 4. Inline CryptoJS.AES.decrypt, Onflix `enc_` Hex-XOR, AES-GCM & `atob(...)` Native Unwrappers

    private static let inlineCryptoJSRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"CryptoJS\.AES\.decrypt\(\s*(['"])([^'"]{16,8192})\1\s*,\s*(['"])([^'"]{1,128})\3"#,
        options: []
    )
    private static let inlineAtobRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"atob\(\s*(['"])([A-Za-z0-9+/=_-]{20,4096})\1\s*\)"#,
        options: []
    )
    private static let inlineOnflixEncRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\b(enc_[0-9a-fA-F]{20,2048})\b"#,
        options: []
    )
    private static let inlineAesGcmRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"decryptAesGcm\(\s*(['"])([^'"]{4,256})\1\s*,\s*(['"])([^'"]{4,256})\3\s*,\s*(['"])([^'"]{16,16384})\5\s*\)"#,
        options: []
    )

    /// Native port of Onflix / Film4 / VaxTV `onflixDecodeEnc`: strips `enc_`, hex-decodes, XORs with repeating key,
    /// and percent-decodes in `<0.1ms` with zero JS runtime overhead.
    static func onflixDecodeEnc(_ raw: String, key: String = "onflix_secure_stream_v2_2026") -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.lowercased().hasPrefix("enc_"), !key.isEmpty else { return nil }
        let hex = String(trimmed.dropFirst(4))
        guard hex.count >= 16, hex.count % 2 == 0,
              let cipherBytes = VaxJSRuntime.decodeHex(hex), !cipherBytes.isEmpty else {
            return nil
        }
        let keyBytes = Array(key.utf8)
        guard !keyBytes.isEmpty else { return nil }
        var plainBytes = [UInt8](repeating: 0, count: cipherBytes.count)
        for i in 0..<cipherBytes.count {
            plainBytes[i] = cipherBytes[i] ^ keyBytes[i % keyBytes.count]
        }
        let rawStr = String(bytes: plainBytes, encoding: .utf8) ?? String(bytes: plainBytes, encoding: .isoLatin1) ?? ""
        guard !rawStr.isEmpty else { return nil }
        let decoded = (rawStr.removingPercentEncoding ?? rawStr).trimmingCharacters(in: .whitespacesAndNewlines)
        return decoded.isEmpty ? nil : decoded
    }

    static func decryptInlinePayloads(_ source: String) -> [String] {
        var out: [String] = []
        let ns = source as NSString
        let scanRange = NSRange(location: 0, length: min(ns.length, 400_000))
        if source.contains("CryptoJS"), let rx = inlineCryptoJSRegex {
            for m in rx.matches(in: source, range: scanRange).prefix(6) where m.numberOfRanges >= 5 {
                let ct = ns.substring(with: m.range(at: 2))
                let pass = ns.substring(with: m.range(at: 4))
                let plain = VaxJSRuntime.cryptoJSAesDecrypt(passphrase: pass, payload: ct)
                if !plain.isEmpty { out.append(plain) }
            }
        }
        if source.contains("enc_"), let rx = inlineOnflixEncRegex {
            var seenEnc = Set<String>()
            for m in rx.matches(in: source, range: scanRange).prefix(6) where m.numberOfRanges >= 2 {
                let encToken = ns.substring(with: m.range(at: 1))
                guard seenEnc.insert(encToken).inserted else { continue }
                if let decoded = onflixDecodeEnc(encToken), !decoded.isEmpty {
                    out.append(decoded)
                }
            }
        }
        if source.contains("decryptAesGcm"), let rx = inlineAesGcmRegex {
            for m in rx.matches(in: source, range: scanRange).prefix(6) where m.numberOfRanges >= 7 {
                let a1 = ns.substring(with: m.range(at: 2))
                let a2 = ns.substring(with: m.range(at: 4))
                let a3 = ns.substring(with: m.range(at: 6))
                let plain = VaxJSRuntime.aesGCMDecrypt(arg1: a1, arg2: a2, arg3: a3)
                if !plain.isEmpty { out.append(plain) }
            }
        }
        if source.contains("#ENC-AESGCM"),
           let plainPlaylist = VaxUpstreamEngine.decryptViCDNPlaylist(source),
           !plainPlaylist.isEmpty {
            out.append(plainPlaylist)
        }
        if source.contains("atob("), let rx = inlineAtobRegex {
            for m in rx.matches(in: source, range: scanRange).prefix(10) where m.numberOfRanges >= 3 {
                let b64 = ns.substring(with: m.range(at: 2))
                if let d = VBookJSRuntime.decodeFlexibleBase64(b64),
                   let s = String(data: d, encoding: .utf8), !s.isEmpty {
                    out.append(s)
                }
            }
        }
        return out
    }

    // MARK: 5. Direct Playable Stream & Subtitle Extractor Across Raw + Unpacked Buffers

    private static let keyedMediaURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:["']?(?:file|hls|m3u8Url|m3u8_url|videoUrl|video_url|streamUrl|stream_url|source|src)["']?\s*[:=]\s*["'])((?:https?:)?//[^"'<>\\\s]+)"#,
        options: [.caseInsensitive]
    )
    private static let directHLSRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(https?://[^\s"'<>\\)]+?\.m3u8(?:\?[^\s"'<>\\)]*)?)"#,
        options: [.caseInsensitive]
    )
    private static let directMP4Regex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(https?://[^\s"'<>\\)]+?\.mp4(?:\?[^\s"'<>\\)]*)?)"#,
        options: [.caseInsensitive]
    )
    private static let subtitleURLRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(https?://[^\s"'<>\\)]+?\.(?:vtt|srt)(?:\?[^\s"'<>\\)]*)?)"#,
        options: [.caseInsensitive]
    )

    private static func normalizeEscapedURL(_ raw: String, pageURL: URL?) -> String? {
        var s = raw
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u002f", with: "/")
            .replacingOccurrences(of: "\\u002F", with: "/")
            .replacingOccurrences(of: "\\x2f", with: "/")
            .replacingOccurrences(of: "\\x2F", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "&amp;", with: "&")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("//") {
            let scheme = pageURL?.scheme ?? "https"
            s = "\(scheme):\(s)"
        } else if s.hasPrefix("/"), let pageURL,
                  let abs = URL(string: s, relativeTo: pageURL)?.absoluteString {
            s = abs
        }
        let low = s.lowercased()
        guard (low.hasPrefix("http://") || low.hasPrefix("https://")),
              URL(string: s) != nil,
              !low.contains("/2s_2026.m3u8"),
              !LiveMangaSourceEngine.isBlockedSentinelStreamURL(s) else { return nil }
        let nonVideoExt = [".jpg", ".jpeg", ".png", ".webp", ".gif", ".svg", ".css", ".js", ".woff", ".ico", ".vtt", ".srt"]
        let pathOnly = (URL(string: s)?.path ?? low).lowercased()
        if nonVideoExt.contains(where: { pathOnly.hasSuffix($0) }) { return nil }
        let adTokens = ["doubleclick.", "googlesyndication.", "vast", "preroll", "popads", "exoclick", "juicyads"]
        if adTokens.contains(where: { low.contains($0) }) { return nil }
        return s
    }

    private static let jsBlockCommentStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?s)/\*.*?\*/"#,
        options: []
    )
    private static let jsLineCommentStripRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?m)(?:^|[;\s{}(),])//[^\r\n]*"#,
        options: []
    )

    static func stripJavaScriptCommentsPreservingURLs(_ source: String) -> String {
        guard source.contains("//") || source.contains("/*") else { return source }
        var out = source
        if out.contains("/*"), let blockRx = jsBlockCommentStripRegex {
            let r = NSRange(location: 0, length: (out as NSString).length)
            out = blockRx.stringByReplacingMatches(in: out, options: [], range: r, withTemplate: " ")
        }
        if out.contains("//"), let lineRx = jsLineCommentStripRegex {
            let r = NSRange(location: 0, length: (out as NSString).length)
            out = lineRx.stringByReplacingMatches(in: out, options: [], range: r, withTemplate: " ")
        }
        return out
    }

    static func extractPlayableStreamFromHTML(
        _ html: String,
        pageURL: URL? = nil
    ) -> (streamURL: String, subtitles: [(label: String, url: String)])? {
        guard !html.isEmpty else { return nil }

        // Check MacCMS `player_aaaa` first
        if let macURL = extractMacCMSPlayerURL(html),
           let normMac = normalizeEscapedURL(macURL, pageURL: pageURL) {
            let low = normMac.lowercased()
            if low.contains(".m3u8") || low.contains(".mp4") || low.contains("/hls/") {
                return (normMac, [])
            }
        }

        var buffers: [String] = []
        // Prioritize unpacked obfuscated scripts ahead of outer HTML so packed player configs win over page chrome!
        let packed = unpackDeanEdwardsPacker(html)
        buffers.append(contentsOf: packed)
        let hunter = unpackHunterObfuscation(html)
        buffers.append(contentsOf: hunter)
        for p in packed {
            buffers.append(contentsOf: decryptInlinePayloads(p))
        }
        for h in hunter {
            buffers.append(contentsOf: decryptInlinePayloads(h))
        }
        buffers.append(contentsOf: decryptInlinePayloads(html))
        buffers.append(html)

        var hlsCandidates: [String] = []
        var mp4Candidates: [String] = []
        var subtitles: [(label: String, url: String)] = []
        var seenURLs = Set<String>()
        var seenSubs = Set<String>()

        for buf in buffers {
            let commentFreeBuf = stripJavaScriptCommentsPreservingURLs(buf)
            let normalizedBuf = commentFreeBuf
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "\\u002f", with: "/")
                .replacingOccurrences(of: "\\u002F", with: "/")
                .replacingOccurrences(of: "\\x2f", with: "/")
                .replacingOccurrences(of: "\\x2F", with: "/")
            let ns = normalizedBuf as NSString
            let range = NSRange(location: 0, length: min(ns.length, 400_000))

            if let rx = directHLSRegex {
                for m in rx.matches(in: normalizedBuf, range: range).prefix(10) where m.numberOfRanges >= 2 {
                    if let u = normalizeEscapedURL(ns.substring(with: m.range(at: 1)), pageURL: pageURL),
                       seenURLs.insert(u).inserted {
                        hlsCandidates.append(u)
                    }
                }
            }
            if let rx = keyedMediaURLRegex {
                for m in rx.matches(in: normalizedBuf, range: range).prefix(12) where m.numberOfRanges >= 2 {
                    guard let u = normalizeEscapedURL(ns.substring(with: m.range(at: 1)), pageURL: pageURL) else { continue }
                    let low = u.lowercased()
                    if low.contains(".m3u8") || low.contains("/hls/") || low.contains("master.txt") || low.contains("playlist") {
                        if seenURLs.insert(u).inserted { hlsCandidates.append(u) }
                    } else if low.contains(".mp4") || low.contains("mime=video") || low.contains("videoplayback") {
                        if seenURLs.insert(u).inserted { mp4Candidates.append(u) }
                    }
                }
            }
            if hlsCandidates.isEmpty, let rx = directMP4Regex {
                for m in rx.matches(in: normalizedBuf, range: range).prefix(8) where m.numberOfRanges >= 2 {
                    if let u = normalizeEscapedURL(ns.substring(with: m.range(at: 1)), pageURL: pageURL),
                       seenURLs.insert(u).inserted {
                        mp4Candidates.append(u)
                    }
                }
            }
            if let rx = subtitleURLRegex {
                for m in rx.matches(in: normalizedBuf, range: range).prefix(6) where m.numberOfRanges >= 2 {
                    let subRaw = ns.substring(with: m.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
                    if (subRaw.hasPrefix("http://") || subRaw.hasPrefix("https://")),
                       !subRaw.lowercased().contains("thumbnails"),
                       !subRaw.lowercased().contains("sprites"),
                       seenSubs.insert(subRaw).inserted {
                        subtitles.append((label: subtitles.isEmpty ? "Vietsub" : "Phụ đề \(subtitles.count + 1)", url: subRaw))
                    }
                }
            }
        }

        // Prefer master / index `.m3u8` over variant or `.mp4`
        if let master = hlsCandidates.first(where: { $0.lowercased().contains("master") || $0.lowercased().contains("index") }) ?? hlsCandidates.first {
            return (master, subtitles)
        }
        if let mp4 = mp4Candidates.first {
            return (mp4, subtitles)
        }
        return nil
    }

    // MARK: 6. Fast Coalesced HTTP Embed Unwrapper (`<3.2s`, 1-Hop Iframe Follow + Instant HLS Prewarm)

    func unwrapEmbedURL(_ rawURL: String, headers: [String: String] = [:], skipKnownHostCheck: Bool = false) async -> UnwrappedStream? {
        if Task.isCancelled { return nil }
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://"),
              !Self.isMSEOnlyWebEmbedHost(trimmed),
              URL(string: trimmed) != nil else { return nil }

        let referer = headers.first(where: { $0.key.lowercased() == "referer" })?.value ?? ""
        let cacheKey = "\(trimmed)|\(referer)"

        let lookup: (hit: Bool, value: UnwrappedStream?) = lock.withLock {
            let now = Date()
            if let entry = cache[cacheKey], entry.expiresAt > now {
                return (true, entry.stream)
            }
            cache.removeValue(forKey: cacheKey)
            return (false, nil)
        }
        if lookup.hit { return lookup.value }

        let task: Task<UnwrappedStream?, Never> = lock.withLock {
            if let existing = inFlight[cacheKey] { return existing }
            let created = Task<UnwrappedStream?, Never> { [weak self] in
                let resolved = await Self.performHTTPUnwrap(urlStr: trimmed, headers: headers, depth: 0, skipKnownHostCheck: skipKnownHostCheck)
                if let self {
                    self.lock.withLock {
                        self.inFlight.removeValue(forKey: cacheKey)
                        let now = Date()
                        let ttl = (resolved != nil) ? Self.positiveTTL : Self.negativeTTL
                        self.cache[cacheKey] = CacheEntry(stream: resolved, expiresAt: now.addingTimeInterval(ttl))
                        if self.cache.count > 96 {
                            self.cache = self.cache.filter { $0.value.expiresAt > now }
                        }
                        if self.cache.count > Self.maxCacheEntries {
                            let overflow = self.cache.count - Self.maxCacheEntries
                            let oldestKeys = self.cache
                                .sorted { $0.value.expiresAt < $1.value.expiresAt }
                                .prefix(overflow)
                                .map(\.key)
                            for k in oldestKeys {
                                self.cache.removeValue(forKey: k)
                            }
                        }
                    }
                }
                return resolved
            }
            inFlight[cacheKey] = created
            return created
        }

        final class WaitGate: @unchecked Sendable {
            private let lock = NSLock()
            private var resumed = false
            private var continuation: CheckedContinuation<UnwrappedStream?, Never>?
            private var pendingValue: UnwrappedStream?

            func start(_ cont: CheckedContinuation<UnwrappedStream?, Never>) -> Bool {
                lock.lock()
                if resumed {
                    let val = pendingValue
                    lock.unlock()
                    cont.resume(returning: val)
                    return false
                }
                continuation = cont
                lock.unlock()
                return true
            }

            func finish(_ value: UnwrappedStream?) {
                lock.lock()
                guard !resumed else {
                    lock.unlock()
                    return
                }
                resumed = true
                if let cont = continuation {
                    continuation = nil
                    lock.unlock()
                    cont.resume(returning: value)
                } else {
                    pendingValue = value
                    lock.unlock()
                }
            }
        }
        let gate = WaitGate()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                guard gate.start(cont) else { return }
                Task {
                    let val = await task.value
                    gate.finish(val)
                }
            }
        } onCancel: {
            gate.finish(nil)
        }
    }

    private static func performHTTPUnwrap(urlStr: String, headers: [String: String], depth: Int, skipKnownHostCheck: Bool = false) async -> UnwrappedStream? {
        if Task.isCancelled || depth > 1 { return nil }

        // 0) Delegate directly to specialized native embed engines if matched (Streamfree, Abyss/Hydrax, StreamVSMov, StreamC, OK.ru)
        if !(depth == 0 && skipKnownHostCheck),
           let known = await VaxUpstreamEngine.resolveKnownEmbedHostIfMatched(urlStr, headers: headers),
           !known.streamURL.isEmpty,
           !known.prefersWebView {
            let subs = known.subtitles.map { (label: $0.label.isEmpty ? "Phụ đề" : $0.label, url: $0.url) }
            return UnwrappedStream(
                streamURL: known.streamURL,
                headers: known.headers,
                subtitles: subs,
                mimeType: known.mimeType
            )
        }

        guard let targetURL = URL(string: urlStr) else { return nil }
        var req = URLRequest(url: targetURL)
        req.timeoutInterval = 3.4
        req.setValue("text/html,application/xhtml+xml,application/vnd.apple.mpegurl,*/*;q=0.8", forHTTPHeaderField: "Accept")
        req.setValue("vi-VN,vi;q=0.9,en-US;q=0.8", forHTTPHeaderField: "Accept-Language")
        for (k, v) in headers where !v.isEmpty {
            let lk = k.lowercased()
            if lk == "accept-encoding" || VaxHTTPReqSpec.isVaxPseudoHeader(lk) { continue }
            req.setValue(v, forHTTPHeaderField: k)
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        }
        if req.value(forHTTPHeaderField: "Referer") == nil,
           let scheme = targetURL.scheme, let host = targetURL.host {
            req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        let data: Data
        let finalURL: URL
        let cType: String
        var isBoundedDirectMedia = false
        switch await VaxUpstreamEngine.VaxBoundedFetchPool.shared.run(request: req, maxBytes: 1_500_000) {
        case .directMedia(let mime, let redirectedURL):
            let mimeLow = (mime ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            let isMediaMime = mimeLow.contains("mpegurl")
                || mimeLow.hasPrefix("video/") || mimeLow.contains("video/")
                || mimeLow.hasPrefix("audio/") || mimeLow.contains("audio/")
            guard isMediaMime else { return nil }
            data = Data()
            finalURL = redirectedURL ?? targetURL
            cType = mimeLow
            isBoundedDirectMedia = true
        case .text(let status, let bodyData, let ct, let redirectedURL):
            guard (200..<300).contains(status), !bodyData.isEmpty else { return nil }
            data = bodyData
            finalURL = redirectedURL ?? targetURL
            cType = ct.lowercased()
        case .challengeStatus, .failed:
            return nil
        }

        let embedOrigin: String = {
            if let s = finalURL.scheme, let h = finalURL.host {
                if let p = finalURL.port { return "\(s)://\(h):\(p)" }
                return "\(s)://\(h)"
            }
            return ""
        }()

        func buildPlaybackHeaders(preserveExplicitInputHeaders: Bool = false) -> [String: String] {
            var out: [String: String] = [
                "User-Agent": req.value(forHTTPHeaderField: "User-Agent") ?? LiveMangaSourceEngine.browserUA
            ]
            if preserveExplicitInputHeaders {
                if let explicitRef = headers.first(where: { $0.key.lowercased() == "referer" })?.value, !explicitRef.isEmpty {
                    out["Referer"] = explicitRef
                } else if !embedOrigin.isEmpty {
                    out["Referer"] = embedOrigin + "/"
                }
                if let explicitOrigin = headers.first(where: { $0.key.lowercased() == "origin" })?.value,
                   let sanitizedOrigin = VaxUpstreamEngine.sanitizeExplicitOriginHeader(explicitOrigin) {
                    out["Origin"] = sanitizedOrigin
                } else if !embedOrigin.isEmpty {
                    out["Origin"] = embedOrigin
                }
                if let explicitCookie = headers.first(where: { $0.key.lowercased() == "cookie" })?.value,
                   !explicitCookie.isEmpty,
                   finalURL.host?.lowercased() == targetURL.host?.lowercased() {
                    out["Cookie"] = explicitCookie
                }
                return out
            }
            if !embedOrigin.isEmpty {
                out["Referer"] = embedOrigin + "/"
                out["Origin"] = embedOrigin
            } else if let ref = req.value(forHTTPHeaderField: "Referer") {
                out["Referer"] = ref
            }
            return out
        }

        // 1) Direct HLS playlist or direct video/audio response after redirect (headers-only abort for video/audio via VaxBoundedFetchPool)
        if isBoundedDirectMedia || cType.contains("mpegurl") || cType.hasPrefix("video/") || cType.hasPrefix("audio/") {
            let playHdrs = buildPlaybackHeaders(preserveExplicitInputHeaders: isBoundedDirectMedia)
            let sURL = finalURL.absoluteString
            if let h = finalURL.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: playHdrs, allowHTTP: finalURL.scheme?.lowercased() == "http")
            }
            let resolvedMime: String = {
                if cType.contains("mpegurl") { return "application/vnd.apple.mpegurl" }
                if let base = cType.split(separator: ";").first.map({ String($0).trimmingCharacters(in: .whitespacesAndNewlines) }),
                   (base.hasPrefix("video/") || base.hasPrefix("audio/")) {
                    return base
                }
                return cType.contains("audio/") ? "audio/mp4" : "video/mp4"
            }()
            return UnwrappedStream(
                streamURL: sURL,
                headers: playHdrs,
                subtitles: [],
                mimeType: resolvedMime
            )
        }

        guard !data.isEmpty, data.count <= 1_500_000,
              let text = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) else {
            return nil
        }

        if text.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("#EXTM3U") {
            let playHdrs = buildPlaybackHeaders()
            let sURL = finalURL.absoluteString
            if let h = finalURL.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: playHdrs, allowHTTP: finalURL.scheme?.lowercased() == "http")
            }
            Task.detached(priority: .utility) {
                await MeineHLSResourceLoader.shared.prewarmHLSStream(url: finalURL, headers: playHdrs)
            }
            return UnwrappedStream(
                streamURL: sURL,
                headers: playHdrs,
                subtitles: [],
                mimeType: "application/vnd.apple.mpegurl"
            )
        }

        // 2) Run native deobfuscators (P.A.C.K.E.R, Hunter, MacCMS `player_aaaa`, CryptoJS AES, `atob`, JWPlayer/Hls.js)
        if let extracted = extractPlayableStreamFromHTML(text, pageURL: finalURL) {
            let playHdrs = buildPlaybackHeaders()
            if let streamU = URL(string: extracted.streamURL) {
                if let h = streamU.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: playHdrs, allowHTTP: streamU.scheme?.lowercased() == "http")
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: extracted.streamURL, headers: playHdrs)
                if extracted.streamURL.lowercased().contains(".m3u8") {
                    Task.detached(priority: .utility) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: streamU, headers: playHdrs)
                    }
                }
            }
            return UnwrappedStream(
                streamURL: extracted.streamURL,
                headers: playHdrs,
                subtitles: extracted.subtitles,
                mimeType: extracted.streamURL.lowercased().contains(".m3u8") ? "application/vnd.apple.mpegurl" : nil
            )
        }

        // 3) 1-hop nested `<iframe>` wrapper follow (e.g. `player.php` -> `streamfree.vip/embed/...` or inner player)
        if depth == 0,
           let macNested = extractMacCMSPlayerURL(text),
           macNested != urlStr {
            var innerHdrs = headers
            if !embedOrigin.isEmpty { innerHdrs["Referer"] = embedOrigin + "/" }
            if let nested = await performHTTPUnwrap(urlStr: macNested, headers: innerHdrs, depth: 1) {
                return nested
            }
        }
        if depth == 0,
           let rx = try? NSRegularExpression(pattern: #"(?is)<iframe\b[^>]*?\b(?:data-src|src)\s*=\s*["']([^"']+)["']"#) {
            let ns = text as NSString
            var iframeURLs: [String] = []
            for m in rx.matches(in: text, range: NSRange(location: 0, length: min(ns.length, 250_000))) where m.numberOfRanges >= 2 {
                var rawSrc = ns.substring(with: m.range(at: 1))
                    .replacingOccurrences(of: "\\/", with: "/")
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if rawSrc.hasPrefix("//") {
                    rawSrc = "\(finalURL.scheme ?? "https"):\(rawSrc)"
                } else if rawSrc.hasPrefix("/") {
                    rawSrc = "\(embedOrigin)\(rawSrc)"
                }
                let low = rawSrc.lowercased()
                guard (low.hasPrefix("http://") || low.hasPrefix("https://")),
                      rawSrc != urlStr,
                      !low.contains("googletagmanager"),
                      !low.contains("doubleclick"),
                      !low.contains("recaptcha"),
                      !low.contains("challenges.cloudflare"),
                      !iframeURLs.contains(rawSrc) else { continue }
                iframeURLs.append(rawSrc)
                if iframeURLs.count >= 3 { break }
            }
            if !iframeURLs.isEmpty {
                var innerHdrs = headers
                if !embedOrigin.isEmpty { innerHdrs["Referer"] = embedOrigin + "/" }
                let capturedHdrs = innerHdrs
                if iframeURLs.count == 1 {
                    if let nested = await performHTTPUnwrap(urlStr: iframeURLs[0], headers: capturedHdrs, depth: 1) {
                        return nested
                    }
                } else {
                    let hit: UnwrappedStream? = await withTaskGroup(of: UnwrappedStream?.self) { group in
                        for target in iframeURLs {
                            group.addTask {
                                if Task.isCancelled { return nil }
                                return await performHTTPUnwrap(urlStr: target, headers: capturedHdrs, depth: 1)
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
                    if let hit { return hit }
                }
            }
        }

        return nil
    }
}

// MARK: - Meine Plugin Upstream Engine (Novel, Movie, Anime & Short Execution + Mirrors + Subtitles + Legacy Vax Compat)

enum VaxUpstreamEngine {
    static let detailPrefix = "vax://detail|"
    static let novelPrefix = "vax://novel|"
    static let videoPrefix = "vax://video|"
    static let meineDetailPrefix = "meine://detail|"
    static let meineNovelPrefix = "meine://novel|"
    static let meineVideoPrefix = "meine://video|"

    private static let browserUA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36"

    /// Unified dead-host facade delegating directly to `SharedDeadHostCache.shared` (4-strike threshold, 15s max TTL, zero timeout strikes).
    private final class DeadHostCache: @unchecked Sendable {
        static let shared = DeadHostCache()

        func isDead(_ host: String) -> Bool {
            SharedDeadHostCache.shared.isDeadHost(host)
        }

        func markDead(_ host: String) {
            SharedDeadHostCache.shared.recordInfrastructureFailure(forHost: host)
        }

        func clearHost(_ hostOrURL: String) {
            SharedDeadHostCache.shared.clearHost(hostOrURL)
        }

        func clearAll() {
            SharedDeadHostCache.shared.clearAll()
        }
    }

    /// 10-minute in-memory cache for `getManifest()` keyed by `(scriptURL, effectiveDomainOverride)` so opening episodes
    /// never re-executes `getManifest()` in JS while instantly respecting user domain override updates.
    fileprivate final class VaxManifestCache: @unchecked Sendable {
        static let shared = VaxManifestCache()
        private let lock = NSLock()
        private var entries: [String: (manifest: JSONValue, cachedAt: Date)] = [:]
        private let ttl: TimeInterval = 600.0
        private let maxEntries = 256

        static func cacheKey(scriptURL: String, effectiveOverride: String?) -> String {
            let normScript = scriptURL.trimmingCharacters(in: .whitespacesAndNewlines)
            let normOv = VaxDomainOverrideRegistry.sanitizeURL(effectiveOverride).lowercased()
            return "\(normScript)|\(normOv)"
        }

        func get(_ key: String) -> JSONValue? {
            let now = Date()
            return lock.withLock {
                guard let hit = entries[key] else { return nil }
                if now.timeIntervalSince(hit.cachedAt) > ttl {
                    entries.removeValue(forKey: key)
                    return nil
                }
                return hit.manifest
            }
        }

        func set(_ key: String, manifest: JSONValue) {
            lock.withLock {
                if entries.count >= maxEntries {
                    let now = Date()
                    entries = entries.filter { now.timeIntervalSince($0.value.cachedAt) <= ttl }
                    if entries.count >= maxEntries,
                       let oldest = entries.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                        entries.removeValue(forKey: oldest)
                    }
                }
                entries[key] = (manifest, Date())
            }
        }

        func invalidateAll() {
            lock.withLock { entries.removeAll() }
        }
    }

    private final class ResolvedStreamCache: @unchecked Sendable {
        static let shared = ResolvedStreamCache()
        private let lock = NSLock()
        private var entries: [String: (stream: VaxResolvedVideoStream, cachedAt: Date, ttl: TimeInterval)] = [:]
        private let defaultTTL: TimeInterval = 90
        private let inlineSessionTTL: TimeInterval = 60
        private let maxEntries = 32

        func get(_ key: String) -> VaxResolvedVideoStream? {
            let now = Date()
            let hit: VaxResolvedVideoStream? = lock.withLock {
                guard let entry = entries[key] else { return nil }
                if now.timeIntervalSince(entry.cachedAt) > entry.ttl {
                    entries.removeValue(forKey: key)
                    return nil
                }
                return entry.stream
            }
            guard let hit else { return nil }
            let low = hit.streamURL.lowercased()
            if low.hasPrefix("meine-abyss://"),
               let url = URL(string: hit.streamURL),
               !AbyssHydraxStreamEngine.shared.hasActiveSession(forURL: url) {
                lock.withLock { _ = entries.removeValue(forKey: key) }
                return nil
            }
            return hit
        }

        func set(_ key: String, stream: VaxResolvedVideoStream) {
            let low = stream.streamURL.lowercased()
            let entryTTL: TimeInterval
            if low.hasPrefix("http://") || low.hasPrefix("https://") {
                entryTTL = defaultTTL
            } else if low.hasPrefix("meine-abyss://") || low.hasPrefix("meine-hls-inline://") {
                entryTTL = inlineSessionTTL
            } else {
                return
            }
            lock.withLock {
                if entries.count >= maxEntries {
                    if let oldest = entries.min(by: { $0.value.cachedAt < $1.value.cachedAt })?.key {
                        entries.removeValue(forKey: oldest)
                    }
                }
                entries[key] = (stream, Date(), entryTTL)
            }
        }

        func clearAll() {
            lock.withLock { entries.removeAll() }
        }
    }

    static func invalidateManifestAndStreamCaches() {
        VaxManifestCache.shared.invalidateAll()
        ResolvedStreamCache.shared.clearAll()
        KnownEmbedHostCache.shared.clearAll()
        PendingSniffEmbedCache.shared.clearAll()
        VaxShortGETCache.shared.clearAll()
        Task { await BrowsePageCache.shared.clearAll() }
    }

    static func clearDeadHost(_ hostOrURL: String) {
        SharedDeadHostCache.shared.clearHost(hostOrURL)
    }

    static func clearDeadHosts() {
        SharedDeadHostCache.shared.clearAll()
        ResolvedStreamCache.shared.clearAll()
        KnownEmbedHostCache.shared.clearAll()
        PendingSniffEmbedCache.shared.clearAll()
        VaxShortGETCache.shared.clearAll()
    }

    private static func loadCachedManifestJSON(
        script: String,
        scriptURL: String,
        key: String? = nil,
        explicitOverride: String? = nil
    ) async -> (json: JSONValue?, effectiveOverride: String?) {
        let resolvedOv = explicitOverride ?? VaxDomainOverrideRegistry.shared.overrideURL(key: key, scriptURL: scriptURL)
        let cleanOv = VaxDomainOverrideRegistry.sanitizeURL(resolvedOv)
        let cacheKey = VaxManifestCache.cacheKey(scriptURL: scriptURL, effectiveOverride: cleanOv)
        if let hit = VaxManifestCache.shared.get(cacheKey) {
            return (hit, cleanOv.isEmpty ? nil : cleanOv)
        }
        let raw = await VaxJSRuntime.shared.invoke(script: script, fn: "getManifest", args: [])
        let parsed = decodeJSONObjectOrArray(raw)
        if let parsed {
            VaxManifestCache.shared.set(cacheKey, manifest: parsed)
        }
        return (parsed, cleanOv.isEmpty ? nil : cleanOv)
    }

    static func isDetailScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.hasPrefix(detailPrefix) || raw.hasPrefix(meineDetailPrefix)
    }

    static func isNovelScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.hasPrefix(novelPrefix) || raw.hasPrefix(meineNovelPrefix)
    }

    static func isVideoScheme(_ raw: String?) -> Bool {
        guard let raw else { return false }
        return raw.hasPrefix(videoPrefix) || raw.hasPrefix(meineVideoPrefix)
    }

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
        let prefix: String
        if raw.hasPrefix(detailPrefix) {
            prefix = detailPrefix
        } else if raw.hasPrefix(meineDetailPrefix) {
            prefix = meineDetailPrefix
        } else {
            return nil
        }
        let parts = String(raw.dropFirst(prefix.count)).split(separator: "|", omittingEmptySubsequences: false).map(String.init)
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
        } else if raw.hasPrefix(meineNovelPrefix) {
            prefix = meineNovelPrefix; kind = "novel"
        } else if raw.hasPrefix(videoPrefix) {
            prefix = videoPrefix; kind = "video"
        } else if raw.hasPrefix(meineVideoPrefix) {
            prefix = meineVideoPrefix; kind = "video"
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
        let key = upstream.config["key"]?.string ?? upstream.config["pluginID"]?.string ?? upstream.id
        let scriptURL = upstream.config["scriptURL"]?.string
        let candidates = [
            VaxDomainOverrideRegistry.shared.overrideURL(key: key, scriptURL: scriptURL),
            upstream.config["homepage"]?.string,
            upstream.config["sourceURL"]?.string,
            upstream.config["baseURL"]?.string,
            upstream.config["baseUrl"]?.string
        ]
        for raw in candidates {
            guard let raw = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty,
                  let u = URL(string: raw),
                  let sch = u.scheme?.lowercased(), (sch == "http" || sch == "https"),
                  !UpstreamRunner.isNonWebManifestURL(u) else { continue }
            return u
        }
        return nil
    }

    private static func resolveConfig(for config: JSONValue) -> (category: VaxRepoCategory, key: String, siteName: String, scriptURL: String, mediaKind: MediaKind) {
        let catRaw = (config["category"]?.string ?? "movie").lowercased()
        let typeStr = (config["type"]?.string ?? (catRaw == "novel" ? "NOVEL" : "MOVIE")).uppercased()
        let cat: VaxRepoCategory = {
            if let exact = VaxRepoCategory(rawValue: catRaw) { return exact }
            if typeStr == "NOVEL" { return .novel }
            if typeStr == "ANIME" { return .anime }
            if typeStr == "SHORTFILM" || typeStr == "SHORT" { return .short }
            if typeStr == "TV" || typeStr == "IPTV" || typeStr == "IPTV_M3U" { return .tv }
            return .movie
        }()
        let key = config["key"]?.string ?? config["pluginID"]?.string ?? ""
        let siteName = config["name"]?.string ?? key
        let file = config["file"]?.string ?? "\(key)_plugin.js"
        let rawBase = config["repoRawBase"]?.string ?? cat.defaultRawBaseURL
        let scriptURL = config["scriptURL"]?.string ?? "\(rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/")))/\(file)"
        _ = VaxDomainOverrideRegistry.shared.syncFromConfig(config, key: key, scriptURL: scriptURL)
        let kind: MediaKind = {
            if cat == .novel || typeStr == "NOVEL" { return .novel }
            if cat == .short || typeStr == "SHORTFILM" || typeStr == "SHORT" { return .shorts }
            return .cinema
        }()
        return (cat, key, siteName, scriptURL, kind)
    }

    private static func extractManifestMeta(
        _ manifestJSON: JSONValue?,
        fallbackBaseURL: String? = nil,
        overrideBaseURL: String? = nil
    ) -> (origin: String?, headers: [String: String], readerElement: String?) {
        let cleanOverride = VaxDomainOverrideRegistry.sanitizeURL(overrideBaseURL)
        let origin: String? = {
            if !cleanOverride.isEmpty { return cleanOverride }
            for k in ["BASEURL", "baseUrl", "imageReferer"] {
                if let s = manifestJSON?[k]?.string, !s.isEmpty {
                    return VaxDomainOverrideRegistry.shared.rewriteURLString(s)
                }
            }
            return fallbackBaseURL.map { VaxDomainOverrideRegistry.shared.rewriteURLString($0) }
        }()
        var hdrs: [String: String] = [:]
        if let hObj = manifestJSON?["headers"]?.object {
            for (k, v) in hObj where !VaxHTTPReqSpec.isVaxPseudoHeader(k) {
                if let s = v.stringified, !s.isEmpty {
                    hdrs[k] = VaxDomainOverrideRegistry.shared.rewriteURLString(s)
                }
            }
        }
        if let loginStr = (manifestJSON?["loginUrl"]?.string ?? manifestJSON?["loginURL"]?.string),
           !loginStr.isEmpty,
           let originStr = origin,
           let originHost = URL(string: originStr)?.host?.lowercased() {
            let resolvedLogin = VaxHTTPReqSpec.resolveRelativeURL(loginStr, baseOrigin: originStr)
            registerKnownLoginURL(resolvedLogin, forHost: originHost)
        }
        let readerEl = manifestJSON?["readerElement"]?.string
        return (origin, hdrs, readerEl)
    }

    struct VaxAuthChallengeInfo: Sendable {
        let host: String
        let statusCode: Int
        let loginURL: URL?
        let message: String
        let recordedAt: Date

        var requiresAccountLogin: Bool {
            if statusCode == 401 { return true }
            let low = message.lowercased()
            return low.contains("đăng nhập") || low.contains("login")
        }
    }

    private static let diagnosticLock = NSLock()
    private static var _lastResolveDiagnostic: String?
    private static var _lastDetailDiagnostic: String?
    private static var _authChallengesByHost: [String: VaxAuthChallengeInfo] = [:]
    private static var _knownLoginURLByHost: [String: String] = [:]
    private static let ytVisitorLock = NSLock()
    private static var _cachedYTVisitorData: (value: String, fetchedAt: Date)?

    static func registerKnownLoginURL(_ loginURL: String, forHost rawHost: String?) {
        guard let h = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !h.isEmpty, !loginURL.isEmpty else { return }
        let bare = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        diagnosticLock.withLock {
            _knownLoginURLByHost[bare] = loginURL
        }
    }

    static func recordAuthChallenge(host rawHost: String?, statusCode: Int, loginURL: String?, message: String) {
        guard let h = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !h.isEmpty,
              !WebViewCookieBridge.shouldSkipStaticRegistry(forHost: h) else { return }
        let bare = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        diagnosticLock.withLock {
            let effectiveLoginStr = (loginURL ?? _knownLoginURLByHost[bare])?.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedLoginURL = (effectiveLoginStr?.isEmpty == false) ? URL(string: effectiveLoginStr!) : nil
            _authChallengesByHost[bare] = VaxAuthChallengeInfo(
                host: bare,
                statusCode: statusCode,
                loginURL: parsedLoginURL,
                message: message,
                recordedAt: Date()
            )
        }
    }

    static func lastAuthChallenge(forHost rawHost: String?) -> VaxAuthChallengeInfo? {
        guard let h = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !h.isEmpty else { return nil }
        let bare = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        return diagnosticLock.withLock {
            let now = Date()
            if let exact = _authChallengesByHost[bare], now.timeIntervalSince(exact.recordedAt) < 600 {
                return exact
            }
            for (k, v) in _authChallengesByHost where now.timeIntervalSince(v.recordedAt) < 600 {
                if bare.hasSuffix("." + k) || k.hasSuffix("." + bare) {
                    return v
                }
            }
            return nil
        }
    }

    static func lastAuthChallenge(forURL url: URL?) -> VaxAuthChallengeInfo? {
        lastAuthChallenge(forHost: url?.host)
    }

    static func clearAuthChallenge(forHost rawHost: String?) {
        guard let h = rawHost?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !h.isEmpty else { return }
        let bare = h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
        diagnosticLock.withLock {
            _authChallengesByHost.removeValue(forKey: bare)
            for k in Array(_authChallengesByHost.keys) where bare.hasSuffix("." + k) || k.hasSuffix("." + bare) {
                _authChallengesByHost.removeValue(forKey: k)
            }
        }
    }

    static func clearAuthChallenges() {
        diagnosticLock.withLock {
            _authChallengesByHost.removeAll()
        }
    }

    static func recordResolveDiagnostic(_ message: String?) {
        diagnosticLock.withLock {
            if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _lastResolveDiagnostic = message
            }
        }
    }

    static func clearResolveDiagnostic() {
        diagnosticLock.withLock { _lastResolveDiagnostic = nil }
    }

    static func takeLastResolveDiagnostic() -> String? {
        diagnosticLock.withLock {
            let val = _lastResolveDiagnostic
            _lastResolveDiagnostic = nil
            return val
        }
    }

    static func recordDetailDiagnostic(_ message: String?) {
        diagnosticLock.withLock {
            if let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _lastDetailDiagnostic = message
            }
        }
    }

    static func clearDetailDiagnostic() {
        diagnosticLock.withLock { _lastDetailDiagnostic = nil }
    }

    static func takeLastDetailDiagnostic() -> String? {
        diagnosticLock.withLock {
            let val = _lastDetailDiagnostic
            _lastDetailDiagnostic = nil
            return val
        }
    }

    /// Filters genuine placeholder/error episode references (`blankvd.mp4`, `example.com/qa.mp4`, `about:blank`)
    /// while ALLOWING synthetic `example.com` plugin episode descriptors (e.g. `CLB Phim Xưa VIP`, `Blu Phim` D1,
    /// `Bilibili Anime`, `PineDrama`, `MiniDrama`, `ShortAnywhere`, `All Short`) that plugins resolve via JS!
    static func isBlockedEpisodeDescriptorRef(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lower.isEmpty else { return true }
        if lower == "about:blank" || lower.hasPrefix("about:") {
            return true
        }
        let sentinelTokens = [
            "blankvd.mp4", "example.com/qa.mp4", "/blank.mp4",
            "/error.mp4", "/blocked.mp4", "/placeholder.mp4",
            "/no-video.mp4", "/notfound.mp4"
        ]
        if sentinelTokens.contains(where: { lower.contains($0) }) {
            return true
        }
        if let u = URL(string: raw), let host = u.host?.lowercased() {
            if host == "google.com" || host == "www.google.com" {
                return true
            }
        }
        return false
    }

    static func isSyntheticPluginURL(_ urlStr: String) -> Bool {
        let low = urlStr.lowercased()
        if !low.hasPrefix("http://") && !low.hasPrefix("https://") {
            return true
        }
        return low.contains("example.com")
            || low.hasPrefix("tvlive://")
            || low.hasPrefix("blk:")
            || low.hasPrefix("anilist:")
            || low.contains("fr_mode=")
            || low.contains("fr_detail=")
            || low.contains("fr_ep=")
            || low.contains("phimmini=")
            || low.contains("anydrama=")
            || low.contains("setdata=")
            || low.contains("stream=")
            || low.contains("cate=true")
            || low.contains("embed.streamc.xyz")
            || low.contains("iq_list=")
            || low.contains("iq_search=")
            || low.contains("iq_detail=")
            || low.contains("iq_play=")
            || low.contains("www.iq.com/play/")
            || low.contains("www.iq.com/album/")
            || low.contains("wetv.vip/vi")
    }

    private enum VaxHTTPFetchResult: Sendable {
        case ok(String)
        case failed(statusCode: Int?, reason: String)
    }

    /// True non-blocking async HTTP fetch supporting pipe headers, `vax.local` unwrapping, host-scoped manifest defaults, POST bodies, and CF WebView fallback.
    private static func fetchHTTPTextDetailed(
        _ urlStr: String,
        referer: String? = nil,
        baseOrigin: String? = nil,
        manifestHeaders: [String: String] = [:],
        headers extra: [String: String] = [:],
        method: String = "GET",
        body: String? = nil
    ) async -> VaxHTTPFetchResult {
        let pipeParsed = VaxHTTPReqSpec.parsePipeSpec(urlStr)
        let rawResolvedURL = VaxHTTPReqSpec.resolveRelativeURL(pipeParsed.url, baseOrigin: baseOrigin ?? referer)
        let resolvedURL = VaxDomainOverrideRegistry.shared.rewriteURLString(rawResolvedURL)
        let lowerURL = resolvedURL.lowercased()
        guard lowerURL.hasPrefix("http://") || lowerURL.hasPrefix("https://"),
              !lowerURL.contains("vax.local") else {
            return .failed(statusCode: nil, reason: "URL nội bộ không hợp lệ")
        }

        var candidateURLs: [String] = [resolvedURL]
        if let range = resolvedURL.range(of: "/Plugins/movie/", options: [.caseInsensitive]),
           lowerURL.contains("workers.dev") {
            let suffix = String(resolvedURL[range.upperBound...])
            candidateURLs.insert("https://cdn.jsdelivr.net/gh/MayMayne/Meine-iOS@main/sources/meine/movie/\(suffix)", at: 0)
            candidateURLs.append("https://raw.githubusercontent.com/MayMayne/Meine-iOS/main/sources/meine/movie/\(suffix)")
        }

        let effectiveRef = referer.map { VaxDomainOverrideRegistry.shared.rewriteURLString($0) }
        let effectiveOrigin = baseOrigin.map { VaxDomainOverrideRegistry.shared.rewriteURLString($0) }
        let spec = VaxHTTPReqSpec(url: resolvedURL, options: ["referer": effectiveRef as Any, "headers": extra], baseOrigin: effectiveOrigin ?? effectiveRef, defaultHeaders: manifestHeaders)
        var mergedHeaders = spec.headers
        func setHeaderCI(_ k: String, _ v: String) {
            guard !VaxHTTPReqSpec.isVaxPseudoHeader(k) else { return }
            let lk = k.lowercased()
            if let existing = mergedHeaders.keys.first(where: { $0.lowercased() == lk }) { mergedHeaders.removeValue(forKey: existing) }
            mergedHeaders[k] = VaxDomainOverrideRegistry.shared.rewriteURLString(v)
        }
        for (k, v) in pipeParsed.headers where !k.isEmpty && !v.isEmpty {
            setHeaderCI(k, v)
        }
        for (k, v) in extra where !k.isEmpty && !v.isEmpty {
            setHeaderCI(k, v)
        }

        let upperMethod = method.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        let effectiveMethod = upperMethod.isEmpty ? (body != nil ? "POST" : "GET") : upperMethod

        var lastStatus: Int? = nil
        var lastReason = "Không kết nối được máy chủ"
        for candidate in candidateURLs {
            guard let url = URL(string: candidate) else { continue }
            if SharedDeadHostCache.shared.isDeadHost(url.host) {
                lastReason = "Máy chủ \(url.host ?? "") tạm không phản hồi"
                continue
            }
            let hostLower = (url.host ?? "").lowercased()
            let isVaxWorker = hostLower.contains("vaxplugin") || hostLower.contains("alokillgtv")
            let hasCustomAuthHeader = isVaxWorker || mergedHeaders.keys.contains { key in
                let lk = key.lowercased()
                return lk.hasPrefix("x-") || lk == "authorization" || lk == "api-key"
            }
            var req = URLRequest(url: url)
            req.httpMethod = effectiveMethod
            req.timeoutInterval = isVaxWorker ? 6.5 : 5.5
            for (k, v) in mergedHeaders where !VaxHTTPReqSpec.isVaxPseudoHeader(k) {
                if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                   v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                    continue
                }
                req.setValue(v, forHTTPHeaderField: k)
            }
            if let body {
                req.httpBody = body.data(using: .utf8)
                if req.value(forHTTPHeaderField: "Content-Type") == nil {
                    let trimmedBody = body.trimmingCharacters(in: .whitespacesAndNewlines)
                    let defaultCT = (trimmedBody.hasPrefix("{") || trimmedBody.hasPrefix("["))
                        ? "application/json; charset=utf-8"
                        : "application/x-www-form-urlencoded; charset=UTF-8"
                    req.setValue(defaultCT, forHTTPHeaderField: "Content-Type")
                }
            }
            if isVaxWorker {
                req.setValue("VaxPlayer", forHTTPHeaderField: "User-Agent")
            }
            if req.value(forHTTPHeaderField: "Accept") == nil {
                req.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
            }
            MeineFastCDN.applyFastTransport(to: &req)
            if !isVaxWorker {
                CloudHTTPAuthRegistry.shared.apply(to: &req)
            }
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(
                    isVaxWorker ? "VaxPlayer" : (WebViewCookieBridge.syncedUserAgent(forHost: hostLower) ?? browserUA),
                    forHTTPHeaderField: "User-Agent"
                )
            }
            if let ae = req.value(forHTTPHeaderField: "Accept-Encoding"),
               ae.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                req.setValue(nil, forHTTPHeaderField: "Accept-Encoding")
            }

            let shortGETKey: String? = (effectiveMethod == "GET" && body == nil)
                ? VaxShortGETCache.cacheKey(url: candidate, noCookie: false, cookieHeader: req.value(forHTTPHeaderField: "Cookie"))
                : nil
            if let shortGETKey, let hit = VaxShortGETCache.shared.get(shortGETKey) {
                return .ok(hit.body)
            }

            for attempt in 0..<2 {
                if Task.isCancelled {
                    return .failed(statusCode: nil, reason: "Đã huỷ yêu cầu")
                }
                var attemptReq = req
                if attempt == 1 {
                    attemptReq.assumesHTTP3Capable = false
                    attemptReq.timeoutInterval = 6.5
                }
                do {
                    let (data, resp) = try await MeineNetwork.apiSession.data(for: attemptReq)
                    if let http = resp as? HTTPURLResponse {
                        SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? url.host)
                        if let reqHost = url.host, reqHost != http.url?.host {
                            SharedDeadHostCache.shared.recordHealthyHost(reqHost)
                        }
                        lastStatus = http.statusCode
                        let text = TextEncodingDecoder.decode(data)
                            ?? String(data: data, encoding: .utf8)
                            ?? String(data: data, encoding: .isoLatin1)
                            ?? ""
                        let respCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                        let isHTMLResp = respCT.contains("text/html") || respCT.contains("application/xhtml")
                        let hasCFMitigated = (http.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased().contains("challenge")
                        let looksChallengeBody = HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: text, title: "")
                        let looksCF = (http.statusCode == 403 || http.statusCode == 503)
                            ? (isHTMLResp && (looksChallengeBody || hasCFMitigated))
                            : ((respCT.isEmpty || isHTMLResp) && looksChallengeBody)
                        if (200..<300).contains(http.statusCode), !text.isEmpty, !looksCF {
                            if let shortGETKey, http.statusCode == 200 {
                                VaxShortGETCache.shared.set(shortGETKey, url: candidate, body: text, contentType: respCT, finalURL: http.url?.absoluteString ?? candidate)
                            }
                            return .ok(text)
                        }
                        if attempt == 0 && !looksCF && (http.statusCode == 429 || (500...599).contains(http.statusCode)) {
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            continue
                        }
                        if http.statusCode == 401, !isVaxWorker {
                            recordAuthChallenge(
                                host: hostLower,
                                statusCode: 401,
                                loginURL: nil,
                                message: "Nguồn yêu cầu đăng nhập tài khoản (HTTP 401)."
                            )
                        }
                        if looksCF, !hasCustomAuthHeader, effectiveMethod == "GET", candidate == candidateURLs.first {
                            let rendered = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                                url: url,
                                referer: mergedHeaders.first(where: { $0.key.lowercased() == "referer" })?.value,
                                timeout: 6.5
                            )
                            if case .html(let html, _) = rendered, !html.isEmpty {
                                return .ok(html)
                            }
                            if !isVaxWorker {
                                recordAuthChallenge(
                                    host: hostLower,
                                    statusCode: http.statusCode,
                                    loginURL: nil,
                                    message: "Trang đang yêu cầu xác minh truy cập (HTTP \(http.statusCode))."
                                )
                            }
                            lastReason = "Trang đang chặn Cloudflare (HTTP \(http.statusCode))"
                        } else {
                            lastReason = "HTTP \(http.statusCode)"
                        }
                    }
                    break
                } catch {
                    if let urlErr = error as? URLError,
                       attempt == 0,
                       (urlErr.code == .timedOut || urlErr.code == .networkConnectionLost) {
                        try? await Task.sleep(nanoseconds: 250_000_000)
                        continue
                    }
                    if let urlErr = error as? URLError,
                       !hasCustomAuthHeader,
                       (urlErr.code == .timedOut || urlErr.code == .networkConnectionLost),
                       effectiveMethod == "GET",
                       candidate == candidateURLs.first {
                        let headlessTimeout: TimeInterval = (urlErr.code == .timedOut) ? 3.5 : 6.5
                        let rendered = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                            url: url,
                            referer: mergedHeaders.first(where: { $0.key.lowercased() == "referer" })?.value,
                            timeout: headlessTimeout
                        )
                        if case .html(let html, _) = rendered, !html.isEmpty {
                            SharedDeadHostCache.shared.recordHealthyHost(url.host)
                            return .ok(html)
                        }
                    }
                    SharedDeadHostCache.shared.recordTransportError(error, for: url)
                    lastReason = error.localizedDescription
                    break
                }
            }
        }
        return .failed(statusCode: lastStatus, reason: lastReason)
    }

    private static func fetchHTTPText(
        _ urlStr: String,
        referer: String? = nil,
        baseOrigin: String? = nil,
        manifestHeaders: [String: String] = [:],
        headers extra: [String: String] = [:],
        method: String = "GET",
        body: String? = nil
    ) async -> String? {
        if case .ok(let text) = await fetchHTTPTextDetailed(
            urlStr,
            referer: referer,
            baseOrigin: baseOrigin,
            manifestHeaders: manifestHeaders,
            headers: extra,
            method: method,
            body: body
        ) {
            return text
        }
        return nil
    }

    private static func decodeJSONObjectOrArray(_ raw: String?) -> JSONValue? {
        guard let raw, let d = raw.data(using: .utf8) else { return nil }
        return JSONValue.decodeFast(from: d)
    }

    /// Decodes real book titles embedded inside inline `data:image/svg+xml` covers (used by `lmvn`, `doctruyen14`, `truyenc`).
    private static func extractTitleFromInlineSVG(_ rawPoster: String?) -> String? {
        guard let raw = rawPoster?.trimmingCharacters(in: .whitespacesAndNewlines),
              raw.lowercased().hasPrefix("data:image/svg") else { return nil }
        guard let commaIdx = raw.firstIndex(of: ",") else { return nil }
        let meta = String(raw[..<commaIdx]).lowercased()
        let payload = String(raw[raw.index(after: commaIdx)...])
        let svgText: String?
        if meta.contains(";base64") {
            let cleaned = payload.replacingOccurrences(of: "\n", with: "").replacingOccurrences(of: "\r", with: "")
            svgText = Data(base64Encoded: cleaned, options: [.ignoreUnknownCharacters])
                .flatMap { String(data: $0, encoding: .utf8) }
        } else {
            svgText = payload.removingPercentEncoding ?? payload
        }
        guard let svgText, svgText.contains("<text") else { return nil }
        guard let rx = try? NSRegularExpression(pattern: #"<text\b[^>]*>(.*?)</text>"#, options: [.caseInsensitive, .dotMatchesLineSeparators]) else {
            return nil
        }
        let ns = svgText as NSString
        let matches = rx.matches(in: svgText, range: NSRange(location: 0, length: ns.length))
        var parts: [String] = []
        for m in matches where m.numberOfRanges >= 2 {
            let rawChunk = ns.substring(with: m.range(at: 1))
                .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            let decoded = MediaFolderGrouper.decodeHTMLEntities(rawChunk).trimmingCharacters(in: .whitespacesAndNewlines)
            if !decoded.isEmpty && decoded.lowercased() != "truyện" && decoded.lowercased() != "novel" {
                parts.append(decoded)
            }
        }
        let joined = parts.joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return joined.isEmpty ? nil : joined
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

    /// Scores home sections so valid "Mới cập nhật / Phổ biến / Hot" sections rank first and menu stubs (`cate=true`, `tim-truyen-audio`) rank last.
    private static func orderedCandidateSlugs(sections: [JSONValue], cats: [JSONValue], sort: SourceBrowseSort) -> [String] {
        var scored: [(slug: String, score: Int, idx: Int)] = []
        for (idx, sec) in sections.enumerated() {
            let slug = (sec["slug"]?.string ?? sec["url"]?.string ?? sec["id"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let name = (sec["title"]?.string ?? sec["name"]?.string ?? "").lowercased()
            let lowSlug = slug.lowercased()
            var score = 0
            if lowSlug.contains("cate=true") || lowSlug.contains("tim-truyen-audio") || lowSlug == "/theloai/" || lowSlug == "theloai" || lowSlug.contains("c1000up") {
                score -= 200
            }
            if slug.isEmpty { score -= 40 }
            if sort == .popular {
                if name.contains("phổ biến") || name.contains("hot") || name.contains("trending") || name.contains("nổi bật") || name.contains("top") { score += 30 }
                if name.contains("mới") || name.contains("cập nhật") { score += 15 }
            } else {
                if name.contains("mới") || name.contains("latest") || name.contains("cập nhật") || name.contains("phim bộ") || name.contains("phim lẻ") { score += 30 }
                if name.contains("hot") || name.contains("nổi bật") || name.contains("phổ biến") { score += 15 }
            }
            if idx == 0 { score += 5 }
            scored.append((slug, score, idx))
        }
        scored.sort { a, b in a.score != b.score ? a.score > b.score : a.idx < b.idx }
        var out = scored.map(\.slug)
        for cat in cats {
            if let s = cat["slug"]?.string, !s.isEmpty, !out.contains(s) {
                out.append(s)
            }
        }
        if out.isEmpty { out = [""] }
        return out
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

        let activeOverride = VaxDomainOverrideRegistry.shared.overrideURL(key: info.key, scriptURL: info.scriptURL)
        let manifestCacheKey = VaxManifestCache.cacheKey(scriptURL: info.scriptURL, effectiveOverride: activeOverride)
        let preCachedManifest = VaxManifestCache.shared.get(manifestCacheKey)

        // Skip eager `getPrimaryCategories()` when `genre == nil` so slow plugins (`sottruyen`!) don't stall home browse!
        var initSteps: [(fn: String, args: [String])] = []
        if preCachedManifest == nil {
            initSteps.append(("getManifest", []))
        }
        initSteps.append(("getHomeSections", []))
        if genre != nil {
            initSteps.append(("getPrimaryCategories", []))
        }
        let seq = await VaxJSRuntime.shared.invokeSequence(script: script, steps: initSteps)
        let manifestJSON: JSONValue?
        let sectionsIdx: Int
        if let preCachedManifest {
            manifestJSON = preCachedManifest
            sectionsIdx = 0
        } else {
            let decodedManifest = decodeJSONObjectOrArray(seq.first ?? nil)
            if let decodedManifest {
                VaxManifestCache.shared.set(manifestCacheKey, manifest: decodedManifest)
            }
            manifestJSON = decodedManifest
            sectionsIdx = 1
        }
        let normOv = VaxDomainOverrideRegistry.sanitizeURL(activeOverride)
        let manifestMeta = extractManifestMeta(
            manifestJSON,
            fallbackBaseURL: config["baseURL"]?.string,
            overrideBaseURL: normOv.isEmpty ? nil : normOv
        )
        let sections = (seq.count > sectionsIdx ? decodeJSONObjectOrArray(seq[sectionsIdx])?.array : nil) ?? []
        let catsIdx = sectionsIdx + 1
        let cats = (seq.count > catsIdx ? decodeJSONObjectOrArray(seq[catsIdx])?.array : nil) ?? []

        let candidateSlugs: [String] = {
            if let g = genre {
                let gLow = g.name.lowercased()
                let gSlugLow = g.slug.lowercased()
                if let match = cats.first(where: {
                    let s = $0["slug"]?.string ?? ""
                    let n = $0["name"]?.string ?? ""
                    return s.lowercased() == gSlugLow
                        || n.lowercased() == gLow
                        || GenreSlugHelper.matches(n, query: g.name)
                        || GenreSlugHelper.matches(s, query: g.name)
                }), let s = match["slug"]?.string {
                    return [s]
                }
                if let match = sections.first(where: {
                    let s = $0["slug"]?.string ?? ""
                    let t = $0["title"]?.string ?? ""
                    return s.lowercased() == gSlugLow
                        || t.lowercased() == gLow
                        || GenreSlugHelper.matches(t, query: g.name)
                        || GenreSlugHelper.matches(s, query: g.name)
                }), let s = match["slug"]?.string {
                    return [s]
                }
                let cleanSlug = (g.slug.contains("|") || g.slug.contains("://"))
                    ? GenreSlugHelper.slugify(g.name)
                    : g.slug
                return cleanSlug.isEmpty ? [] : [cleanSlug]
            }
            return Array(orderedCandidateSlugs(sections: sections, cats: cats, sort: sort).prefix(2))
        }()

        let filtersJSON = "{\"page\":\(max(1, page))}"
        var lastError: String? = nil

        for targetSlug in candidateSlugs {
            guard let listURLRaw = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlList", args: [targetSlug, filtersJSON]),
                  !listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                let jsErr = VaxJSRuntime.shared.lastException(for: script)
                lastError = jsErr != nil
                    ? "Nguồn \(info.siteName) lỗi JS: \(jsErr!)"
                    : "Nguồn \(info.siteName) chưa trả về URL danh sách."
                continue
            }

            let trimmedListURL = listURLRaw.trimmingCharacters(in: .whitespacesAndNewlines)
            let parsedJSON: JSONValue?
            var fetchFailureReason: String? = nil
            if trimmedListURL.hasPrefix("{") || trimmedListURL.hasPrefix("[") {
                parsedJSON = decodeJSONObjectOrArray(trimmedListURL)
            } else {
                let pipeSpec = VaxHTTPReqSpec.parsePipeSpec(trimmedListURL)
                let cleanListURL = VaxHTTPReqSpec.resolveRelativeURL(pipeSpec.url, baseOrigin: manifestMeta.origin)
                let listRawPayload: String
                if isSyntheticPluginURL(cleanListURL) {
                    listRawPayload = ""
                } else {
                    switch await fetchHTTPTextDetailed(
                        trimmedListURL,
                        referer: manifestMeta.origin,
                        baseOrigin: manifestMeta.origin,
                        manifestHeaders: manifestMeta.headers
                    ) {
                    case .ok(let text):
                        listRawPayload = text
                    case .failed(_, let reason):
                        listRawPayload = ""
                        fetchFailureReason = reason
                    }
                }
                let parsedStr = await VaxJSRuntime.shared.invoke(
                    script: script,
                    fn: "parseListResponse",
                    args: [listRawPayload, trimmedListURL, pipeSpec.dataSend]
                )
                parsedJSON = decodeJSONObjectOrArray(parsedStr)
            }

            guard let parsedJSON else {
                let jsErr = VaxJSRuntime.shared.lastException(for: script)
                if let jsErr, !jsErr.isEmpty {
                    lastError = "Không phân tích được \(info.siteName) (\(jsErr))."
                } else if let fetchFailureReason {
                    lastError = "Không tải được \(info.siteName) (\(fetchFailureReason))."
                } else {
                    lastError = "Không phân tích được danh sách \(info.siteName)."
                }
                continue
            }
            let mapped = mapListJSON(
                parsedJSON,
                category: info.category,
                key: info.key,
                siteName: info.siteName,
                scriptURL: info.scriptURL,
                upstreamID: upstreamID,
                defaultKind: info.mediaKind,
                pluginOrigin: manifestMeta.origin
            )
            if !mapped.isEmpty {
                let currentPage = parsedJSON["pagination"]?["currentPage"]?.int ?? page
                let totalPages = parsedJSON["pagination"]?["totalPages"]?.int ?? (mapped.count >= 10 ? currentPage + 1 : currentPage)
                return CatalogPageResult(items: mapped, hasNextPage: currentPage < totalPages, nextPage: page + 1, error: nil)
            }
            if let fetchFailureReason {
                lastError = "Không tải được \(info.siteName) (\(fetchFailureReason))."
            } else if let jsErr = VaxJSRuntime.shared.lastException(for: script) {
                lastError = "Lỗi plugin \(info.siteName): \(jsErr)"
            }
            if targetSlug == candidateSlugs.last {
                return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: lastError)
            }
        }

        return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: lastError)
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
        let cachedManifest = await loadCachedManifestJSON(
            script: script,
            scriptURL: info.scriptURL,
            key: info.key
        )
        let manifestMeta = extractManifestMeta(
            cachedManifest.json,
            fallbackBaseURL: config["baseURL"]?.string,
            overrideBaseURL: cachedManifest.effectiveOverride
        )

        guard let searchURLRaw = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlSearch", args: [q, filtersJSON]),
              !searchURLRaw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return ([], nil)
        }
        let trimmed = searchURLRaw.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsedJSON: JSONValue?
        if trimmed.hasPrefix("{") || trimmed.hasPrefix("[") {
            parsedJSON = decodeJSONObjectOrArray(trimmed)
        } else {
            let pipeSpec = VaxHTTPReqSpec.parsePipeSpec(trimmed)
            let cleanSearchURL = VaxHTTPReqSpec.resolveRelativeURL(pipeSpec.url, baseOrigin: manifestMeta.origin)
            let rawPayload: String = isSyntheticPluginURL(cleanSearchURL)
                ? ""
                : (await fetchHTTPText(
                    trimmed,
                    referer: manifestMeta.origin,
                    baseOrigin: manifestMeta.origin,
                    manifestHeaders: manifestMeta.headers
                ) ?? "")
            let searchOut = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "parseSearchResponse",
                args: [rawPayload, trimmed, pipeSpec.dataSend]
            )
            let primaryJSON = decodeJSONObjectOrArray(searchOut)
            let primaryHasItems: Bool = {
                guard let primaryJSON else { return false }
                if let arr = primaryJSON.array { return !arr.isEmpty }
                if let items = primaryJSON["items"]?.array { return !items.isEmpty }
                if let data = primaryJSON["data"]?.array { return !data.isEmpty }
                if let dataItems = primaryJSON["data"]?["items"]?.array { return !dataItems.isEmpty }
                return false
            }()
            if primaryHasItems {
                parsedJSON = primaryJSON
            } else {
                let listOut = await VaxJSRuntime.shared.invoke(
                    script: script,
                    fn: "parseListResponse",
                    args: [rawPayload, trimmed, pipeSpec.dataSend]
                )
                parsedJSON = decodeJSONObjectOrArray(listOut) ?? primaryJSON
            }
        }
        guard let parsedJSON else { return ([], nil) }
        let items = mapListJSON(
            parsedJSON,
            category: info.category,
            key: info.key,
            siteName: info.siteName,
            scriptURL: info.scriptURL,
            upstreamID: upstreamID,
            defaultKind: info.mediaKind,
            pluginOrigin: manifestMeta.origin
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
                if slug.lowercased().contains("cate=true") { continue }
                if seen.insert(slug.lowercased()).inserted {
                    out.append(SourceGenre(id: "meine-\(slug)", name: name, slug: slug))
                }
            }
        }
        if let secs = decodeJSONObjectOrArray(seq[1])?.array {
            for s in secs {
                guard let name = (s["title"]?.string ?? s["name"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                      let slug = s["slug"]?.string, !slug.isEmpty, !slug.lowercased().contains("cate=true") else { continue }
                if seen.insert(slug.lowercased()).inserted {
                    out.append(SourceGenre(id: "meine-\(slug)", name: name, slug: slug))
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
            ?? parsed["data"]?.array
            ?? parsed.array
            ?? []
        var items: [CatalogItem] = []
        items.reserveCapacity(rawItems.count)
        let badg: String = {
            switch category {
            case .novel: return "NOVEL"
            case .anime: return "ANIME"
            case .short: return "SHORT"
            case .tv: return "LIVE"
            case .videoClips: return "CLIP"
            case .movie: return defaultKind == .shorts ? "SHORT" : "HD"
            }
        }()

        func firstNonEmptyRowString(_ row: JSONValue, keys: [String]) -> String? {
            for k in keys {
                if let s = row[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                    return s
                }
                if let i = row[k]?.int {
                    return String(i)
                }
            }
            return nil
        }

        func extractRowStringList(_ row: JSONValue, keys: [String]) -> [String] {
            var collected: [String] = []
            for k in keys {
                if let arr = row[k]?.array {
                    for el in arr {
                        if let s = (el.string ?? el["name"]?.string ?? el["title"]?.string), !s.isEmpty {
                            collected.append(s)
                        }
                    }
                } else if let s = row[k]?.string, !s.isEmpty {
                    collected.append(s)
                }
            }
            return collected
        }

        for row in rawItems {
            let itemID = firstNonEmptyRowString(row, keys: ["id", "slug", "url"]) ?? ""
            guard !itemID.isEmpty else { continue }
            let rawPosterCandidate = firstNonEmptyRowString(row, keys: ["posterUrl", "poster_url", "cover", "thumbUrl"])
            let decodedTitle = MediaFolderGrouper.decodeHTMLEntities(
                (row["title"]?.string ?? row["name"]?.string ?? "")
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            let rawTitle = EditorialMetadataSanitizer.cleanText(decodedTitle) ?? decodedTitle
            let svgExtractedTitle = rawTitle.isEmpty ? extractTitleFromInlineSVG(rawPosterCandidate) : nil
            let title = !rawTitle.isEmpty
                ? rawTitle
                : (svgExtractedTitle ?? humanizedFallbackTitle(from: itemID))
            guard !title.isEmpty else { continue }

            let poster = sanitizePosterURL(rawPosterCandidate, baseOrigin: pluginOrigin)
            let rawBackdropCandidate = firstNonEmptyRowString(row, keys: ["backdropUrl", "backdrop_url", "thumb_url", "banner"])
            let sanitizedBackdropCandidate = sanitizePosterURL(rawBackdropCandidate, baseOrigin: pluginOrigin)
            let backdrop = EditorialMetadataSanitizer.distinctBackdropURL(sanitizedBackdropCandidate, coverURL: poster)

            let rawStatusField = firstNonEmptyRowString(row, keys: ["status", "episode_current"])
            let parsedRowMeta = EditorialMetadataSanitizer.parseStructuredMetadataBlock(rawStatusField)
            let cleanYear = EditorialMetadataSanitizer.normalizeYear(firstNonEmptyRowString(row, keys: ["year"])) ?? parsedRowMeta.year
            let cleanStatus = EditorialMetadataSanitizer.compactStatusBadge(rawStatusField) ?? parsedRowMeta.status
            let cleanRating = EditorialMetadataSanitizer.normalizeRating(row["rating"]?.double ?? row["score"]?.double) ?? parsedRowMeta.rating

            let cleanDirectors = EditorialMetadataSanitizer.cleanPersonList(extractRowStringList(row, keys: ["director"]))
            let cleanDirector = cleanDirectors.isEmpty ? parsedRowMeta.director : cleanDirectors.joined(separator: ", ")

            let cleanAuthors = EditorialMetadataSanitizer.cleanPersonList(extractRowStringList(row, keys: ["author", "writer"]))
            let cleanAuthor = cleanAuthors.isEmpty ? parsedRowMeta.author : cleanAuthors.joined(separator: ", ")

            let cleanCast = EditorialMetadataSanitizer.cleanPersonList(
                extractRowStringList(row, keys: ["casts", "actors", "cast"]) + parsedRowMeta.cast
            )
            let cleanGenres = EditorialMetadataSanitizer.cleanGenres(
                extractRowStringList(row, keys: ["category", "genres", "tags"]) + parsedRowMeta.genres
            )

            let cleanSynopsis = EditorialMetadataSanitizer.cleanText(row["description"]?.string, preserveNewlines: true)
            let originName = EditorialMetadataSanitizer.cleanText(firstNonEmptyRowString(row, keys: ["originName", "origin_name"])) ?? parsedRowMeta.originTitle
            let rawEpBadge = firstNonEmptyRowString(row, keys: ["episode_current", "quality"])
            let epBadge = EditorialMetadataSanitizer.compactStatusBadge(rawEpBadge) ?? badg
            let polishedSub = EditorialMetadataSanitizer.polishedSubtitle(
                rawSubtitle: nil,
                title: title,
                synopsis: cleanSynopsis,
                originTitle: originName,
                director: cleanDirector,
                author: cleanAuthor,
                status: cleanStatus ?? (epBadge != badg ? epBadge : nil),
                year: cleanYear,
                genres: cleanGenres
            )
            let sub = polishedSub.isEmpty ? siteName : polishedSub
            let rowSkip = SourceSkipMarkerParser.parse(fromJSONValue: row)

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
                synopsis: cleanSynopsis ?? originName,
                year: cleanYear,
                status: cleanStatus,
                director: cleanDirector,
                author: cleanAuthor,
                cast: cleanCast,
                genres: cleanGenres,
                rating: cleanRating,
                badge: epBadge.isEmpty ? badg : epBadge,
                tags: upstreamID.isEmpty ? [] : ["up:\(upstreamID)"],
                seriesID: "vax-\(key)-\(slugHash)",
                seriesTitle: title,
                detailURL: detailURL,
                introStart: rowSkip?.introStart,
                introEnd: rowSkip?.introEnd,
                outroStart: rowSkip?.outroStart,
                outroEnd: rowSkip?.outroEnd
            ))
        }
        if let pluginOrigin, !pluginOrigin.isEmpty {
            let coverURLs = items.compactMap(\.coverURL)
            if !coverURLs.isEmpty {
                CloudHTTPAuthRegistry.shared.registerSafeImageReferer(
                    imageURLs: coverURLs,
                    refererBase: pluginOrigin,
                    userAgent: browserUA,
                    sourceID: key
                )
            }
        }
        return items
    }

    // MARK: - Detail Hydration (Novel Chapters + 2-Step `extra` + Named Edition Expansion + Deduplicated `ep.ids` Mirrors!)

    /// Recognizes explicit audio/subtitle edition labels (e.g. `Thuyết Minh`, `Vietsub`, `Lồng Tiếng`, `Engsub`)
    /// inside per-episode `ep.ids` arrays, while excluding generic backup mirror labels (`Server 1`, `VIP`, `HLS`).
    static func isNamedAudioSubtitleEdition(_ rawName: String) -> Bool {
        let folded = rawName
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
            .replacingOccurrences(of: "đ", with: "d")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !folded.isEmpty else { return false }
        let editionTokens = [
            "vietsub", "viet sub", "thuyet minh", "long tieng", "phu de",
            "engsub", "eng sub", "aisub", "ai sub", "sub viet", "ban goc",
            "khong sub", "dubbed", "dubbing", "dub", "raw"
        ]
        if editionTokens.contains(where: { folded.contains($0) }) {
            return true
        }
        return ["sub", "tm", "lt", "vs"].contains(folded)
    }

    /// Expands a single generic server whose episodes carry multiple distinct named language/audio editions inside `ep.ids`
    /// (e.g. `phimngan_plugin.js` / `xemshort_plugin.js` with `[{name:"Thuyết Minh", url:...}, {name:"Vietsub", url:...}]`)
    /// into separate edition servers so Shorts, Cinema, and WorkDetailView all expose a clean edition selector.
    static func expandNamedEditionServers(_ servers: [JSONValue]) -> [JSONValue] {
        guard !servers.isEmpty else { return servers }
        var output: [JSONValue] = []
        output.reserveCapacity(servers.count)

        func foldKey(_ raw: String) -> String {
            raw.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "vi_VN"))
                .replacingOccurrences(of: "đ", with: "d")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }

        func isGenericServerName(_ raw: String) -> Bool {
            let f = foldKey(raw)
            if f.isEmpty { return true }
            return ["server", "server 1", "default", "main", "nguon", "nguon 1", "tap", "phim"].contains(f)
        }

        for srv in servers {
            guard var srvObj = srv.object, let eps = srvObj["episodes"]?.array, !eps.isEmpty else {
                output.append(srv)
                continue
            }
            var editionOrder: [String] = []
            var displayByFolded: [String: String] = [:]

            for ep in eps {
                guard let idsArr = ep["ids"]?.array, idsArr.count >= 2 else { continue }
                for mid in idsArr {
                    let rawLabel = (mid["name"]?.string ?? mid["server"]?.string ?? mid["lang"]?.string ?? "")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard isNamedAudioSubtitleEdition(rawLabel) else { continue }
                    let fk = foldKey(rawLabel)
                    if displayByFolded[fk] == nil {
                        displayByFolded[fk] = rawLabel
                        editionOrder.append(fk)
                    }
                }
            }

            guard editionOrder.count >= 2 else {
                output.append(srv)
                continue
            }

            let baseServerName = (srvObj["name"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let usePlainEditionName = isGenericServerName(baseServerName)

            for fk in editionOrder {
                let edDisplay = displayByFolded[fk] ?? fk
                let finalSrvName: String = {
                    if usePlainEditionName || foldKey(baseServerName).contains(fk) {
                        return edDisplay
                    }
                    return "\(baseServerName) · \(edDisplay)"
                }()
                var splitEps: [JSONValue] = []
                splitEps.reserveCapacity(eps.count)

                for ep in eps {
                    guard var epObj = ep.object else { continue }
                    guard let idsArr = epObj["ids"]?.array, !idsArr.isEmpty else {
                        splitEps.append(ep)
                        continue
                    }
                    let matchingMids = idsArr.filter { mid in
                        let lbl = (mid["name"]?.string ?? mid["server"]?.string ?? mid["lang"]?.string ?? "")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        return foldKey(lbl) == fk
                    }
                    guard let firstMatch = matchingMids.first else { continue }

                    var chosenRef = ""
                    for k in ["url", "id", "link"] {
                        if let s = firstMatch[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                            chosenRef = s
                            break
                        }
                    }
                    let chosenDS = firstMatch["datasend"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !chosenRef.isEmpty {
                        epObj["id"] = .string(chosenRef)
                    }
                    if let chosenDS, !chosenDS.isEmpty {
                        epObj["datasend"] = .string(chosenDS)
                    }
                    epObj.removeValue(forKey: "link_m3u8")
                    epObj.removeValue(forKey: "link_embed")
                    epObj.removeValue(forKey: "url")
                    if matchingMids.count > 1 {
                        epObj["ids"] = .array(Array(matchingMids.dropFirst()))
                    } else {
                        epObj.removeValue(forKey: "ids")
                    }
                    splitEps.append(.object(epObj))
                }

                if !splitEps.isEmpty {
                    srvObj["name"] = .string(finalSrvName)
                    srvObj["episodes"] = .array(splitEps)
                    output.append(.object(srvObj))
                }
            }
        }
        return output
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        guard let parsed = parseDetailScheme(detailSchemeURL) else { return nil }
        let matchedUp = source.upstreams.first(where: { $0.config["key"]?.string == parsed.key })
        var activeOverride: String? = nil
        if let matchedUp {
            activeOverride = VaxDomainOverrideRegistry.shared.syncFromConfig(
                matchedUp.config,
                key: parsed.key,
                scriptURL: parsed.scriptURL
            )
        } else {
            activeOverride = VaxDomainOverrideRegistry.shared.overrideURL(key: parsed.key, scriptURL: parsed.scriptURL)
        }
        guard let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            recordDetailDiagnostic("Không tải được script plugin nguồn")
            return nil
        }

        let cachedManifest = await loadCachedManifestJSON(
            script: script,
            scriptURL: parsed.scriptURL,
            key: parsed.key,
            explicitOverride: activeOverride
        )
        let manifestMeta = extractManifestMeta(
            cachedManifest.json,
            fallbackBaseURL: matchedUp?.config["baseURL"]?.string,
            overrideBaseURL: cachedManifest.effectiveOverride
        )
        let siteName = matchedUp?.name ?? parsed.key

        guard let detailTarget = await VaxJSRuntime.shared.invoke(script: script, fn: "getUrlDetail", args: [parsed.itemID, parsed.datasend]),
              !detailTarget.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            recordDetailDiagnostic("Plugin không trả về liên kết chi tiết")
            return nil
        }

        let trimmedTarget = detailTarget.trimmingCharacters(in: .whitespacesAndNewlines)
        var detailFetchError: String? = nil
        let primaryDetail: JSONValue
        let effectiveDetailURL: String
        if trimmedTarget.hasPrefix("{") || trimmedTarget.hasPrefix("[") {
            guard let direct = decodeJSONObjectOrArray(trimmedTarget), direct.object != nil else {
                recordDetailDiagnostic("Dữ liệu chi tiết từ plugin không hợp lệ")
                return nil
            }
            primaryDetail = direct
            effectiveDetailURL = parsed.itemID
        } else {
            let detPipe = VaxHTTPReqSpec.parsePipeSpec(trimmedTarget)
            effectiveDetailURL = VaxHTTPReqSpec.resolveRelativeURL(detPipe.url, baseOrigin: manifestMeta.origin)
            let rawDetailBody: String
            if isSyntheticPluginURL(effectiveDetailURL) {
                rawDetailBody = ""
            } else {
                switch await fetchHTTPTextDetailed(
                    trimmedTarget,
                    referer: manifestMeta.origin,
                    baseOrigin: manifestMeta.origin,
                    manifestHeaders: manifestMeta.headers
                ) {
                case .ok(let text):
                    rawDetailBody = text
                case .failed(_, let reason):
                    rawDetailBody = ""
                    detailFetchError = reason
                }
            }
            let detDS = detPipe.dataSend.isEmpty ? parsed.datasend : detPipe.dataSend
            let detailJSONStr = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "parseMovieDetail",
                args: [rawDetailBody, trimmedTarget, detDS]
            )
            guard let dec = decodeJSONObjectOrArray(detailJSONStr), dec.object != nil else {
                recordDetailDiagnostic(detailFetchError ?? "Plugin không phân tích được dữ liệu chi tiết")
                return nil
            }
            primaryDetail = dec
        }

        // Two-step `extra` episode fetch supporting BOTH string URL AND `{ url, datasend }` object!
        var mergedServers: [JSONValue] = primaryDetail["servers"]?.array ?? []
        var secondaryDetail: JSONValue? = nil
        let extraURLRaw: String = {
            if let s = primaryDetail["extra"]?.string { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            if let s = primaryDetail["extra"]?["url"]?.string { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
            return ""
        }()
        let extraDatasend = primaryDetail["extra"]?["datasend"]?.string ?? parsed.datasend
        if !extraURLRaw.isEmpty,
           extraURLRaw != effectiveDetailURL {
            let extraPipe = VaxHTTPReqSpec.parsePipeSpec(extraURLRaw)
            let extraBody: String
            if extraURLRaw.hasPrefix("{") || extraURLRaw.hasPrefix("[") {
                extraBody = extraURLRaw
            } else {
                switch await fetchHTTPTextDetailed(
                    extraURLRaw,
                    referer: effectiveDetailURL.isEmpty ? manifestMeta.origin : effectiveDetailURL,
                    baseOrigin: manifestMeta.origin,
                    manifestHeaders: manifestMeta.headers
                ) {
                case .ok(let text):
                    extraBody = text
                case .failed(_, let reason):
                    extraBody = ""
                    if detailFetchError == nil { detailFetchError = reason }
                }
            }
            let effectiveExtraDS = extraPipe.dataSend.isEmpty ? extraDatasend : extraPipe.dataSend
            if let extraJSONStr = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "parseMovieDetail",
                args: [extraBody, extraURLRaw, effectiveExtraDS]
            ),
            let extraParsed = decodeJSONObjectOrArray(extraJSONStr) {
                secondaryDetail = extraParsed
                if let extraServers = extraParsed["servers"]?.array, !extraServers.isEmpty {
                    if mergedServers.isEmpty || mergedServers.allSatisfy({ ($0["episodes"]?.array ?? []).isEmpty }) {
                        mergedServers = extraServers
                    } else {
                        mergedServers.append(contentsOf: extraServers)
                    }
                }
            }
        }
        if mergedServers.isEmpty || mergedServers.allSatisfy({ ($0["episodes"]?.array ?? []).isEmpty }),
           let topEps = (primaryDetail["episodes"]?.array ?? secondaryDetail?["episodes"]?.array),
           !topEps.isEmpty {
            mergedServers = [.object(["name": .string("Server 1"), "episodes": .array(topEps)])]
        }

        func pickString(_ key: String) -> String? {
            if let s = primaryDetail[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
            if let s = secondaryDetail?[key]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty { return s }
            return nil
        }

        func pickStringList(_ keys: [String]) -> [String] {
            var out: [String] = []
            for src in [primaryDetail, secondaryDetail].compactMap({ $0 }) {
                for k in keys {
                    if let arr = src[k]?.array {
                        for el in arr {
                            if let s = (el.string ?? el["name"]?.string ?? el["title"]?.string), !s.isEmpty {
                                out.append(s)
                            }
                        }
                    } else if let s = src[k]?.string, !s.isEmpty {
                        out.append(s)
                    }
                }
            }
            return out
        }

        let rawStatusVal = pickString("status")
        let parsedStatusMeta = EditorialMetadataSanitizer.parseStructuredMetadataBlock(rawStatusVal)

        let title = EditorialMetadataSanitizer.cleanText(pickString("title")) ?? work.title
        let cover = sanitizePosterURL(pickString("posterUrl") ?? pickString("poster_url"), baseOrigin: manifestMeta.origin) ?? work.coverURL
        let rawDetailBackdrop = sanitizePosterURL(pickString("backdropUrl") ?? pickString("backdrop_url"), baseOrigin: manifestMeta.origin) ?? work.backdropURL
        let backdrop = EditorialMetadataSanitizer.distinctBackdropURL(rawDetailBackdrop, coverURL: cover)
        let synopsis = EditorialMetadataSanitizer.cleanText(pickString("description"), preserveNewlines: true) ?? work.synopsis

        let directorTokens = EditorialMetadataSanitizer.cleanPersonList(pickStringList(["director"]))
        let director: String? = {
            if !directorTokens.isEmpty { return directorTokens.joined(separator: ", ") }
            if let d = parsedStatusMeta.director { return d }
            return work.director
        }()

        // Strictly map `author` / `writer` to `author` (NEVER `casts` or `director`!)
        let authorTokens = EditorialMetadataSanitizer.cleanPersonList(pickStringList(["author", "writer"]))
        let author: String? = {
            if !authorTokens.isEmpty { return authorTokens.joined(separator: ", ") }
            if let a = parsedStatusMeta.author { return a }
            return work.author
        }()

        // Strictly map `casts` / `actors` / `cast` to `cast`!
        let parsedCast = EditorialMetadataSanitizer.cleanPersonList(
            pickStringList(["casts", "actors", "cast"]) + parsedStatusMeta.cast
        )
        let cast: [String] = parsedCast.isEmpty ? EditorialMetadataSanitizer.cleanPersonList(work.cast) : parsedCast

        let status = EditorialMetadataSanitizer.compactStatusBadge(rawStatusVal)
            ?? parsedStatusMeta.status
            ?? EditorialMetadataSanitizer.compactStatusBadge(work.status)
        let rawRatingDouble = primaryDetail["rating"]?.double ?? secondaryDetail?["rating"]?.double
        let rating = EditorialMetadataSanitizer.normalizeRating(rawRatingDouble)
            ?? parsedStatusMeta.rating
            ?? EditorialMetadataSanitizer.normalizeRating(work.rating)
        let rawYearStr = pickString("year") ?? primaryDetail["year"]?.int.map(String.init)
        let year = EditorialMetadataSanitizer.normalizeYear(rawYearStr)
            ?? parsedStatusMeta.year
            ?? EditorialMetadataSanitizer.normalizeYear(work.year)

        let genres: [String] = {
            var rawTokens: [String] = []
            for rawPiece in pickStringList(["category", "genres", "tags"]) {
                for piece in rawPiece.split(separator: ",") {
                    var p = piece.trimmingCharacters(in: .whitespacesAndNewlines)
                    if p.hasPrefix("["), let close = p.firstIndex(of: "]") {
                        p = String(p[p.index(after: p.startIndex)..<close])
                    }
                    if !p.isEmpty { rawTokens.append(p) }
                }
            }
            rawTokens.append(contentsOf: parsedStatusMeta.genres)
            let cleaned = EditorialMetadataSanitizer.cleanGenres(rawTokens)
            return cleaned.isEmpty ? EditorialMetadataSanitizer.cleanGenres(work.genres) : cleaned
        }()

        let originTitle = pickString("originName") ?? pickString("origin_name") ?? parsedStatusMeta.originTitle
        let polishedWorkSubtitle = EditorialMetadataSanitizer.polishedSubtitle(
            rawSubtitle: work.subtitle,
            title: title,
            synopsis: synopsis,
            originTitle: originTitle,
            director: director,
            author: author,
            status: status,
            year: year,
            genres: genres
        )
        let effectiveWorkSubtitle = polishedWorkSubtitle.isEmpty ? work.subtitle : polishedWorkSubtitle
        let workLevelSkip = SourceSkipMarkerParser.parse(fromJSONValue: primaryDetail)
            ?? SourceSkipMarkerParser.parse(fromJSONValue: secondaryDetail)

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
            if rawEps.isEmpty, let directChapters = (primaryDetail["chapters"]?.array ?? primaryDetail["episodes"]?.array ?? secondaryDetail?["chapters"]?.array) {
                rawEps = directChapters
            }

            let mode = (meta?["mode"]?.string ?? "").lowercased()
            let pageDir = (meta?["pageDirection"]?.string ?? "asc").lowercased()
            let totalChapters = meta?["totalChapters"]?.int ?? rawEps.count
            let pattern = meta?["chapterUrlPattern"]?.string ?? ""
            let slugPath = meta?["slug"]?.string ?? parsed.itemID

            if mode == "pattern", !pattern.isEmpty, totalChapters > rawEps.count {
                let cap = min(totalChapters, 2000)
                let zeroPad = rawEps.first?["id"]?.string?.contains("chuong-0") == true
                    || rawEps.first?["url"]?.string?.contains("chuong-0") == true
                for n in 1...cap {
                    let nStr = (zeroPad && n < 10) ? "0\(n)" : String(n)
                    let chapURL = pattern
                        .replacingOccurrences(of: "{slug}", with: slugPath)
                        .replacingOccurrences(of: "{N}", with: nStr)
                        .replacingOccurrences(of: "{index}", with: nStr)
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
                        cast: cast,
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
                var collectedRows: [(url: String, name: String, datasend: String)] = []
                func collectRow(_ ep: JSONValue, indexHint: Int) {
                    let chURL = ep["id"]?.string ?? ep["url"]?.string ?? ep["slug"]?.string ?? ""
                    guard !chURL.isEmpty, seenEpIDs.insert(chURL).inserted else { return }
                    let chName = ep["name"]?.string ?? ep["title"]?.string ?? "Chương \(indexHint)"
                    let epDS = ep["datasend"]?.string ?? ""
                    collectedRows.append((chURL, chName, epDS))
                }
                for (i, ep) in rawEps.enumerated() { collectRow(ep, indexHint: i + 1) }

                let totalPages = min(meta?["totalPages"]?.int ?? 1, 6)
                let pagePattern = meta?["pageUrlPattern"]?.string ?? ""
                if mode == "server", totalPages >= 2, !pagePattern.isEmpty {
                    for p in 2...totalPages {
                        let pageURL = pagePattern
                            .replacingOccurrences(of: "{slug}", with: slugPath)
                            .replacingOccurrences(of: "{page}", with: String(p))
                        guard let html = await fetchHTTPText(
                                pageURL,
                                referer: manifestMeta.origin,
                                baseOrigin: manifestMeta.origin,
                                manifestHeaders: manifestMeta.headers
                              ),
                              let extraStr = await VaxJSRuntime.shared.invoke(script: script, fn: "parseChapterPageResponse", args: [html, pageURL]),
                              let extraArr = decodeJSONObjectOrArray(extraStr)?.array else {
                            break
                        }
                        for ep in extraArr {
                            collectRow(ep, indexHint: collectedRows.count + 1)
                        }
                    }
                }
                if pageDir == "desc" {
                    collectedRows.reverse()
                }
                let novelHasNumberedSiblings = collectedRows.contains { row in
                    EpisodeNumberExtractor.extractExplicitNumber(fromTitle: row.name, slug: row.url) != nil
                }
                for (idx, row) in collectedRows.enumerated() {
                    let epNum = EpisodeNumberExtractor.extract(
                        fromTitle: row.name,
                        slug: row.url,
                        hasNumberedSiblings: novelHasNumberedSiblings,
                        totalCountInEdition: collectedRows.count,
                        fallbackIndex: idx
                    )
                    let badgeLabel = epNum.map { "Ch. \($0)" } ?? "Ch. \(idx + 1)"
                    let schemeURL = makeNovelScheme(key: parsed.key, chapterURL: row.url, scriptURL: parsed.scriptURL, datasend: row.datasend)
                    episodes.append(CatalogItem(
                        id: "\(work.id)::ch::\(idx + 1)",
                        title: row.name,
                        subtitle: siteName,
                        kind: .novel,
                        symbol: MediaKind.novel.symbol,
                        coverURL: cover,
                        backdropURL: backdrop,
                        synopsis: synopsis,
                        author: author,
                        cast: cast,
                        genres: genres,
                        badge: badgeLabel,
                        tags: work.tags,
                        seriesID: work.id,
                        seriesTitle: title,
                        episode: epNum,
                        episodeTotal: collectedRows.count,
                        detailURL: schemeURL
                    ))
                }
            }
        } else {
            let effectiveKind: MediaKind = parsed.category == .short ? .shorts : work.kind

            func extractEpisodeTitleAndSlug(_ ep: JSONValue, fallbackIndex: Int) -> (title: String, slug: String?) {
                var epTitle = ""
                if let n = ep["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty {
                    epTitle = n
                } else if let t = ep["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty {
                    epTitle = t
                } else {
                    epTitle = "Tập \(fallbackIndex + 1)"
                }
                var epSlug: String? = nil
                for k in ["slug", "url", "id", "link_embed", "link_m3u8"] {
                    if let s = ep[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                        epSlug = s
                        break
                    }
                }
                return (epTitle, epSlug)
            }

            let expandedServers = Self.expandNamedEditionServers(mergedServers)
            for (sIdx, srv) in expandedServers.enumerated() {
                let serverName = (srv["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
                    ? srv["name"]!.string!.trimmingCharacters(in: .whitespacesAndNewlines)
                    : "Server \(sIdx + 1)"
                let srvEps = srv["episodes"]?.array ?? []
                let hasNumberedSiblings = srvEps.enumerated().contains { idx, rawEp in
                    let info = extractEpisodeTitleAndSlug(rawEp, fallbackIndex: idx)
                    return EpisodeNumberExtractor.extractExplicitNumber(fromTitle: info.title, slug: info.slug) != nil
                }

                for (eIdx, ep) in srvEps.enumerated() {
                    let epDatasend = ep["datasend"]?.string ?? ""
                    // Collect primary + up to 5 distinct alternate mirrors from `ep.ids` (dedupe by full ref+datasend, NOT host-only!)
                    var rawRefs: [(ref: String, ds: String)] = []
                    var seenKeys = Set<String>()
                    var primaryCandidate: String? = nil
                    for k in ["id", "link_m3u8", "link_embed", "url", "slug"] {
                        if let s = ep[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !s.isEmpty,
                           !Self.isBlockedEpisodeDescriptorRef(s) {
                            primaryCandidate = s
                            break
                        }
                    }
                    if let clean = primaryCandidate {
                        if seenKeys.insert("\(clean)||\(epDatasend)").inserted {
                            rawRefs.append((clean, epDatasend))
                        }
                    }
                    for k in ["link_m3u8", "link_embed", "url"] where rawRefs.count < 6 {
                        if let s = ep[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                           !s.isEmpty,
                           (s.lowercased().hasPrefix("http://") || s.lowercased().hasPrefix("https://")),
                           !Self.isBlockedEpisodeDescriptorRef(s),
                           seenKeys.insert("\(s)||\(epDatasend)").inserted {
                            rawRefs.append((s, epDatasend))
                        }
                    }
                    if let idsArr = ep["ids"]?.array {
                        for mid in idsArr {
                            var cand = ""
                            if let directStr = mid.string {
                                cand = directStr.trimmingCharacters(in: .whitespacesAndNewlines)
                            } else {
                                for k in ["url", "id", "link"] {
                                    if let s = mid[k]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty {
                                        cand = s
                                        break
                                    }
                                }
                            }
                            if !cand.isEmpty && Self.isBlockedEpisodeDescriptorRef(cand) {
                                continue
                            }
                            let midDS = (mid["datasend"]?.string ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                            let effectiveDS = midDS.isEmpty ? epDatasend : midDS
                            let effectiveRef = cand.isEmpty ? (midDS.isEmpty ? "" : "https://example.com/mirror") : cand
                            guard !effectiveRef.isEmpty else { continue }
                            if seenKeys.insert("\(effectiveRef)||\(effectiveDS)").inserted {
                                rawRefs.append((effectiveRef, effectiveDS))
                            }
                            if rawRefs.count >= 6 { break }
                        }
                    }
                    guard let primaryEp = rawRefs.first else { continue }

                    let epInfo = extractEpisodeTitleAndSlug(ep, fallbackIndex: eIdx)
                    let epName = epInfo.title
                    let extractedEpNumber = EpisodeNumberExtractor.extract(
                        fromTitle: epName,
                        slug: epInfo.slug,
                        hasNumberedSiblings: hasNumberedSiblings,
                        totalCountInEdition: srvEps.count,
                        fallbackIndex: eIdx
                    )
                    let epSkip = SourceSkipMarkerParser.parse(fromJSONValue: ep) ?? workLevelSkip
                    let primaryScheme = makeVideoScheme(
                        key: parsed.key,
                        episodeURL: primaryEp.ref,
                        scriptURL: parsed.scriptURL,
                        datasend: primaryEp.ds
                    )
                    let mirrorSchemes: [String] = rawRefs.dropFirst().map { alt in
                        makeVideoScheme(
                            key: parsed.key,
                            episodeURL: alt.ref,
                            scriptURL: parsed.scriptURL,
                            datasend: alt.ds
                        )
                    }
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
                        status: status,
                        director: director,
                        author: author,
                        cast: cast,
                        genres: genres,
                        rating: rating,
                        badge: EditorialMetadataSanitizer.compactStatusBadge(pickString("quality")) ?? work.primaryItem.badge,
                        tags: work.tags,
                        mirrors: mirrorSchemes,
                        seriesID: work.id,
                        seriesTitle: title,
                        edition: serverName,
                        episode: extractedEpNumber,
                        episodeTotal: srvEps.count,
                        detailURL: primaryScheme,
                        introStart: epSkip?.introStart,
                        introEnd: epSkip?.introEnd,
                        outroStart: epSkip?.outroStart,
                        outroEnd: epSkip?.outroEnd
                    ))
                }
            }
        }

        if episodes.isEmpty {
            let existingPlayable = work.episodes.filter { ep in
                if let s = ep.streamURL, !s.isEmpty { return true }
                if let d = ep.detailURL, Self.parseMediaScheme(d) != nil { return true }
                return false
            }
            guard !existingPlayable.isEmpty else {
                recordDetailDiagnostic(detailFetchError ?? "Nguồn không trả về danh sách tập/chương")
                return nil
            }
            episodes = existingPlayable
        }

        return CatalogWork(
            id: work.id,
            sourceID: work.sourceID,
            title: title,
            subtitle: effectiveWorkSubtitle,
            kind: parsed.category == .short ? .shorts : work.kind,
            coverURL: cover,
            backdropURL: backdrop,
            synopsis: synopsis,
            year: year,
            status: status,
            rating: rating,
            director: director,
            author: author,
            cast: cast,
            genres: genres,
            tags: work.tags,
            episodes: episodes,
            detailURL: work.detailURL
        )
    }

    // MARK: - Novel Chapter Body Resolution (With Dedicated Non-Media `readerElement` WebView Fallback)

    static func fetchNovelText(novelSchemeURL: String) async -> String? {
        guard let parsed = parseMediaScheme(novelSchemeURL), parsed.kind == "novel",
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            return nil
        }
        let cachedManifest = await loadCachedManifestJSON(
            script: script,
            scriptURL: parsed.scriptURL,
            key: parsed.key
        )
        let manifestMeta = extractManifestMeta(
            cachedManifest.json,
            overrideBaseURL: cachedManifest.effectiveOverride
        )

        let targetURL = parsed.urlOrID
        let pipeSpec = VaxHTTPReqSpec.parsePipeSpec(targetURL)
        let cleanTarget = VaxHTTPReqSpec.resolveRelativeURL(pipeSpec.url, baseOrigin: manifestMeta.origin)
        let rawBody: String
        if cleanTarget.lowercased().hasPrefix("http://") || cleanTarget.lowercased().hasPrefix("https://") {
            rawBody = await fetchHTTPText(
                targetURL,
                referer: manifestMeta.origin,
                baseOrigin: manifestMeta.origin,
                manifestHeaders: manifestMeta.headers
            ) ?? ""
        } else {
            rawBody = targetURL
        }

        let effectiveDS = pipeSpec.dataSend.isEmpty ? parsed.datasend : pipeSpec.dataSend
        let parseRes = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "parseDetailResponse",
            args: [rawBody, targetURL, effectiveDS]
        )
        var respJSON = decodeJSONObjectOrArray(parseRes)
        if respJSON == nil || (respJSON?["content"]?.string?.isEmpty ?? true) && respJSON?["isEmbed"]?.bool != true {
            // `getChapterContent(chapterUrl, datasend)` expects the URL (NOT raw HTML)!
            let fallbackRes = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "getChapterContent",
                args: [cleanTarget, effectiveDS]
            )
            if let dec = decodeJSONObjectOrArray(fallbackRes) {
                respJSON = dec
            }
        }

        // Handle WebView `isEmbed` + `readerElement` novels via media-disabled extractor!
        if respJSON?["isEmbed"]?.bool == true {
            let readerURLStr = respJSON?["url"]?.string ?? cleanTarget
            let selector = respJSON?["readerElement"]?.string ?? manifestMeta.readerElement ?? ""
            if let webURL = URL(string: readerURLStr) {
                var hdrs = manifestMeta.headers
                for (k, v) in pipeSpec.headers { hdrs[k] = v }
                if let extractedHTML = await VaxNovelWebViewExtractor.shared.extractReaderHTML(
                    url: webURL,
                    selector: selector,
                    headers: hdrs
                ) {
                    let text = htmlChapterToPlainText(extractedHTML)
                    if !text.isEmpty { return text }
                }
            }
            return nil
        }

        let contentHTML: String = {
            if let obj = respJSON?.object {
                if let c = obj["content"]?.string, !c.isEmpty { return c }
                if let t = obj["text"]?.string, !t.isEmpty { return t }
                // NEVER fall back to printing raw JSON object `{...}` as chapter prose!
                return ""
            }
            if let s = respJSON?.string, !s.isEmpty { return s }
            if let raw = parseRes, !raw.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{") {
                return raw
            }
            return ""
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

    // MARK: - Movie / Anime / Short Stream, Mirror Failover & Subtitle Resolution

    private static let base64HTMLDirectRegexes: [NSRegularExpression] = [
        #"(?i)\bmainSrc\s*=\s*["'](https?://[^"']+)["']"#,
        #"(?i)\bbackupSrc\s*=\s*["'](https?://[^"']+)["']"#,
        #"(https?://[^"'<>\s]+\.m3u8[^"'<>\s]*)"#,
        #"(https?://[^"'<>\s]+\.mp4[^"'<>\s]*)"#,
        #"(?i)<iframe[^>]+src\s*=\s*["']([^"']+)["']"#,
        #"(?i)<source[^>]+src\s*=\s*["']([^"']+)["']"#,
        #"(?i)<video[^>]+src\s*=\s*["']([^"']+)["']"#
    ].compactMap { try? NSRegularExpression(pattern: $0) }

    static func extractURLFromBase64DataHTML(_ raw: String) -> String? {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().contains("base64html."),
           let comps = URLComponents(string: trimmed),
           let inner = comps.queryItems?.first(where: { $0.name.lowercased() == "url" || $0.name.lowercased() == "data" })?.value,
           !inner.isEmpty {
            trimmed = inner.trimmingCharacters(in: .whitespacesAndNewlines)
        }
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
        let normalizedHTML = html.contains("\\/") ? html.replacingOccurrences(of: "\\/", with: "/") : html
        let scanRange = NSRange(normalizedHTML.startIndex..., in: normalizedHTML)
        for rx in Self.base64HTMLDirectRegexes {
            if let m = rx.firstMatch(in: normalizedHTML, range: scanRange),
               let r = Range(m.range(at: 1), in: normalizedHTML) {
                var u = String(normalizedHTML[r])
                    .replacingOccurrences(of: "&amp;", with: "&")
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                if u.hasPrefix("//") { u = "https:\(u)" }
                if u.lowercased().hasPrefix("http://") || u.lowercased().hasPrefix("https://") {
                    return u
                }
            }
        }
        return nil
    }

    private static let rejectedSubtitleKinds: Set<String> = [
        "thumbnails", "thumbnail", "chapters", "chapter", "metadata", "sprites", "sprite"
    ]

    private static func extractSubtitles(from obj: JSONValue?, headers: [String: String]) -> [VaxSubtitleTrack] {
        guard case .object(let root) = obj, !root.isEmpty else { return [] }
        var out: [VaxSubtitleTrack] = []
        var seenURLs = Set<String>()
        let urlKeys = ["url", "file", "src", "subUrl", "vtt", "srt"]
        let containerKeys = ["subtitles", "subs", "captions", "tracks", "subtitle", "sub", "subUrl", "vtt", "srt"]

        func isSpriteImageURL(_ rawURL: String) -> Bool {
            let noQuery = (rawURL.lowercased().components(separatedBy: "?").first ?? rawURL.lowercased())
            return noQuery.hasSuffix(".jpg")
                || noQuery.hasSuffix(".jpeg")
                || noQuery.hasSuffix(".png")
                || noQuery.hasSuffix(".webp")
                || noQuery.hasSuffix(".gif")
        }

        func appendTrack(rawURLInput: String, rawInline: String?, langHint: String?, labelHint: String?, kindHint: String?) {
            if let k = kindHint?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
               !k.isEmpty,
               (rejectedSubtitleKinds.contains(k) || k.contains("thumbnail") || k.contains("sprite")) {
                return
            }
            let cleanedURL = rawURLInput
                .replacingOccurrences(of: "\\/", with: "/")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanedURL.isEmpty && isSpriteImageURL(cleanedURL) {
                return
            }
            // Never treat an HTTP URL duplicated in `row["data"]` (e.g. freereels) as inline subtitle text!
            let inline: String? = {
                guard let s = rawInline?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return nil }
                let low = s.lowercased()
                if low.hasPrefix("http://") || low.hasPrefix("https://") { return nil }
                return rawInline
            }()
            guard !cleanedURL.isEmpty || inline != nil else { return }
            if !cleanedURL.isEmpty {
                let lowURL = cleanedURL.lowercased()
                guard lowURL.hasPrefix("http://") || lowURL.hasPrefix("https://") else {
                    if inline == nil { return }
                    return
                }
                guard seenURLs.insert(cleanedURL).inserted else { return }
            }
            let lang = (langHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty) ?? "vi"
            let label = (labelHint?.trimmingCharacters(in: .whitespacesAndNewlines).nonEmpty) ?? lang.uppercased()
            // Register video/subtitle headers on each subtitle URL's host so `fetchSubtitleText` never gets 403!
            if !cleanedURL.isEmpty, let u = URL(string: cleanedURL), let h = u.host?.lowercased(), !headers.isEmpty {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: headers, allowHTTP: u.scheme?.lowercased() == "http")
            }
            out.append(VaxSubtitleTrack(url: cleanedURL, lang: lang, label: label, inlineContent: inline))
        }

        func parseRow(_ row: JSONValue, fallbackLabel: String? = nil) {
            switch row {
            case .string(let str):
                let trimmed = str.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !trimmed.isEmpty else { return }
                let low = trimmed.lowercased()
                if low.hasPrefix("http://") || low.hasPrefix("https://") {
                    appendTrack(rawURLInput: trimmed, rawInline: nil, langHint: fallbackLabel, labelHint: fallbackLabel, kindHint: nil)
                } else if trimmed.contains("WEBVTT") || trimmed.contains("-->") {
                    appendTrack(rawURLInput: "", rawInline: trimmed, langHint: fallbackLabel, labelHint: fallbackLabel, kindHint: nil)
                }
            case .object(let dict):
                let kindVal = dict["kind"]?.string ?? dict["type"]?.string
                var pickedURL = ""
                for uk in urlKeys {
                    if let s = dict[uk]?.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        pickedURL = s
                        break
                    }
                }
                let rawInline = dict["content"]?.string ?? dict["data"]?.string
                if !pickedURL.isEmpty || rawInline != nil {
                    let lang = dict["lang"]?.string ?? dict["language"]?.string ?? dict["srclang"]?.string
                    let label = dict["label"]?.string ?? dict["name"]?.string ?? dict["title"]?.string
                    appendTrack(
                        rawURLInput: pickedURL,
                        rawInline: rawInline,
                        langHint: lang ?? fallbackLabel,
                        labelHint: label ?? fallbackLabel,
                        kindHint: kindVal
                    )
                } else {
                    // Support language-keyed map `{ "vi": "https://...", "en": "https://..." }`
                    for (langKey, subVal) in dict {
                        parseRow(subVal, fallbackLabel: langKey)
                    }
                }
            case .array(let arr):
                for item in arr {
                    parseRow(item, fallbackLabel: fallbackLabel)
                }
            default:
                break
            }
        }

        for key in containerKeys {
            if let val = root[key] {
                parseRow(val)
            }
        }
        return out
    }

    private static func mergeHeadersCI(_ base: [String: String], _ override: [String: String]) -> [String: String] {
        var out = base
        for (k, v) in override where !v.isEmpty {
            let lk = k.lowercased()
            for existingKey in out.keys where existingKey.lowercased() == lk && existingKey != k {
                out.removeValue(forKey: existingKey)
            }
            out[k] = v
        }
        return out
    }

    private static func headerValueCI(_ name: String, in headers: [String: String]) -> String? {
        let lk = name.lowercased()
        return headers.first(where: { $0.key.lowercased() == lk })?.value
    }

    /// Bounded 512-byte streaming probe using `URLSession.bytes` (never buffers multi-hundred-MB MP4s, retries without Range on HTTP 416,
    /// inspects `#EXTM3U`/MP4/MPEG-TS magic bytes before rejecting `text/html`, distinguishes HTML player pages from dead links,
    /// and NEVER poisons `SharedDeadHostCache` on HTTP 5xx or timeouts!).
    private static func quickValidateMediaStream(
        urlStr: String,
        headers: [String: String],
        allowPoisonDeadHost: Bool = true
    ) async -> (ok: Bool, detectedMime: String?, isHTMLPage: Bool, statusCode: Int?) {
        guard !LiveMangaSourceEngine.isBlockedSentinelStreamURL(urlStr),
              let url = URL(string: urlStr) else { return (false, nil, false, nil) }
        if AbyssHydraxStreamEngine.isAbyssScheme(url) { return (true, "video/mp4", false, 200) }
        if MeineHLSResourceLoader.isCustomHLSScheme(url) || CloudMediaTypeSniffer.isLocalNetworkHost(url) { return (true, nil, false, 200) }

        func probe(sendRange: Bool) async -> (status: Int, contentType: String, prefix: Data)? {
            var req = URLRequest(url: url)
            req.httpMethod = "GET"
            req.timeoutInterval = 4.0
            if sendRange {
                req.setValue("bytes=0-511", forHTTPHeaderField: "Range")
            }
            for (k, v) in headers where k.lowercased() != "custom-js" && k.lowercased() != "sniffer" {
                req.setValue(v, forHTTPHeaderField: k)
            }
            if req.value(forHTTPHeaderField: "User-Agent") == nil {
                req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
            }
            do {
                let (bytes, resp) = try await MeineNetwork.apiSession.bytes(for: req)
                guard let http = resp as? HTTPURLResponse else { return nil }
                SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? url.host)
                if let reqHost = url.host, reqHost != http.url?.host {
                    SharedDeadHostCache.shared.recordHealthyHost(reqHost)
                }
                var buf = Data()
                buf.reserveCapacity(512)
                for try await b in bytes {
                    buf.append(b)
                    if buf.count >= 512 { break }
                }
                let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                return (http.statusCode, ct, buf)
            } catch let err as URLError {
                if allowPoisonDeadHost {
                    SharedDeadHostCache.shared.recordTransportError(err, for: url)
                }
                return nil
            } catch {
                return nil
            }
        }

        let isPlaylist = HLSAdCleaner.isHLSURL(url) || urlStr.lowercased().contains("/playlist")
        guard var hit = await probe(sendRange: !isPlaylist) else { return (false, nil, false, nil) }
        if hit.status == 416 && !isPlaylist {
            if let retry = await probe(sendRange: false) {
                hit = retry
            }
        }
        guard (200..<400).contains(hit.status) else { return (false, nil, false, hit.status) }

        let headStr = String(data: hit.prefix.prefix(256), encoding: .isoLatin1) ?? ""
        let trimmedHead = headStr.trimmingCharacters(in: .whitespacesAndNewlines)
        let hasM3U = trimmedHead.hasPrefix("#EXTM3U") || headStr.contains("#EXTM3U")
        if hasM3U {
            return (true, "application/vnd.apple.mpegurl", false, hit.status)
        }
        let hasMP4 = hit.prefix.count >= 8 && String(data: hit.prefix.subdata(in: 4..<8), encoding: .ascii) == "ftyp"
        if hasMP4 {
            return (true, "video/mp4", false, hit.status)
        }
        let hasTS = LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: hit.prefix) != nil
        if hasTS {
            return (true, "video/mp2t", false, hit.status)
        }
        let lowHead = trimmedHead.lowercased()
        let looksHTML = hit.contentType.contains("text/html")
            || lowHead.hasPrefix("<!doctype")
            || lowHead.hasPrefix("<html")
            || lowHead.hasPrefix("<head")
            || lowHead.hasPrefix("<script")
            || lowHead.hasPrefix("<iframe")
        if looksHTML { return (false, nil, true, hit.status) }
        return (true, hit.contentType.isEmpty ? nil : hit.contentType, false, hit.status)
    }

    // MARK: - Bounded Media-Aware Embed Page Fetcher (Zero Full-Video Download Risk)

    private enum EmbedHopFetchResult: Sendable {
        case text(String)
        case directMedia(mimeType: String?)
        case failed(String)
    }

    fileprivate final class VaxBoundedFetchPool: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        static let shared = VaxBoundedFetchPool()

        enum Outcome: Sendable {
            case text(status: Int, data: Data, contentType: String, finalURL: URL?)
            case directMedia(mimeType: String?, finalURL: URL?)
            case challengeStatus(Int)
            case failed(String)
        }

        private final class TaskState: @unchecked Sendable {
            let maxBytes: Int
            weak var task: URLSessionDataTask?
            var statusCode = 0
            var contentType = ""
            var finalURL: URL? = nil
            var buffer = Data()
            var redirectCount = 0
            var finished = false
            var continuation: CheckedContinuation<Outcome, Never>?

            init(maxBytes: Int, task: URLSessionDataTask) {
                self.maxBytes = maxBytes
                self.task = task
            }
        }

        private let lock = NSLock()
        private let sessionLock = NSLock()
        private var states: [Int: TaskState] = [:]
        private var _session: URLSession?

        private var session: URLSession {
            sessionLock.withLock {
                if let existing = _session { return existing }
                let cfg = URLSessionConfiguration.default
                cfg.urlCache = nil
                cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
                cfg.httpCookieStorage = HTTPCookieStorage.shared
                cfg.httpShouldSetCookies = true
                cfg.httpMaximumConnectionsPerHost = 16
                cfg.httpShouldUsePipelining = true
                cfg.allowsExpensiveNetworkAccess = true
                cfg.allowsConstrainedNetworkAccess = true
                cfg.shouldUseExtendedBackgroundIdleMode = true
                cfg.waitsForConnectivity = false
                cfg.timeoutIntervalForRequest = 10
                cfg.timeoutIntervalForResource = 16
                MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
                let created = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
                _session = created
                return created
            }
        }

        private override init() {
            super.init()
            MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
                guard let self else { return }
                let old: URLSession? = self.sessionLock.withLock {
                    let prev = self._session
                    self._session = nil
                    return prev
                }
                MeineNetwork.retireSessionGracefully(old)
            }
        }

        func run(request: URLRequest, maxBytes: Int = 2_097_152) async -> Outcome {
            if Task.isCancelled { return .failed("Đã hủy yêu cầu") }
            var req = request
            MeineFastCDN.applyFastTransport(to: &req)
            let task = session.dataTask(with: req)
            let taskID = task.taskIdentifier
            let state = TaskState(maxBytes: maxBytes, task: task)

            return await withTaskCancellationHandler {
                await withCheckedContinuation { (cont: CheckedContinuation<Outcome, Never>) in
                    let alreadyCancelled: Bool = lock.withLock {
                        if state.finished {
                            return true
                        }
                        state.continuation = cont
                        states[taskID] = state
                        return false
                    }
                    if alreadyCancelled {
                        cont.resume(returning: .failed("Đã hủy yêu cầu"))
                        return
                    }
                    if Task.isCancelled {
                        finishOnce(taskID: taskID, outcome: .failed("Đã hủy yêu cầu"), cancelTask: true)
                        return
                    }
                    task.resume()
                }
            } onCancel: { [weak self] in
                guard let self else { return }
                let (cont, taskToCancel): (CheckedContinuation<Outcome, Never>?, URLSessionDataTask?) = self.lock.withLock {
                    self.states.removeValue(forKey: taskID)
                    guard !state.finished else { return (nil, nil) }
                    state.finished = true
                    state.buffer.removeAll(keepingCapacity: false)
                    let c = state.continuation
                    state.continuation = nil
                    return (c, state.task)
                }
                taskToCancel?.cancel()
                cont?.resume(returning: .failed("Đã hủy yêu cầu"))
            }
        }

        private func finishOnce(taskID: Int, outcome: Outcome, cancelTask: Bool) {
            let (cont, taskToCancel): (CheckedContinuation<Outcome, Never>?, URLSessionDataTask?) = lock.withLock {
                guard let state = states.removeValue(forKey: taskID) else { return (nil, nil) }
                guard !state.finished else { return (nil, nil) }
                state.finished = true
                state.buffer.removeAll(keepingCapacity: false)
                let c = state.continuation
                state.continuation = nil
                return (c, cancelTask ? state.task : nil)
            }
            taskToCancel?.cancel()
            cont?.resume(returning: outcome)
        }

        func urlSession(
            _ session: URLSession,
            task: URLSessionTask,
            willPerformHTTPRedirection response: HTTPURLResponse,
            newRequest request: URLRequest,
            completionHandler: @escaping (URLRequest?) -> Void
        ) {
            let tooManyRedirects: Bool = lock.withLock {
                guard let state = states[task.taskIdentifier], !state.finished else { return true }
                state.redirectCount += 1
                return state.redirectCount > 8
            }
            if tooManyRedirects {
                completionHandler(nil)
                return
            }
            SafeRedirectDelegate.shared.urlSession(
                session,
                task: task,
                willPerformHTTPRedirection: response,
                newRequest: request,
                completionHandler: completionHandler
            )
        }

        func urlSession(
            _ session: URLSession,
            dataTask: URLSessionDataTask,
            didReceive response: URLResponse,
            completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
        ) {
            let taskID = dataTask.taskIdentifier
            guard let http = response as? HTTPURLResponse else {
                completionHandler(.cancel)
                finishOnce(taskID: taskID, outcome: .failed("Phản hồi không hợp lệ"), cancelTask: false)
                return
            }
            let status = http.statusCode
            let ct = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
            let expectedLen = http.expectedContentLength
            let responseURL = http.url

            let maxBytes: Int? = lock.withLock {
                guard let state = states[taskID], !state.finished else { return nil }
                state.statusCode = status
                state.contentType = ct
                state.finalURL = responseURL
                return state.maxBytes
            }
            guard let maxBytes else {
                completionHandler(.cancel)
                return
            }

            if status == 403 || status == 503 {
                completionHandler(.cancel)
                finishOnce(taskID: taskID, outcome: .challengeStatus(status), cancelTask: false)
                return
            }
            guard (200..<400).contains(status) else {
                completionHandler(.cancel)
                finishOnce(taskID: taskID, outcome: .failed("HTTP \(status)"), cancelTask: false)
                return
            }
            if (200..<300).contains(status),
               (ct.contains("video/") || ct.contains("audio/") || ct.contains("mpegurl")) {
                completionHandler(.cancel)
                finishOnce(taskID: taskID, outcome: .directMedia(mimeType: ct, finalURL: responseURL), cancelTask: false)
                return
            }
            if expectedLen > Int64(maxBytes) && !ct.contains("text/html") && !ct.contains("application/json") {
                completionHandler(.cancel)
                finishOnce(taskID: taskID, outcome: .directMedia(mimeType: ct.isEmpty ? nil : ct, finalURL: responseURL), cancelTask: false)
                return
            }
            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            let taskID = dataTask.taskIdentifier
            let check: (isFirstInspection: Bool, prefix: Data, exceeded: Bool, ct: String, status: Int, truncatedBuf: Data, finalURL: URL?) = lock.withLock {
                guard let state = states[taskID], !state.finished else {
                    return (false, Data(), false, "", 0, Data(), nil)
                }
                let wasEmpty = state.buffer.isEmpty
                if state.buffer.count < state.maxBytes {
                    let remaining = state.maxBytes - state.buffer.count
                    if data.count <= remaining {
                        state.buffer.append(data)
                    } else {
                        state.buffer.append(data.prefix(remaining))
                    }
                }
                let inspectNow = (wasEmpty || state.buffer.count <= 4096) && state.buffer.count >= 8
                let head = inspectNow ? Data(state.buffer.prefix(512)) : Data()
                let over = state.buffer.count >= state.maxBytes && data.count > 0
                let trunc = over ? state.buffer : Data()
                return (inspectNow, head, over, state.contentType, state.statusCode, trunc, state.finalURL)
            }

            if check.isFirstInspection && !check.prefix.isEmpty {
                let headStr = String(data: check.prefix.prefix(256), encoding: .isoLatin1) ?? ""
                let trimmed = headStr.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.hasPrefix("#EXTM3U") || headStr.contains("#EXTM3U") {
                    finishOnce(taskID: taskID, outcome: .directMedia(mimeType: "application/vnd.apple.mpegurl", finalURL: check.finalURL), cancelTask: true)
                    return
                }
                if check.prefix.count >= 8 && String(data: check.prefix.subdata(in: 4..<8), encoding: .ascii) == "ftyp" {
                    finishOnce(taskID: taskID, outcome: .directMedia(mimeType: "video/mp4", finalURL: check.finalURL), cancelTask: true)
                    return
                }
                if LocalMediaHeaderProxy.detectDisguisedMPEGTSOffset(in: check.prefix) != nil {
                    finishOnce(taskID: taskID, outcome: .directMedia(mimeType: "video/mp2t", finalURL: check.finalURL), cancelTask: true)
                    return
                }
            }
            if check.exceeded {
                if !check.ct.contains("text/html") && !check.ct.contains("application/json") && !check.ct.contains("javascript") {
                    finishOnce(taskID: taskID, outcome: .directMedia(mimeType: check.ct.isEmpty ? nil : check.ct, finalURL: check.finalURL), cancelTask: true)
                } else {
                    finishOnce(taskID: taskID, outcome: .text(status: check.status, data: check.truncatedBuf, contentType: check.ct, finalURL: check.finalURL), cancelTask: true)
                }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            let taskID = task.taskIdentifier
            let snap: (status: Int, data: Data, contentType: String, finalURL: URL?, cont: CheckedContinuation<Outcome, Never>?)? = lock.withLock {
                guard let state = states.removeValue(forKey: taskID) else { return nil }
                guard !state.finished else { return nil }
                state.finished = true
                let buf = state.buffer
                state.buffer.removeAll(keepingCapacity: false)
                let c = state.continuation
                state.continuation = nil
                return (state.statusCode, buf, state.contentType, state.finalURL, c)
            }
            guard let snap else { return }
            if let error {
                SharedDeadHostCache.shared.recordTransportError(error, for: task.originalRequest?.url)
                snap.cont?.resume(returning: .failed(error.localizedDescription))
                return
            }
            snap.cont?.resume(returning: .text(status: snap.status, data: snap.data, contentType: snap.contentType, finalURL: snap.finalURL))
        }
    }

    private static func fetchEmbedPageOrDetectDirectMedia(
        _ urlStr: String,
        referer: String?,
        baseOrigin: String?,
        manifestHeaders: [String: String],
        headers extra: [String: String],
        method: String = "GET",
        body: String? = nil
    ) async -> EmbedHopFetchResult {
        if method.uppercased() == "POST" || (body?.isEmpty == false) {
            switch await fetchHTTPTextDetailed(
                urlStr,
                referer: referer,
                baseOrigin: baseOrigin,
                manifestHeaders: manifestHeaders,
                headers: extra,
                method: method,
                body: body
            ) {
            case .ok(let text): return .text(text)
            case .failed(_, let reason): return .failed(reason)
            }
        }

        let pipeParsed = VaxHTTPReqSpec.parsePipeSpec(urlStr)
        let rawResolvedURL = VaxHTTPReqSpec.resolveRelativeURL(pipeParsed.url, baseOrigin: baseOrigin ?? referer)
        let resolvedURL = VaxDomainOverrideRegistry.shared.rewriteURLString(rawResolvedURL)
        guard let url = URL(string: resolvedURL),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https") else {
            return .failed("URL embed không hợp lệ")
        }

        let effectiveRef = referer.map { VaxDomainOverrideRegistry.shared.rewriteURLString($0) }
        let effectiveOrigin = baseOrigin.map { VaxDomainOverrideRegistry.shared.rewriteURLString($0) }
        let spec = VaxHTTPReqSpec(
            url: resolvedURL,
            options: ["referer": effectiveRef as Any, "headers": extra],
            baseOrigin: effectiveOrigin ?? effectiveRef,
            defaultHeaders: manifestHeaders
        )
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.httpMethod = "GET"
        var hasUA = false
        for (k, v) in spec.headers where k.lowercased() != "sniffer" && k.lowercased() != "custom-js" {
            req.setValue(VaxDomainOverrideRegistry.shared.rewriteURLString(v), forHTTPHeaderField: k)
            if k.lowercased() == "user-agent" { hasUA = true }
        }
        for (k, v) in pipeParsed.headers where k.lowercased() != "sniffer" && k.lowercased() != "custom-js" {
            req.setValue(VaxDomainOverrideRegistry.shared.rewriteURLString(v), forHTTPHeaderField: k)
            if k.lowercased() == "user-agent" { hasUA = true }
        }
        if !hasUA {
            req.setValue(browserUA, forHTTPHeaderField: "User-Agent")
        }
        MeineFastCDN.applyFastTransport(to: &req)
        CloudHTTPAuthRegistry.shared.apply(to: &req)

        let shortGETKey = VaxShortGETCache.cacheKey(url: resolvedURL, noCookie: false, cookieHeader: req.value(forHTTPHeaderField: "Cookie"))
        if let hit = VaxShortGETCache.shared.get(shortGETKey) {
            return .text(hit.body)
        }

        switch await VaxBoundedFetchPool.shared.run(request: req, maxBytes: 2_097_152) {
        case .directMedia(let mime, _):
            return .directMedia(mimeType: mime)
        case .text(let status, let data, let ct, let finalURL):
            let text = TextEncodingDecoder.decode(data)
                ?? String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? ""
            if status == 200, !text.isEmpty,
               !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: text, title: "") {
                VaxShortGETCache.shared.set(shortGETKey, url: resolvedURL, body: text, contentType: ct, finalURL: finalURL?.absoluteString ?? resolvedURL)
            }
            return .text(text)
        case .challengeStatus:
            // Fall back to full fetchHTTPTextDetailed (includes headless WKWebView Cloudflare challenge bypass!)
            switch await fetchHTTPTextDetailed(
                urlStr,
                referer: referer,
                baseOrigin: baseOrigin,
                manifestHeaders: manifestHeaders,
                headers: extra
            ) {
            case .ok(let text): return .text(text)
            case .failed(_, let reason): return .failed(reason)
            }
        case .failed(let reason):
            return .failed(reason)
        }
    }

    // MARK: - Native In-Process Embed Host Extractors (StreamVSMov, StreamC, YouTube)

    static func extractStreamVSMovInfo(from urlStr: String) -> (origin: String, hash: String, masterM3U8: String)? {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased(),
              (host == "streamvsmov.com" || host.hasSuffix(".streamvsmov.com")) else {
            return nil
        }
        let parts = url.pathComponents
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            .filter { !$0.isEmpty }
        guard let videoIdx = parts.firstIndex(where: { $0.lowercased() == "video" }),
              videoIdx + 1 < parts.count else {
            return nil
        }
        let hash = parts[videoIdx + 1]
        guard hash.count >= 6 else { return nil }
        let origin = "\(scheme)://\(host)"
        return (origin, hash, "\(origin)/stream/\(hash)/master.m3u8")
    }

    /// Native CryptoKit AES-GCM decryptor for `#ENC-AESGCM;iv=<hex>` + `#EXT-X-B65` encrypted HLS playlists and VTT subtitles
    /// (used by ViCDN, StreamC/NguonC, ZoPhim, ToPhim). Also transparently normalizes base64-wrapped plaintext bodies.
    static func decryptEncAesGcmPlaylist(_ rawBody: String, keyData: Data) -> String? {
        var text = rawBody
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }

        if !text.contains("#ENC-AESGCM")
            && !text.hasPrefix("#EXTM3U")
            && !text.contains("WEBVTT")
            && !text.contains("-->")
            && !text.hasPrefix("<") {
            var b64Candidate = text
            if let rx = try? NSRegularExpression(pattern: #"^data:[^,]*;base64,([\s\S]+)$"#, options: [.caseInsensitive]),
               let m = rx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
               m.numberOfRanges >= 2,
               let r = Range(m.range(at: 1), in: text) {
                b64Candidate = String(text[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            }
            if b64Candidate.count >= 8,
               let decoded = VaxJSRuntime.decodeBase64Flexible(b64Candidate),
               let decodedStr = (String(data: decoded, encoding: .utf8) ?? String(data: decoded, encoding: .isoLatin1))?
                .replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines),
               !decodedStr.isEmpty {
                text = decodedStr
            }
        }

        if !text.contains("#ENC-AESGCM") {
            if text.hasPrefix("#EXTM3U") || text.contains("#EXTM3U") || text.contains("WEBVTT") || text.contains("-->") {
                return text
            }
            return nil
        }

        guard let ivRx = try? NSRegularExpression(pattern: #"#ENC-AESGCM;iv=([0-9a-fA-F]+)"#, options: [.caseInsensitive]),
              let ivMatch = ivRx.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              ivMatch.numberOfRanges >= 2,
              let ivRange = Range(ivMatch.range(at: 1), in: text),
              let ivData = VaxJSRuntime.decodeHex(String(text[ivRange])),
              ivData.count >= 12 else {
            return nil
        }

        let lines = text.components(separatedBy: .newlines)
        var payload = ""
        var collecting = false
        for line in lines {
            let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
            if trimmed.hasPrefix("#EXT-X-B65") {
                collecting = true
                continue
            }
            if collecting && !trimmed.isEmpty {
                payload += trimmed
            }
        }
        if payload.isEmpty {
            // Fallback for variants without explicit `#EXT-X-B65` header line
            var pastEnc = false
            for line in lines {
                let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.contains("#ENC-AESGCM") {
                    pastEnc = true
                    continue
                }
                if pastEnc && !trimmed.isEmpty && !trimmed.hasPrefix("#") {
                    payload += trimmed
                }
            }
        }
        guard !payload.isEmpty,
              let combined = VaxJSRuntime.decodeBase64Flexible(payload),
              combined.count > 16,
              let plain = VaxJSRuntime.decryptAesGcmRaw(keyData: keyData, ivData: ivData, ciphertextPlusTag: combined),
              let out = (String(data: plain, encoding: .utf8) ?? String(data: plain, encoding: .isoLatin1))?
                .replacingOccurrences(of: "\u{FEFF}", with: "")
                .trimmingCharacters(in: .whitespacesAndNewlines),
              !out.isEmpty else {
            return nil
        }
        return out
    }

    static func decryptViCDNPlaylist(_ rawBody: String) -> String? {
        let keyData = Data(SHA256.hash(data: Data("vicdn_cc_key".utf8)))
        return decryptEncAesGcmPlaylist(rawBody, keyData: keyData)
    }

    private static func fetchStreamVSMovPage(
        candidateURL: String,
        origin: String,
        streamHeaders: [String: String],
        needSubtitles: Bool
    ) async -> (overrideHash: String?, subs: [VaxSubtitleTrack]) {
        var overrideHash: String? = nil
        var foundSubs: [VaxSubtitleTrack] = []
        guard let pageURL = URL(string: candidateURL) else { return (nil, []) }
        var pageReq = URLRequest(url: pageURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5.0)
        for (k, v) in streamHeaders { pageReq.setValue(v, forHTTPHeaderField: k) }
        MeineFastCDN.applyFastTransport(to: &pageReq)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: pageReq),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) else {
            return (nil, [])
        }
        if let re = try? NSRegularExpression(pattern: #"data-hash=["']([^"']+)["']"#, options: [.caseInsensitive]),
           let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           m.numberOfRanges >= 2,
           let r = Range(m.range(at: 1), in: html) {
            let h = String(html[r]).trimmingCharacters(in: .whitespacesAndNewlines)
            if !h.isEmpty { overrideHash = h }
        }
        if needSubtitles,
           let subRe = try? NSRegularExpression(pattern: #"subtitles\s*:\s*(\[[\s\S]*?\])(?=\s*,\s*audios|\s*\})"#, options: [.caseInsensitive]),
           let sm = subRe.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           sm.numberOfRanges >= 2,
           let sr = Range(sm.range(at: 1), in: html) {
            var fixed = String(html[sr]).replacingOccurrences(of: "'", with: "\"")
            if let keyRe = try? NSRegularExpression(pattern: #"([{,])\s*([A-Za-z0-9_]+)\s*:"#) {
                fixed = keyRe.stringByReplacingMatches(in: fixed, range: NSRange(fixed.startIndex..., in: fixed), withTemplate: "$1\"$2\":")
            }
            if let d = fixed.data(using: .utf8),
               let arr = (try? JSONSerialization.jsonObject(with: d)) as? [[String: Any]] {
                for item in arr {
                    guard var subURL = (item["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !subURL.isEmpty else { continue }
                    if !subURL.lowercased().hasPrefix("http") {
                        subURL = origin + (subURL.hasPrefix("/") ? subURL : "/\(subURL)")
                    }
                    let lang = (item["code"] as? String) ?? (item["name"] as? String) ?? "vi"
                    let label = (item["name"] as? String) ?? lang
                    foundSubs.append(VaxSubtitleTrack(url: subURL, lang: lang, label: label, inlineContent: nil))
                }
            }
        }
        return (overrideHash, foundSubs)
    }

    private static func resolveStreamVSMovIfMatched(
        _ candidateURL: String,
        headers: [String: String],
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard let info = extractStreamVSMovInfo(from: candidateURL) else { return nil }
        let trimmedCandidate = candidateURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let candidateParsed = URL(string: trimmedCandidate)
        let targetHostBare = normalizedBareHost(trimmedCandidate) ?? normalizedBareHost(info.origin)
        let sourceHostBare = normalizedBareHost(headerValueCI("Referer", in: headers))
            ?? normalizedBareHost(headerValueCI("Origin", in: headers))
        let isSameHostCookie: Bool = {
            guard let target = targetHostBare, let src = sourceHostBare else { return false }
            return target == src || target.hasSuffix("." + src) || src.hasSuffix("." + target)
        }()
        var sanitizedHeaders = headers
        if !isSameHostCookie {
            for key in Array(sanitizedHeaders.keys) where key.lowercased() == "cookie" {
                sanitizedHeaders.removeValue(forKey: key)
            }
        }
        let streamHeaders = mergeHeadersCI(sanitizedHeaders, [
            "Referer": "\(info.origin)/",
            "Origin": info.origin,
            "User-Agent": browserUA
        ])

        let candidatePathLow = (candidateParsed?.path
            ?? trimmedCandidate.split(separator: "?", maxSplits: 1).first.map(String.init)
            ?? "").lowercased()
        let isAlreadyM3U8 = candidatePathLow.hasSuffix(".m3u8")

        let pageInfo: (overrideHash: String?, subs: [VaxSubtitleTrack])
        let initialProbe: (ok: Bool, detectedMime: String?, isHTMLPage: Bool, statusCode: Int?)
        if isAlreadyM3U8 {
            pageInfo = (nil, [])
            initialProbe = await quickValidateMediaStream(
                urlStr: trimmedCandidate,
                headers: streamHeaders,
                allowPoisonDeadHost: false
            )
        } else {
            // Race `/video/<hash>` (metadata/subtitles/override-hash) and `/stream/<hash>/master.m3u8` concurrently via `async let`!
            async let pageTask = fetchStreamVSMovPage(
                candidateURL: candidateURL,
                origin: info.origin,
                streamHeaders: streamHeaders,
                needSubtitles: existingSubtitles.isEmpty
            )
            async let defaultMasterProbe = quickValidateMediaStream(
                urlStr: info.masterM3U8,
                headers: streamHeaders,
                allowPoisonDeadHost: false
            )
            let raced = await (pageTask, defaultMasterProbe)
            pageInfo = raced.0
            initialProbe = raced.1
        }
        let effectiveHash = pageInfo.overrideHash ?? info.hash
        let mergedSubs = existingSubtitles.isEmpty ? pageInfo.subs : existingSubtitles
        let m3u8URL = (isAlreadyM3U8 && pageInfo.overrideHash == nil)
            ? trimmedCandidate
            : "\(info.origin)/stream/\(effectiveHash)/master.m3u8"

        let probe: (ok: Bool, detectedMime: String?, isHTMLPage: Bool, statusCode: Int?)
        if effectiveHash == info.hash {
            probe = initialProbe
        } else {
            probe = await quickValidateMediaStream(urlStr: m3u8URL, headers: streamHeaders, allowPoisonDeadHost: false)
        }
        guard probe.ok else { return nil }

        if let u = URL(string: m3u8URL) {
            if let h = u.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: streamHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            }
            CloudHTTPAuthRegistry.shared.register(urlPrefix: m3u8URL, headers: streamHeaders)
            Task.detached(priority: .utility) {
                await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: streamHeaders)
            }
        }
        return VaxResolvedVideoStream(
            streamURL: m3u8URL,
            headers: streamHeaders,
            subtitles: mergedSubs,
            mimeType: "application/vnd.apple.mpegurl"
        )
    }

    static func isStreamCEmbedURL(_ urlStr: String) -> Bool {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              (host == "streamc.xyz" || host.hasSuffix(".streamc.xyz")) else {
            return false
        }
        let pathLow = url.path.lowercased()
        let queryLow = (url.query ?? "").lowercased()
        if pathLow.hasSuffix(".m3u8") { return false }
        return pathLow.contains("embed") || queryLow.contains("hash=")
    }

    private static func resolveStreamCEmbedIfMatched(
        _ candidateURL: String,
        headers: [String: String],
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard isStreamCEmbedURL(candidateURL),
              let embedURL = URL(string: candidateURL),
              let scheme = embedURL.scheme,
              let host = embedURL.host else {
            return nil
        }

        let origin = "\(scheme)://\(host)"
        let ua = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/145.0.0.0 Safari/537.36"
        let urlHash = URLComponents(url: embedURL, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name.lowercased() == "hash" })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        let postJSONRaw: @Sendable (URL, Data, String) async -> Data? = { url, bodyData, referer in
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
            req.httpMethod = "POST"
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json, */*", forHTTPHeaderField: "Accept")
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
            req.setValue(origin, forHTTPHeaderField: "Origin")
            req.setValue(referer, forHTTPHeaderField: "Referer")
            MeineFastCDN.applyFastTransport(to: &req)
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                  let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
                return nil
            }
            // Transparently unwrap encrypted `aesgcm-v1` bootstrap envelope via CryptoKit when server forces it
            if (obj["format"] as? String)?.lowercased() == "aesgcm-v1",
               let ivStr = obj["iv"] as? String,
               let ctStr = obj["data"] as? String,
               let ivData = VaxJSRuntime.decodeHex(ivStr) ?? VaxJSRuntime.decodeBase64Flexible(ivStr),
               let ctData = VaxJSRuntime.decodeBase64Flexible(ctStr) {
                let aadStr = "stream-bootstrap-v1\n\(url.absoluteString)"
                let aadData = Data(aadStr.utf8)
                let bootKey = Data(SHA256.hash(data: aadData))
                if let plain = VaxJSRuntime.decryptAesGcmRaw(keyData: bootKey, ivData: ivData, ciphertextPlusTag: ctData, aad: aadData) {
                    return plain
                }
            }
            return data
        }

        func postJSON(to url: URL, payload: [String: Any], referer: String) async -> [String: Any]? {
            guard let bodyData = try? JSONSerialization.data(withJSONObject: payload),
                  let raw = await postJSONRaw(url, bodyData, referer) else { return nil }
            return (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any]
        }

        let candidateRefs = ["https://embed.streamc.xyz/", "\(origin)/", "https://phim.nguonc.com/"]
        var bootDict: [String: Any]? = nil
        var chosenRef = "https://embed.streamc.xyz/"

        let encodedRefs: [(ref: String, bodyData: Data)] = candidateRefs.compactMap { ref in
            let frameOrigin = ref.hasSuffix("/") ? String(ref.dropLast()) : ref
            let payload: [String: Any] = [
                "action": "bootstrap",
                "referrer": ref,
                "frame_origins": [frameOrigin],
                "request_grant": true,
                "playlist_format": "hls",
                "pretty_url": true,
                "path_chunks": true,
                "bootstrap_format": "json"
            ]
            guard let bodyData = try? JSONSerialization.data(withJSONObject: payload) else { return nil }
            return (ref, bodyData)
        }
        if let hit: (ref: String, raw: Data) = await withTaskGroup(of: (ref: String, raw: Data)?.self, body: { group in
            for item in encodedRefs {
                group.addTask {
                    if Task.isCancelled { return nil }
                    guard let raw = await postJSONRaw(embedURL, item.bodyData, item.ref),
                          let dict = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else {
                        return nil
                    }
                    let turnstile = (dict["turnstileEnabled"] as? Bool) ?? false
                    let hasPreissued = !(((dict["preissued"] as? [String: Any])?["playlist"] as? String) ?? "").isEmpty
                    let hasBoot = !((dict["bootstrap"] as? String) ?? "").isEmpty
                    guard !turnstile && (hasPreissued || hasBoot) else { return nil }
                    return (ref: item.ref, raw: raw)
                }
            }
            for await res in group {
                if let res {
                    group.cancelAll()
                    return res
                }
            }
            return nil
        }) {
            bootDict = (try? JSONSerialization.jsonObject(with: hit.raw)) as? [String: Any]
            chosenRef = hit.ref
        }
        guard let boot = bootDict else { return nil }

        let videoHash = ((boot["video"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 } ?? urlHash
        var rawPlaylist = ((boot["preissued"] as? [String: Any])?["playlist"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        var issueDict: [String: Any]? = nil
        if rawPlaylist.isEmpty, let bootToken = boot["bootstrap"] as? String, !bootToken.isEmpty {
            let apiStr = (boot["api"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? candidateURL
            let resolvedApi = VaxHTTPReqSpec.resolveRelativeURL(apiStr, baseOrigin: origin)
            if let apiURL = URL(string: resolvedApi) {
                let frameOrigin = chosenRef.hasSuffix("/") ? String(chosenRef.dropLast()) : chosenRef
                let issuePayload: [String: Any] = [
                    "action": "issue",
                    "bootstrap": bootToken,
                    "turnstile_response": "",
                    "playlist_format": "hls",
                    "pretty_url": true,
                    "path_chunks": true,
                    "frame_origins": [frameOrigin]
                ]
                if let issue = await postJSON(to: apiURL, payload: issuePayload, referer: chosenRef),
                   let pl = issue["playlist"] as? String {
                    issueDict = issue
                    rawPlaylist = pl.trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }
        guard !rawPlaylist.isEmpty else { return nil }

        let resolvedPlaylistStr = VaxHTTPReqSpec.resolveRelativeURL(rawPlaylist, baseOrigin: origin)
        guard let playlistURL = URL(string: resolvedPlaylistStr) else { return nil }

        var plReq = URLRequest(url: playlistURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.0)
        plReq.setValue(ua, forHTTPHeaderField: "User-Agent")
        plReq.setValue("*/*", forHTTPHeaderField: "Accept")
        plReq.setValue(origin, forHTTPHeaderField: "Origin")
        plReq.setValue(chosenRef, forHTTPHeaderField: "Referer")
        MeineFastCDN.applyFastTransport(to: &plReq)

        guard let (plData, plResp) = try? await MeineNetwork.apiSession.data(for: plReq),
              (200..<300).contains((plResp as? HTTPURLResponse)?.statusCode ?? 0),
              let rawBody = String(data: plData, encoding: .utf8) ?? String(data: plData, encoding: .isoLatin1),
              !rawBody.isEmpty else {
            return nil
        }

        let trimmedBody = rawBody.replacingOccurrences(of: "\u{FEFF}", with: "").trimmingCharacters(in: .whitespacesAndNewlines)
        let wasEncrypted = trimmedBody.contains("#ENC-AESGCM")
        let cleanM3U8: String
        if wasEncrypted {
            var candidateKeys: [Data] = []
            if !videoHash.isEmpty {
                let saltData = Data("stream-derive-v1".utf8)
                let hashData = Data(videoHash.utf8)
                candidateKeys.append(Data(HMAC<SHA256>.authenticationCode(for: hashData, using: SymmetricKey(data: saltData))))
                candidateKeys.append(Data(HMAC<SHA256>.authenticationCode(for: saltData, using: SymmetricKey(data: hashData))))
            }
            if let explicitKey = (issueDict?["key"] as? String) ?? (boot["key"] as? String), !explicitKey.isEmpty {
                if let hexK = VaxJSRuntime.decodeHex(explicitKey), [16, 24, 32].contains(hexK.count) { candidateKeys.append(hexK) }
                if let b64K = VaxJSRuntime.decodeBase64Flexible(explicitKey), [16, 24, 32].contains(b64K.count) { candidateKeys.append(b64K) }
                candidateKeys.append(Data(SHA256.hash(data: Data(explicitKey.utf8))))
            }
            candidateKeys.append(Data(SHA256.hash(data: Data("vicdn_cc_key".utf8))))

            var decrypted: String? = nil
            for keyData in candidateKeys {
                if let dec = decryptEncAesGcmPlaylist(trimmedBody, keyData: keyData),
                   dec.contains("#EXTM3U") {
                    decrypted = dec
                    break
                }
            }
            guard let decrypted else { return nil }
            cleanM3U8 = decrypted
        } else {
            guard trimmedBody.contains("#EXTM3U") else { return nil }
            cleanM3U8 = trimmedBody
        }

        let plOrigin: String = {
            if let s = playlistURL.scheme, let h = playlistURL.host { return "\(s)://\(h)" }
            return origin
        }()
        let segHeaders = mergeHeadersCI(headers, [
            "User-Agent": ua,
            "Referer": "\(plOrigin)/",
            "Origin": plOrigin
        ])
        if let plHost = playlistURL.host {
            CloudHTTPAuthRegistry.shared.register(host: plHost, headers: segHeaders, allowHTTP: playlistURL.scheme?.lowercased() == "http")
        }
        if let inlineURL = MeineHLSResourceLoader.shared.registerInlinePlaylist(
            cleanM3U8,
            baseURL: playlistURL,
            headers: segHeaders
        ) {
            if !wasEncrypted {
                Task.detached(priority: .utility) {
                    await MeineHLSResourceLoader.shared.prewarmHLSStream(url: playlistURL, headers: segHeaders)
                }
            } else if let variantURL = firstMasterVariantURL(inM3U8: cleanM3U8, baseURL: playlistURL) {
                Task.detached(priority: .utility) {
                    await MeineHLSResourceLoader.shared.prewarmHLSStream(url: variantURL, headers: segHeaders)
                }
            }
            return VaxResolvedVideoStream(
                streamURL: inlineURL.absoluteString,
                headers: segHeaders,
                subtitles: existingSubtitles,
                mimeType: "application/vnd.apple.mpegurl"
            )
        }
        return nil
    }

    static func extractYouTubeVideoID(from urlStr: String) -> String? {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased() else {
            return nil
        }
        let isYT = host == "youtube.com"
            || host.hasSuffix(".youtube.com")
            || host == "youtube-nocookie.com"
            || host.hasSuffix(".youtube-nocookie.com")
            || host == "youtu.be"
            || host.hasSuffix(".youtu.be")
        guard isYT else { return nil }

        func isValidID(_ s: String) -> Bool {
            guard s.count == 11 else { return false }
            for sc in s.unicodeScalars {
                let v = sc.value
                let ok = (v >= 48 && v <= 57) || (v >= 65 && v <= 90) || (v >= 97 && v <= 122) || v == 45 || v == 95
                if !ok { return false }
            }
            return true
        }

        let parts = url.pathComponents
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "/")) }
            .filter { !$0.isEmpty }

        if host == "youtu.be" || host.hasSuffix(".youtu.be") {
            if let first = parts.first, isValidID(first) { return first }
            return nil
        }
        if let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
           let v = comps.queryItems?.first(where: { $0.name == "v" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines),
           isValidID(v) {
            return v
        }
        let prefixes: Set<String> = ["embed", "shorts", "live", "v"]
        if parts.count >= 2, prefixes.contains(parts[0].lowercased()), isValidID(parts[1]) {
            return parts[1]
        }
        return nil
    }

    private static func fetchYouTubeVisitorData() async -> String? {
        if let hit = ytVisitorLock.withLock({ _cachedYTVisitorData }),
           Date().timeIntervalSince(hit.fetchedAt) < 1800,
           !hit.value.isEmpty {
            return hit.value
        }
        guard let url = URL(string: "https://www.youtube.com/?hl=vi") else { return nil }
        var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6)
        req.setValue("Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15", forHTTPHeaderField: "User-Agent")
        req.setValue("CONSENT=YES+cb", forHTTPHeaderField: "Cookie")
        req.setValue("vi-VN,vi;q=0.9,en;q=0.8", forHTTPHeaderField: "Accept-Language")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let re = try? NSRegularExpression(pattern: #""visitorData"\s*:\s*"([^"]+)""#),
              let m = re.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
              m.numberOfRanges >= 2,
              let r = Range(m.range(at: 1), in: html) else {
            return nil
        }
        let val = String(html[r])
        if !val.isEmpty {
            ytVisitorLock.withLock { _cachedYTVisitorData = (val, Date()) }
            return val
        }
        return nil
    }

    private struct YTClientSpec: Sendable {
        let key: String
        let nameID: String
        let version: String
        let ua: String
        let bodyData: Data
        let visitorData: String?
    }

    private static func fetchYouTubeClientSpec(
        _ spec: YTClientSpec,
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard !Task.isCancelled,
              let apiURL = URL(string: "https://www.youtube.com/youtubei/v1/player?key=\(spec.key)&prettyPrint=false") else {
            return nil
        }
        var req = URLRequest(url: apiURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 6.5)
        req.httpMethod = "POST"
        req.httpBody = spec.bodyData
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(spec.ua, forHTTPHeaderField: "User-Agent")
        req.setValue(spec.nameID, forHTTPHeaderField: "X-YouTube-Client-Name")
        req.setValue(spec.version, forHTTPHeaderField: "X-YouTube-Client-Version")
        req.setValue("https://www.youtube.com", forHTTPHeaderField: "Origin")
        req.setValue("https://www.youtube.com/", forHTTPHeaderField: "Referer")
        if let v = spec.visitorData {
            req.setValue(v, forHTTPHeaderField: "X-Goog-Visitor-Id")
        }
        MeineFastCDN.applyFastTransport(to: &req)

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any],
              let streaming = json["streamingData"] as? [String: Any] else {
            return nil
        }

        var subs = existingSubtitles
        if subs.isEmpty,
           let captions = json["captions"] as? [String: Any],
           let listRenderer = captions["playerCaptionsTracklistRenderer"] as? [String: Any],
           let tracks = listRenderer["captionTracks"] as? [[String: Any]] {
            for tr in tracks {
                guard let base = tr["baseUrl"] as? String, !base.isEmpty else { continue }
                let vttURL = base.contains("fmt=") ? base : "\(base)&fmt=vtt"
                let lang = (tr["languageCode"] as? String) ?? "und"
                let nameObj = tr["name"] as? [String: Any]
                let label = (nameObj?["simpleText"] as? String)
                    ?? ((nameObj?["runs"] as? [[String: Any]])?.first?["text"] as? String)
                    ?? lang
                subs.append(VaxSubtitleTrack(url: vttURL, lang: lang, label: label, inlineContent: nil))
            }
        }

        let mediaHeaders: [String: String] = [
            "User-Agent": spec.ua,
            "Origin": "https://www.youtube.com",
            "Referer": "https://www.youtube.com/"
        ]

        // Priority 1: Native HLS manifest (audio + video + adaptive bitrate!)
        if let hls = (streaming["hlsManifestUrl"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !hls.isEmpty {
            if let u = URL(string: hls), let h = u.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: mediaHeaders, allowHTTP: false)
                CloudHTTPAuthRegistry.shared.register(urlPrefix: hls, headers: mediaHeaders)
            }
            return VaxResolvedVideoStream(streamURL: hls, headers: mediaHeaders, subtitles: subs, mimeType: "application/vnd.apple.mpegurl")
        }

        // Priority 2: Direct muxed MP4 stream
        if let formats = streaming["formats"] as? [[String: Any]] {
            let mp4s = formats.compactMap { fmt -> (url: String, height: Int)? in
                guard let u = (fmt["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                      !u.isEmpty,
                      let mime = (fmt["mimeType"] as? String)?.lowercased(),
                      mime.contains("video/mp4") else { return nil }
                let h = (fmt["height"] as? Int) ?? ((fmt["height"] as? NSNumber)?.intValue ?? 0)
                return (u, h)
            }.sorted { $0.height > $1.height }
            if let best = mp4s.first {
                if let u = URL(string: best.url), let h = u.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: mediaHeaders, allowHTTP: false)
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: best.url, headers: mediaHeaders)
                }
                return VaxResolvedVideoStream(streamURL: best.url, headers: mediaHeaders, subtitles: subs, mimeType: "video/mp4")
            }
        }

        // Priority 3: Dual-track fMP4 (avc1 video + mp4a audio) via MeineHLSResourceLoader
        if let adaptive = streaming["adaptiveFormats"] as? [[String: Any]] {
            func parseRange(_ raw: Any?) -> String? {
                guard let dict = raw as? [String: Any],
                      let s = dict["start"], let e = dict["end"] else { return nil }
                return "\(s)-\(e)"
            }
            func parseLen(_ raw: Any?) -> Int64? {
                if let s = raw as? String { return Int64(s) }
                if let n = raw as? NSNumber { return n.int64Value }
                return nil
            }
            let bestVideo = adaptive.filter { fmt in
                guard let u = fmt["url"] as? String, !u.isEmpty,
                      let m = (fmt["mimeType"] as? String)?.lowercased() else { return false }
                return m.contains("video/mp4") && m.contains("avc1")
            }.sorted {
                ((($0["height"] as? NSNumber)?.intValue ?? 0)) > ((($1["height"] as? NSNumber)?.intValue ?? 0))
            }.first
            let bestAudio = adaptive.filter { fmt in
                guard let u = fmt["url"] as? String, !u.isEmpty,
                      let m = (fmt["mimeType"] as? String)?.lowercased() else { return false }
                return m.contains("audio/mp4") && m.contains("mp4a")
            }.sorted {
                ((($0["bitrate"] as? NSNumber)?.intValue ?? 0)) > ((($1["bitrate"] as? NSNumber)?.intValue ?? 0))
            }.first
            if let bv = bestVideo, let ba = bestAudio,
               let vStr = bv["url"] as? String, let vURL = URL(string: vStr),
               let aStr = ba["url"] as? String, let aURL = URL(string: aStr) {
                let durMs = Double((bv["approxDurationMs"] as? String) ?? "") ?? 1_440_000
                let durSec = max(10.0, durMs / 1000.0)
                if let inlineMaster = MeineHLSResourceLoader.shared.registerFMP4DualTrackHLS(
                    videoURL: vURL,
                    audioURL: aURL,
                    videoInitRange: parseRange(bv["initRange"]),
                    videoSize: parseLen(bv["contentLength"]),
                    audioInitRange: parseRange(ba["initRange"]),
                    audioSize: parseLen(ba["contentLength"]),
                    durationSeconds: durSec,
                    headers: mediaHeaders
                ) {
                    return VaxResolvedVideoStream(
                        streamURL: inlineMaster.absoluteString,
                        headers: mediaHeaders,
                        subtitles: subs,
                        mimeType: "application/vnd.apple.mpegurl"
                    )
                }
            }
        }
        return nil
    }

    private static func resolveYouTubeEmbedIfMatched(
        _ candidateURL: String,
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard let videoID = extractYouTubeVideoID(from: candidateURL) else { return nil }

        func makeSpec(
            key: String,
            nameID: String,
            version: String,
            ua: String,
            client: [String: Any],
            visitorData: String?
        ) -> YTClientSpec? {
            let bodyObj: [String: Any] = [
                "videoId": videoID,
                "context": ["client": client],
                "contentCheckOk": true,
                "racyCheckOk": true
            ]
            guard let bodyData = try? JSONSerialization.data(withJSONObject: bodyObj) else { return nil }
            return YTClientSpec(key: key, nameID: nameID, version: version, ua: ua, bodyData: bodyData, visitorData: visitorData)
        }

        func makeVisionOSSpec(visitor: String) -> YTClientSpec? {
            makeSpec(
                key: "AIzaSyAO_FJ2SlqU8Q4STEHLGCilw_Y9_11qcW8",
                nameID: "101",
                version: "1.02",
                ua: "Mozilla/5.0 (Macintosh; Intel Mac OS X 15_7_3) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/26.0 Safari/605.1.15",
                client: [
                    "clientName": "VISIONOS",
                    "clientVersion": "1.02",
                    "deviceMake": "Apple",
                    "deviceModel": "RealityDevice17,1",
                    "osName": "visionOS",
                    "osVersion": "26.5.23O471",
                    "hl": "vi",
                    "gl": "VN",
                    "visitorData": visitor
                ],
                visitorData: visitor
            )
        }

        // Check cached `visitorData` synchronously (0ms) so cold starts race IOS + ANDROID immediately without blocking on YouTube homepage fetch!
        let cachedVisitor: String? = ytVisitorLock.withLock {
            guard let hit = _cachedYTVisitorData,
                  Date().timeIntervalSince(hit.fetchedAt) < 1800,
                  !hit.value.isEmpty else { return nil }
            return hit.value
        }

        var mutableSpecs: [YTClientSpec] = []
        if let visitor = cachedVisitor, let visionSpec = makeVisionOSSpec(visitor: visitor) {
            mutableSpecs.append(visionSpec)
        }
        if let iosSpec = makeSpec(
            key: "AIzaSyB-63vPrdThhKuerbB2N_l7Kwwcxj6yUAc",
            nameID: "5",
            version: "20.10.4",
            ua: "com.google.ios.youtube/20.10.4 (iPhone16,2; U; CPU iOS 18_3_1 like Mac OS X;)",
            client: [
                "clientName": "IOS",
                "clientVersion": "20.10.4",
                "deviceMake": "Apple",
                "deviceModel": "iPhone16,2",
                "osName": "iPhone",
                "osVersion": "18.3.1.22D72",
                "hl": "vi",
                "gl": "VN"
            ],
            visitorData: nil
        ) {
            mutableSpecs.append(iosSpec)
        }
        if let androidSpec = makeSpec(
            key: "AIzaSyA8eiZmM1FaDVjRy-df2KTyQ_vz_yYM39w",
            nameID: "3",
            version: "20.10.38",
            ua: "com.google.android.youtube/20.10.38 (Linux; U; Android 14) gzip",
            client: [
                "clientName": "ANDROID",
                "clientVersion": "20.10.38",
                "androidSdkVersion": 34,
                "hl": "vi",
                "gl": "VN"
            ],
            visitorData: nil
        ) {
            mutableSpecs.append(androidSpec)
        }
        let raceSpecs = mutableSpecs

        let racedWinner: VaxResolvedVideoStream? = await withTaskGroup(of: VaxResolvedVideoStream?.self) { group in
            for spec in raceSpecs {
                group.addTask {
                    await fetchYouTubeClientSpec(spec, existingSubtitles: existingSubtitles)
                }
            }
            for await result in group {
                if let result {
                    group.cancelAll()
                    return result
                }
            }
            return nil
        }

        if let racedWinner {
            if cachedVisitor == nil {
                Task.detached(priority: .utility) {
                    _ = await fetchYouTubeVisitorData()
                }
            }
            return racedWinner
        }

        // Fallback if both IOS & ANDROID failed and `visitorData` was not yet warm -> fetch `visitorData` and try VISIONOS.
        if cachedVisitor == nil,
           let freshVisitor = await fetchYouTubeVisitorData(),
           let visionSpec = makeVisionOSSpec(visitor: freshVisitor) {
            return await fetchYouTubeClientSpec(visionSpec, existingSubtitles: existingSubtitles)
        }
        return nil
    }

    // MARK: - Native In-Process ViCDN (`vicdn.cc`) & Ayama/Neuronix (`moviking.ayama.fun` / `moviking.neuronix.sbs`) Extractors

    static func isViCDNURL(_ urlStr: String) -> Bool {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased(),
              (host == "vicdn.cc" || host.hasSuffix(".vicdn.cc")) else {
            return false
        }
        let pathLow = url.path.lowercased()
        let directExts = [".m3u8", ".mp4", ".vtt", ".srt", ".ts", ".jpg", ".jpeg", ".png", ".webp", ".js", ".css"]
        if directExts.contains(where: { pathLow.hasSuffix($0) }) { return false }
        return !pathLow.isEmpty && pathLow != "/"
    }

    private static func firstMasterVariantURL(inM3U8 m3u8: String, baseURL: URL) -> URL? {
        guard m3u8.contains("#EXT-X-STREAM-INF") else { return nil }
        for rawLine in m3u8.components(separatedBy: .newlines) {
            let t = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty, !t.hasPrefix("#") else { continue }
            if let u = URL(string: t, relativeTo: baseURL)?.absoluteURL {
                return u
            }
        }
        return nil
    }

    private static func fetchViCDNPlaylistText(
        url: URL,
        headers: [String: String]
    ) async -> String? {
        var plReq = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5.5)
        for (k, v) in headers { plReq.setValue(v, forHTTPHeaderField: k) }
        plReq.setValue("*/*", forHTTPHeaderField: "Accept")
        MeineFastCDN.applyFastTransport(to: &plReq)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: plReq),
              (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
              let text = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              !text.isEmpty else {
            return nil
        }
        return text
    }

    private static func fetchViCDNSubtitles(
        candidates: [(url: String, lang: String, label: String)],
        existingSubtitles: [VaxSubtitleTrack],
        headers: [String: String],
        candidateKeys: [Data]
    ) async -> [VaxSubtitleTrack] {
        if !existingSubtitles.isEmpty || candidates.isEmpty { return existingSubtitles }
        return await withTaskGroup(of: (Int, VaxSubtitleTrack?).self) { group in
            for (idx, item) in candidates.enumerated() {
                group.addTask {
                    guard let subURL = URL(string: item.url) else { return (idx, nil) }
                    var sReq = URLRequest(url: subURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 3.0)
                    for (k, v) in headers { sReq.setValue(v, forHTTPHeaderField: k) }
                    MeineFastCDN.applyFastTransport(to: &sReq)
                    guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: sReq),
                          (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                          let rawSub = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
                          !rawSub.isEmpty else {
                        return (idx, nil)
                    }
                    var decrypted: String? = nil
                    for kData in candidateKeys {
                        if let d = decryptEncAesGcmPlaylist(rawSub, keyData: kData),
                           (d.contains("WEBVTT") || d.contains("-->")) {
                            decrypted = d
                            break
                        }
                    }
                    guard let validVTT = decrypted else { return (idx, nil) }
                    return (idx, VaxSubtitleTrack(url: item.url, lang: item.lang, label: item.label, inlineContent: validVTT))
                }
            }
            var collected: [(Int, VaxSubtitleTrack)] = []
            for await (idx, track) in group {
                if let track { collected.append((idx, track)) }
            }
            return collected.sorted { $0.0 < $1.0 }.map(\.1)
        }
    }

    private static func resolveViCDNIfMatched(
        _ candidateURL: String,
        headers: [String: String],
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard isViCDNURL(candidateURL), let origURL = URL(string: candidateURL) else { return nil }

        let scheme = origURL.scheme ?? "https"
        let host = origURL.host ?? "vicdn.cc"
        let origin = "\(scheme)://\(host)"

        // Support BOTH `https://vicdn.cc/<slug>-<ep>` player URLs AND `https://vicdn.cc/api/info/<slug>?current=<ep>&tm=<tm>` API URLs
        let comps = URLComponents(url: origURL, resolvingAgainstBaseURL: false)
        let queryTM = comps?.queryItems?.first(where: { $0.name.lowercased() == "tm" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let tmKey = (queryTM?.isEmpty == false) ? queryTM! : "raw"

        let playerURL: URL
        var videoKey: String? = nil
        let pathTrimmed = origURL.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if pathTrimmed.lowercased().hasPrefix("api/info/") {
            let slug = String(pathTrimmed.dropFirst("api/info/".count))
            let currentEp = comps?.queryItems?.first(where: { $0.name.lowercased() == "current" })?.value ?? "1"
            let vk = "\(slug)-\(currentEp)"
            videoKey = vk
            guard let built = URL(string: "\(origin)/\(vk)") else { return nil }
            playerURL = built
        } else {
            playerURL = origURL
            let lastSeg = origURL.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !lastSeg.isEmpty, lastSeg.contains("-"), !lastSeg.contains(".") {
                videoKey = lastSeg
            }
        }

        let ua = headers.first(where: { $0.key.lowercased() == "user-agent" })?.value
            ?? "Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36"
        let vicHeaders: [String: String] = [
            "User-Agent": ua,
            "Referer": playerURL.absoluteString,
            "Origin": origin
        ]

        // 1) Single GET embed HTML
        var pageReq = URLRequest(url: playerURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 5.5)
        for (k, v) in vicHeaders { pageReq.setValue(v, forHTTPHeaderField: k) }
        pageReq.setValue("text/html,application/xhtml+xml,*/*;q=0.8", forHTTPHeaderField: "Accept")
        MeineFastCDN.applyFastTransport(to: &pageReq)

        guard let (pageData, pageResp) = try? await MeineNetwork.apiSession.data(for: pageReq),
              (200..<300).contains((pageResp as? HTTPURLResponse)?.statusCode ?? 0),
              let pageHTML = TextEncodingDecoder.decode(pageData) ?? String(data: pageData, encoding: .utf8) ?? String(data: pageData, encoding: .isoLatin1),
              !pageHTML.isEmpty else {
            return nil
        }

        // 2) O(N) Dean Edwards P.A.C.K.E.R unpack
        let unpackedBlocks = UniversalNativeStreamDecryptor.unpackDeanEdwardsPacker(pageHTML)
        let combinedScript = (unpackedBlocks.isEmpty ? pageHTML : (unpackedBlocks.joined(separator: "\n") + "\n" + pageHTML))
            .replacingOccurrences(of: "\\/", with: "/")
            .replacingOccurrences(of: "\\u0026", with: "&")
            .replacingOccurrences(of: "\\u003d", with: "=")
            .replacingOccurrences(of: "\\u003f", with: "?")

        func firstCapture(_ pattern: String, in text: String) -> String? {
            guard let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
            let ns = text as NSString
            guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 400_000))),
                  m.numberOfRanges >= 2 else { return nil }
            let val = ns.substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            return val.isEmpty ? nil : val
        }

        func findViCDNSource(forTM tm: String) -> String? {
            let sourceKey = tm == "tm1" ? "female" : (tm == "tm2" ? "male" : "original")
            if let sv = firstCapture(#"['"]"# + NSRegularExpression.escapedPattern(for: tm) + #"['"]\s*:\s*\{\s*['"]file['"]\s*:\s*['"]([^'"]+)['"]"#, in: combinedScript) {
                return sv
            }
            if let dot = firstCapture(#"AUDIO_SOURCES\s*\.\s*"# + sourceKey + #"\s*=\s*['"]([^'"]+)['"]"#, in: combinedScript) {
                return dot
            }
            if let br = firstCapture(#"AUDIO_SOURCES\s*\[\s*['"]"# + sourceKey + #"['"]\s*\]\s*=\s*['"]([^'"]+)['"]"#, in: combinedScript) {
                return br
            }
            if let rx = try? NSRegularExpression(pattern: #"https?://[^'"\s<>]*vicdn\.cc/hls/(x\d+)/[^'"\s<>]+"#, options: [.caseInsensitive]) {
                let ns = combinedScript as NSString
                let matches = rx.matches(in: combinedScript, range: NSRange(location: 0, length: min(ns.length, 400_000)))
                let prefix = sourceKey == "male" ? "x3" : (sourceKey == "female" ? "x2" : "x1")
                for m in matches where m.numberOfRanges >= 2 {
                    let code = ns.substring(with: m.range(at: 1)).lowercased()
                    if code.hasPrefix(prefix) {
                        return ns.substring(with: m.range(at: 0))
                    }
                }
                if sourceKey == "original", let first = matches.first {
                    return ns.substring(with: first.range(at: 0))
                }
            }
            return nil
        }

        var rawPlaylistURL = findViCDNSource(forTM: tmKey)
        if rawPlaylistURL == nil && tmKey != "raw" {
            rawPlaylistURL = findViCDNSource(forTM: "raw")
        }
        if rawPlaylistURL == nil {
            rawPlaylistURL = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(combinedScript, pageURL: playerURL)?.streamURL
                ?? firstCapture(#"(https?://[^'"\s<>]*vicdn\.cc/hls/[^'"\s<>]+)"#, in: combinedScript)
        }
        guard let playlistURLStr = rawPlaylistURL,
              let playlistURL = URL(string: playlistURLStr, relativeTo: playerURL)?.absoluteURL else {
            return nil
        }

        // Discover optional VTT subtitle URLs from unpacked HTML or videoKey
        var mutableCandidateSubs: [(url: String, lang: String, label: String)] = []
        if existingSubtitles.isEmpty {
            let viTrack = firstCapture(#"(https?://[^'"\s<>]*vicdn\.cc/vtt/[^'"\s<>]+-vi\.vtt)"#, in: combinedScript)
                ?? videoKey.map { "\(origin)/vtt/\($0)-vi.vtt" }
            let enTrack = firstCapture(#"(https?://[^'"\s<>]*vicdn\.cc/vtt/[^'"\s<>]+-en\.vtt)"#, in: combinedScript)
                ?? videoKey.map { "\(origin)/vtt/\($0)-en.vtt" }
            if let vi = viTrack { mutableCandidateSubs.append((vi, "vi", "Vietsub")) }
            if let en = enTrack { mutableCandidateSubs.append((en, "en", "English")) }
        }
        let candidateSubs = mutableCandidateSubs

        let vicKeyData = Data(SHA256.hash(data: Data("vicdn_cc_key".utf8)))
        var mutableCandidateKeys: [Data] = [vicKeyData]
        if let customKeyLiteral = firstCapture(#"vicdnBase64\s*\(\s*['"]([^'"]{4,64})['"]\s*\)"#, in: combinedScript),
           customKeyLiteral != "vicdn_cc_key" {
            mutableCandidateKeys.append(Data(SHA256.hash(data: Data(customKeyLiteral.utf8))))
        }
        let extraCandidateKeys = mutableCandidateKeys

        // 3) Run 1 GET playlist + parallel VTT subtitle probes concurrently
        async let playlistFetchTask = fetchViCDNPlaylistText(url: playlistURL, headers: vicHeaders)
        async let subsFetchTask = fetchViCDNSubtitles(
            candidates: candidateSubs,
            existingSubtitles: existingSubtitles,
            headers: vicHeaders,
            candidateKeys: extraCandidateKeys
        )

        let (rawPlaylistBody, resolvedSubs) = await (playlistFetchTask, subsFetchTask)
        guard let rawPlaylistBody else { return nil }

        // 4) CryptoKit AES-256-GCM decrypt playlist
        let wasEncrypted = rawPlaylistBody.contains("#ENC-AESGCM")
        var clearM3U8: String? = nil
        for kData in extraCandidateKeys {
            if let dec = decryptEncAesGcmPlaylist(rawPlaylistBody, keyData: kData),
               dec.contains("#EXTM3U") {
                clearM3U8 = dec
                break
            }
        }
        guard let clearM3U8, clearM3U8.contains("#EXTM3U") else { return nil }

        // 5) Register inline HLS + trigger prewarmHLSStream
        let playHeaders = mergeHeadersCI(headers, vicHeaders)
        if let plHost = playlistURL.host {
            CloudHTTPAuthRegistry.shared.register(host: plHost, headers: playHeaders, allowHTTP: playlistURL.scheme?.lowercased() == "http")
        }
        CloudHTTPAuthRegistry.shared.register(host: host, headers: playHeaders, allowHTTP: scheme == "http")

        if let inlineURL = MeineHLSResourceLoader.shared.registerInlinePlaylist(
            clearM3U8,
            baseURL: playlistURL,
            headers: playHeaders
        ) {
            if !wasEncrypted {
                Task.detached(priority: .utility) {
                    await MeineHLSResourceLoader.shared.prewarmHLSStream(url: playlistURL, headers: playHeaders)
                }
            } else if let variantURL = firstMasterVariantURL(inM3U8: clearM3U8, baseURL: playlistURL) {
                Task.detached(priority: .utility) {
                    await MeineHLSResourceLoader.shared.prewarmHLSStream(url: variantURL, headers: playHeaders)
                }
            }
            return VaxResolvedVideoStream(
                streamURL: inlineURL.absoluteString,
                headers: playHeaders,
                subtitles: resolvedSubs,
                mimeType: "application/vnd.apple.mpegurl"
            )
        }
        return nil
    }

    static func isAyamaEmbedURL(_ urlStr: String) -> Bool {
        let trimmed = urlStr.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              (scheme == "http" || scheme == "https"),
              let host = url.host?.lowercased() else {
            return false
        }
        let isAyamaHost = host == "moviking.ayama.fun"
            || host.hasSuffix(".ayama.fun")
            || host == "moviking.neuronix.sbs"
            || host.hasSuffix(".neuronix.sbs")
        guard isAyamaHost else { return false }
        let pathLow = url.path.lowercased()
        let directExts = [".m3u8", ".mp4", ".vtt", ".srt", ".ts", ".js", ".css"]
        if directExts.contains(where: { pathLow.hasSuffix($0) }) { return false }
        return true
    }

    private static func resolveAyamaIfMatched(
        _ candidateURL: String,
        headers: [String: String],
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard isAyamaEmbedURL(candidateURL),
              let embedURL = URL(string: candidateURL),
              let scheme = embedURL.scheme,
              let host = embedURL.host else {
            return nil
        }

        let embedOrigin = "\(scheme)://\(host)"
        let ua = headers.first(where: { $0.key.lowercased() == "user-agent" })?.value
            ?? "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/122.0.0.0 Safari/537.36"
        let isAyamaDomain = host.lowercased().contains("ayama.fun")
        let defaultRef = isAyamaDomain ? "https://freetube.com.mx/" : "\(embedOrigin)/"
        let initialReferer = headers.first(where: { $0.key.lowercased() == "referer" })?.value ?? defaultRef
        let videoId = URLComponents(url: embedURL, resolvingAgainstBaseURL: false)?
            .queryItems?
            .first(where: { $0.name.lowercased() == "id" })?
            .value?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""

        func isInvalidCDN(_ raw: String) -> Bool {
            let low = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if low.isEmpty { return true }
            if let u = URL(string: low), let h = u.host?.lowercased() {
                return h == "no" || h == "undefined" || h == "null"
            }
            return low == "no" || low == "undefined" || low == "null" || low.hasSuffix("://no")
        }

        func extractStreamAndSubs(fromHTML html: String, fallbackCDN: String) -> (streamURL: String?, subs: [VaxSubtitleTrack]) {
            var varsMap: [String: String] = [:]
            if let varRx = try? NSRegularExpression(pattern: #"(?:var|let|const)\s+([a-zA-Z0-9_]+)\s*=\s*["']([^"']*)["']"#) {
                let ns = html as NSString
                for m in varRx.matches(in: html, range: NSRange(location: 0, length: min(ns.length, 300_000))) where m.numberOfRanges >= 3 {
                    varsMap[ns.substring(with: m.range(at: 1))] = ns.substring(with: m.range(at: 2))
                }
            }
            if !videoId.isEmpty && varsMap["videoId"] == nil {
                varsMap["videoId"] = videoId
            }

            var targetCDN = fallbackCDN
            if let rawCDN = varsMap["cdn"], !isInvalidCDN(rawCDN) {
                var c = rawCDN.trimmingCharacters(in: .whitespacesAndNewlines)
                if !c.lowercased().hasPrefix("http://") && !c.lowercased().hasPrefix("https://") {
                    c = "https://\(c)"
                }
                targetCDN = c.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }

            var rawLink = ""
            if let urlLineRx = try? NSRegularExpression(pattern: #"(?:var|let|const)\s+url\s*=\s*([^;\r\n]+)"#),
               let m = urlLineRx.firstMatch(in: html, range: NSRange(location: 0, length: min((html as NSString).length, 300_000))),
               m.numberOfRanges >= 2 {
                let expr = (html as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                var assembled = ""
                for rawPart in expr.components(separatedBy: "+") {
                    let part = rawPart.trimmingCharacters(in: .whitespacesAndNewlines)
                    if (part.hasPrefix("'") && part.hasSuffix("'") && part.count >= 2)
                        || (part.hasPrefix("\"") && part.hasSuffix("\"") && part.count >= 2) {
                        assembled += String(part.dropFirst().dropLast())
                    } else if let v = varsMap[part] {
                        assembled += v
                    }
                }
                rawLink = assembled
            }

            if rawLink.isEmpty,
               let directRx = try? NSRegularExpression(pattern: #"(?:file|url|source)\s*[:=]\s*['"](https?://[^'"]+)['"]"#, options: [.caseInsensitive]),
               let m = directRx.firstMatch(in: html, range: NSRange(location: 0, length: min((html as NSString).length, 300_000))),
               m.numberOfRanges >= 2 {
                rawLink = (html as NSString).substring(with: m.range(at: 1))
            }

            if rawLink.isEmpty,
               let m3u8Rx = try? NSRegularExpression(pattern: #"(https?://[^\s"'<>]+(?:\.m3u8|/segment/)[^\s"'<>]*)"#, options: [.caseInsensitive]),
               let m = m3u8Rx.firstMatch(in: html, range: NSRange(location: 0, length: min((html as NSString).length, 300_000))),
               m.numberOfRanges >= 2 {
                rawLink = (html as NSString).substring(with: m.range(at: 1))
            }

            var finalURL: String? = nil
            if !rawLink.isEmpty {
                var resolved = rawLink.replacingOccurrences(of: #"(?i)^(?:https?:)?//(?:no|undefined|null)(?=/|$)"#, with: targetCDN, options: .regularExpression)
                if resolved.hasPrefix("/") {
                    resolved = targetCDN + resolved
                }
                if !isInvalidCDN(resolved),
                   (resolved.lowercased().hasPrefix("http://") || resolved.lowercased().hasPrefix("https://")),
                   (resolved.lowercased().contains(".m3u8") || resolved.lowercased().contains("/segment/") || (!videoId.isEmpty && resolved.contains(videoId))) {
                    finalURL = resolved
                }
            }

            var subs: [VaxSubtitleTrack] = []
            if existingSubtitles.isEmpty,
               let tracksRx = try? NSRegularExpression(pattern: #"tracks\s*:\s*(\[[\s\S]*?\])\s*,"#),
               let tm = tracksRx.firstMatch(in: html, range: NSRange(location: 0, length: min((html as NSString).length, 300_000))),
               tm.numberOfRanges >= 2 {
                let rawArr = (html as NSString).substring(with: tm.range(at: 1))
                if let data = rawArr.data(using: .utf8),
                   let arr = (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] {
                    for tr in arr {
                        guard var file = (tr["file"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                              !file.isEmpty else { continue }
                        if !file.lowercased().hasPrefix("http://") && !file.lowercased().hasPrefix("https://") {
                            file = file.replacingOccurrences(of: #"(?i)^(?:https?:)?//(?:no|undefined|null)(?=/|$)"#, with: "", options: .regularExpression)
                            file = file.hasPrefix("/") ? "\(targetCDN)\(file)" : "\(targetCDN)/\(file)"
                        }
                        let label = (tr["label"] as? String) ?? (tr["kind"] as? String) ?? "Subtitle"
                        let lang = (tr["language"] as? String) ?? (label.lowercased().contains("viet") ? "vi" : "en")
                        subs.append(VaxSubtitleTrack(url: file, lang: lang, label: label, inlineContent: nil))
                    }
                }
            }
            return (finalURL, subs)
        }

        func finishStream(_ directURLStr: String, cdnOrigin: String, subs: [VaxSubtitleTrack]) -> VaxResolvedVideoStream {
            let finalOrigin: String = {
                if let u = URL(string: directURLStr), let s = u.scheme, let h = u.host {
                    return "\(s)://\(h)"
                }
                return cdnOrigin
            }()
            let playHdrs = mergeHeadersCI(headers, [
                "User-Agent": ua,
                "Referer": "\(cdnOrigin)/",
                "Origin": cdnOrigin
            ])
            if let streamU = URL(string: directURLStr) {
                if let h = streamU.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: playHdrs, allowHTTP: streamU.scheme?.lowercased() == "http")
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: directURLStr, headers: playHdrs)
                if let finalH = URL(string: finalOrigin)?.host {
                    CloudHTTPAuthRegistry.shared.register(host: finalH, headers: playHdrs, allowHTTP: streamU.scheme?.lowercased() == "http")
                }
                Task.detached(priority: .utility) {
                    await MeineHLSResourceLoader.shared.prewarmHLSStream(url: streamU, headers: playHdrs)
                }
            }
            let mergedSubs = existingSubtitles.isEmpty ? subs : existingSubtitles
            for sub in mergedSubs where !sub.url.isEmpty {
                if let su = URL(string: sub.url), let sh = su.host {
                    CloudHTTPAuthRegistry.shared.register(host: sh, headers: playHdrs, allowHTTP: su.scheme?.lowercased() == "http")
                }
            }
            return VaxResolvedVideoStream(
                streamURL: directURLStr,
                headers: playHdrs,
                subtitles: mergedSubs,
                mimeType: "application/vnd.apple.mpegurl"
            )
        }

        // 1) GET embed HTML
        var embedReq = URLRequest(url: embedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        embedReq.setValue(ua, forHTTPHeaderField: "User-Agent")
        embedReq.setValue(initialReferer, forHTTPHeaderField: "Referer")
        embedReq.setValue("text/html,application/xhtml+xml,*/*;q=0.8", forHTTPHeaderField: "Accept")
        MeineFastCDN.applyFastTransport(to: &embedReq)

        guard let (embedData, embedResp) = try? await MeineNetwork.apiSession.data(for: embedReq),
              (200..<300).contains((embedResp as? HTTPURLResponse)?.statusCode ?? 0),
              let embedHTML = TextEncodingDecoder.decode(embedData) ?? String(data: embedData, encoding: .utf8) ?? String(data: embedData, encoding: .isoLatin1),
              !embedHTML.isEmpty else {
            return nil
        }

        var cdn = embedOrigin
        if let cdnRx = try? NSRegularExpression(pattern: #"var\s+cdn\s*=\s*['"]([^'"]+)['"]"#, options: [.caseInsensitive]),
           let m = cdnRx.firstMatch(in: embedHTML, range: NSRange(location: 0, length: min((embedHTML as NSString).length, 200_000))),
           m.numberOfRanges >= 2 {
            let found = (embedHTML as NSString).substring(with: m.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines)
            if !isInvalidCDN(found) {
                cdn = found.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
        }

        // Fast path A: Direct stream already embedded in HTML (e.g. `moviking.neuronix.sbs` / `streaming`)
        let directFromEmbed = extractStreamAndSubs(fromHTML: embedHTML, fallbackCDN: cdn)
        if let directURL = directFromEmbed.streamURL {
            return finishStream(directURL, cdnOrigin: cdn, subs: directFromEmbed.subs)
        }

        // Fast path B: `/embed3rd` nested `<iframe src=".../streaming3rd?...">`
        if let nestedRx = try? NSRegularExpression(pattern: #"<iframe[^>]+src=['"]([^'"]*\/streaming3rd\?[^'"]+)['"]"#, options: [.caseInsensitive]),
           let nm = nestedRx.firstMatch(in: embedHTML, range: NSRange(location: 0, length: min((embedHTML as NSString).length, 200_000))),
           nm.numberOfRanges >= 2 {
            let nestedStr = (embedHTML as NSString).substring(with: nm.range(at: 1)).replacingOccurrences(of: "&amp;", with: "&")
            if let nestedURL = URL(string: nestedStr, relativeTo: embedURL)?.absoluteURL {
                let thirdOrigin = (nestedURL.scheme != nil && nestedURL.host != nil) ? "\(nestedURL.scheme!)://\(nestedURL.host!)" : cdn
                var thirdReq = URLRequest(url: nestedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
                thirdReq.setValue(ua, forHTTPHeaderField: "User-Agent")
                thirdReq.setValue(candidateURL, forHTTPHeaderField: "Referer")
                thirdReq.setValue(embedOrigin, forHTTPHeaderField: "Origin")
                MeineFastCDN.applyFastTransport(to: &thirdReq)
                if let (tData, tResp) = try? await MeineNetwork.apiSession.data(for: thirdReq),
                   (200..<300).contains((tResp as? HTTPURLResponse)?.statusCode ?? 0),
                   let tHTML = String(data: tData, encoding: .utf8) ?? String(data: tData, encoding: .isoLatin1) {
                    let parsedThird = extractStreamAndSubs(fromHTML: tHTML, fallbackCDN: thirdOrigin)
                    if let thirdStream = parsedThird.streamURL {
                        return finishStream(thirdStream, cdnOrigin: thirdOrigin, subs: parsedThird.subs)
                    }
                }
            }
        }

        // Fast path C: Ayama `/geturl` multipart POST -> `/streaming` GET
        guard !videoId.isEmpty, let getURL = URL(string: "\(embedOrigin)/geturl") else { return nil }
        let boundary = "----WebKitFormBoundary7MA4YWxkTrZu0gW"
        let domainField = isAyamaDomain ? "https://freetube.com.mx/" : initialReferer
        let multipartBody = "--\(boundary)\r\n"
            + "Content-Disposition: form-data; name=\"renderer\"\r\n\r\n"
            + "ANGLE (Google, Vulkan 1.3.0 (SwiftShader Device (Subzero) (0x0000C0DE)), SwiftShader driver)\r\n"
            + "--\(boundary)\r\n"
            + "Content-Disposition: form-data; name=\"id\"\r\n\r\n"
            + "3c8a9f6d7e1b4a5c9d2e3f4a5b6c7d8e\r\n"
            + "--\(boundary)\r\n"
            + "Content-Disposition: form-data; name=\"videoId\"\r\n\r\n"
            + "\(videoId)\r\n"
            + "--\(boundary)\r\n"
            + "Content-Disposition: form-data; name=\"domain\"\r\n\r\n"
            + "\(domainField)\r\n"
            + "--\(boundary)--\r\n"

        var tokenReq = URLRequest(url: getURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        tokenReq.httpMethod = "POST"
        tokenReq.httpBody = Data(multipartBody.utf8)
        tokenReq.setValue(ua, forHTTPHeaderField: "User-Agent")
        tokenReq.setValue(candidateURL, forHTTPHeaderField: "Referer")
        tokenReq.setValue(embedOrigin, forHTTPHeaderField: "Origin")
        tokenReq.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        MeineFastCDN.applyFastTransport(to: &tokenReq)

        guard let (tokData, tokResp) = try? await MeineNetwork.apiSession.data(for: tokenReq),
              (200..<300).contains((tokResp as? HTTPURLResponse)?.statusCode ?? 0),
              let tokens = (String(data: tokData, encoding: .utf8) ?? String(data: tokData, encoding: .isoLatin1))?.trimmingCharacters(in: .whitespacesAndNewlines),
              tokens.contains("token1=") else {
            return nil
        }

        let webHost = URL(string: domainField)?.host ?? "freetube.com.mx"
        let streamingStr = "\(cdn)/streaming?id=\(videoId)&subId=&web=\(webHost)&\(tokens)&cdn=\(cdn)&lang=vi"
        guard let streamingURL = URL(string: streamingStr) else { return nil }

        var streamReq = URLRequest(url: streamingURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 4.5)
        streamReq.setValue(ua, forHTTPHeaderField: "User-Agent")
        streamReq.setValue("\(embedOrigin)/", forHTTPHeaderField: "Referer")
        MeineFastCDN.applyFastTransport(to: &streamReq)

        guard let (sData, sResp) = try? await MeineNetwork.apiSession.data(for: streamReq),
              (200..<300).contains((sResp as? HTTPURLResponse)?.statusCode ?? 0),
              let streamHTML = TextEncodingDecoder.decode(sData) ?? String(data: sData, encoding: .utf8) ?? String(data: sData, encoding: .isoLatin1) else {
            return nil
        }

        let parsed = extractStreamAndSubs(fromHTML: streamHTML, fallbackCDN: cdn)
        guard let directHLS = parsed.streamURL else { return nil }
        return finishStream(directHLS, cdnOrigin: cdn, subs: parsed.subs)
    }

    private static let okRuIDRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:^|/)video(?:embed)?/(\d{6,20})(?:[/?#]|$)"#,
        options: []
    )
    private static let okRuDataOptionsRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)data-options\s*=\s*(?:"([^"]+)"|'([^']+)')"#,
        options: []
    )

    static func extractOKRuVideoID(from raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let host = url.host?.lowercased(),
              (host == "ok.ru" || host.hasSuffix(".ok.ru") || host == "odnoklassniki.ru" || host.hasSuffix(".odnoklassniki.ru")),
              let re = okRuIDRegex else { return nil }
        let path = url.path
        let ns = path as NSString
        guard let m = re.firstMatch(in: path, range: NSRange(location: 0, length: ns.length)),
              m.numberOfRanges > 1 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    /// Parses `ok.ru/videoembed/<id>` HTML (`data-options` -> `flashvars.metadata`) into HLS / ranked MP4 streams.
    static func parseOKRuEmbedMetadata(fromHTML html: String) -> (hlsURL: String?, mp4URLs: [(quality: String, url: String)])? {
        guard let re = okRuDataOptionsRegex else { return nil }
        let ns = html as NSString
        let matches = re.matches(in: html, range: NSRange(location: 0, length: ns.length))
        for m in matches {
            let captured: String?
            if m.numberOfRanges > 1 && m.range(at: 1).location != NSNotFound {
                captured = ns.substring(with: m.range(at: 1))
            } else if m.numberOfRanges > 2 && m.range(at: 2).location != NSNotFound {
                captured = ns.substring(with: m.range(at: 2))
            } else {
                captured = nil
            }
            guard let rawAttr = captured, !rawAttr.isEmpty else { continue }
            let decodedOuter = MediaFolderGrouper.decodeHTMLEntities(rawAttr)
            guard let outerData = decodedOuter.data(using: .utf8),
                  let outerObj = (try? JSONSerialization.jsonObject(with: outerData)) as? [String: Any],
                  let flashvars = outerObj["flashvars"] as? [String: Any],
                  let metaStr = flashvars["metadata"] as? String,
                  let metaData = metaStr.data(using: .utf8),
                  let metaObj = (try? JSONSerialization.jsonObject(with: metaData)) as? [String: Any] else {
                continue
            }
            let hlsRaw = (metaObj["hlsManifestUrl"] as? String)
                ?? (metaObj["hlsMasterPlaylistUrl"] as? String)
                ?? (metaObj["ondemandHls"] as? String)
            let hls = hlsRaw?.trimmingCharacters(in: .whitespacesAndNewlines)
            let validHLS = (hls?.hasPrefix("http") == true) ? hls : nil

            let rankOrder: [String: Int] = [
                "ultra": 0, "quad": 1, "full": 2, "hd": 3, "sd": 4, "low": 5, "lowest": 6, "mobile": 7
            ]
            var mp4s: [(quality: String, url: String)] = []
            if let videos = metaObj["videos"] as? [[String: Any]] {
                for v in videos {
                    guard let u = (v["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
                          u.hasPrefix("http") else { continue }
                    let name = ((v["name"] as? String) ?? "").lowercased()
                    mp4s.append((quality: name, url: u))
                }
                mp4s.sort { (rankOrder[$0.quality] ?? 99) < (rankOrder[$1.quality] ?? 99) }
            }
            if validHLS != nil || !mp4s.isEmpty {
                return (validHLS, mp4s)
            }
        }
        return nil
    }

    private static func resolveOKRuEmbedIfMatched(
        _ rawURL: String,
        headers: [String: String],
        existingSubtitles: [VaxSubtitleTrack]
    ) async -> VaxResolvedVideoStream? {
        guard let videoID = extractOKRuVideoID(from: rawURL),
              let embedURL = URL(string: "https://ok.ru/videoembed/\(videoID)") else { return nil }
        let ua = headers.first(where: { $0.key.lowercased() == "user-agent" })?.value ?? LiveMangaSourceEngine.browserUA
        var req = URLRequest(url: embedURL, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        req.setValue(ua, forHTTPHeaderField: "User-Agent")
        req.setValue("https://ok.ru/", forHTTPHeaderField: "Referer")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")

        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1),
              let parsed = parseOKRuEmbedMetadata(fromHTML: html) else {
            return nil
        }

        let mediaHeaders: [String: String] = [
            "User-Agent": ua,
            "Referer": "https://ok.ru/",
            "Origin": "https://ok.ru"
        ]
        if let hls = parsed.hlsURL {
            if let u = URL(string: hls), let h = u.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: mediaHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            }
            return VaxResolvedVideoStream(
                streamURL: hls,
                headers: mediaHeaders,
                subtitles: existingSubtitles,
                mimeType: "application/vnd.apple.mpegurl"
            )
        }
        if let best = parsed.mp4URLs.first {
            if let u = URL(string: best.url), let h = u.host {
                CloudHTTPAuthRegistry.shared.register(host: h, headers: mediaHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            }
            return VaxResolvedVideoStream(
                streamURL: best.url,
                headers: mediaHeaders,
                subtitles: existingSubtitles,
                mimeType: "video/mp4"
            )
        }
        return nil
    }

    private final class KnownEmbedHostCache: @unchecked Sendable {
        static let shared = KnownEmbedHostCache()
        private let lock = NSLock()
        private var negativeUntil: [String: Date] = [:]
        private var inFlight: [String: Task<VaxResolvedVideoStream?, Never>] = [:]
        private let negativeTTL: TimeInterval = 30.0
        private let maxNegativeEntries = 128

        enum Lookup {
            case negativeHit
            case inFlight(Task<VaxResolvedVideoStream?, Never>)
            case leader(Task<VaxResolvedVideoStream?, Never>)
        }

        func acquire(key: String, makeTask: () -> Task<VaxResolvedVideoStream?, Never>) -> Lookup {
            let now = Date()
            return lock.withLock {
                if let until = negativeUntil[key] {
                    if until > now {
                        return .negativeHit
                    }
                    negativeUntil.removeValue(forKey: key)
                }
                if let existing = inFlight[key] {
                    return .inFlight(existing)
                }
                let created = makeTask()
                inFlight[key] = created
                return .leader(created)
            }
        }

        func finish(key: String, result: VaxResolvedVideoStream?, wasCancelled: Bool) {
            let now = Date()
            lock.withLock {
                inFlight.removeValue(forKey: key)
                if result == nil && !wasCancelled {
                    if negativeUntil.count >= maxNegativeEntries {
                        negativeUntil = negativeUntil.filter { $0.value > now }
                        if negativeUntil.count >= maxNegativeEntries,
                           let oldest = negativeUntil.min(by: { $0.value < $1.value })?.key {
                            negativeUntil.removeValue(forKey: oldest)
                        }
                    }
                    negativeUntil[key] = now.addingTimeInterval(negativeTTL)
                } else if result != nil {
                    negativeUntil.removeValue(forKey: key)
                }
            }
        }

        func clearAll() {
            lock.withLock {
                negativeUntil.removeAll()
                inFlight.removeAll()
            }
        }
    }

    static func resolveKnownEmbedHostIfMatched(
        _ candidateURL: String,
        headers: [String: String],
        subtitles: [VaxSubtitleTrack] = [],
        skipMarkers: SourceSkipMarkerSpan? = nil
    ) async -> VaxResolvedVideoStream? {
        let unwrappedCandidate = VBookUpstreamEngine.unwrapDoubleM3U8ProxyAndPlayerURL(candidateURL)
        if unwrappedCandidate != candidateURL,
           let innerURL = URL(string: unwrappedCandidate),
           let innerHost = innerURL.host?.lowercased() {
            let lowInner = unwrappedCandidate.lowercased()
            if lowInner.contains(".m3u8") || lowInner.contains(".mp4") || lowInner.contains("/hls/") {
                var mergedHeaders = headers
                if let wrapperURL = URL(string: candidateURL),
                   let wrapperHost = wrapperURL.host,
                   wrapperHost.lowercased() != innerHost {
                    let wrapperScheme = wrapperURL.scheme ?? "https"
                    mergedHeaders["Referer"] = "\(wrapperScheme)://\(wrapperHost)/"
                    mergedHeaders["Origin"] = "\(wrapperScheme)://\(wrapperHost)"
                }
                CloudHTTPAuthRegistry.shared.register(
                    host: innerHost,
                    headers: mergedHeaders,
                    allowHTTP: innerURL.scheme?.lowercased() == "http"
                )
                CloudHTTPAuthRegistry.shared.register(urlPrefix: unwrappedCandidate, headers: mergedHeaders)
                let mime = (lowInner.contains(".mp4") && !lowInner.contains(".m3u8"))
                    ? "video/mp4"
                    : "application/vnd.apple.mpegurl"
                return VaxResolvedVideoStream(
                    streamURL: unwrappedCandidate,
                    headers: mergedHeaders,
                    subtitles: subtitles,
                    mimeType: mime,
                    skipMarkers: skipMarkers
                )
            }
        }
        let lowCand = candidateURL.lowercased()
        let matchesDailymotion = lowCand.contains("dailymotion.com/") || lowCand.contains("dai.ly/")
        let matchesStreamfree = StreamfreeStreamEngine.isStreamfreeURL(candidateURL)
        let abyssSlug = AbyssHydraxStreamEngine.extractSlug(from: candidateURL)
        let matchesViCDN = isViCDNURL(candidateURL)
        let matchesAyama = isAyamaEmbedURL(candidateURL)
        let matchesStreamVSMov = extractStreamVSMovInfo(from: candidateURL) != nil
        let matchesStreamC = isStreamCEmbedURL(candidateURL)
        let matchesYouTube = extractYouTubeVideoID(from: candidateURL) != nil
        let matchesOKRu = extractOKRuVideoID(from: candidateURL) != nil
        guard matchesDailymotion || matchesStreamfree || abyssSlug != nil || matchesViCDN
            || matchesAyama || matchesStreamVSMov || matchesStreamC || matchesYouTube || matchesOKRu else {
            return nil
        }

        let referer = headers.first(where: { $0.key.lowercased() == "referer" })?.value ?? ""
        let cacheKey = "\(candidateURL)|\(referer)"
        let lookup = KnownEmbedHostCache.shared.acquire(key: cacheKey) {
            Task<VaxResolvedVideoStream?, Never> {
                let resolved = await resolveKnownEmbedHostCore(
                    candidateURL: candidateURL,
                    headers: headers,
                    subtitles: subtitles,
                    skipMarkers: skipMarkers,
                    matchesDailymotion: matchesDailymotion,
                    matchesStreamfree: matchesStreamfree,
                    abyssSlug: abyssSlug,
                    matchesViCDN: matchesViCDN,
                    matchesAyama: matchesAyama,
                    matchesStreamVSMov: matchesStreamVSMov,
                    matchesStreamC: matchesStreamC,
                    matchesYouTube: matchesYouTube,
                    matchesOKRu: matchesOKRu
                )
                KnownEmbedHostCache.shared.finish(key: cacheKey, result: resolved, wasCancelled: Task.isCancelled)
                return resolved
            }
        }
        switch lookup {
        case .negativeHit:
            return nil
        case .leader(let task), .inFlight(let task):
            guard var resolved = await task.value else { return nil }
            if resolved.subtitles.isEmpty && !subtitles.isEmpty { resolved.subtitles = subtitles }
            if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
            return resolved
        }
    }

    private static func resolveKnownEmbedHostCore(
        candidateURL: String,
        headers: [String: String],
        subtitles: [VaxSubtitleTrack],
        skipMarkers: SourceSkipMarkerSpan?,
        matchesDailymotion: Bool,
        matchesStreamfree: Bool,
        abyssSlug: String?,
        matchesViCDN: Bool,
        matchesAyama: Bool,
        matchesStreamVSMov: Bool,
        matchesStreamC: Bool,
        matchesYouTube: Bool,
        matchesOKRu: Bool
    ) async -> VaxResolvedVideoStream? {
        if matchesDailymotion {
            if let dmHLS = await VBookUpstreamEngine.resolveDailymotionMetadataHLS(from: candidateURL) {
                var dmHeaders = headers
                dmHeaders["Referer"] = "https://www.dailymotion.com/"
                dmHeaders["Origin"] = "https://www.dailymotion.com"
                if let dmURL = URL(string: dmHLS), let dmHost = dmURL.host {
                    CloudHTTPAuthRegistry.shared.register(
                        host: dmHost,
                        headers: dmHeaders,
                        allowHTTP: dmURL.scheme?.lowercased() == "http"
                    )
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: dmHLS, headers: dmHeaders)
                return VaxResolvedVideoStream(
                    streamURL: dmHLS,
                    headers: dmHeaders,
                    subtitles: subtitles,
                    mimeType: "application/vnd.apple.mpegurl",
                    skipMarkers: skipMarkers
                )
            }
        }
        if matchesStreamfree {
            if let info = StreamfreeStreamEngine.extractVideoID(from: candidateURL) {
                let ref = headers.first(where: { $0.key.lowercased() == "referer" })?.value
                if let resolved = await StreamfreeStreamEngine.shared.resolveStream(for: candidateURL, referer: ref) {
                    return VaxResolvedVideoStream(
                        streamURL: resolved.streamURL,
                        headers: resolved.headers,
                        subtitles: subtitles,
                        mimeType: resolved.mimeType,
                        skipMarkers: skipMarkers
                    )
                }
                recordResolveDiagnostic("Streamfree (\(info.id)) không giải mã được luồng HLS")
            } else {
                recordResolveDiagnostic("Streamfree trả về mã video rỗng")
            }
        }
        if let slug = abyssSlug {
            if let resolved = await AbyssHydraxStreamEngine.shared.resolveStream(for: candidateURL, preferredHeaders: headers) {
                return VaxResolvedVideoStream(
                    streamURL: resolved.streamURL,
                    headers: resolved.headers,
                    subtitles: subtitles,
                    mimeType: resolved.mimeType,
                    skipMarkers: skipMarkers
                )
            }
            recordResolveDiagnostic("AbyssPlayer (\(slug)) không phản hồi")
        }
        if matchesViCDN {
            if var resolved = await resolveViCDNIfMatched(candidateURL, headers: headers, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("ViCDN không giải mã được luồng HLS")
        }
        if matchesAyama {
            if var resolved = await resolveAyamaIfMatched(candidateURL, headers: headers, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("Ayama không trả về luồng HLS")
        }
        if matchesStreamVSMov {
            if var resolved = await resolveStreamVSMovIfMatched(candidateURL, headers: headers, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("StreamVSMov không trả về playlist")
        }
        if matchesStreamC {
            if var resolved = await resolveStreamCEmbedIfMatched(candidateURL, headers: headers, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("StreamC không cấp phát luồng HLS")
        }
        if matchesYouTube {
            if var resolved = await resolveYouTubeEmbedIfMatched(candidateURL, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("YouTube không trích xuất được luồng")
        }
        if matchesOKRu {
            if var resolved = await resolveOKRuEmbedIfMatched(candidateURL, headers: headers, existingSubtitles: subtitles) {
                if resolved.skipMarkers == nil { resolved.skipMarkers = skipMarkers }
                return resolved
            }
            recordResolveDiagnostic("OK.ru không trả về luồng video")
        }
        return nil
    }

    private static let iframeSrcAttrRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?is)<iframe\b[^>]*?\b(?:data-src|src)\s*=\s*["']([^"']+)["']"#,
        options: []
    )

    static func isIframeOnlyEmbedHost(_ urlStr: String) -> Bool {
        let low = urlStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard low.hasPrefix("http://") || low.hasPrefix("https://") else { return false }
        let markers: [String] = [
            "streamfree.", "strmfree.",
            "hydrax.", "playhydrax.", "abyss",
            "short.ink", "short.icu",
            "ok.ru/videoembed",
            "vidsrc", "2embed", "multiembed",
            "filemoon", "voe.sx", "dood", "d000d", "streamtape"
        ]
        return markers.contains { low.contains($0) }
    }

    private static func extractIframeSrc(fromHTML html: String, baseURL: String?) -> String? {
        guard html.range(of: "<iframe", options: .caseInsensitive) != nil,
              let rx = iframeSrcAttrRegex else { return nil }
        let ignoredTokens = [
            "googletagmanager", "googlesyndication", "doubleclick",
            "recaptcha", "hcaptcha", "challenges.cloudflare",
            "about:blank", "javascript:"
        ]
        let ns = html as NSString
        for match in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)) where match.numberOfRanges >= 2 {
            var raw = ns.substring(with: match.range(at: 1))
                .replacingOccurrences(of: "\\/", with: "/")
                .replacingOccurrences(of: "&amp;", with: "&")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !raw.isEmpty else { continue }
            let low = raw.lowercased()
            if ignoredTokens.contains(where: { low.contains($0) }) { continue }
            if low.contains("facebook.com") && !low.contains("facebook.com/plugins/video.php") {
                continue
            }
            if raw.hasPrefix("//") {
                raw = "https:" + raw
            } else if !(low.hasPrefix("http://") || low.hasPrefix("https://")), let baseURL {
                raw = VaxHTTPReqSpec.resolveRelativeURL(raw, baseOrigin: baseURL)
            }
            let resolvedLow = raw.lowercased()
            if (resolvedLow.hasPrefix("http://") || resolvedLow.hasPrefix("https://")),
               !LiveMangaSourceEngine.isBlockedSentinelStreamURL(raw) {
                return raw
            }
        }
        return nil
    }

    private static func normalizedBareHost(_ urlStr: String?) -> String? {
        guard let urlStr, let h = URL(string: urlStr)?.host?.lowercased(), !h.isEmpty else { return nil }
        return h.hasPrefix("www.") ? String(h.dropFirst(4)) : h
    }

    private static func originWithTrailingSlash(_ urlStr: String?) -> String? {
        guard let urlStr,
              let comps = URLComponents(string: urlStr),
              let scheme = comps.scheme?.lowercased(),
              let host = comps.host, !host.isEmpty else { return nil }
        if let port = comps.port {
            return "\(scheme)://\(host):\(port)/"
        }
        return "\(scheme)://\(host)/"
    }

    /// Sanitizes an explicit `Origin` header by trimming whitespace and stripping trailing slashes
    /// (e.g. `"https://playembed.vip/"` -> `"https://playembed.vip"`).
    static func sanitizeExplicitOriginHeader(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.lowercased() == "null" { return "null" }
        var cleaned = trimmed
        while cleaned.hasSuffix("/") {
            cleaned.removeLast()
        }
        return cleaned.isEmpty ? nil : cleaned
    }

    /// Strips old-domain `Custom-Js`, `Origin`, and rewrites `Referer` when transitioning *automatically* via an unwrapped HTML `<iframe src>`
    /// to a third-party embed host (`streamfree.vip`). When a plugin explicitly returned `Custom-Js`, `Origin`, or `Referer`
    /// (`isAutomaticIframeTransition == false`), those values are preserved while still stripping pseudo-headers, stale `Host`,
    /// unrelated-host `Cookie` (unless `hasExplicitCookie == true`), and normalizing trailing slashes on `Origin`.
    static func sanitizeThirdPartyEmbedTransition(
        newURL: String,
        pluginOrigin: String?,
        previousURL: String?,
        headers: inout [String: String],
        customJS: inout String?,
        isAutomaticIframeTransition: Bool = false,
        hasExplicitCookie: Bool = false
    ) {
        for key in Array(headers.keys) where key.lowercased() == "origin" {
            if let val = headers[key], let sanitized = sanitizeExplicitOriginHeader(val) {
                headers[key] = sanitized
            } else {
                headers.removeValue(forKey: key)
            }
        }
        guard let newBare = normalizedBareHost(newURL) else { return }
        let originBare = normalizedBareHost(pluginOrigin) ?? normalizedBareHost(previousURL)
        guard let originBare, newBare != originBare,
              !newBare.hasSuffix("." + originBare),
              !originBare.hasSuffix("." + newBare) else {
            return
        }
        for key in Array(headers.keys) {
            let lk = key.lowercased()
            if VaxHTTPReqSpec.isVaxPseudoHeader(lk) || lk == "host" || (lk == "cookie" && !hasExplicitCookie) {
                headers.removeValue(forKey: key)
            }
        }
        guard isAutomaticIframeTransition else {
            return
        }
        customJS = nil
        for key in Array(headers.keys) where key.lowercased() == "origin" {
            headers.removeValue(forKey: key)
        }
        if let refOrigin = originWithTrailingSlash(pluginOrigin ?? previousURL) {
            for key in Array(headers.keys) where key.lowercased() == "referer" && key != "Referer" {
                headers.removeValue(forKey: key)
            }
            headers["Referer"] = refOrigin
        }
    }

    private struct DeferredSniffCandidate: Sendable {
        var embedURL: URL
        var headers: [String: String]
        var customJS: String?
        var subtitles: [VaxSubtitleTrack]
        var mimeType: String?
        var isIframeOnly: Bool = false
        var baseOrigin: String? = nil
        var skipMarkers: SourceSkipMarkerSpan? = nil
        var prefetchedHTML: String? = nil
        var alreadyAttemptedNativeUnwrap: Bool = false
    }

    private final class PendingSniffEmbedCache: @unchecked Sendable {
        static let shared = PendingSniffEmbedCache()
        private let lock = NSLock()
        private var entries: [String: (embeds: [(idx: Int, cand: DeferredSniffCandidate)], storedAt: Date)] = [:]
        private let ttl: TimeInterval = 60.0
        private let maxEntries = 16

        func store(_ embeds: [(idx: Int, cand: DeferredSniffCandidate)], for key: String) {
            guard !key.isEmpty, !embeds.isEmpty else { return }
            let now = Date()
            lock.withLock {
                entries = entries.filter { now.timeIntervalSince($0.value.storedAt) < ttl }
                if entries.count >= maxEntries,
                   let oldest = entries.min(by: { $0.value.storedAt < $1.value.storedAt })?.key {
                    entries.removeValue(forKey: oldest)
                }
                entries[key] = (embeds, now)
            }
        }

        func take(for key: String) -> [(idx: Int, cand: DeferredSniffCandidate)]? {
            guard !key.isEmpty else { return nil }
            let now = Date()
            return lock.withLock {
                guard let hit = entries.removeValue(forKey: key) else { return nil }
                guard now.timeIntervalSince(hit.storedAt) < ttl else { return nil }
                return hit.embeds
            }
        }

        func clearAll() {
            lock.withLock { entries.removeAll() }
        }
    }

    private enum SingleResolveOutcome: Sendable {
        case resolved(VaxResolvedVideoStream)
        case iframeWebOnly(DeferredSniffCandidate)
        case needsSniff(DeferredSniffCandidate)
        case failed
    }

    private static func makeWebPlayerCandidate(
        from cand: DeferredSniffCandidate,
        index: Int
    ) -> VBookUpstreamEngine.VBookWebPlayerCandidate {
        let hostTitle = cand.embedURL.host ?? "Server \(index + 1)"
        let title = index == 0 ? hostTitle : "Server \(index + 1) · \(hostTitle)"
        let baseRef = headerValueCI("Referer", in: cand.headers) ?? originWithTrailingSlash(cand.baseOrigin)
        return VBookUpstreamEngine.VBookWebPlayerCandidate(
            title: title,
            url: cand.embedURL.absoluteString,
            html: nil,
            baseURL: baseRef,
            headers: cand.headers,
            isExplicitWebView: cand.isIframeOnly
        )
    }

    /// Backward-compatible tuple helper delegating to `resolveVideoStreamWithSubtitles`.
    static func resolveVideoStream(
        videoSchemeURL: String,
        mirrors: [String] = [],
        allowWebViewSniff: Bool = true
    ) async -> (streamURL: String, headers: [String: String])? {
        guard let res = await resolveVideoStreamWithSubtitles(
            videoSchemeURL: videoSchemeURL,
            mirrors: mirrors,
            allowWebViewSniff: allowWebViewSniff
        ), !res.prefersWebView else {
            return nil
        }
        return (res.streamURL, res.headers)
    }

    /// Resolves a plugin video episode (plus optional same-edition `CatalogItem.mirrors` hedged parallel failover with dead-host skipping,
    /// 90s resolved stream caching, `<iframe src>` unwrapping, 0ms WebView promotion for iframe-only hosts, and sniffer-timeout WebView fallback).
    static func resolveVideoStreamWithSubtitles(
        videoSchemeURL: String,
        mirrors: [String] = [],
        allowWebViewSniff: Bool = true
    ) async -> VaxResolvedVideoStream? {
        if let cached = ResolvedStreamCache.shared.get(videoSchemeURL) {
            clearResolveDiagnostic()
            return cached
        }
        clearResolveDiagnostic()
        var candidates: [String] = [videoSchemeURL]
        for m in mirrors where !m.isEmpty && !candidates.contains(m) {
            candidates.append(m)
        }
        var liveCandidates: [String] = []
        var coolingCandidates: [String] = []
        for cand in candidates {
            if let parsed = parseMediaScheme(cand),
               let rawHost = URL(string: VaxHTTPReqSpec.parsePipeSpec(parsed.urlOrID).url)?.host {
                if DeadHostCache.shared.isDead(rawHost) {
                    recordResolveDiagnostic("Máy chủ \(rawHost) tạm không phản hồi")
                    continue
                }
                if SharedDeadHostCache.shared.isTimeoutCoolingDown(rawHost) {
                    coolingCandidates.append(cand)
                    continue
                }
            }
            liveCandidates.append(cand)
        }
        liveCandidates.append(contentsOf: coolingCandidates)
        if liveCandidates.isEmpty {
            liveCandidates = candidates
        }

        var orderedEmbeds: [(idx: Int, cand: DeferredSniffCandidate)] = []
        var resumedFromPendingSniff = false

        if allowWebViewSniff, let pending = PendingSniffEmbedCache.shared.take(for: videoSchemeURL), !pending.isEmpty {
            orderedEmbeds = pending
            resumedFromPendingSniff = true
        }

        // Pass 1: Hedged parallel JS/HTTP + native host extractor resolution across same-edition `[videoSchemeURL] + mirrors`
        if resumedFromPendingSniff {
            // Jump directly into Pass 2 (`VaxWebViewMediaSniffer`) using embeds saved from the prior `allowWebViewSniff == false` pass.
        } else if liveCandidates.count == 1 {
            switch await resolveSingleVideoScheme(
                videoSchemeURL: liveCandidates[0],
                validateReachability: false
            ) {
            case .resolved(let stream):
                clearResolveDiagnostic()
                ResolvedStreamCache.shared.set(videoSchemeURL, stream: stream)
                return stream
            case .iframeWebOnly(let webCand):
                let candStr = webCand.embedURL.absoluteString
                // Run `UniversalNativeStreamDecryptor` on non-MSE decryptable embed hosts (`filemoon`, `voe.sx`, `dood`, `streamtape`, etc.)
                // even when `liveCandidates.count == 1` instead of bypassing straight to WebView!
                if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(candStr)
                    && !StreamfreeStreamEngine.isStreamfreeURL(candStr)
                    && AbyssHydraxStreamEngine.extractSlug(from: candStr) == nil {
                    orderedEmbeds.append((0, webCand))
                } else {
                    let webList = [makeWebPlayerCandidate(from: webCand, index: 0)]
                    let webStream = VaxResolvedVideoStream(
                        streamURL: candStr,
                        headers: webCand.headers,
                        subtitles: webCand.subtitles,
                        mimeType: nil,
                        webCandidates: webList,
                        prefersWebView: true,
                        skipMarkers: webCand.skipMarkers
                    )
                    clearResolveDiagnostic()
                    ResolvedStreamCache.shared.set(videoSchemeURL, stream: webStream)
                    return webStream
                }
            case .needsSniff(let sniffCand):
                orderedEmbeds.append((0, sniffCand))
            case .failed:
                break
            }
        } else {
            let cappedMirrors = Array(liveCandidates.prefix(3))
            typealias RaceResult = (winner: VaxResolvedVideoStream?, embeds: [(Int, DeferredSniffCandidate)])
            final class MirrorRaceState: @unchecked Sendable {
                private let lock = NSLock()
                private var finished = false
                private var remaining: Int
                private var embeds: [(Int, DeferredSniffCandidate)] = []
                private var tasks: [Task<Void, Never>] = []
                private var continuation: CheckedContinuation<RaceResult, Never>?
                private var pendingResult: RaceResult?

                init(count: Int) {
                    self.remaining = count
                }

                func start(with cont: CheckedContinuation<RaceResult, Never>) -> Bool {
                    lock.lock()
                    if finished || remaining <= 0 {
                        finished = true
                        let res = pendingResult ?? (nil, embeds)
                        lock.unlock()
                        cont.resume(returning: res)
                        return false
                    }
                    continuation = cont
                    lock.unlock()
                    return true
                }

                func registerTasks(_ spawned: [Task<Void, Never>]) {
                    var toCancel: [Task<Void, Never>] = []
                    lock.lock()
                    if finished {
                        toCancel = spawned
                    } else {
                        tasks = spawned
                    }
                    lock.unlock()
                    if !toCancel.isEmpty {
                        Task.detached(priority: .utility) {
                            for t in toCancel { t.cancel() }
                        }
                    }
                }

                func complete(idx: Int, outcome: SingleResolveOutcome) {
                    var contToResume: CheckedContinuation<RaceResult, Never>? = nil
                    var payload: RaceResult? = nil
                    var tasksToCancel: [Task<Void, Never>] = []
                    lock.lock()
                    guard !finished else {
                        lock.unlock()
                        return
                    }
                    remaining -= 1
                    switch outcome {
                    case .resolved(let stream):
                        finished = true
                        payload = (stream, [])
                        pendingResult = payload
                        contToResume = continuation
                        continuation = nil
                        tasksToCancel = tasks
                        tasks.removeAll()
                    case .iframeWebOnly(let webCand):
                        embeds.append((idx, webCand))
                        if remaining <= 0 {
                            finished = true
                            payload = (nil, embeds)
                            pendingResult = payload
                            contToResume = continuation
                            continuation = nil
                            tasks.removeAll()
                        }
                    case .needsSniff(let sniffCand):
                        embeds.append((idx, sniffCand))
                        if remaining <= 0 {
                            finished = true
                            payload = (nil, embeds)
                            pendingResult = payload
                            contToResume = continuation
                            continuation = nil
                            tasks.removeAll()
                        }
                    case .failed:
                        if remaining <= 0 {
                            finished = true
                            payload = (nil, embeds)
                            pendingResult = payload
                            contToResume = continuation
                            continuation = nil
                            tasks.removeAll()
                        }
                    }
                    lock.unlock()
                    if !tasksToCancel.isEmpty {
                        Task.detached(priority: .utility) {
                            for t in tasksToCancel { t.cancel() }
                        }
                    }
                    if let cont = contToResume, let payload {
                        cont.resume(returning: payload)
                    }
                }

                func cancelAll() {
                    var contToResume: CheckedContinuation<RaceResult, Never>? = nil
                    var tasksToCancel: [Task<Void, Never>] = []
                    lock.lock()
                    if !finished {
                        finished = true
                        pendingResult = (nil, [])
                        contToResume = continuation
                        continuation = nil
                    }
                    tasksToCancel = tasks
                    tasks.removeAll()
                    lock.unlock()
                    if !tasksToCancel.isEmpty {
                        Task.detached(priority: .utility) {
                            for t in tasksToCancel { t.cancel() }
                        }
                    }
                    contToResume?.resume(returning: (nil, []))
                }
            }

            let raceState = MirrorRaceState(count: cappedMirrors.count)
            let raced: RaceResult = await withTaskCancellationHandler {
                await withCheckedContinuation { cont in
                    guard raceState.start(with: cont) else { return }
                    var spawned: [Task<Void, Never>] = []
                    spawned.reserveCapacity(cappedMirrors.count)
                    for (idx, cand) in cappedMirrors.enumerated() {
                        let t = Task {
                            if idx > 0 {
                                try? await Task.compatSleep(milliseconds: idx * 450)
                                if Task.isCancelled {
                                    raceState.complete(idx: idx, outcome: .failed)
                                    return
                                }
                            }
                            let outcome = await resolveSingleVideoScheme(
                                videoSchemeURL: cand,
                                validateReachability: idx > 0
                            )
                            raceState.complete(idx: idx, outcome: outcome)
                        }
                        spawned.append(t)
                    }
                    raceState.registerTasks(spawned)
                }
            } onCancel: {
                raceState.cancelAll()
            }
            if let winner = raced.winner {
                clearResolveDiagnostic()
                ResolvedStreamCache.shared.set(videoSchemeURL, stream: winner)
                return winner
            }
            orderedEmbeds = raced.embeds.sorted { $0.0 < $1.0 }
        }

        guard let leadEmbed = orderedEmbeds.first?.cand else {
            return nil
        }

        // Gather `editionWebCandidates` STRICTLY from mirrors of the SAME language edition (`[videoSchemeURL] + mirrors`)
        var editionWebCandidates: [VBookUpstreamEngine.VBookWebPlayerCandidate] = []
        var seenWebURLs = Set<String>()
        for (pos, entry) in orderedEmbeds.enumerated() {
            let urlKey = entry.cand.embedURL.absoluteString
            if seenWebURLs.insert(urlKey).inserted {
                editionWebCandidates.append(makeWebPlayerCandidate(from: entry.cand, index: pos))
            }
        }
        // Include any extra un-raced direct HTTP(S) embed mirrors from the same edition
        for extraRaw in liveCandidates.dropFirst(3) {
            guard let parsed = parseMediaScheme(extraRaw) else { continue }
            let pipe = VaxHTTPReqSpec.parsePipeSpec(parsed.urlOrID)
            let trimmedURL = pipe.url.trimmingCharacters(in: .whitespacesAndNewlines)
            let low = trimmedURL.lowercased()
            guard (low.hasPrefix("http://") || low.hasPrefix("https://")),
                  !isSyntheticPluginURL(trimmedURL),
                  !LiveMangaSourceEngine.isBlockedSentinelStreamURL(trimmedURL),
                  seenWebURLs.insert(trimmedURL).inserted else { continue }
            let mergedHdrs = mergeHeadersCI(leadEmbed.headers, pipe.headers)
            let hostTitle = URL(string: trimmedURL)?.host ?? "Server \(editionWebCandidates.count + 1)"
            editionWebCandidates.append(VBookUpstreamEngine.VBookWebPlayerCandidate(
                title: "Server \(editionWebCandidates.count + 1) · \(hostTitle)",
                url: trimmedURL,
                html: nil,
                baseURL: headerValueCI("Referer", in: mergedHdrs) ?? originWithTrailingSlash(leadEmbed.baseOrigin),
                headers: mergedHdrs,
                isExplicitWebView: isIframeOnlyEmbedHost(trimmedURL)
            ))
        }

        // Fast pure-Swift Universal Native Stream Decryptor (<300ms HTTP + P.A.C.K.E.R / Hunter / MacCMS / CryptoJS / Onflix / JWPlayer unwrap):
        // Parallelize `orderedEmbeds.prefix(2)` in `withTaskGroup`, trying in-memory prefetched HTML (0ms) before any HTTP fetch,
        // picking the first valid playable stream and cancelling the slower candidate!
        let snapshotWebCandidates = editionWebCandidates
        let decryptCandidates = orderedEmbeds.prefix(2).map(\.cand).filter { cand in
            if cand.alreadyAttemptedNativeUnwrap { return false }
            let candStr = cand.embedURL.absoluteString
            return !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(candStr)
                && !StreamfreeStreamEngine.isStreamfreeURL(candStr)
                && AbyssHydraxStreamEngine.extractSlug(from: candStr) == nil
        }
        if !resumedFromPendingSniff && !decryptCandidates.isEmpty {
            let fastNativeStream: VaxResolvedVideoStream? = await withTaskGroup(of: VaxResolvedVideoStream?.self) { group in
                for cand in decryptCandidates {
                    group.addTask {
                        let candStr = cand.embedURL.absoluteString
                        if let html = cand.prefetchedHTML, !html.isEmpty,
                           let extracted = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(html, pageURL: cand.embedURL),
                           !LiveMangaSourceEngine.isBlockedSentinelStreamURL(extracted.streamURL) {
                            var mergedSubs = cand.subtitles
                            for sub in extracted.subtitles where !sub.url.isEmpty {
                                if !mergedSubs.contains(where: { $0.url == sub.url }) {
                                    mergedSubs.append(VaxSubtitleTrack(url: sub.url, lang: "vi", label: sub.label, inlineContent: nil))
                                }
                            }
                            if let u = URL(string: extracted.streamURL) {
                                if let h = u.host {
                                    CloudHTTPAuthRegistry.shared.register(host: h, headers: cand.headers, allowHTTP: u.scheme?.lowercased() == "http")
                                }
                                CloudHTTPAuthRegistry.shared.register(urlPrefix: extracted.streamURL, headers: cand.headers)
                                if extracted.streamURL.lowercased().contains(".m3u8") {
                                    let preHdrs = cand.headers
                                    Task.detached(priority: .utility) {
                                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: preHdrs)
                                    }
                                }
                            }
                            return VaxResolvedVideoStream(
                                streamURL: extracted.streamURL,
                                headers: cand.headers,
                                subtitles: mergedSubs,
                                mimeType: extracted.streamURL.lowercased().contains(".m3u8") ? "application/vnd.apple.mpegurl" : cand.mimeType,
                                webCandidates: snapshotWebCandidates,
                                prefersWebView: false,
                                skipMarkers: cand.skipMarkers
                            )
                        }
                        guard let unwrapped = await UniversalNativeStreamDecryptor.shared.unwrapEmbedURL(candStr, headers: cand.headers, skipKnownHostCheck: true),
                              !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.streamURL) else {
                            return nil
                        }
                        let mergedHdrs = mergeHeadersCI(cand.headers, unwrapped.headers)
                        var mergedSubs = cand.subtitles
                        for sub in unwrapped.subtitles where !sub.url.isEmpty {
                            if !mergedSubs.contains(where: { $0.url == sub.url }) {
                                mergedSubs.append(VaxSubtitleTrack(url: sub.url, lang: "vi", label: sub.label, inlineContent: nil))
                            }
                        }
                        return VaxResolvedVideoStream(
                            streamURL: unwrapped.streamURL,
                            headers: mergedHdrs,
                            subtitles: mergedSubs,
                            mimeType: unwrapped.mimeType ?? cand.mimeType,
                            webCandidates: snapshotWebCandidates,
                            prefersWebView: false,
                            skipMarkers: cand.skipMarkers
                        )
                    }
                }
                for await winner in group {
                    if let winner {
                        group.cancelAll()
                        return winner
                    }
                }
                return nil
            }
            if let fastNativeStream {
                clearResolveDiagnostic()
                ResolvedStreamCache.shared.set(videoSchemeURL, stream: fastNativeStream)
                return fastNativeStream
            }
        }

        // Fast-path for iframe-only embed hosts (`streamfree.vip`, `hydrax`, `abyss`, `ok.ru/videoembed`, `vidsrc`, `2embed`, `filemoon`, `voe.sx`, `dood`):
        // SKIP the 6.0s `VaxWebViewMediaSniffer` wait completely and return `prefersWebView: true` immediately!
        if leadEmbed.isIframeOnly {
            let instantWebStream = VaxResolvedVideoStream(
                streamURL: leadEmbed.embedURL.absoluteString,
                headers: leadEmbed.headers,
                subtitles: leadEmbed.subtitles,
                mimeType: nil,
                webCandidates: editionWebCandidates,
                prefersWebView: true,
                skipMarkers: leadEmbed.skipMarkers
            )
            clearResolveDiagnostic()
            ResolvedStreamCache.shared.set(videoSchemeURL, stream: instantWebStream)
            return instantWebStream
        }

        // Pass 2: Run tokenized audio-safe WKWebView sniffer ONLY on sniffable embeds (`123embed`, `ayama`, etc.)!
        var allSniffsSawDeadOrChallenged = false
        var interactiveChallengeFallback: DeferredSniffCandidate? = nil
        if allowWebViewSniff {
            let sniffableCands = orderedEmbeds.map(\.cand).filter { !$0.isIframeOnly }
            allSniffsSawDeadOrChallenged = !sniffableCands.isEmpty
            for sniffCand in sniffableCands.prefix(2) {
                let needsLongerSniff = sniffCand.customJS.map { js in
                    js.contains("SnifferBridge") || js.range(of: "turnstile", options: .caseInsensitive) != nil
                } ?? false
                if let webSniffed = await VaxWebViewMediaSniffer.shared.sniff(
                    embedURL: sniffCand.embedURL,
                    headers: sniffCand.headers,
                    customJS: sniffCand.customJS,
                    timeoutSeconds: needsLongerSniff ? 9.0 : 6.0
                ), !LiveMangaSourceEngine.isBlockedSentinelStreamURL(webSniffed.streamURL) {
                    let mergedHdrs = mergeHeadersCI(sniffCand.headers, webSniffed.headers)
                    if let known = await resolveKnownEmbedHostIfMatched(
                        webSniffed.streamURL,
                        headers: mergedHdrs,
                        subtitles: sniffCand.subtitles,
                        skipMarkers: sniffCand.skipMarkers
                    ) {
                        clearResolveDiagnostic()
                        ResolvedStreamCache.shared.set(videoSchemeURL, stream: known)
                        return known
                    }
                    if let u = URL(string: webSniffed.streamURL), let h = u.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: mergedHdrs, allowHTTP: u.scheme?.lowercased() == "http")
                        CloudHTTPAuthRegistry.shared.register(urlPrefix: webSniffed.streamURL, headers: mergedHdrs)
                    }
                    let finalStream = VaxResolvedVideoStream(
                        streamURL: webSniffed.streamURL,
                        headers: mergedHdrs,
                        subtitles: sniffCand.subtitles,
                        mimeType: sniffCand.mimeType,
                        webCandidates: editionWebCandidates,
                        prefersWebView: false,
                        skipMarkers: sniffCand.skipMarkers
                    )
                    clearResolveDiagnostic()
                    ResolvedStreamCache.shared.set(videoSchemeURL, stream: finalStream)
                    return finalStream
                }
                let sniffDiag = await MainActor.run {
                    (
                        deadOrChallenged: VaxWebViewMediaSniffer.shared.lastSniffSawDeadOrChallengedPage,
                        staticWAF: VaxWebViewMediaSniffer.shared.lastSniffSawStaticWAFBlock,
                        interactive: VaxWebViewMediaSniffer.shared.lastSniffSawInteractiveChallenge
                    )
                }
                let failedOrChallenged = sniffDiag.deadOrChallenged
                if !failedOrChallenged {
                    allSniffsSawDeadOrChallenged = false
                } else if sniffDiag.interactive && !sniffDiag.staticWAF && interactiveChallengeFallback == nil {
                    let schemeLow = sniffCand.embedURL.scheme?.lowercased() ?? ""
                    let isDead = sniffCand.embedURL.host.map { DeadHostCache.shared.isDead($0) } ?? false
                    if (schemeLow == "http" || schemeLow == "https") && !isDead {
                        interactiveChallengeFallback = sniffCand
                    }
                }
                if let h = sniffCand.embedURL.host {
                    recordResolveDiagnostic(
                        sniffDiag.staticWAF
                            ? "Máy chủ \(h) chặn truy cập tự động (WAF HTTP 403)"
                            : (failedOrChallenged
                                ? "Máy chủ \(h) không kết nối được hoặc yêu cầu xác minh truy cập"
                                : "Không bắt được luồng trực tiếp từ \(h), chuyển sang trình phát Web")
                    )
                }
            }
        } else if !leadEmbed.isIframeOnly {
            // Background prewarm (`allowWebViewSniff == false`) must NOT fabricate `prefersWebView: true`
            // for non-explicit `.needsSniff` candidates (prevents prewarm cache poisoning).
            PendingSniffEmbedCache.shared.store(orderedEmbeds, for: videoSchemeURL)
            return nil
        }

        // Do NOT wrap a dead or static-WAF-blocked embed failure as a "playable" web stream — returning `nil`
        // preserves sibling server failover and CinemaPlayerView's Cloudflare/WAF error banner.
        // For interactive Turnstile/JS challenges (not static WAF blocks), return an uncached `prefersWebView: true`
        // fallback (keeping the recorded auth challenge) so the user can tap and solve Turnstile right in the player.
        if allSniffsSawDeadOrChallenged && !orderedEmbeds.contains(where: { $0.cand.isIframeOnly }) {
            if let challengeCand = interactiveChallengeFallback {
                if let h = challengeCand.embedURL.host?.lowercased(),
                   !WebViewCookieBridge.shouldSkipStaticRegistry(forHost: h),
                   lastAuthChallenge(forHost: h) == nil {
                    recordAuthChallenge(
                        host: h,
                        statusCode: 403,
                        loginURL: nil,
                        message: "Trình phát yêu cầu xác minh truy cập trình duyệt."
                    )
                }
                var challengeWebCandidates = editionWebCandidates
                if challengeWebCandidates.isEmpty {
                    challengeWebCandidates = [makeWebPlayerCandidate(from: challengeCand, index: 0)]
                } else if let idx = challengeWebCandidates.firstIndex(where: { $0.url == challengeCand.embedURL.absoluteString }), idx != 0 {
                    let item = challengeWebCandidates.remove(at: idx)
                    challengeWebCandidates.insert(item, at: 0)
                }
                return VaxResolvedVideoStream(
                    streamURL: challengeCand.embedURL.absoluteString,
                    headers: challengeCand.headers,
                    subtitles: challengeCand.subtitles,
                    mimeType: nil,
                    webCandidates: challengeWebCandidates,
                    prefersWebView: true,
                    skipMarkers: challengeCand.skipMarkers
                )
            }
            return nil
        }

        // Sniffer timed out on a live MSE/iframe embed -> fall back cleanly to inline WebView Player
        let fallbackWebStream = VaxResolvedVideoStream(
            streamURL: leadEmbed.embedURL.absoluteString,
            headers: leadEmbed.headers,
            subtitles: leadEmbed.subtitles,
            mimeType: nil,
            webCandidates: editionWebCandidates,
            prefersWebView: true,
            skipMarkers: leadEmbed.skipMarkers
        )
        clearResolveDiagnostic()
        return fallbackWebStream
    }

    private static func resolveSingleVideoScheme(
        videoSchemeURL: String,
        validateReachability: Bool
    ) async -> SingleResolveOutcome {
        guard let parsed = parseMediaScheme(videoSchemeURL), parsed.kind == "video",
              let script = await VaxJSRuntime.shared.loadScript(from: parsed.scriptURL) else {
            recordResolveDiagnostic("Không tải được script plugin")
            return .failed
        }
        let cachedManifest = await loadCachedManifestJSON(
            script: script,
            scriptURL: parsed.scriptURL,
            key: parsed.key
        )
        let manifestMeta = extractManifestMeta(
            cachedManifest.json,
            overrideBaseURL: cachedManifest.effectiveOverride
        )

        let rawEpRef = parsed.urlOrID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawEpRef.isEmpty else {
            recordResolveDiagnostic("Thiếu đường dẫn tập phim")
            return .failed
        }

        let epPipe = VaxHTTPReqSpec.parsePipeSpec(rawEpRef)
        let epRef = VaxHTTPReqSpec.resolveRelativeURL(epPipe.url, baseOrigin: manifestMeta.origin)
        let lowerRef = epRef.lowercased()

        // Always allow plugin `getStreamLink` / `parseDetailResponse` to attach Referer/Origin/subtitles/inline-M3U8!
        var effectiveEpURL = epRef
        var effectiveEpPipeRaw = rawEpRef
        var effectiveEpHeaders = epPipe.headers
        var directDetailObj: JSONValue? = nil
        var fetchedInitialEmbedHTML: String? = nil
        var effectiveDS = epPipe.dataSend.isEmpty ? parsed.datasend : epPipe.dataSend

        if let fromGetStream = await VaxJSRuntime.shared.invoke(
            script: script,
            fn: "getStreamLink",
            args: [rawEpRef, effectiveDS]
        )?.trimmingCharacters(in: .whitespacesAndNewlines), !fromGetStream.isEmpty {
            if fromGetStream.hasPrefix("{"), let obj = decodeJSONObjectOrArray(fromGetStream), obj.object != nil {
                directDetailObj = obj
            } else if let iframeFromStream = extractIframeSrc(fromHTML: fromGetStream, baseURL: manifestMeta.origin) {
                effectiveEpPipeRaw = iframeFromStream
                effectiveEpURL = iframeFromStream
            } else {
                let p = VaxHTTPReqSpec.parsePipeSpec(fromGetStream)
                let resolved = VaxHTTPReqSpec.resolveRelativeURL(p.url, baseOrigin: manifestMeta.origin)
                if resolved.lowercased().hasPrefix("http://") || resolved.lowercased().hasPrefix("https://") {
                    effectiveEpPipeRaw = fromGetStream
                    effectiveEpURL = resolved
                    effectiveEpHeaders = mergeHeadersCI(effectiveEpHeaders, p.headers)
                    if !p.dataSend.isEmpty { effectiveDS = p.dataSend }
                }
            }
        } else if !(lowerRef.hasPrefix("http://") || lowerRef.hasPrefix("https://")) {
            if let fromGetDetail = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "getUrlDetail",
                args: [rawEpRef, effectiveDS]
            )?.trimmingCharacters(in: .whitespacesAndNewlines), !fromGetDetail.isEmpty {
                if fromGetDetail.hasPrefix("{"), let obj = decodeJSONObjectOrArray(fromGetDetail), obj.object != nil {
                    directDetailObj = obj
                } else if let iframeFromDetail = extractIframeSrc(fromHTML: fromGetDetail, baseURL: manifestMeta.origin) {
                    effectiveEpPipeRaw = iframeFromDetail
                    effectiveEpURL = iframeFromDetail
                } else {
                    let p = VaxHTTPReqSpec.parsePipeSpec(fromGetDetail)
                    effectiveEpPipeRaw = fromGetDetail
                    effectiveEpURL = VaxHTTPReqSpec.resolveRelativeURL(p.url, baseOrigin: manifestMeta.origin)
                    effectiveEpHeaders = mergeHeadersCI(effectiveEpHeaders, p.headers)
                    if !p.dataSend.isEmpty { effectiveDS = p.dataSend }
                }
            }
        }

        let detailObj: JSONValue
        if let directDetailObj {
            detailObj = directDetailObj
        } else {
            let effLower = effectiveEpURL.lowercased()
            let effExt = URL(string: effectiveEpURL)?.pathExtension.lowercased() ?? ""
            let effHostLow = URL(string: effectiveEpURL)?.host?.lowercased() ?? ""
            let isDramafrenHost = effHostLow == "dramafren.org" || effHostLow.hasSuffix(".dramafren.org")
            let isDirectMediaRef = ["m3u8", "mp4", "mkv", "mov", "ts"].contains(effExt)
                && !effLower.contains("stream=")
                && !effLower.contains("url=")
            let isPlayEmbedHost = effHostLow == "playembed.vip" || effHostLow.hasSuffix(".playembed.vip")
            let isKnownEmbedRef = StreamfreeStreamEngine.isStreamfreeURL(effectiveEpURL)
                || AbyssHydraxStreamEngine.extractSlug(from: effectiveEpURL) != nil
                || extractStreamVSMovInfo(from: effectiveEpURL) != nil
                || isStreamCEmbedURL(effectiveEpURL)
                || extractYouTubeVideoID(from: effectiveEpURL) != nil
                || isViCDNURL(effectiveEpURL)
                || isAyamaEmbedURL(effectiveEpURL)
                || isPlayEmbedHost
                || isIframeOnlyEmbedHost(effectiveEpURL)
            let rawInputForDetail: String
            if (effLower.hasPrefix("http://") || effLower.hasPrefix("https://"))
                && !isDirectMediaRef
                && !isKnownEmbedRef
                && !isDramafrenHost
                && !isSyntheticPluginURL(effectiveEpURL)
                && !effLower.contains("api/v1/movie")
                && !effLower.contains("phimapi.com") {
                switch await fetchEmbedPageOrDetectDirectMedia(
                    effectiveEpPipeRaw,
                    referer: manifestMeta.origin,
                    baseOrigin: manifestMeta.origin,
                    manifestHeaders: manifestMeta.headers,
                    headers: effectiveEpHeaders
                ) {
                case .directMedia(let detectedMime):
                    var hdrs = mergeHeadersCI(manifestMeta.headers, effectiveEpHeaders)
                    if headerValueCI("User-Agent", in: hdrs) == nil { hdrs["User-Agent"] = browserUA }
                    if let u = URL(string: effectiveEpURL), let h = u.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: u.scheme?.lowercased() == "http")
                        CloudHTTPAuthRegistry.shared.register(urlPrefix: effectiveEpURL, headers: hdrs)
                    }
                    return .resolved(VaxResolvedVideoStream(
                        streamURL: effectiveEpURL,
                        headers: hdrs,
                        subtitles: [],
                        mimeType: detectedMime
                    ))
                case .text(let htmlText):
                    if !htmlText.isEmpty { fetchedInitialEmbedHTML = htmlText }
                    rawInputForDetail = htmlText.isEmpty ? effectiveEpURL : htmlText
                case .failed:
                    rawInputForDetail = effectiveEpURL
                }
            } else {
                rawInputForDetail = effectiveEpURL
            }

            if let detailOut = await VaxJSRuntime.shared.invoke(
                script: script,
                fn: "parseDetailResponse",
                args: [rawInputForDetail, effectiveEpPipeRaw, effectiveDS]
            ), let decoded = decodeJSONObjectOrArray(detailOut), decoded.object != nil {
                detailObj = decoded
            } else if let html = fetchedInitialEmbedHTML,
                      let extractedDirect = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(html, pageURL: URL(string: effectiveEpURL)),
                      !LiveMangaSourceEngine.isBlockedSentinelStreamURL(extractedDirect.streamURL) {
                var hdrs = mergeHeadersCI(manifestMeta.headers, effectiveEpHeaders)
                if headerValueCI("User-Agent", in: hdrs) == nil { hdrs["User-Agent"] = browserUA }
                if let u = URL(string: extractedDirect.streamURL) {
                    if let h = u.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: u.scheme?.lowercased() == "http")
                    }
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: extractedDirect.streamURL, headers: hdrs)
                    if extractedDirect.streamURL.lowercased().contains(".m3u8") {
                        let preHdrs = hdrs
                        Task.detached(priority: .utility) {
                            await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: preHdrs)
                        }
                    }
                }
                let subs = extractedDirect.subtitles.map { VaxSubtitleTrack(url: $0.url, lang: "vi", label: $0.label, inlineContent: nil) }
                return .resolved(VaxResolvedVideoStream(
                    streamURL: extractedDirect.streamURL,
                    headers: hdrs,
                    subtitles: subs,
                    mimeType: extractedDirect.streamURL.lowercased().contains(".m3u8") ? "application/vnd.apple.mpegurl" : nil
                ))
            } else if let html = fetchedInitialEmbedHTML,
                      let unwrappedIframe = extractIframeSrc(fromHTML: html, baseURL: effectiveEpURL) {
                var hdrs = mergeHeadersCI(manifestMeta.headers, effectiveEpHeaders)
                var noCustomJS: String? = nil
                sanitizeThirdPartyEmbedTransition(
                    newURL: unwrappedIframe,
                    pluginOrigin: manifestMeta.origin,
                    previousURL: effectiveEpURL,
                    headers: &hdrs,
                    customJS: &noCustomJS,
                    isAutomaticIframeTransition: true
                )
                if let knownDirect = await resolveKnownEmbedHostIfMatched(unwrappedIframe, headers: hdrs, subtitles: []) {
                    return .resolved(knownDirect)
                }
                if let embedURL = URL(string: unwrappedIframe) {
                    let cand = DeferredSniffCandidate(
                        embedURL: embedURL,
                        headers: hdrs,
                        customJS: nil,
                        subtitles: [],
                        mimeType: nil,
                        isIframeOnly: isIframeOnlyEmbedHost(unwrappedIframe),
                        baseOrigin: manifestMeta.origin
                    )
                    return cand.isIframeOnly ? .iframeWebOnly(cand) : .needsSniff(cand)
                }
                return .failed
            } else if isKnownEmbedRef {
                var hdrs = mergeHeadersCI(manifestMeta.headers, effectiveEpHeaders)
                var noCustomJS: String? = nil
                let hasExplicitRefOrOrigin = headerValueCI("Referer", in: effectiveEpHeaders) != nil
                    || headerValueCI("Origin", in: effectiveEpHeaders) != nil
                let hasExplicitEpCookie = headerValueCI("Cookie", in: effectiveEpHeaders) != nil
                sanitizeThirdPartyEmbedTransition(
                    newURL: effectiveEpURL,
                    pluginOrigin: manifestMeta.origin,
                    previousURL: manifestMeta.origin,
                    headers: &hdrs,
                    customJS: &noCustomJS,
                    isAutomaticIframeTransition: !hasExplicitRefOrOrigin,
                    hasExplicitCookie: hasExplicitEpCookie
                )
                if let knownDirect = await resolveKnownEmbedHostIfMatched(effectiveEpURL, headers: hdrs, subtitles: []) {
                    return .resolved(knownDirect)
                }
                let iframeOnly = isIframeOnlyEmbedHost(effectiveEpURL)
                if (iframeOnly || isPlayEmbedHost), let embedURL = URL(string: effectiveEpURL) {
                    let cand = DeferredSniffCandidate(
                        embedURL: embedURL,
                        headers: hdrs,
                        customJS: nil,
                        subtitles: [],
                        mimeType: nil,
                        isIframeOnly: iframeOnly,
                        baseOrigin: manifestMeta.origin
                    )
                    return iframeOnly ? .iframeWebOnly(cand) : .needsSniff(cand)
                }
                return .failed
            } else if isDirectMediaRef && !LiveMangaSourceEngine.isBlockedSentinelStreamURL(effectiveEpURL) {
                // Plugin doesn't define `parseDetailResponse` for direct media URLs -> fall back cleanly
                var hdrs = mergeHeadersCI(manifestMeta.headers, epPipe.headers)
                if headerValueCI("User-Agent", in: hdrs) == nil { hdrs["User-Agent"] = browserUA }
                if let u = URL(string: effectiveEpURL), let h = u.host {
                    if DeadHostCache.shared.isDead(h) {
                        recordResolveDiagnostic("Máy chủ \(h) tạm không phản hồi")
                        return .failed
                    }
                    if validateReachability {
                        let check = await quickValidateMediaStream(urlStr: effectiveEpURL, headers: hdrs)
                        if !check.ok {
                            recordResolveDiagnostic("Luồng \(h) lỗi HTTP \(check.statusCode ?? 0)")
                            return .failed
                        }
                    }
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: hdrs, allowHTTP: u.scheme?.lowercased() == "http")
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: effectiveEpURL, headers: hdrs)
                }
                return .resolved(VaxResolvedVideoStream(streamURL: effectiveEpURL, headers: hdrs, subtitles: []))
            } else {
                if let jsErr = VaxJSRuntime.shared.lastException(for: script), !jsErr.isEmpty {
                    recordResolveDiagnostic("Lỗi JS: \(jsErr)")
                } else {
                    recordResolveDiagnostic("Plugin không trả về dữ liệu luồng")
                }
                return .failed
            }
        }

        let rawURLField = detailObj["url"]?.string ?? detailObj["streamUrl"]?.string
        let fallbackLinkField = detailObj["link"]?.string ?? detailObj["embed"]?.string
        var streamURL = (rawURLField ?? fallbackLinkField ?? "")
            .replacingOccurrences(of: "\\/", with: "/")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        var isEmbed = detailObj["isEmbed"]?.bool ?? false
        var explicitMime = detailObj["mimeType"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines)
        var cleanHeaders: [String: String] = mergeHeadersCI(manifestMeta.headers, epPipe.headers)
        let epPipeHasCookie = headerValueCI("Cookie", in: epPipe.headers) != nil
        var detailProvidedCookie = false
        var wantsSniff = (detailObj["sniffer"]?.bool == true) || (detailObj["sniffer"]?.string?.lowercased() == "true")
        var customJS: String? = detailObj["customJs"]?.string ?? detailObj["custom_js"]?.string
        var skipMarkers: SourceSkipMarkerSpan? = SourceSkipMarkerParser.parse(fromJSONValue: detailObj)

        if let rawHdrs = detailObj["headers"]?.object {
            var overrideHdrs: [String: String] = [:]
            for (k, v) in rawHdrs {
                let lk = k.lowercased()
                if lk == "sniffer" {
                    if v.bool == true || v.string?.lowercased() == "true" { wantsSniff = true }
                    continue
                }
                if lk == "custom-js" {
                    if let s = v.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { customJS = s }
                    continue
                }
                if VaxHTTPReqSpec.isVaxPseudoHeader(lk) {
                    continue
                }
                if let s = v.stringified, !s.isEmpty {
                    if lk == "cookie" { detailProvidedCookie = true }
                    overrideHdrs[k] = s
                }
            }
            cleanHeaders = mergeHeadersCI(cleanHeaders, overrideHdrs)
        }
        for key in Array(cleanHeaders.keys) where VaxHTTPReqSpec.isVaxPseudoHeader(key) {
            cleanHeaders.removeValue(forKey: key)
        }
        if headerValueCI("User-Agent", in: cleanHeaders) == nil {
            cleanHeaders["User-Agent"] = browserUA
        }

        var subtitles = extractSubtitles(from: detailObj, headers: cleanHeaders)

        // Unwrap `<iframe src>` if returned directly in `streamURL`, `detailObj["html"]`/`data`, or initial HTML when `parseDetailResponse` echoed `effectiveEpURL`
        var unwrappedAutomaticDetailIframe = false
        if streamURL.range(of: "<iframe", options: .caseInsensitive) != nil,
           let iframeURL = extractIframeSrc(fromHTML: streamURL, baseURL: manifestMeta.origin ?? effectiveEpURL) {
            streamURL = iframeURL
            isEmbed = true
        } else if streamURL.isEmpty,
                  let inlineHTML = detailObj["html"]?.string ?? detailObj["data"]?.string,
                  let iframeURL = extractIframeSrc(fromHTML: inlineHTML, baseURL: manifestMeta.origin ?? effectiveEpURL) {
            streamURL = iframeURL
            isEmbed = true
        } else if (streamURL.isEmpty || streamURL == effectiveEpURL),
                  let html = fetchedInitialEmbedHTML,
                  let iframeURL = extractIframeSrc(fromHTML: html, baseURL: effectiveEpURL) {
            streamURL = iframeURL
            isEmbed = true
            unwrappedAutomaticDetailIframe = true
        }

        func handleDualTrackDash(_ urlStr: String) -> VaxResolvedVideoStream? {
            guard urlStr.lowercased().contains("vax.local/hls/master") else { return nil }
            let localInfo = VaxHTTPReqSpec.unwrapVaxLocal(urlStr)
            guard localInfo.isDashHLS,
                  let vStr = localInfo.dashParams["v"], let vURL = URL(string: vStr),
                  let aStr = localInfo.dashParams["a"], let aURL = URL(string: aStr) else { return nil }
            let dur = Double(localInfo.dashParams["d"] ?? "") ?? 1440.0
            let vSz = Int64(localInfo.dashParams["vsz"] ?? "")
            let aSz = Int64(localInfo.dashParams["asz"] ?? "")
            let isWebM = vStr.lowercased().contains("mime=video%2fwebm") || vStr.lowercased().contains("mime=video/webm")
            if !isWebM,
               let inlineMaster = MeineHLSResourceLoader.shared.registerFMP4DualTrackHLS(
                   videoURL: vURL,
                   audioURL: aURL,
                   videoInitRange: localInfo.dashParams["vinit"],
                   videoSize: vSz,
                   audioInitRange: localInfo.dashParams["ainit"],
                   audioSize: aSz,
                   durationSeconds: dur,
                   headers: cleanHeaders
               ) {
                return VaxResolvedVideoStream(
                    streamURL: inlineMaster.absoluteString,
                    headers: cleanHeaders,
                    subtitles: subtitles,
                    mimeType: "application/vnd.apple.mpegurl",
                    skipMarkers: skipMarkers
                )
            }
            return VaxResolvedVideoStream(
                streamURL: vStr,
                headers: cleanHeaders,
                subtitles: subtitles,
                mimeType: explicitMime,
                skipMarkers: skipMarkers
            )
        }

        if let dashRes = handleDualTrackDash(streamURL) {
            return .resolved(dashRes)
        }

        // Unwrap inline pipe headers & `vax.local/fetch` / `vax.local/p` / `vax.local/proxy` on returned `streamURL`
        if !streamURL.isEmpty {
            let streamPipe = VaxHTTPReqSpec.parsePipeSpec(streamURL)
            streamURL = streamPipe.url
            if headerValueCI("Cookie", in: streamPipe.headers) != nil {
                detailProvidedCookie = true
            }
            cleanHeaders = mergeHeadersCI(cleanHeaders, streamPipe.headers)
        }

        // Handle inline M3U8 payload via in-process `MeineHLSResourceLoader` (zero socket, PiP-safe!)
        if let m3u8Content = detailObj["m3u8Content"]?.string,
           m3u8Content.contains("#EXTM3U") {
            if skipMarkers == nil {
                skipMarkers = SourceSkipMarkerParser.parseHLSDateRanges(m3u8Content)
            }
            let baseCandidate = (detailObj["baseUrl"]?.string ?? streamURL).trimmingCharacters(in: .whitespacesAndNewlines)
            let baseURL = URL(string: baseCandidate) ?? URL(string: effectiveEpURL)
            if let inlineURL = MeineHLSResourceLoader.shared.registerInlinePlaylist(
                m3u8Content,
                baseURL: baseURL,
                headers: cleanHeaders
            ) {
                return .resolved(VaxResolvedVideoStream(
                    streamURL: inlineURL.absoluteString,
                    headers: cleanHeaders,
                    subtitles: subtitles,
                    mimeType: "application/vnd.apple.mpegurl",
                    skipMarkers: skipMarkers
                ))
            }
        }

        if let unwrapped = extractURLFromBase64DataHTML(streamURL) {
            streamURL = unwrapped
        }

        guard !streamURL.isEmpty,
              !LiveMangaSourceEngine.isBlockedSentinelStreamURL(streamURL) else {
            recordResolveDiagnostic("Plugin trả về luồng rỗng hoặc link báo lỗi")
            return .failed
        }

        let sameBareAsEp: Bool = {
            guard let sBare = normalizedBareHost(streamURL), let eBare = normalizedBareHost(effectiveEpURL) else { return false }
            return sBare == eBare
        }()
        var hasExplicitCookieForStream = unwrappedAutomaticDetailIframe
            ? ((detailProvidedCookie || epPipeHasCookie) && sameBareAsEp)
            : (detailProvidedCookie || (epPipeHasCookie && sameBareAsEp))
        sanitizeThirdPartyEmbedTransition(
            newURL: streamURL,
            pluginOrigin: manifestMeta.origin,
            previousURL: effectiveEpURL,
            headers: &cleanHeaders,
            customJS: &customJS,
            isAutomaticIframeTransition: unwrappedAutomaticDetailIframe,
            hasExplicitCookie: hasExplicitCookieForStream
        )

        if let h = URL(string: streamURL)?.host, DeadHostCache.shared.isDead(h) {
            recordResolveDiagnostic("Máy chủ \(h) tạm không phản hồi")
            return .failed
        }

        // Intercept known native embed extractors (Abyss/Hydrax direct, StreamVSMov, StreamC, YouTube) BEFORE `parseEmbedResponse` or WebView!
        var lastCheckedKnownURL: String? = streamURL
        if let knownRes = await resolveKnownEmbedHostIfMatched(
            streamURL,
            headers: cleanHeaders,
            subtitles: subtitles,
            skipMarkers: skipMarkers
        ) {
            return .resolved(knownRes)
        }

        // Multi-hop intermediate HTML/AJAX player page resolution (up to 4 hops, supporting `datasend`, `postBody`, `method`,
        // AND unwrapping `<iframe src>` from `player.php` / `dox_ajax_player` / `/ajax/` even when `customJS != nil`!).
        let hasParseEmbedFn = script.contains("parseEmbedResponse")
        var currentDatasend = Self.extractDatasendString(from: detailObj) ?? effectiveDS
        var currentPostBody = Self.extractPostBodyString(from: detailObj)
        var currentMethod = detailObj["method"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        var verifiedDirectMedia = false
        let pluginBareHost = normalizedBareHost(manifestMeta.origin)
        var lastFetchedHTML: (url: String, html: String)? = fetchedInitialEmbedHTML.map { (effectiveEpURL, $0) }

        for hopIndex in 0..<4 {
            if isIframeOnlyEmbedHost(streamURL) { break }
            let streamLow = streamURL.lowercased()
            let streamExt = URL(string: streamURL)?.pathExtension.lowercased() ?? ""
            let looksMediaExt = ["m3u8", "mp4", "mkv", "mov", "ts"].contains(streamExt)
            let hasPost = (currentPostBody?.isEmpty == false) || currentMethod == "POST"
            let streamBareHost = normalizedBareHost(streamURL)
            let isSameOriginAsPlugin: Bool = {
                guard let pluginBareHost, let streamBareHost else { return false }
                return streamBareHost == pluginBareHost
                    || streamBareHost.hasSuffix("." + pluginBareHost)
                    || pluginBareHost.hasSuffix("." + streamBareHost)
            }()
            let isAjaxOrPlayerWrapper = streamLow.contains("player.php")
                || streamLow.contains("dox_ajax_player")
                || streamLow.contains("/ajax/")
                || streamLow.contains("embed.php")
                || (isSameOriginAsPlugin && !looksMediaExt && isEmbed && hopIndex == 0)

            let shouldHop: Bool = {
                if hasPost { return true }
                if looksMediaExt { return false }
                if isAjaxOrPlayerWrapper { return true }
                if !hasParseEmbedFn { return false }
                if wantsSniff || customJS != nil { return false }
                return true
            }()
            guard shouldHop else { break }

            let hopMethod = hasPost ? (currentMethod?.isEmpty == false ? currentMethod! : "POST") : "GET"
            let embedHTML: String
            if !hasPost,
               let cached = lastFetchedHTML,
               !cached.html.isEmpty,
               cached.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
                == streamURL.trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased() {
                embedHTML = cached.html
            } else {
                switch await fetchEmbedPageOrDetectDirectMedia(
                    streamURL,
                    referer: manifestMeta.origin,
                    baseOrigin: manifestMeta.origin,
                    manifestHeaders: manifestMeta.headers,
                    headers: cleanHeaders,
                    method: hopMethod,
                    body: currentPostBody
                ) {
                case .directMedia(let detectedMime):
                    verifiedDirectMedia = true
                    if explicitMime == nil || explicitMime?.isEmpty == true {
                        explicitMime = detectedMime
                    }
                    embedHTML = ""
                case .text(let htmlText):
                    embedHTML = htmlText
                    if !htmlText.isEmpty && !hasPost {
                        lastFetchedHTML = (streamURL, htmlText)
                    }
                case .failed:
                    embedHTML = ""
                }
            }
            if verifiedDirectMedia { break }

            var embedJSON: JSONValue? = nil
            if hasParseEmbedFn,
               let embedOut = await VaxJSRuntime.shared.invoke(
                   script: script,
                   fn: "parseEmbedResponse",
                   args: [embedHTML, streamURL, currentDatasend]
               ) {
                embedJSON = decodeJSONObjectOrArray(embedOut)
            }

            var embedProvidedCustomJS = false
            var embedProvidedCookie = false
            if let embedJSON {
                if skipMarkers == nil {
                    skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: embedJSON)
                }
                if let eh = embedJSON["headers"]?.object {
                    var overrideHdrs: [String: String] = [:]
                    for (k, v) in eh {
                        let lk = k.lowercased()
                        if lk == "sniffer" {
                            if v.bool == true || v.string?.lowercased() == "true" { wantsSniff = true }
                            continue
                        }
                        if lk == "custom-js" {
                            if let s = v.string, !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                customJS = s
                                embedProvidedCustomJS = true
                            }
                            continue
                        }
                        if let s = v.stringified, !s.isEmpty {
                            if lk == "cookie" { embedProvidedCookie = true }
                            overrideHdrs[k] = s
                        }
                    }
                    cleanHeaders = mergeHeadersCI(cleanHeaders, overrideHdrs)
                }
                if let em = embedJSON["mimeType"]?.string, !em.isEmpty { explicitMime = em }
                let moreSubs = extractSubtitles(from: embedJSON, headers: cleanHeaders)
                if !moreSubs.isEmpty { subtitles = moreSubs }
                if let m3u8 = embedJSON["m3u8Content"]?.string, m3u8.contains("#EXTM3U") {
                    if skipMarkers == nil {
                        skipMarkers = SourceSkipMarkerParser.parseHLSDateRanges(m3u8)
                    }
                    let baseU = URL(string: embedJSON["baseUrl"]?.string ?? streamURL)
                    if let inlineURL = MeineHLSResourceLoader.shared.registerInlinePlaylist(m3u8, baseURL: baseU, headers: cleanHeaders) {
                        return .resolved(VaxResolvedVideoStream(
                            streamURL: inlineURL.absoluteString,
                            headers: cleanHeaders,
                            subtitles: subtitles,
                            mimeType: "application/vnd.apple.mpegurl",
                            skipMarkers: skipMarkers
                        ))
                    }
                }
            }

            let nextDatasend = embedJSON.flatMap { Self.extractDatasendString(from: $0) }
            let nextPostBody = embedJSON.flatMap { Self.extractPostBodyString(from: $0) }
            let nextMethod = embedJSON?["method"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            if let nextDatasend { currentDatasend = nextDatasend }
            currentPostBody = nextPostBody
            currentMethod = nextMethod

            var nextRaw: String? = (embedJSON?["url"]?.string ?? embedJSON?["streamUrl"]?.string)?
                .replacingOccurrences(of: "\\/", with: "/")
                .trimmingCharacters(in: .whitespacesAndNewlines)

            var unwrappedAutomaticHopIframe = false
            if let candRaw = nextRaw, candRaw.range(of: "<iframe", options: .caseInsensitive) != nil,
               let unwrappedIframe = extractIframeSrc(fromHTML: candRaw, baseURL: streamURL) {
                nextRaw = unwrappedIframe
                unwrappedAutomaticHopIframe = !embedProvidedCustomJS
            }

            // Even when `plugin.hasCustomJS` is true, if `player.php` / `dox_ajax_player` / `/ajax/` HTML contains `<iframe src="...">`
            // (and `parseEmbedResponse` was absent, returned empty/sentinel, or echoed the wrapper URL), unwrap `<iframe src>`!
            if (nextRaw == nil || nextRaw?.isEmpty == true || nextRaw == streamURL || LiveMangaSourceEngine.isBlockedSentinelStreamURL(nextRaw ?? "")),
               !embedHTML.isEmpty {
                if let unwrappedIframe = extractIframeSrc(fromHTML: embedHTML, baseURL: streamURL) {
                    nextRaw = unwrappedIframe
                    unwrappedAutomaticHopIframe = true
                } else if embedHTML.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("{"),
                          let ajaxObj = decodeJSONObjectOrArray(embedHTML) {
                    if skipMarkers == nil {
                        skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: ajaxObj)
                    }
                    let ajaxSubs = extractSubtitles(from: ajaxObj, headers: cleanHeaders)
                    if !ajaxSubs.isEmpty { subtitles = ajaxSubs }
                    let rawAjaxTarget = (ajaxObj["url"]?.string ?? ajaxObj["link"]?.string)
                        ?? (ajaxObj["embed"]?.string ?? ajaxObj["data"]?.string)
                    if let rawAjaxTarget {
                        if let iframeInJSON = extractIframeSrc(fromHTML: rawAjaxTarget, baseURL: streamURL) {
                            nextRaw = iframeInJSON
                            unwrappedAutomaticHopIframe = true
                        } else {
                            let cleanedAjax = rawAjaxTarget
                                .replacingOccurrences(of: "\\/", with: "/")
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if cleanedAjax.lowercased().hasPrefix("http://") || cleanedAjax.lowercased().hasPrefix("https://") {
                                nextRaw = cleanedAjax
                            }
                        }
                    }
                }
            }

            guard let resolvedNextRaw = nextRaw, !resolvedNextRaw.isEmpty else {
                break
            }
            if let dashRes = handleDualTrackDash(resolvedNextRaw) {
                return .resolved(dashRes)
            }
            let nextPipe = VaxHTTPReqSpec.parsePipeSpec(resolvedNextRaw)
            var candidateNextURL = nextPipe.url
            if let unwrapped = extractURLFromBase64DataHTML(candidateNextURL) {
                candidateNextURL = unwrapped
            }
            // Guard against ANY `parseEmbedResponse` catch/fallback block overwriting a valid embed URL with `blankvd.mp4`!
            if LiveMangaSourceEngine.isBlockedSentinelStreamURL(candidateNextURL) {
                break
            }

            let prevURL = streamURL
            streamURL = candidateNextURL
            if headerValueCI("Cookie", in: nextPipe.headers) != nil {
                embedProvidedCookie = true
            }
            cleanHeaders = mergeHeadersCI(cleanHeaders, nextPipe.headers)
            if !nextPipe.dataSend.isEmpty {
                currentDatasend = nextPipe.dataSend
            }
            if let explicitEmbedFlag = embedJSON?["isEmbed"]?.bool {
                isEmbed = explicitEmbedFlag
            } else if streamURL != prevURL && isIframeOnlyEmbedHost(streamURL) {
                isEmbed = true
            }

            let isAutoHopIframe = unwrappedAutomaticHopIframe && !embedProvidedCustomJS
            let sameBareAsPrev: Bool = {
                guard let pBare = normalizedBareHost(prevURL), let nBare = normalizedBareHost(streamURL) else { return false }
                return pBare == nBare
            }()
            if !sameBareAsPrev {
                hasExplicitCookieForStream = isAutoHopIframe ? false : embedProvidedCookie
            } else if embedProvidedCookie {
                hasExplicitCookieForStream = true
            }
            sanitizeThirdPartyEmbedTransition(
                newURL: streamURL,
                pluginOrigin: manifestMeta.origin,
                previousURL: prevURL,
                headers: &cleanHeaders,
                customJS: &customJS,
                isAutomaticIframeTransition: isAutoHopIframe,
                hasExplicitCookie: hasExplicitCookieForStream
            )

            if streamURL != lastCheckedKnownURL {
                lastCheckedKnownURL = streamURL
                if let knownRes = await resolveKnownEmbedHostIfMatched(
                    streamURL,
                    headers: cleanHeaders,
                    subtitles: subtitles,
                    skipMarkers: skipMarkers
                ) {
                    return .resolved(knownRes)
                }
            }

            if isIframeOnlyEmbedHost(streamURL) {
                isEmbed = true
                break
            }

            let nextHasPost = (currentPostBody?.isEmpty == false) || currentMethod == "POST"
            let nextExt = URL(string: streamURL)?.pathExtension.lowercased() ?? ""
            let nextLooksMediaExt = ["m3u8", "mp4", "mkv", "mov", "ts"].contains(nextExt)
            if nextLooksMediaExt && !nextHasPost {
                break
            }
            if streamURL == prevURL && !nextHasPost && nextDatasend == nil {
                break
            }
            if !isEmbed && !nextHasPost && nextDatasend == nil && hopIndex >= 1 {
                break
            }
        }

        // Re-check sentinel error videos AFTER `parseEmbedResponse` too (prevents `blankvd.mp4` 30s error clips!)
        guard !streamURL.isEmpty,
              !LiveMangaSourceEngine.isBlockedSentinelStreamURL(streamURL) else {
            recordResolveDiagnostic("Luồng giải mã trả về video lỗi")
            return .failed
        }

        sanitizeThirdPartyEmbedTransition(
            newURL: streamURL,
            pluginOrigin: manifestMeta.origin,
            previousURL: effectiveEpURL,
            headers: &cleanHeaders,
            customJS: &customJS,
            isAutomaticIframeTransition: false,
            hasExplicitCookie: hasExplicitCookieForStream
        )

        if streamURL != lastCheckedKnownURL {
            lastCheckedKnownURL = streamURL
            if let knownRes = await resolveKnownEmbedHostIfMatched(
                streamURL,
                headers: cleanHeaders,
                subtitles: subtitles,
                skipMarkers: skipMarkers
            ) {
                return .resolved(knownRes)
            }
        }

        if let u = URL(string: streamURL), let host = u.host, !cleanHeaders.isEmpty {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: cleanHeaders, allowHTTP: u.scheme?.lowercased() == "http")
            CloudHTTPAuthRegistry.shared.register(urlPrefix: streamURL, headers: cleanHeaders)
        }

        func normalizedURLKey(_ raw: String) -> String {
            raw.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "/")).lowercased()
        }
        func cachedHTMLForStream(_ targetURL: String) -> String? {
            if let cached = lastFetchedHTML, !cached.html.isEmpty,
               normalizedURLKey(cached.url) == normalizedURLKey(targetURL) {
                return cached.html
            }
            if let initial = fetchedInitialEmbedHTML, !initial.isEmpty,
               normalizedURLKey(effectiveEpURL) == normalizedURLKey(targetURL) {
                return initial
            }
            return nil
        }

        // 0ms in-memory extraction BEFORE issuing any second HTTP fetch when HTML for `streamURL` is already in memory!
        if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(streamURL),
           let inMemHTML = cachedHTMLForStream(streamURL),
           let extracted = UniversalNativeStreamDecryptor.extractPlayableStreamFromHTML(inMemHTML, pageURL: URL(string: streamURL)),
           !LiveMangaSourceEngine.isBlockedSentinelStreamURL(extracted.streamURL) {
            var mergedSubs = subtitles
            for sub in extracted.subtitles where !sub.url.isEmpty {
                if !mergedSubs.contains(where: { $0.url == sub.url }) {
                    mergedSubs.append(VaxSubtitleTrack(url: sub.url, lang: "vi", label: sub.label, inlineContent: nil))
                }
            }
            if let u = URL(string: extracted.streamURL) {
                if let h = u.host {
                    CloudHTTPAuthRegistry.shared.register(host: h, headers: cleanHeaders, allowHTTP: u.scheme?.lowercased() == "http")
                }
                CloudHTTPAuthRegistry.shared.register(urlPrefix: extracted.streamURL, headers: cleanHeaders)
                if extracted.streamURL.lowercased().contains(".m3u8") {
                    let preHdrs = cleanHeaders
                    Task.detached(priority: .utility) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: preHdrs)
                    }
                }
            }
            return .resolved(VaxResolvedVideoStream(
                streamURL: extracted.streamURL,
                headers: cleanHeaders,
                subtitles: mergedSubs,
                mimeType: extracted.streamURL.lowercased().contains(".m3u8") ? "application/vnd.apple.mpegurl" : explicitMime,
                skipMarkers: skipMarkers
            ))
        }

        // Fast-path: iframe-only embed hosts skip `VaxWebViewMediaSniffer`!
        if isIframeOnlyEmbedHost(streamURL), let embedURL = URL(string: streamURL) {
            return .iframeWebOnly(DeferredSniffCandidate(
                embedURL: embedURL,
                headers: cleanHeaders,
                customJS: nil,
                subtitles: subtitles,
                mimeType: nil,
                isIframeOnly: true,
                baseOrigin: manifestMeta.origin,
                skipMarkers: skipMarkers,
                prefetchedHTML: cachedHTMLForStream(streamURL)
            ))
        }

        let finalLow = streamURL.lowercased()
        let hasURLMediaExt = (URL(string: streamURL).map {
            HLSAdCleaner.isHLSURL($0) || AbyssHydraxStreamEngine.isAbyssScheme($0) || MeineHLSResourceLoader.isCustomHLSScheme($0)
        } ?? false)
            || finalLow.contains(".mp4") || finalLow.contains(".mkv") || finalLow.contains(".mov")
        let mimeLow = (explicitMime ?? "").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let hasExplicitMediaMime = !isEmbed && !wantsSniff
            && (mimeLow.hasPrefix("video/") || mimeLow.contains("mpegurl") || mimeLow.hasPrefix("audio/"))
        let hasMediaHint = verifiedDirectMedia || hasURLMediaExt || hasExplicitMediaMime
        // Never force a verified direct media URL into WKWebView just because a plugin attached default `Custom-Js`!
        let needsSniff = isEmbed || wantsSniff || (customJS != nil && !hasMediaHint)

        if needsSniff || !hasMediaHint {
            var attemptedNativeUnwrap = false
            // Run fast native `UniversalNativeStreamDecryptor` FIRST, demoting slower `LiveMangaSourceEngine.resolveAnimeEpisodeStream` behind it!
            if customJS == nil && !wantsSniff {
                if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(streamURL) {
                    attemptedNativeUnwrap = true
                    if let unwrapped = await UniversalNativeStreamDecryptor.shared.unwrapEmbedURL(streamURL, headers: cleanHeaders, skipKnownHostCheck: streamURL == lastCheckedKnownURL),
                       !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.streamURL) {
                        let mergedHdrs = mergeHeadersCI(cleanHeaders, unwrapped.headers)
                        var mergedSubs = subtitles
                        for sub in unwrapped.subtitles where !sub.url.isEmpty {
                            if !mergedSubs.contains(where: { $0.url == sub.url }) {
                                mergedSubs.append(VaxSubtitleTrack(url: sub.url, lang: "vi", label: sub.label, inlineContent: nil))
                            }
                        }
                        if let u = URL(string: unwrapped.streamURL), let h = u.host {
                            CloudHTTPAuthRegistry.shared.register(host: h, headers: mergedHdrs, allowHTTP: u.scheme?.lowercased() == "http")
                            CloudHTTPAuthRegistry.shared.register(urlPrefix: unwrapped.streamURL, headers: mergedHdrs)
                        }
                        return .resolved(VaxResolvedVideoStream(
                            streamURL: unwrapped.streamURL,
                            headers: mergedHdrs,
                            subtitles: mergedSubs,
                            mimeType: unwrapped.mimeType ?? explicitMime,
                            skipMarkers: skipMarkers
                        ))
                    }
                }
                if !attemptedNativeUnwrap,
                   let sniffed = await LiveMangaSourceEngine.resolveAnimeEpisodeStream(detailSchemeURL: streamURL, initialHeaders: cleanHeaders, skipKnownHostCheck: streamURL == lastCheckedKnownURL),
                   !LiveMangaSourceEngine.isBlockedSentinelStreamURL(sniffed.streamURL) {
                    let mergedHdrs = mergeHeadersCI(cleanHeaders, sniffed.headers)
                    if let knownRes = await resolveKnownEmbedHostIfMatched(
                        sniffed.streamURL,
                        headers: mergedHdrs,
                        subtitles: subtitles,
                        skipMarkers: skipMarkers
                    ) {
                        return .resolved(knownRes)
                    }
                    if isIframeOnlyEmbedHost(sniffed.streamURL), let embedURL = URL(string: sniffed.streamURL) {
                        var iframeHdrs = mergedHdrs
                        var noCustom: String? = nil
                        sanitizeThirdPartyEmbedTransition(
                            newURL: sniffed.streamURL,
                            pluginOrigin: manifestMeta.origin,
                            previousURL: streamURL,
                            headers: &iframeHdrs,
                            customJS: &noCustom,
                            isAutomaticIframeTransition: true
                        )
                        return .iframeWebOnly(DeferredSniffCandidate(
                            embedURL: embedURL,
                            headers: iframeHdrs,
                            customJS: nil,
                            subtitles: subtitles,
                            mimeType: nil,
                            isIframeOnly: true,
                            baseOrigin: manifestMeta.origin,
                            skipMarkers: skipMarkers
                        ))
                    }
                    if let u = URL(string: sniffed.streamURL), let h = u.host {
                        CloudHTTPAuthRegistry.shared.register(host: h, headers: mergedHdrs, allowHTTP: u.scheme?.lowercased() == "http")
                        CloudHTTPAuthRegistry.shared.register(urlPrefix: sniffed.streamURL, headers: mergedHdrs)
                    }
                    return .resolved(VaxResolvedVideoStream(
                        streamURL: sniffed.streamURL,
                        headers: mergedHdrs,
                        subtitles: subtitles,
                        mimeType: explicitMime,
                        skipMarkers: skipMarkers
                    ))
                }
            }
            if needsSniff {
                guard let embedURL = URL(string: streamURL) else { return .failed }
                let cand = DeferredSniffCandidate(
                    embedURL: embedURL,
                    headers: cleanHeaders,
                    customJS: customJS,
                    subtitles: subtitles,
                    mimeType: explicitMime,
                    isIframeOnly: isIframeOnlyEmbedHost(streamURL),
                    baseOrigin: manifestMeta.origin,
                    skipMarkers: skipMarkers,
                    prefetchedHTML: cachedHTMLForStream(streamURL),
                    alreadyAttemptedNativeUnwrap: attemptedNativeUnwrap
                )
                return cand.isIframeOnly ? .iframeWebOnly(cand) : .needsSniff(cand)
            }
            // Extensionless non-embed URL: validate media vs HTML player page (escalating HTML pages to WKWebView sniffer!)
            let probe = await quickValidateMediaStream(
                urlStr: streamURL,
                headers: cleanHeaders,
                allowPoisonDeadHost: validateReachability
            )
            if probe.isHTMLPage, let embedURL = URL(string: streamURL) {
                let cand = DeferredSniffCandidate(
                    embedURL: embedURL,
                    headers: cleanHeaders,
                    customJS: customJS,
                    subtitles: subtitles,
                    mimeType: nil,
                    isIframeOnly: isIframeOnlyEmbedHost(streamURL),
                    baseOrigin: manifestMeta.origin,
                    skipMarkers: skipMarkers,
                    prefetchedHTML: cachedHTMLForStream(streamURL),
                    alreadyAttemptedNativeUnwrap: attemptedNativeUnwrap
                )
                return cand.isIframeOnly ? .iframeWebOnly(cand) : .needsSniff(cand)
            }
            if !probe.ok {
                let host = URL(string: streamURL)?.host ?? "nguồn"
                recordResolveDiagnostic("Luồng \(host) lỗi \(probe.statusCode.map { "HTTP \($0)" } ?? "kết nối")")
                return .failed
            }
            if explicitMime == nil || explicitMime?.isEmpty == true {
                explicitMime = probe.detectedMime
            }
        } else if validateReachability && !verifiedDirectMedia {
            let probe = await quickValidateMediaStream(
                urlStr: streamURL,
                headers: cleanHeaders,
                allowPoisonDeadHost: true
            )
            if probe.isHTMLPage, let embedURL = URL(string: streamURL) {
                let cand = DeferredSniffCandidate(
                    embedURL: embedURL,
                    headers: cleanHeaders,
                    customJS: customJS,
                    subtitles: subtitles,
                    mimeType: nil,
                    isIframeOnly: isIframeOnlyEmbedHost(streamURL),
                    baseOrigin: manifestMeta.origin,
                    skipMarkers: skipMarkers,
                    prefetchedHTML: cachedHTMLForStream(streamURL)
                )
                return cand.isIframeOnly ? .iframeWebOnly(cand) : .needsSniff(cand)
            }
            if !probe.ok {
                let host = URL(string: streamURL)?.host ?? "nguồn"
                recordResolveDiagnostic("Luồng \(host) lỗi \(probe.statusCode.map { "HTTP \($0)" } ?? "kết nối")")
                return .failed
            }
            if explicitMime == nil || explicitMime?.isEmpty == true {
                explicitMime = probe.detectedMime
            }
        }

        return .resolved(VaxResolvedVideoStream(
            streamURL: streamURL,
            headers: cleanHeaders,
            subtitles: subtitles,
            mimeType: explicitMime,
            skipMarkers: skipMarkers
        ))
    }

    static func extractDatasendString(from obj: JSONValue) -> String? {
        guard let raw = obj["datasend"] ?? obj["dataSend"] else { return nil }
        switch raw {
        case .null:
            return nil
        case .string(let s):
            return s.isEmpty ? nil : s
        case .number, .bool:
            return raw.stringified
        case .array, .object:
            guard let data = try? JSONEncoder().encode(raw),
                  let str = String(data: data, encoding: .utf8),
                  !str.isEmpty else {
                return nil
            }
            return str
        }
    }

    static func extractPostBodyString(from obj: JSONValue) -> String? {
        guard let raw = obj["postBody"] ?? obj["body"] else { return nil }
        switch raw {
        case .null:
            return nil
        case .string(let s):
            return s.isEmpty ? nil : s
        case .number, .bool:
            return raw.stringified
        case .array, .object:
            guard let data = try? JSONEncoder().encode(raw),
                  let str = String(data: data, encoding: .utf8),
                  !str.isEmpty else {
                return nil
            }
            return str
        }
    }

    /// Reuses `VaxWebViewMediaSniffer` so vBook video/anime plugins returning web/iframe embed URLs
    /// resolve directly to playable `.m3u8`/`.mp4` streams with matching cookies & Referer headers.
    static func sniffPlayableMedia(
        embedURL: URL,
        headers: [String: String],
        timeoutSeconds: Double = 8.5
    ) async -> (streamURL: String, headers: [String: String])? {
        await VaxWebViewMediaSniffer.shared.sniff(
            embedURL: embedURL,
            headers: headers,
            customJS: nil,
            timeoutSeconds: timeoutSeconds
        )
    }
}
