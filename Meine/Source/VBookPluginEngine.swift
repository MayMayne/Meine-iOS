import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore
import Security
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
    }

    var metadata: Metadata
    var script: [String: String]
    var config: JSONValue? = nil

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
}

// MARK: - vBook Repo Parser & plugin.zip Disk Store

enum VBookRepoParser {
    static func isLikelyVBookRepoURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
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

    /// Rewrites legacy `raw.github.com` / `github.com/.../blob/...?raw=true` URLs into fast `cdn.jsdelivr.net/gh/...` edge links.
    static func normalizeGitHubZipURL(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("http") else { return trimmed }
        let patterns: [(String, String)] = [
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

    private var memory: [String: LoadedVBookPackage] = [:]
    private var inFlight: [String: Task<LoadedVBookPackage?, Never>] = [:]

    private let rootDir: URL = {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = appSupport.appendingPathComponent("MeineVBookPlugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    func invalidate(zipURL: String) {
        let clean = VBookRepoParser.normalizeGitHubZipURL(zipURL)
        for candidate in Set([zipURL, clean]) where !candidate.isEmpty {
            let key = StableHash.sha256Hex(of: candidate)
            memory.removeValue(forKey: key)
            inFlight[key]?.cancel()
            inFlight.removeValue(forKey: key)
            try? FileManager.default.removeItem(at: rootDir.appendingPathComponent(key, isDirectory: true))
        }
    }

    func loadPackage(fromZipURL rawURL: String, inlineScripts: [String: String]? = nil, inlineManifest: VBookPluginManifest? = nil) async -> LoadedVBookPackage? {
        if let inlineManifest, let inlineScripts, !inlineScripts.isEmpty {
            let pid = StableHash.sha256Hex(of: inlineManifest.metadata.name + (inlineManifest.metadata.source ?? ""))
            return LoadedVBookPackage(pluginID: pid, manifest: inlineManifest, scripts: inlineScripts)
        }
        let clean = VBookRepoParser.normalizeGitHubZipURL(rawURL)
        guard !clean.isEmpty else { return nil }
        let key = StableHash.sha256Hex(of: clean)
        if let hit = memory[key] { return hit }
        if let existing = inFlight[key] { return await existing.value }

        let dir = rootDir.appendingPathComponent(key, isDirectory: true)
        let task = Task.detached(priority: .userInitiated) { () -> LoadedVBookPackage? in
            if let diskPkg = Self.readPackageFromDisk(dir: dir, pluginID: key) {
                return diskPkg
            }
            guard let url = URL(string: clean) else { return nil }
            if url.isFileURL {
                var isDir: ObjCBool = false
                if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue {
                    if let folderPkg = Self.readPackageFromDisk(dir: url, pluginID: key) {
                        return folderPkg
                    }
                }
            }
            let zipData: Data
            if url.isFileURL {
                guard let d = try? Data(contentsOf: url) else { return nil }
                zipData = d
            } else {
                var candURLs = MeineFastCDN.edgeAcceleratedURLs(for: clean, preferOrigin: false)
                let trimmedOrig = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedOrig.isEmpty && !candURLs.contains(trimmedOrig) {
                    candURLs.append(trimmedOrig)
                }
                let validURLs = candURLs.compactMap(URL.init(string:))
                let downloaded: Data? = await withTaskGroup(of: Data?.self) { group in
                    for (idx, candURL) in validURLs.enumerated() {
                        group.addTask {
                            if idx > 0 {
                                try? await Task.sleep(nanoseconds: UInt64(idx) * 350_000_000)
                                if Task.isCancelled { return nil }
                            }
                            var req = URLRequest(url: candURL)
                            req.timeoutInterval = 6.0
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
        inFlight[key] = task
        let result = await task.value
        inFlight.removeValue(forKey: key)
        if let result { memory[key] = result }
        return result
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
    private var overridesByZipKey: [String: String] = [:]
    private var overridesByUpstreamID: [String: String] = [:]
    private var overridesByPluginID: [String: String] = [:]
    private var runtimeHostRedirects: [String: String] = [:]

    private func canonicalZipKey(_ rawZip: String?) -> String? {
        guard let rawZip else { return nil }
        let norm = VBookRepoParser.normalizeGitHubZipURL(rawZip)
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
              !oldHost.contains("github"),
              !oldHost.contains("jsdelivr") else {
            return
        }
        let bareOld = oldHost.hasPrefix("www.") ? String(oldHost.dropFirst(4)) : oldHost
        lock.lock()
        runtimeHostRedirects[oldHost] = cleanOrigin
        if bareOld != oldHost {
            runtimeHostRedirects[bareOld] = cleanOrigin
        }
        lock.unlock()
        SharedDeadHostCache.shared.clearHost(oldHost)
        SharedDeadHostCache.shared.clearHost(cleanOrigin)
    }

    func setOverride(_ rawURL: String?, zipURL: String? = nil, upstreamID: String? = nil, pluginID: String? = nil) {
        let rawSanitized = LoadedVBookPackage.sanitizeSourceURL(rawURL)
        let sanitized = rawSanitized.isEmpty ? "" : RuntimeDomainRedirectRegistry.shared.rewriteURLString(rawSanitized)
        lock.lock()
        if sanitized.isEmpty {
            if let zk = canonicalZipKey(zipURL) { overridesByZipKey.removeValue(forKey: zk) }
            if let uid = upstreamID, !uid.isEmpty { overridesByUpstreamID.removeValue(forKey: uid) }
            if let pid = pluginID, !pid.isEmpty { overridesByPluginID.removeValue(forKey: pid) }
        } else {
            if let zk = canonicalZipKey(zipURL) { overridesByZipKey[zk] = sanitized }
            if let uid = upstreamID, !uid.isEmpty { overridesByUpstreamID[uid] = sanitized }
            if let pid = pluginID, !pid.isEmpty { overridesByPluginID[pid] = sanitized }
        }
        lock.unlock()
        if !sanitized.isEmpty {
            SharedDeadHostCache.shared.clearHost(sanitized)
        }
    }

    func resolveAndSync(zipURL: String?, upstreamID: String? = nil, config: JSONValue, pkg: LoadedVBookPackage) -> String {
        let cfgRaw = config["sourceURL"]?.string ?? config["baseURL"]?.string
        let cfgSanitized = LoadedVBookPackage.sanitizeSourceURL(cfgRaw)
        let pkgBase = pkg.baseHost
        if !cfgSanitized.isEmpty {
            if cfgSanitized.caseInsensitiveCompare(pkgBase) != .orderedSame {
                setOverride(cfgSanitized, zipURL: zipURL, upstreamID: upstreamID, pluginID: pkg.pluginID)
                return cfgSanitized
            } else {
                setOverride(nil, zipURL: zipURL, upstreamID: upstreamID, pluginID: pkg.pluginID)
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
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(exp)
        }
        lock.lock()
        if let uid = upstreamID, let hit = overridesByUpstreamID[uid], !hit.isEmpty {
            lock.unlock()
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit)
        }
        if let zk = canonicalZipKey(zipURL), let hit = overridesByZipKey[zk], !hit.isEmpty {
            lock.unlock()
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit)
        }
        if let hit = overridesByPluginID[pkg.pluginID], !hit.isEmpty {
            lock.unlock()
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(hit)
        }
        let pkgHost = URL(string: pkg.baseHost)?.host?.lowercased() ?? ""
        let barePkgHost = pkgHost.hasPrefix("www.") ? String(pkgHost.dropFirst(4)) : pkgHost
        let runtimeHit = runtimeHostRedirects[pkgHost] ?? runtimeHostRedirects[barePkgHost]
        lock.unlock()
        if let runtimeHit, !runtimeHit.isEmpty {
            return runtimeHit
        }
        return RuntimeDomainRedirectRegistry.shared.rewriteURLString(pkg.baseHost)
    }

    func clearAll() {
        lock.lock()
        overridesByZipKey.removeAll()
        overridesByUpstreamID.removeAll()
        overridesByPluginID.removeAll()
        runtimeHostRedirects.removeAll()
        lock.unlock()
    }

    static func rewriteString(_ input: String, originalBaseHost: String, effectiveBaseHost: String) -> String {
        guard !input.isEmpty else { return input }
        let orig = LoadedVBookPackage.sanitizeSourceURL(originalBaseHost)
        let eff = LoadedVBookPackage.sanitizeSourceURL(effectiveBaseHost)
        var out = input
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
        if out.hasPrefix("http://") || out.hasPrefix("https://") {
            return RuntimeDomainRedirectRegistry.shared.rewriteURLString(out)
        }
        return out
    }
}

// MARK: - Native JavaScriptCore vBook Script Sandbox Runner

enum VBookJSRuntime {
    private static let loadDirectiveRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"load\s*\(\s*['"]([^'"]+)['"]\s*\)\s*;?"#
    )

    private static let builtinCryptoScriptNames: Set<String> = [
        "crypto.js", "crypto-js.js", "cryptojs.js", "crypto-js.min.js"
    ]

    private static func lookupScript(_ name: String, in scripts: [String: String]) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = scripts[clean] { return direct }
        let noDot = clean.hasPrefix("./") ? String(clean.dropFirst(2)) : clean
        if let hit = scripts[noDot] { return hit }
        let base = (noDot as NSString).lastPathComponent
        if let hit = scripts[base] { return hit }
        if builtinCryptoScriptNames.contains(base.lowercased()) {
            // `CryptoJS` 4.x is injected natively into every JSContext prelude (`VBookCryptoJSScript.source`)
            return ""
        }
        return nil
    }

    /// Expands `load('config.js')` text substitutions recursively (up to depth 4) per vBook specification,
    /// deduplicating repeated loads of the same helper file to prevent duplicate `let`/`const` SyntaxErrors.
    static func preprocessLoads(_ source: String, scripts: [String: String], depth: Int = 0) -> String {
        var loaded = Set<String>()
        return preprocessLoads(source, scripts: scripts, depth: depth, loaded: &loaded)
    }

    private static func preprocessLoads(_ source: String, scripts: [String: String], depth: Int, loaded: inout Set<String>) -> String {
        guard depth < 4, let rx = loadDirectiveRegex else { return source }
        let ns = source as NSString
        let matches = rx.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return source }

        var result = source
        for m in matches.reversed() where m.numberOfRanges >= 2 {
            let fileName = ns.substring(with: m.range(at: 1))
            let normKey = (fileName.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).lastPathComponent.lowercased()
            let replacement: String
            if loaded.contains(normKey) {
                replacement = ""
            } else {
                loaded.insert(normKey)
                let rawReplacement = lookupScript(fileName, in: scripts) ?? ""
                replacement = rawReplacement.isEmpty ? "" : preprocessLoads(rawReplacement, scripts: scripts, depth: depth + 1, loaded: &loaded)
            }
            if let swiftRange = Range(m.range, in: result) {
                result.replaceSubrange(swiftRange, with: replacement)
            }
        }
        return result
    }

    /// 4-slot serial-queue-pinned `JSVirtualMachine` pool so each VM is accessed exclusively on its own serial queue
    /// (preventing JSC heap races while eliminating per-call `JSVirtualMachine` allocation spikes).
    private final class VMPoolSlot: @unchecked Sendable {
        let queue: DispatchQueue
        let key: DispatchSpecificKey<Int>
        let index: Int
        var vm: JSVirtualMachine?

        init(index: Int) {
            self.index = index
            self.key = DispatchSpecificKey<Int>()
            self.queue = DispatchQueue(label: "app.meine.vbook.js.vm.\(index)", qos: .userInitiated)
            self.queue.setSpecific(key: key, value: index)
        }
    }

    private static let vmSlots: [VMPoolSlot] = {
        let slots = (0..<4).map(VMPoolSlot.init)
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

    private static func nextVMSlot() -> VMPoolSlot {
        vmSlotLock.lock()
        let idx = vmSlotCursor % vmSlots.count
        vmSlotCursor = (vmSlotCursor &+ 1) % vmSlots.count
        vmSlotLock.unlock()
        return vmSlots[idx]
    }

    private static func isCurrentlyOnAnyVMSlotQueue() -> Bool {
        for slot in vmSlots where DispatchQueue.getSpecific(key: slot.key) != nil {
            return true
        }
        return false
    }

    /// Executes a vBook JS script (`execute(arg1, arg2, ...)`) off-MainActor inside an isolated `JSContext`.
    static func executeScript(
        named scriptName: String,
        in package: LoadedVBookPackage,
        arguments: [String] = [],
        overrideBaseHost: String? = nil,
        timeoutSeconds: TimeInterval = 11.5
    ) async -> VBookJSResult {
        guard let rawCode = lookupScript(scriptName, in: package.scripts) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không tìm thấy script \(scriptName) trong plugin \(package.manifest.metadata.name).")
        }
        let effectiveBase = VBookDomainOverrideRegistry.shared.effectiveBaseHost(
            for: package,
            explicitOverride: overrideBaseHost
        )
        let expandedCode = preprocessLoads(rawCode, scripts: package.scripts)
        let token = JSCancellationToken(timeoutSeconds: timeoutSeconds, startImmediately: false)
        let slot = nextVMSlot()

        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                slot.queue.async {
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
        let slot = nextVMSlot()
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

        let nativeBridgeKeys: [NSString] = [
            "__nativeFetch", "__nativeBrowserLaunch", "__nativeBrowserEval", "__nativeBrowserClose",
            "__cryptoRandomBytes", "__cryptoHash", "__cryptoHMAC", "__cryptoAES",
            "__decodeB64", "__encodeB64", "__encodeB64Latin1",
            "__htmlParse", "__htmlSelect", "__htmlText", "__htmlData", "__htmlInner", "__htmlOuter",
            "__htmlAttr", "__htmlAttrs", "__htmlRemove", "__htmlOwnText", "__htmlTagName", "__htmlHasAttr",
            "__htmlParent", "__htmlChildren", "__htmlNext", "__htmlPrev", "__sleep", "__htmlClean",
            "__storeGet", "__storeSet", "__storeRemove"
        ]

        defer {
            ctx.exceptionHandler = nil
            for k in nativeBridgeKeys {
                ctx.setObject(nil, forKeyedSubscript: k)
            }
            domRegistry.nodes.removeAll()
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
            if let queries = parsedOpts["queries"] as? [String: Any], !queries.isEmpty {
                var items = resolvedComps.queryItems ?? []
                for (k, v) in queries {
                    items.append(URLQueryItem(name: k, value: "\(v)"))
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
            let cacheableGET = (method == "GET") && ((parsedOpts["headers"] as? [String: Any])?["Authorization"] == nil)
            let cacheKey = finalURL.absoluteString
            if cacheableGET, let cached = Self.fastFetchCacheGet(cacheKey) {
                return cached
            }

            let remainingBudget = cancelToken.map { max(1.2, $0.deadline.timeIntervalSinceNow) } ?? 11.0
            var req = URLRequest(url: finalURL)
            req.httpMethod = method
            let requestedMs = (parsedOpts["timeout"] as? Double) ?? 5_500
            let clampedSeconds = min(max(min(requestedMs, 7_500) / 1000.0, 2.2), min(6.5, remainingBudget))
            req.timeoutInterval = clampedSeconds
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("vi-VN,vi;q=0.9,zh-CN;q=0.7,en-US;q=0.6", forHTTPHeaderField: "Accept-Language")
            req.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)

            if let hdrs = parsedOpts["headers"] as? [String: Any] {
                for (k, v) in hdrs {
                    let valStr = VBookDomainOverrideRegistry.rewriteString(
                        "\(v)",
                        originalBaseHost: origBaseHost,
                        effectiveBaseHost: effectiveBaseHost
                    )
                    // Never allow manual `Accept-Encoding: br, gzip` to disable CFNetwork's automatic Brotli/Gzip decompression!
                    if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
                       valStr.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                        continue
                    }
                    req.setValue(valStr, forHTTPHeaderField: k)
                }
            }
            if req.value(forHTTPHeaderField: "Referer") == nil, !effectiveBaseHost.isEmpty {
                req.setValue(effectiveBaseHost.hasSuffix("/") ? effectiveBaseHost : (effectiveBaseHost + "/"), forHTTPHeaderField: "Referer")
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            // Ensure manualAcceptEncoding wasn't re-added by any stored host header
            if let ae = req.value(forHTTPHeaderField: "Accept-Encoding"),
               ae.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                req.setValue(nil, forHTTPHeaderField: "Accept-Encoding")
            }
            if req.value(forHTTPHeaderField: "Cookie") == nil,
               let cookies = HTTPCookieStorage.shared.cookies(for: finalURL), !cookies.isEmpty {
                for (k, v) in HTTPCookie.requestHeaderFields(with: cookies) {
                    req.setValue(v, forHTTPHeaderField: k)
                }
            }

            if method != "GET" && method != "HEAD" {
                let cType = (req.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                if let bodyStr = parsedOpts["body"] as? String {
                    req.httpBody = bodyStr.data(using: .utf8)
                } else if let bodyObj = parsedOpts["body"], !(bodyObj is NSNull) {
                    if cType.contains("application/json"),
                       JSONSerialization.isValidJSONObject(bodyObj),
                       let jsonData = try? JSONSerialization.data(withJSONObject: bodyObj) {
                        req.httpBody = jsonData
                    } else if let bodyDict = bodyObj as? [String: Any] {
                        var formAllowed = CharacterSet.alphanumerics
                        formAllowed.insert(charactersIn: "-._~")
                        let encoded = bodyDict.map { k, v in
                            let ek = k.addingPercentEncoding(withAllowedCharacters: formAllowed) ?? k
                            let ev = "\(v)".addingPercentEncoding(withAllowedCharacters: formAllowed) ?? "\(v)"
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
                            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                        }
                    }
                }
            }

            let sem = DispatchSemaphore(value: 0)
            final class Box: @unchecked Sendable {
                var data: Data?
                var response: URLResponse?
                var error: Error?
            }
            let box = Box()
            let task = MeineNetwork.apiSession.dataTask(with: req) { data, resp, err in
                box.data = data
                box.response = resp
                box.error = err
                sem.signal()
            }
            cancelToken?.onCancel {
                task.cancel()
            }
            task.resume()
            let waitRes = sem.wait(timeout: .now() + req.timeoutInterval + 0.6)
            if waitRes == .timedOut || cancelToken?.isCancelledOrExpired == true {
                task.cancel()
                return #"{"ok":false,"status":504,"statusText":"Timeout","url":"","headers":{},"bodyBase64":""}"#
            }
            if let err = box.error {
                SharedDeadHostCache.shared.recordTransportError(err, for: finalURL)
            }

            // Automatic http -> https upgrade retry if plain http failed without DNS/timeout error
            if box.response == nil,
               !(cancelToken?.isCancelledOrExpired ?? false),
               finalURL.scheme?.lowercased() == "http",
               !SharedDeadHostCache.shared.isDeadHost(finalURL.host),
               var httpsComps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false) {
                httpsComps.scheme = "https"
                if let httpsURL = httpsComps.url {
                    var retryReq = req
                    retryReq.url = httpsURL
                    retryReq.timeoutInterval = min(3.5, max(1.5, cancelToken?.deadline.timeIntervalSinceNow ?? 3.5))
                    let retrySem = DispatchSemaphore(value: 0)
                    let retryTask = MeineNetwork.apiSession.dataTask(with: retryReq) { d, r, e in
                        box.data = d
                        box.response = r
                        box.error = e
                        retrySem.signal()
                    }
                    cancelToken?.onCancel { retryTask.cancel() }
                    retryTask.resume()
                    _ = retrySem.wait(timeout: .now() + retryReq.timeoutInterval + 0.4)
                }
            }

            let http = box.response as? HTTPURLResponse
            if let http {
                SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? finalURL.host)
                if let respHost = http.url?.host,
                   let origHost = finalURL.host,
                   respHost.caseInsensitiveCompare(origHost) != .orderedSame {
                    SharedDeadHostCache.shared.recordHealthyHost(origHost)
                }
            }
            var status = http?.statusCode ?? (box.data != nil ? 200 : 504)
            var finalData = box.data ?? Data()
            var resolvedURLString = http?.url?.absoluteString ?? finalURL.absoluteString
            var respHeaders: [String: String] = [:]
            if let all = http?.allHeaderFields {
                var strFields: [String: String] = [:]
                for (k, v) in all {
                    let ks = "\(k)"
                    let vs = "\(v)"
                    respHeaders[ks.lowercased()] = vs
                    strFields[ks] = vs
                }
                if let respURL = http?.url ?? resolvedComps.url {
                    let newCookies = HTTPCookie.cookies(withResponseHeaderFields: strFields, for: respURL)
                    for c in newCookies { HTTPCookieStorage.shared.setCookie(c) }
                }
            }

            let rawText = TextEncodingDecoder.decode(finalData)
                ?? String(data: finalData, encoding: .utf8)
                ?? ""
            let cfMitigated = (respHeaders["cf-mitigated"] ?? "").lowercased().contains("challenge")
            let looksCF = (status == 403 || status == 503 || cfMitigated || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rawText, title: ""))
            let cfRemaining = cancelToken.map { $0.deadline.timeIntervalSinceNow } ?? 6.0
            if looksCF, method == "GET", !(cancelToken?.isCancelledOrExpired ?? false), cfRemaining > 1.8 {
                let cfBudget = min(5.5, max(2.2, cfRemaining - 0.3))
                let wantsJSON = (respHeaders["content-type"] ?? "").lowercased().contains("json")
                    || (req.value(forHTTPHeaderField: "Accept") ?? "").lowercased().contains("json")
                    || finalURL.path.lowercased().contains("/api/")
                let sameHostOrigin = URL(string: "\(finalURL.scheme ?? "https")://\(finalURL.host ?? "")/") ?? finalURL
                let refererHeader = req.value(forHTTPHeaderField: "Referer")
                let cfSem = DispatchSemaphore(value: 0)
                final class CFBox: @unchecked Sendable {
                    var status: Int?
                    var url: String?
                    var data: Data?
                }
                let cfBox = CFBox()
                let cfTask = Task.detached(priority: .userInitiated) {
                    if wantsJSON,
                       let jsonData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(
                           url: finalURL,
                           origin: sameHostOrigin,
                           timeout: cfBudget
                       ),
                       !jsonData.isEmpty {
                        cfBox.status = 200
                        cfBox.url = finalURL.absoluteString
                        cfBox.data = jsonData
                    } else if case .html(let renderedHTML, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                        url: finalURL,
                        referer: refererHeader,
                        timeout: cfBudget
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
                            cfBox.status = 200
                            cfBox.url = navURL.absoluteString
                            cfBox.data = d
                        }
                    }
                    cfSem.signal()
                }
                cancelToken?.onCancel {
                    cfTask.cancel()
                    cfSem.signal()
                }
                _ = cfSem.wait(timeout: .now() + cfBudget + 0.6)
                if let cfStatus = cfBox.status, let cfData = cfBox.data, !cfData.isEmpty {
                    SharedDeadHostCache.shared.recordHealthyHost(finalURL.host)
                    status = cfStatus
                    finalData = cfData
                    resolvedURLString = cfBox.url ?? resolvedURLString
                    if wantsJSON {
                        respHeaders["content-type"] = "application/json; charset=utf-8"
                    }
                }
            }

            let out: [String: Any] = [
                "ok": (200..<300).contains(status),
                "status": status,
                "statusText": HTTPURLResponse.localizedString(forStatusCode: status),
                "url": resolvedURLString,
                "headers": respHeaders,
                "bodyBase64": finalData.base64EncodedString()
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                if cacheableGET && (200..<300).contains(status) && finalData.count > 0 && finalData.count <= 750_000 {
                    Self.fastFetchCacheStore(cacheKey, responseJSON: s)
                }
                return s
            }
            return #"{"ok":false,"status":500,"url":"","headers":{},"bodyBase64":""}"#
        }
        ctx.setObject(nativeFetch, forKeyedSubscript: "__nativeFetch" as NSString)

        // 1b) Stateful Headless WKWebView Bridge for `Engine.newBrowser()` (`launch` -> `callJs` -> `waitUrl` -> `close`)
        let nativeBrowserLaunch: @convention(block) (String, Double, String) -> String = { rawURL, timeoutMs, customUA in
            if cancelToken?.isCancelledOrExpired == true {
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            var targetStr = VBookDomainOverrideRegistry.rewriteString(
                rawURL,
                originalBaseHost: origBaseHost,
                effectiveBaseHost: effectiveBaseHost
            ).trimmingCharacters(in: .whitespacesAndNewlines)
            if targetStr.hasPrefix("//") { targetStr = "https:" + targetStr }
            else if targetStr.hasPrefix("/") && !effectiveOrigin.isEmpty { targetStr = effectiveOrigin + targetStr }
            guard let targetURL = URL(string: targetStr) ?? targetStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:)) else {
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            if SharedDeadHostCache.shared.isDeadHost(targetURL.host) {
                return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
            }
            let remaining = cancelToken.map { max(2.0, $0.deadline.timeIntervalSinceNow) } ?? 8.0
            let budget = min(max(timeoutMs / 1000.0, 3.0), min(7.5, remaining))
            let sessionID = UUID().uuidString
            browserLeases.insert(sessionID)

            let sem = DispatchSemaphore(value: 0)
            final class BrowserBox: @unchecked Sendable {
                var html: String = ""
                var url: String = ""
                var discoveredURLs: [String] = []
                var opened: Bool = false
            }
            let bBox = BrowserBox()
            bBox.url = targetURL.absoluteString
            let ref = effectiveBaseHost.isEmpty ? nil : (effectiveBaseHost.hasSuffix("/") ? effectiveBaseHost : (effectiveBaseHost + "/"))
            let uaOpt = customUA.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : customUA
            let launchTask = Task { @MainActor in
                if let snap = await HeadlessWebViewFetcher.shared.openBrowserSession(
                    sessionID: sessionID,
                    url: targetURL,
                    userAgent: uaOpt,
                    referer: ref,
                    timeout: budget
                ) {
                    bBox.opened = true
                    bBox.html = snap.html
                    bBox.url = snap.finalURL
                    let navURL = URL(string: snap.finalURL) ?? targetURL
                    SharedDeadHostCache.shared.recordHealthyHost(navURL.host ?? targetURL.host)
                    var merged = snap.capturedURLs
                    for u in Self.extractEmbeddedMediaAndAPIURLs(fromHTML: snap.html, baseURL: navURL) where !merged.contains(u) {
                        merged.append(u)
                    }
                    bBox.discoveredURLs = merged
                }
                sem.signal()
            }
            cancelToken?.onCancel {
                launchTask.cancel()
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + budget + 1.2)
            if !bBox.opened {
                browserLeases.remove(sessionID)
            }
            let out: [String: Any] = [
                "ok": !bBox.html.isEmpty,
                "sessionID": bBox.opened ? sessionID : "",
                "url": bBox.url,
                "html": bBox.html,
                "urls": bBox.discoveredURLs
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                return s
            }
            return #"{"ok":false,"sessionID":"","url":"","html":"","urls":[]}"#
        }
        ctx.setObject(nativeBrowserLaunch, forKeyedSubscript: "__nativeBrowserLaunch" as NSString)

        let nativeBrowserEval: @convention(block) (String, String, Double) -> String = { sessionID, script, waitMs in
            guard !sessionID.isEmpty, !(cancelToken?.isCancelledOrExpired ?? false) else {
                return #"{"ok":false,"url":"","html":"","urls":[],"result":""}"#
            }
            let waitSec = min(max(waitMs / 1000.0, 0.2), 3.5)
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
        ctx.setObject(nativeCryptoRandomBytes, forKeyedSubscript: "__cryptoRandomBytes" as NSString)
        ctx.setObject(nativeCryptoHash, forKeyedSubscript: "__cryptoHash" as NSString)
        ctx.setObject(nativeCryptoHMAC, forKeyedSubscript: "__cryptoHMAC" as NSString)
        ctx.setObject(nativeCryptoAES, forKeyedSubscript: "__cryptoAES" as NSString)

        // 2) Flexible Base64 <-> Multi-Charset (UTF-8 / GBK / GB18030 / Big5 / Shift_JIS / EUC-KR / Latin1) decode & encode bridge
        let nativeDecodeBase64: @convention(block) (String, String) -> String = { b64, charset in
            guard let data = Self.decodeFlexibleBase64(b64), !data.isEmpty else { return "" }
            let cs = charset.lowercased()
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
            if cs.contains("latin") || cs.contains("iso-8859") || cs.contains("windows-1252") {
                if let s = String(data: data, encoding: .isoLatin1) { return s }
            }
            return String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? ""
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
        let nativeAttrs: @convention(block) (Int) -> [String: String] = { nodeID in
            domRegistry.node(for: nodeID)?.attributes ?? [:]
        }
        let nativeRemove: @convention(block) (Int) -> Void = { nodeID in
            domRegistry.node(for: nodeID)?.remove()
        }
        let nativeOwnText: @convention(block) (Int) -> String = { nodeID in
            guard let node = domRegistry.node(for: nodeID), !node.isRemoved else { return "" }
            var direct = ""
            for child in node.children where !child.isRemoved {
                if case .text(let s) = child.kind {
                    direct += s
                }
            }
            return HTMLParser.collapseWhitespace(direct)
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
        let nativeSleep: @convention(block) (Int) -> Void = { ms in
            var remainingMs = max(0, min(ms, 2000))
            while remainingMs > 0 {
                if cancelToken?.isCancelledOrExpired == true { break }
                let step = min(remainingMs, 100)
                Thread.sleep(forTimeInterval: Double(step) / 1000.0)
                remainingMs -= step
            }
        }
        let nativeHTMLClean: @convention(block) (String) -> String = { raw in
            let parsed = HTMLParser.parse(raw)
            for script in parsed.select("script, style, noscript, iframe") {
                script.remove()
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
        ctx.setObject(nativeAttrs, forKeyedSubscript: "__htmlAttrs" as NSString)
        ctx.setObject(nativeRemove, forKeyedSubscript: "__htmlRemove" as NSString)
        ctx.setObject(nativeOwnText, forKeyedSubscript: "__htmlOwnText" as NSString)
        ctx.setObject(nativeTagName, forKeyedSubscript: "__htmlTagName" as NSString)
        ctx.setObject(nativeHasAttr, forKeyedSubscript: "__htmlHasAttr" as NSString)
        ctx.setObject(nativeParent, forKeyedSubscript: "__htmlParent" as NSString)
        ctx.setObject(nativeChildren, forKeyedSubscript: "__htmlChildren" as NSString)
        ctx.setObject(nativeNext, forKeyedSubscript: "__htmlNext" as NSString)
        ctx.setObject(nativePrev, forKeyedSubscript: "__htmlPrev" as NSString)
        ctx.setObject(nativeSleep, forKeyedSubscript: "__sleep" as NSString)
        ctx.setObject(nativeHTMLClean, forKeyedSubscript: "__htmlClean" as NSString)

        // 4) Persistent per-plugin storage backed by UserDefaults prefix
        let storagePrefix = "meine.vbook.store.\(pluginID)."
        let storageGet: @convention(block) (String) -> Any = { k in
            UserDefaults.standard.string(forKey: storagePrefix + k) ?? NSNull()
        }
        let storageSet: @convention(block) (String, String) -> Void = { k, v in
            UserDefaults.standard.set(v, forKey: storagePrefix + k)
        }
        let storageRemove: @convention(block) (String) -> Void = { k in
            UserDefaults.standard.removeObject(forKey: storagePrefix + k)
        }
        ctx.setObject(storageGet, forKeyedSubscript: "__storeGet" as NSString)
        ctx.setObject(storageSet, forKeyedSubscript: "__storeSet" as NSString)
        ctx.setObject(storageRemove, forKeyedSubscript: "__storeRemove" as NSString)
        ctx.setObject(LiveMangaSourceEngine.browserUA, forKeyedSubscript: "__defaultUA" as NSString)
        ctx.setObject(effectiveBaseHost, forKeyedSubscript: "__baseHost" as NSString)

        // 5) Inject vBook JS Standard Library Prelude + full CryptoJS 4.x (`CipherParams`, `WordArray`, `OpenSSL`, `AES`, `PBKDF2`)
        ctx.evaluateScript(Self.vbookPreludeJS)
        let hasLexicalDecl: (String) -> Bool = { ident in
            let escaped = NSRegularExpression.escapedPattern(for: ident)
            return activeCode.range(of: #"(?:^|[\r\n;{])\s*(?:let|const)\s+"# + escaped + #"\b"#, options: .regularExpression) != nil
        }
        if !hasLexicalDecl("CryptoJS") {
            ctx.evaluateScript(VBookCryptoJSScript.source)
            ctx.evaluateScript("""
            if (typeof CryptoJS !== "undefined" && CryptoJS.enc && CryptoJS.enc.Base64) {
                var __origB64Parse = CryptoJS.enc.Base64.parse;
                CryptoJS.enc.Base64.parse = function(s) {
                    var clean = String(s || "").replace(/[\\s\\r\\n]+/g, "").replace(/-/g, "+").replace(/_/g, "/");
                    return __origB64Parse.call(CryptoJS.enc.Base64, clean);
                };
            }
            """)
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
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Lỗi JS: \(err)")
        }

        guard let executeFn = ctx.objectForKeyedSubscript("execute"), !executeFn.isUndefined else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Script không định nghĩa hàm execute().")
        }

        let rawReturn = executeFn.call(withArguments: activeArguments)
        if let err = capturedException {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Lỗi chạy execute(): \(err)")
        }

        // Serialize JS return value cleanly to JSON string
        guard let serializer = ctx.objectForKeyedSubscript("__serializeResult"),
              let jsonString = serializer.call(withArguments: [rawReturn as Any])?.toString(),
              let data = jsonString.data(using: .utf8),
              let parsed = JSONValue.decodeFast(from: data) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không giải mã được kết quả trả về từ script vBook.")
        }

        if let okFlag = parsed["__vbook_ok"]?.bool {
            if okFlag {
                let d2 = parsed["data2"]?.stringified
                return VBookJSResult(ok: true, dataJSON: parsed["data"] ?? .null, data2: d2, error: nil)
            } else {
                return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: parsed["error"]?.string ?? "Script trả về lỗi.")
            }
        }
        return VBookJSResult(ok: true, dataJSON: parsed, data2: nil, error: nil)
    }

    // MARK: 45-Second Thread-Safe GET Response Cache & Embedded Media URL Extractor

    private static let fastFetchCacheLock = NSLock()
    private static var fastFetchCache: [String: (json: String, expiresAt: Date)] = [:]

    static func clearFastFetchCache() {
        fastFetchCacheLock.lock()
        fastFetchCache.removeAll()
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

    private static func fastFetchCacheStore(_ key: String, responseJSON: String) {
        fastFetchCacheLock.lock()
        defer { fastFetchCacheLock.unlock() }
        if fastFetchCache.count >= 120 {
            let now = Date()
            fastFetchCache = fastFetchCache.filter { $0.value.expiresAt > now }
            if fastFetchCache.count >= 120 { fastFetchCache.removeAll(keepingCapacity: true) }
        }
        fastFetchCache[key] = (responseJSON, Date().addingTimeInterval(45))
    }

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
        let pattern = #"https?:\\?/\\?/[^\s"'<>\\)]+(?:\.m3u8|\.mp4|\.mpd|/hls/|/api/|/embed/|/player)[^\s"'<>\\)]*"#
        if let rx = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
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
    }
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
    var localCookie = {
        getCookie: function() { return localStorage.getItem("__cookie") || ""; },
        setCookie: function(c) { localStorage.setItem("__cookie", String(c || "")); }
    };
    function atob(s) { return __decodeB64(String(s || ""), "latin1"); }
    function btoa(s) { return __encodeB64Latin1(String(s || "")); }
    var Base64 = {
        encode: function(s) { return __encodeB64(String(s || "")); },
        decode: function(s, charset) { return __decodeB64(String(s || ""), charset || "utf-8"); }
    };
    function sleep(ms) { __sleep(Number(ms || 0) | 0); }

    function __VElement(id) {
        this._id = id;
    }
    __VElement.prototype.text = function() { return this._id ? __htmlText(this._id) : ""; };
    __VElement.prototype.ownText = function() { return this._id ? __htmlOwnText(this._id) : ""; };
    __VElement.prototype.title = function() {
        var t = this.selectFirst("title");
        return t ? t.text() : "";
    };
    __VElement.prototype.textNodes = function() {
        var t = this.ownText();
        return t ? [{ text: function() { return t; }, toString: function() { return t; } }] : [];
    };
    __VElement.prototype.data = function() { return this._id ? __htmlData(this._id) : ""; };
    __VElement.prototype.tagName = function() { return this._id ? __htmlTagName(this._id) : ""; };
    __VElement.prototype.className = function() { return this.attr("class"); };
    __VElement.prototype.id = function() { return this.attr("id"); };
    __VElement.prototype.html = function() { return this._id ? __htmlInner(this._id) : ""; };
    __VElement.prototype.outerHtml = function() { return this._id ? __htmlOuter(this._id) : ""; };
    __VElement.prototype.attr = function(name, value) {
        if (arguments.length >= 2) return this;
        return this._id ? __htmlAttr(this._id, String(name || "")) : "";
    };
    __VElement.prototype.hasAttr = function(name) { return this._id ? !!__htmlHasAttr(this._id, String(name || "")) : false; };
    __VElement.prototype.hasClass = function(cls) {
        var c = this.attr("class");
        if (!c || !cls) return false;
        return (" " + c + " ").indexOf(" " + String(cls) + " ") >= 0;
    };
    __VElement.prototype.val = function() { return this.attr("value"); };
    __VElement.prototype.attributes = function() { return this._id ? __htmlAttrs(this._id) : {}; };
    __VElement.prototype.remove = function() { if (this._id) __htmlRemove(this._id); return this; };
    __VElement.prototype.parent = function() {
        var pid = this._id ? __htmlParent(this._id) : 0;
        return pid ? new __VElement(pid) : null;
    };
    __VElement.prototype.children = function() {
        if (!this._id) return new __VElements([]);
        var ids = __htmlChildren(this._id);
        var arr = [];
        for (var i = 0; i < ids.length; i++) arr.push(new __VElement(ids[i]));
        return new __VElements(arr);
    };
    __VElement.prototype.nextElementSibling = function() {
        var nid = this._id ? __htmlNext(this._id) : 0;
        return nid ? new __VElement(nid) : null;
    };
    __VElement.prototype.previousElementSibling = function() {
        var pid = this._id ? __htmlPrev(this._id) : 0;
        return pid ? new __VElement(pid) : null;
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
        return list.size() > 0 ? list.first() : null;
    };
    __VElement.prototype.first = function() { return this._id ? this : null; };
    __VElement.prototype.last = function() { return this._id ? this : null; };
    __VElement.prototype.eq = function(i) { return (i === 0 && this._id) ? new __VElements([this]) : new __VElements([]); };
    __VElement.prototype.isEmpty = function() { return !this._id; };
    __VElement.prototype.toString = function() { return this.html(); };
    __VElement.prototype.toJSON = function() { return this.outerHtml(); };

    function __VElements(list) {
        this._list = list || [];
        this.length = this._list.length;
        for (var i = 0; i < this._list.length; i++) {
            this[i] = this._list[i];
        }
    }
    __VElements.prototype.size = function() { return this._list.length; };
    __VElements.prototype.isEmpty = function() { return this._list.length === 0; };
    __VElements.prototype.get = function(i) { return (i >= 0 && i < this._list.length) ? this._list[i] : null; };
    __VElements.prototype.eq = function(i) {
        var idx = i < 0 ? (this._list.length + i) : i;
        return (idx >= 0 && idx < this._list.length) ? new __VElements([this._list[idx]]) : new __VElements([]);
    };
    __VElements.prototype.first = function() { return this._list.length > 0 ? this._list[0] : null; };
    __VElements.prototype.last = function() { return this._list.length > 0 ? this._list[this._list.length - 1] : null; };
    __VElements.prototype.forEach = function(cb) { for (var i = 0; i < this._list.length; i++) cb(this._list[i], i); };
    __VElements.prototype.each = function(cb) { this.forEach(cb); return this; };
    __VElements.prototype.filter = function(pred) {
        var out = [];
        if (typeof pred === "function") {
            for (var i = 0; i < this._list.length; i++) {
                if (pred(this._list[i], i)) out.push(this._list[i]);
            }
        } else if (typeof pred === "string") {
            for (var j = 0; j < this._list.length; j++) {
                if (this._list[j].select(pred).size() > 0) out.push(this._list[j]);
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
        } else {
            if (typeof sel === "string" && sel) {
                for (var j = 0; j < this._list.length; j++) {
                    var el = this._list[j];
                    var p = el.parent();
                    var hits = (p && p._id) ? p.select(sel) : el.select(sel);
                    var matched = false;
                    for (var k = 0; k < hits._list.length; k++) {
                        if (hits._list[k]._id === el._id) { matched = true; break; }
                    }
                    if (!matched) out.push(el);
                }
            }
            return new __VElements(out);
        }
        return new __VElements(out);
    };
    __VElements.prototype.map = function(cb) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) out.push(cb(this._list[i], i));
        return out;
    };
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
        if (arguments.length >= 2) return this;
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
    __VElements.prototype.select = function(sel) {
        var out = [];
        for (var i = 0; i < this._list.length; i++) {
            var sub = this._list[i].select(sel);
            for (var j = 0; j < sub._list.length; j++) out.push(sub._list[j]);
        }
        return new __VElements(out);
    };
    __VElements.prototype.selectFirst = function(sel) {
        var list = this.select(sel);
        return list.size() > 0 ? list.first() : null;
    };
    __VElements.prototype.toJSON = function() {
        return this._list.map(function(e) { return e.outerHtml(); });
    };

    var Html = {
        parse: function(str, baseUrl) {
            return new __VElement(__htmlParse(String(str || ""), String(baseUrl || __baseHost || "")));
        },
        clean: function(str, tags) {
            return __htmlClean(String(str || ""));
        }
    };

    var Engine = {
        newBrowser: function() {
            var _doc = new __VElement(0);
            var _html = "";
            var _url = "";
            var _urls = [];
            var _sid = "";
            var _ua = "";
            function _mergeUrls(arr) {
                if (!Array.isArray(arr)) return;
                for (var i = 0; i < arr.length; i++) {
                    if (arr[i] && _urls.indexOf(arr[i]) === -1) _urls.push(arr[i]);
                }
            }
            return {
                setUserAgent: function(ua) { _ua = String(ua || ""); return this; },
                block: function() { return this; },
                urls: function() { return _urls.slice(); },
                launch: function(url, timeout) {
                    if (_sid) { __nativeBrowserClose(_sid); _sid = ""; }
                    _url = String(url || "");
                    var rawJSON = __nativeBrowserLaunch(_url, Number(timeout || 7000), _ua);
                    var res = {};
                    try { res = JSON.parse(rawJSON); } catch (e) {}
                    _sid = (res && res.sessionID) ? String(res.sessionID) : "";
                    if (res && res.ok && res.html) {
                        _url = res.url || _url;
                        _html = res.html || "";
                        _urls = Array.isArray(res.urls) ? res.urls.slice() : [];
                        _doc = Html.parse(_html, _url);
                    } else {
                        var fallback = fetch(_url, { method: "GET", headers: { "Accept": "text/html,application/xhtml+xml,application/json,*/*" }, timeout: timeout || 6500 });
                        _url = fallback.url || _url;
                        _html = fallback.text("utf-8") || "";
                        _urls = [];
                        _doc = Html.parse(_html, _url);
                    }
                    return _doc;
                },
                launchAsync: function(url) { return this.launch(url, 7000); },
                callJs: function(script, wait) {
                    if (!_sid) return _doc;
                    var rawJSON = __nativeBrowserEval(_sid, String(script || ""), Number(wait || 800));
                    var res = {};
                    try { res = JSON.parse(rawJSON); } catch (e) {}
                    if (res && res.ok) {
                        if (res.url) _url = res.url;
                        if (res.html) {
                            _html = res.html;
                            _doc = Html.parse(_html, _url);
                        }
                        _mergeUrls(res.urls);
                    }
                    return _doc;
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
                    var pollRounds = _sid ? Math.min(3, Math.max(1, Math.floor(Number(timeout || 1500) / 500))) : 0;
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
                html: function() { return _doc; },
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

    function fetch(url, options) {
        var opts = options || {};
        var rawJSON = __nativeFetch(String(url || ""), JSON.stringify(opts));
        var res = JSON.parse(rawJSON);
        var resolvedPageUrl = res.url || String(url || "");
        return {
            ok: !!res.ok,
            status: res.status || 0,
            statusText: res.statusText || "",
            url: resolvedPageUrl,
            headers: res.headers || {},
            request: { url: String(url || ""), headers: opts.headers || {} },
            header: function(k) {
                var lk = String(k || "").toLowerCase();
                return (res.headers && res.headers[lk]) ? String(res.headers[lk]) : "";
            },
            base64: function() { return res.bodyBase64 || ""; },
            text: function(charset) { return __decodeB64(res.bodyBase64 || "", charset || "utf-8"); },
            json: function() { return JSON.parse(__decodeB64(res.bodyBase64 || "", "utf-8")); },
            html: function(charset) { return Html.parse(__decodeB64(res.bodyBase64 || "", charset || "utf-8"), resolvedPageUrl); }
        };
    }

    function __HttpReq(method, url) {
        this._method = method;
        this._url = url;
        this._headers = {};
        this._queries = {};
        this._params = {};
        this._body = undefined;
        this._timeout = 6500;
    }
    __HttpReq.prototype.headers = function(h) { this._headers = h || {}; return this; };
    __HttpReq.prototype.params = function(q) { this._params = q || {}; return this; };
    __HttpReq.prototype.queries = function(q) { this._queries = q || {}; return this; };
    __HttpReq.prototype.body = function(b) { this._body = b; return this; };
    __HttpReq.prototype.timeout = function(t) { this._timeout = t || 6500; return this; };
    __HttpReq.prototype._exec = function() {
        var isGetLike = (this._method === "GET" || this._method === "HEAD");
        var mergedQueries = {};
        for (var k in this._queries) mergedQueries[k] = this._queries[k];
        var postBody = this._body;
        if (isGetLike) {
            for (var p in this._params) {
                if (mergedQueries[p] === undefined) mergedQueries[p] = this._params[p];
            }
        } else if (postBody === undefined && this._params && Object.keys(this._params).length > 0) {
            postBody = this._params;
        }
        return fetch(this._url, { method: this._method, headers: this._headers, queries: mergedQueries, body: postBody, timeout: this._timeout });
    };
    __HttpReq.prototype.string = function(charset) { return this._exec().text(charset); };
    __HttpReq.prototype.html = function(charset) { return this._exec().html(charset); };
    __HttpReq.prototype.json = function() { return this._exec().json(); };

    var Http = {
        get: function(url) { return new __HttpReq("GET", url); },
        post: function(url) { return new __HttpReq("POST", url); }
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
                    if let u = URL(string: iArg), let h = u.host?.lowercased(), let baseH = origin?.host?.lowercased() {
                        return h == baseH || h.hasSuffix("." + baseH) || baseH.hasSuffix("." + h)
                    }
                    return pluginGenres.contains(where: { $0.slug == genre.slug || $0.slug == "\(sFile)|\(iArg)" }) || pkg.manifest.script["genre"] == nil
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
                "\(page)"
            }
            let res = await VBookJSRuntime.executeScript(named: scriptFile, in: pkg, arguments: [inputArg, pageArg], overrideBaseHost: effectiveHost)
            await VBookHomeTabCache.shared.storeCursor(res.data2, cacheKey: cKey, scope: scope, page: page)
            let items = stampDetailScheme(mapBookList(res.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
            if !items.isEmpty {
                registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
            }
            return CatalogPageResult(items: items, hasNextPage: (res.data2?.isEmpty == false) && !items.isEmpty, nextPage: page + 1, error: res.ok ? nil : res.error)
        }

        // 2) Explore script if declared (page 1)
        if page == 1, let exploreFile = pkg.manifest.script["explore"] {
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
                    "\(page)"
                }
                let listRes = await VBookJSRuntime.executeScript(named: tabScript, in: pkg, arguments: [tabInput, pageArg], overrideBaseHost: effectiveHost)
                await VBookHomeTabCache.shared.storeCursor(listRes.data2, cacheKey: cKey, scope: scope, page: page)
                let items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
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
                "\(page)"
            }
            let listRes = await VBookJSRuntime.executeScript(named: "gen.js", in: pkg, arguments: ["", pageArg], overrideBaseHost: effectiveHost)
            await VBookHomeTabCache.shared.storeCursor(listRes.data2, cacheKey: cKey, scope: scope, page: page)
            let items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, effectiveHost: effectiveHost, defaultKind: kind), zipURL: zipURL)
            if !items.isEmpty {
                registerImageHostHeaders(items.compactMap(\.coverURL), refererBase: effectiveHost)
            }
            return CatalogPageResult(items: items, hasNextPage: (listRes.data2?.isEmpty == false) && !items.isEmpty, nextPage: page + 1, error: listRes.error)
        }

        return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: homeError ?? "Plugin vBook chưa khai báo home/explore.")
    }

    static func search(upstreamID: String, config: JSONValue, query: String, page: Int = 1) async -> (items: [CatalogItem], error: String?) {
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
        // Format: vbook://detail|<zipURL>|<bookURL>
        let stripped = String(detailSchemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "detail" else { return nil }
        let zipURL = parts[1]
        let rawBookURL = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !rawBookURL.isEmpty,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else { return nil }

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
        if let detailFile = pkg.manifest.script["detail"] {
            let detRes = await VBookJSRuntime.executeScript(named: detailFile, in: pkg, arguments: [bookURL], overrideBaseHost: effectiveHost)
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
        if let pageFile = pkg.manifest.script["page"] {
            let pageRes = await VBookJSRuntime.executeScript(named: pageFile, in: pkg, arguments: [bookURL], overrideBaseHost: effectiveHost)
            if pageRes.ok, let arr = pageRes.dataJSON.array {
                let urls = arr.compactMap(\.string).filter { !$0.isEmpty }.map {
                    VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                }
                if !urls.isEmpty { tocURLs = Array(urls.prefix(40)) }
            }
        }

        var chapters: [CatalogItem] = []
        var allTocWavesSucceeded = true

        if let tocFile = pkg.manifest.script["toc"] {
            var pageResults: [(pageIdx: Int, targetTOC: String, ok: Bool, rows: [JSONValue])] = []
            pageResults.reserveCapacity(tocURLs.count)

            var waveStart = 0
            while waveStart < tocURLs.count {
                let waveEnd = min(waveStart + 4, tocURLs.count)
                let waveSlice = Array(waveStart..<waveEnd)
                waveStart = waveEnd
                let batch = await withTaskGroup(of: (Int, String, Bool, [JSONValue]).self) { group in
                    for pIdx in waveSlice {
                        let targetTOC = tocURLs[pIdx]
                        group.addTask {
                            let tocRes = await VBookJSRuntime.executeScript(
                                named: tocFile,
                                in: pkg,
                                arguments: [targetTOC],
                                overrideBaseHost: effectiveHost
                            )
                            return (pIdx, targetTOC, tocRes.ok, (tocRes.ok ? tocRes.dataJSON.array : nil) ?? [])
                        }
                    }
                    var out: [(Int, String, Bool, [JSONValue])] = []
                    for await r in group { out.append(r) }
                    return out
                }
                pageResults.append(contentsOf: batch)
            }
            pageResults.sort { $0.pageIdx < $1.pageIdx }
            allTocWavesSucceeded = pageResults.allSatisfy(\.ok)

            let bookURLObj = URL(string: bookURL)
            let normBookURL = LiveMangaSourceEngine.normalizedChapterComparisonURL(bookURL)
            let isCinemaLike = (work.kind == .cinema || work.kind == .shortFilm || work.kind == .shorts)
            var seenPrimaryURLs = Set<String>()
            var ctaCandidates: [(title: String, resolvedURL: String)] = []
            var collectedPrimaryRows: [(title: String, resolvedURL: String, row: JSONValue)] = []

            for pageBlock in pageResults {
                let tocPageURL = URL(string: pageBlock.targetTOC)
                for row in pageBlock.rows {
                    if row["type"]?.string == "section" { continue }
                    guard let chName = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !chName.isEmpty,
                          let rawURL = row["url"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                          !rawURL.isEmpty else { continue }
                    let rewrittenRowURL = VBookDomainOverrideRegistry.rewriteString(
                        rawURL,
                        originalBaseHost: pkg.baseHost,
                        effectiveBaseHost: effectiveHost
                    )
                    let rowHostStr = row["host"]?.string.map {
                        VBookDomainOverrideRegistry.rewriteString($0, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                    }
                    let rowOrigin = rowHostStr.flatMap(URL.init(string:)) ?? origin
                    let resolvedURL: String = {
                        if rewrittenRowURL.hasPrefix("http://") || rewrittenRowURL.hasPrefix("https://") {
                            return rewrittenRowURL
                        }
                        if !rewrittenRowURL.hasPrefix("/"),
                           let tocPageURL,
                           let rel = URL(string: rewrittenRowURL, relativeTo: tocPageURL)?.absoluteURL.absoluteString {
                            return rel
                        }
                        return DynamicAPIMapper.resolveAssetURL(rewrittenRowURL, baseURL: nil, fallbackOrigin: rowOrigin ?? tocPageURL) ?? rewrittenRowURL
                    }()
                    let normResolved = LiveMangaSourceEngine.normalizedChapterComparisonURL(resolvedURL)
                    if let resolvedObj = URL(string: resolvedURL) {
                        // Allow single-movie `toc.js` that returns the watch/detail URL itself ONLY for cinema/shorts, never for comics/novels!
                        let detailCompareURL = isCinemaLike ? nil : bookURLObj
                        let verdict = LiveMangaSourceEngine.classifyChapterLink(
                            rawHref: rawURL,
                            resolvedURL: resolvedObj,
                            rawTitle: chName,
                            detailURL: detailCompareURL,
                            isAnime: isCinemaLike,
                            isFallbackAll: false
                        )
                        switch verdict {
                        case .reject:
                            continue
                        case .cta:
                            ctaCandidates.append((title: chName, resolvedURL: resolvedURL))
                            continue
                        case .primary:
                            break
                        }
                    }
                    guard seenPrimaryURLs.insert(normResolved).inserted else { continue }
                    collectedPrimaryRows.append((title: chName, resolvedURL: resolvedURL, row: row))
                    if collectedPrimaryRows.count >= 3_500 { break }
                }
                if collectedPrimaryRows.count >= 3_500 { break }
            }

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
                let hash = String(StableHash.sha256Hex(of: entry.resolvedURL).prefix(10))
                let chapScheme = "vbook://chap|\(zipURL)|\(entry.resolvedURL)"
                chapters.append(CatalogItem(
                    id: "\(work.id)-vb-\(hash)-\(chIdx)",
                    title: entry.title,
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
                    episode: extractedEp,
                    episodeTotal: collectedPrimaryRows.count,
                    detailURL: chapScheme,
                    introStart: rowSkip?.introStart,
                    introEnd: rowSkip?.introEnd,
                    outroStart: rowSkip?.outroStart,
                    outroEnd: rowSkip?.outroEnd
                ))
            }

            // Pass 2: Promote at most 1 distinct valid reader CTA as "Oneshot" ONLY if Pass 1 found 0 primary chapters
            if chapters.isEmpty,
               let promoted = ctaCandidates.first(where: { cand in
                   let normCand = LiveMangaSourceEngine.normalizedChapterComparisonURL(cand.resolvedURL)
                   return !normCand.isEmpty && (isCinemaLike || normCand != normBookURL)
               }) {
                let hash = String(StableHash.sha256Hex(of: promoted.resolvedURL).prefix(10))
                chapters.append(CatalogItem(
                    id: "\(work.id)-vb-cta-\(hash)",
                    title: isCinemaLike ? "Full / Tập 1" : "Oneshot",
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
                    detailURL: "vbook://chap|\(zipURL)|\(promoted.resolvedURL)",
                    introStart: detailSkipMarkers?.introStart,
                    introEnd: detailSkipMarkers?.introEnd,
                    outroStart: detailSkipMarkers?.outroStart,
                    outroEnd: detailSkipMarkers?.outroEnd
                ))
            }
        }

        let isComicWork = (work.kind == .manga || pkg.manifest.metadata.type?.lowercased() == "comic")

        // For multi-chapter comics when `toc.js` returns `[]` (e.g. site changed TOC class names), NEVER synthesize a fake chapter
        // pointing to `bookURL`! Instead fetch the detail HTML and extract real chapter links via `LiveMangaSourceEngine.parseWPMangaChapters`.
        if chapters.isEmpty && isComicWork, let detailPageURL = URL(string: bookURL) {
            let refererHeader = effectiveHost.isEmpty
                ? bookURL
                : (effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/"))
            var detailHTML = ""
            var finalDetailURL = detailPageURL
            var needWebView = false

            var req = URLRequest(url: detailPageURL)
            req.timeoutInterval = 10
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue(refererHeader, forHTTPHeaderField: "Referer")
            MeineFastCDN.applyFastTransport(to: &req)
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? detailPageURL.host)
                if (200..<300).contains(http.statusCode),
                   let decoded = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8),
                   !decoded.isEmpty {
                    if HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: decoded, title: "") {
                        needWebView = true
                    } else {
                        detailHTML = decoded
                        finalDetailURL = http.url ?? detailPageURL
                    }
                } else if http.statusCode == 403 || http.statusCode == 503 || http.statusCode == 429 {
                    needWebView = true
                }
            } else {
                needWebView = true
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

            if chapters.isEmpty && (needWebView || detailHTML.count < 24_000) {
                if case .html(let rendered, let finalURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                    url: detailPageURL,
                    referer: refererHeader,
                    timeout: 9.5
                ) {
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
            }
        }

        // Single-track movie / undeclared-TOC one-shot synthesis ONLY when `chap` exists and either:
        // - non-comic media (`cinema` / `shorts` / `music` / single-page `novel`) where `toc` is nil or succeeded with 0 rows, OR
        // - comic plugin that genuinely declares NO `toc` script at all (never synthesize a fake `bookURL` chapter when `toc.js` returned `[]`!).
        if chapters.isEmpty,
           pkg.manifest.script["chap"] != nil,
           (isComicWork ? (pkg.manifest.script["toc"] == nil) : (pkg.manifest.script["toc"] == nil || allTocWavesSucceeded)) {
            let hash = String(StableHash.sha256Hex(of: bookURL).prefix(10))
            let singleTitle = (work.kind == .cinema || work.kind == .shorts) ? "Full / Tập 1" : updated.title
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

        guard !chapters.isEmpty else { return nil }
        updated.episodes = chapters
        return updated
    }

    /// Extracts a clean HTTP(S) image URL from a vBook comic page entry (stripping `#script=...` fragments
    /// and trailing space-delimited DRM/metadata JSON payloads such as CuuTruyen's `"https://... [{\"x\":0...}]"`).
    static func sanitizeVBookImageURL(_ raw: String, fallbackOrigin: URL?) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.lowercased().hasPrefix("data:") else { return nil }
        let noFragment = trimmed.components(separatedBy: "#").first ?? trimmed
        let cleanToken: String = {
            if let spaceJSON = noFragment.range(of: #"\s+[\[\{]"#, options: .regularExpression) {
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
        return MangaImageURLUpgrader.upgrade(resolved).primaryURL
    }

    /// Resolves comic page URLs from `vbook://chap|<zipURL>|<chapURL>`
    static func resolveComicPages(detailSchemeURL: String) async -> [String] {
        guard let (pkg, _, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return [] }

        let lowerChap = chapURL.lowercased()
        if lowerChap.contains("cuutruyen"),
           let rx = try? NSRegularExpression(pattern: #"/chapters/(\d+)"#),
           let m = rx.firstMatch(in: chapURL, range: NSRange(chapURL.startIndex..., in: chapURL)),
           let idRange = Range(m.range(at: 1), in: chapURL) {
            let chapID = String(chapURL[idRange])
            let apiBase = (effectiveHost.isEmpty ? "https://hetcuutruyen.net" : effectiveHost).trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v2"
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
        }

        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL], overrideBaseHost: effectiveHost)
        let pageURLObj = URL(string: chapURL)
        let origin = pageURLObj.flatMap { URL(string: originPrefix(for: $0.absoluteString) ?? "") } ?? URL(string: effectiveHost)
        let fullChapterReferer: String? = {
            if chapURL.hasPrefix("http://") || chapURL.hasPrefix("https://") {
                return chapURL
            }
            if !effectiveHost.isEmpty {
                return effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
            }
            return nil
        }()

        var out: [String] = []
        if res.ok {
            if let arr = res.dataJSON.array {
                let imageKeys = ["link", "url", "src", "data", "image"]
                for entry in arr {
                    var rawLink: String? = entry.string
                    if rawLink == nil {
                        for ik in imageKeys {
                            if let s = entry[ik]?.string, !s.isEmpty {
                                rawLink = s
                                break
                            }
                        }
                    }
                    guard let rawLink,
                          let resolved = sanitizeVBookImageURL(rawLink, fallbackOrigin: pageURLObj ?? origin),
                          !MangaChapterPageResolver.isBannerOrPlaceholderImageURL(resolved) else { continue }
                    out.append(resolved)
                    if let hdrs = entry["headers"]?.object, !hdrs.isEmpty, let host = URL(string: resolved)?.host {
                        var hDict: [String: String] = [:]
                        for (k, v) in hdrs {
                            if let s = v.stringified, !s.isEmpty { hDict[k] = s }
                        }
                        if !hDict.isEmpty {
                            CloudHTTPAuthRegistry.shared.register(host: host, headers: hDict)
                        }
                    }
                }
            } else if let htmlOrText = res.dataJSON.string, !htmlOrText.isEmpty, let targetPageURL = pageURLObj ?? origin {
                let doc = HTMLParser.parse(htmlOrText, baseURL: targetPageURL)
                out = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: targetPageURL, selector: "", rawHTML: htmlOrText)
            }
        }

        let isDuaLeo = lowerChap.contains("dualeotruyen")

        // Fallback & DuaLeo V12 upgrade: if chap.js returned <= 2 pages (e.g. site banners only) or failed, inspect chapter HTML directly
        var fetchedHTML: String? = nil
        if (isDuaLeo && out.count < 3) || out.count <= 2, let pageURL = pageURLObj {
            var req = URLRequest(url: pageURL)
            req.timeoutInterval = 10
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            if let fullChapterReferer {
                req.setValue(fullChapterReferer, forHTTPHeaderField: "Referer")
            }
            MeineFastCDN.applyFastTransport(to: &req)
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse {
                SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? pageURL.host)
                let html = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) ?? ""
                fetchedHTML = html
                let resolvedPageURL = http.url ?? pageURL
                if (200..<300).contains(http.statusCode), !html.isEmpty {
                    if isDuaLeo {
                        let v12Pages = DuaLeoV10Decoder.extractPages(fromHTML: html, pageURL: resolvedPageURL)
                        if v12Pages.count > out.count {
                            out = v12Pages
                        }
                    }
                    if out.count < 3 {
                        let detailed = MangaChapterPageResolver.extractHTMLChapterImagesDetailed(html: html, pageURL: resolvedPageURL)
                        if detailed.pages.count > out.count {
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
        }

        // Escalate to offscreen WKWebView whenever `out.isEmpty` or chapter relies on <canvas>, JS image injection, or WebKit cookie challenge
        if out.count < 3, let pageURL = pageURLObj {
            let lowerHTML = (fetchedHTML ?? "").lowercased()
            let needsWebView = out.isEmpty
                || fetchedHTML == nil
                || isDuaLeo
                || lowerHTML.contains("<canvas")
                || lowerHTML.contains("__v7")
                || lowerHTML.contains("data-sv1")
                || lowerHTML.contains("cf-browser-verification")
                || lowerHTML.contains("just a moment")
            if needsWebView {
                let wvPages = await HeadlessWebViewFetcher.shared.extractChapterImagesViaWebView(
                    url: pageURL,
                    referer: fullChapterReferer,
                    timeout: 14.0
                ).filter { !MangaChapterPageResolver.isBannerOrPlaceholderImageURL($0) }
                if wvPages.count > out.count {
                    out = wvPages
                }
            }
        }

        if !out.isEmpty {
            registerImageHostHeaders(out, refererBase: fullChapterReferer ?? effectiveHost)
        }
        return out
    }

    /// Detailed novel chapter resolver surfacing plugin/decrypt errors to `NovelReaderView` instead of generic `"Chương trống"`.
    static func resolveNovelChapterDetailed(detailSchemeURL: String) async -> (title: String?, body: String?, error: String?) {
        guard let (pkg, _, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL) else {
            return (nil, nil, "Không tải được gói plugin vBook cho chương này.")
        }
        guard let chapFile = pkg.manifest.script["chap"] else {
            return (nil, nil, "Plugin \(pkg.manifest.metadata.name) không khai báo script chap.js.")
        }
        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL], overrideBaseHost: effectiveHost)
        guard res.ok else {
            return (nil, nil, res.error ?? "Plugin trả về lỗi khi tải chương.")
        }
        let rawHTML: String? = {
            if let s = res.dataJSON.string, !s.isEmpty { return s }
            if let obj = res.dataJSON.object {
                return obj["content"]?.string ?? obj["text"]?.string ?? obj["data"]?.string ?? obj["html"]?.string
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

    /// Resolves novel chapter text from `vbook://chap|<zipURL>|<chapURL>` while preserving clean paragraph breaks (`<p>`, `<br>`, `<div>`).
    static func resolveNovelChapter(detailSchemeURL: String) async -> (title: String?, body: String)? {
        let detailed = await resolveNovelChapterDetailed(detailSchemeURL: detailSchemeURL)
        guard let body = detailed.body, !body.isEmpty else { return nil }
        return (detailed.title, body)
    }

    static func formatNovelHTMLPreservingParagraphs(_ rawHTML: String) -> String {
        var s = rawHTML
            .replacingOccurrences(of: #"(?is)<(?:script|style|noscript|iframe)\b[^>]*>.*?</(?:script|style|noscript|iframe)>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<br\s*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)</(?:p|div|li|h[1-6]|blockquote)>"#, with: "\n\n", options: .regularExpression)
            .replacingOccurrences(of: #"(?i)<(?:p|div)\b[^>]*>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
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
        return s
    }

    private static func isDirectPlayableMediaURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        let noQuery = lower.components(separatedBy: "?").first?.components(separatedBy: "#").first ?? lower
        let mediaExts = [".m3u8", ".mp4", ".m4v", ".mov", ".mp3", ".m4a", ".aac", ".flac", ".ogg", ".opus", ".wav", ".webm", ".ts", ".mpd"]
        if mediaExts.contains(where: { noQuery.hasSuffix($0) }) { return true }
        if lower.contains(".m3u8?") || lower.contains(".m3u8&") || lower.contains(".mp4?") || lower.contains(".mp4&")
            || lower.contains("/hls/") || lower.contains("format=m3u8") || lower.contains("type=m3u8")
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
            "player.vimeo.com", "dailymotion.com/embed", "ok.ru/videoembed",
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
        guard let (pkg, zipURL, chapURL, effectiveHost) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return nil }
        let chapRes = await VBookJSRuntime.executeScript(
            named: chapFile,
            in: pkg,
            arguments: [chapURL],
            overrideBaseHost: effectiveHost
        )
        guard chapRes.ok else { return nil }

        let tracks: [JSONValue] = {
            if let arr = chapRes.dataJSON.array, !arr.isEmpty { return arr }
            if chapRes.dataJSON != .null { return [chapRes.dataJSON] }
            return []
        }()
        guard !tracks.isEmpty else { return nil }

        let chapSkip = SourceSkipMarkerParser.parse(fromJSONValue: chapRes.dataJSON)
        return await resolveTracksCore(
            pkg: pkg,
            zipURL: zipURL,
            effectiveHost: effectiveHost,
            tracks: tracks,
            initialSkipMarkers: chapSkip
        )
    }

    private static let rejectedVBookSubtitleKinds: Set<String> = [
        "thumbnails", "thumbnail", "chapters", "chapter", "metadata", "sprites", "sprite"
    ]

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

        func extractHeaders(from obj: [String: JSONValue]) -> [String: String] {
            var out: [String: String] = [:]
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
            if out["Referer"] == nil, let host = obj["host"]?.string, host.hasPrefix("http") {
                let rwHost = VBookDomainOverrideRegistry.rewriteString(host, originalBaseHost: pkg.baseHost, effectiveBaseHost: effectiveHost)
                out["Referer"] = rwHost.hasSuffix("/") ? rwHost : (rwHost + "/")
            } else if out["Referer"] == nil, !effectiveHost.isEmpty {
                out["Referer"] = effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
            }
            return out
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

        func registerHeaders(_ hdrs: [String: String], for streamURL: String) {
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

        func recordResolved(rawData: String, headers: [String: String], declaredType: String?, hostHint: String?, title: String) async {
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
                    if resolvedURLs.isEmpty && !headers.isEmpty { firstHeaders = headers }
                    registerHeaders(headers, for: embed)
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

            // 3) Raw inline HTML (<iframe ...> or <video ...>)
            if trimmed.hasPrefix("<") && (trimmed.lowercased().contains("<iframe") || trimmed.lowercased().contains("<video") || trimmed.lowercased().contains("<script")) {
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

            let isExplicitWV = (lowerType == "webview" || lowerType == "web" || lowerType == "iframe") || isKnownWebEmbedHost(rewrittenURL)
            if isExplicitWV || (!isDirectPlayableMediaURL(rewrittenURL) && lowerType != "native" && lowerType != "hls" && lowerType != "mp4") {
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
            if resolvedURLs.isEmpty && !headers.isEmpty {
                firstHeaders = headers
            }
            registerHeaders(headers, for: rewrittenURL)
            if !resolvedURLs.contains(rewrittenURL) {
                resolvedURLs.append(rewrittenURL)
            }
        }

        let candidateTracks = Array(tracks.prefix(8))
        for (idx, tr) in candidateTracks.enumerated() {
            if skipMarkers == nil {
                skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: tr)
            }
            if let trObj = tr.object { extractSubtitles(from: trObj) }
            let trackTitle = (tr["title"]?.string ?? tr["name"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let serverLabel = (trackTitle?.isEmpty == false) ? trackTitle! : "Server \(idx + 1)"
            let directTrackURL = firstTrackString(in: tr, keys: ["url", "file", "src", "data"]) ?? tr.string ?? ""
            let trackData = tr["data"]?.string ?? tr.string ?? directTrackURL
            let trType = tr["type"]?.string
            guard !trackData.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { continue }

            var handledByTrackScript = false
            if let trackFile {
                let trRes = await VBookJSRuntime.executeScript(
                    named: trackFile,
                    in: pkg,
                    arguments: [trackData],
                    overrideBaseHost: effectiveHost
                )
                if trRes.ok {
                    if skipMarkers == nil {
                        skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: trRes.dataJSON)
                    }
                    if case .object(let obj) = trRes.dataJSON {
                        extractSubtitles(from: obj)
                        let hdrs = extractHeaders(from: obj)
                        let hostHint = obj["host"]?.string
                        if let stream = firstTrackString(in: trRes.dataJSON, keys: ["data", "url", "file", "src"]) {
                            await recordResolved(rawData: stream, headers: hdrs, declaredType: obj["type"]?.string ?? trType, hostHint: hostHint, title: serverLabel)
                            handledByTrackScript = true
                        } else if let nestedArr = obj["data"]?.array ?? obj["tracks"]?.array ?? obj["sources"]?.array {
                            for (nIdx, item) in nestedArr.enumerated() {
                                if skipMarkers == nil {
                                    skipMarkers = SourceSkipMarkerParser.parse(fromJSONValue: item)
                                }
                                if let itemObj = item.object { extractSubtitles(from: itemObj) }
                                let itemHdrs = item.object.map(extractHeaders) ?? hdrs
                                let nTitle = item["title"]?.string ?? "\(serverLabel) #\(nIdx + 1)"
                                if let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src"]) {
                                    await recordResolved(rawData: s, headers: itemHdrs.isEmpty ? hdrs : itemHdrs, declaredType: item["type"]?.string ?? obj["type"]?.string, hostHint: item["host"]?.string ?? hostHint, title: nTitle)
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
                            if let s = item.string ?? firstTrackString(in: item, keys: ["data", "url", "file", "src"]) {
                                await recordResolved(rawData: s, headers: hdrs, declaredType: item["type"]?.string ?? trType, hostHint: item["host"]?.string, title: nTitle)
                                handledByTrackScript = true
                            }
                        }
                    } else if let stream = trRes.dataJSON.string {
                        let fallbackHdr = effectiveHost.isEmpty ? [:] : ["Referer": effectiveHost + "/"]
                        await recordResolved(rawData: stream, headers: fallbackHdr, declaredType: trType, hostHint: nil, title: serverLabel)
                        handledByTrackScript = true
                    }
                }
            }

            if !handledByTrackScript && !directTrackURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hdrs = tr.object.map(extractHeaders) ?? (effectiveHost.isEmpty ? [:] : ["Referer": effectiveHost + "/"])
                await recordResolved(rawData: directTrackURL, headers: hdrs, declaredType: trType, hostHint: tr["host"]?.string, title: serverLabel)
            }

            // Once the primary/first playable track resolves (`!resolvedURLs.isEmpty` or `!webCandidates.isEmpty`),
            // DO NOT serially run `track.js` for the remaining backup mirrors! Encode remaining tracks lazily as `vbook://track|...`.
            if !resolvedURLs.isEmpty || !webCandidates.isEmpty {
                if idx + 1 < candidateTracks.count {
                    for remTrack in candidateTracks[(idx + 1)...] {
                        if let lazyScheme = makeLazyTrackScheme(zipURL: zipURL, effectiveHost: effectiveHost, track: remTrack) {
                            lazyBackupMirrors.append(lazyScheme)
                        }
                    }
                }
                break
            }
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
                if let node = doc.selectFirst("iframe[src], iframe[data-src], video[src], video source[src]") {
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
        // unwrap Google Drive `/preview`, direct `.mp4`/`.m3u8` URLs, and known embed hosts (YouTube, Abyss/Hydrax, StreamC) to native AVPlayer/VLCKit!
        for cand in webCandidates.prefix(4) {
            guard let urlString = extractCandidateInspectableURL(cand) else { continue }
            var baseHdrs = cand.headers
            if baseHdrs["Referer"] == nil && baseHdrs["referer"] == nil {
                if let b = cand.baseURL, !b.isEmpty {
                    baseHdrs["Referer"] = b.hasSuffix("/") ? b : (b + "/")
                } else if !effectiveHost.isEmpty {
                    baseHdrs["Referer"] = effectiveHost.hasSuffix("/") ? effectiveHost : (effectiveHost + "/")
                }
            }

            // 1) Google Drive `/file/d/<id>/preview`, `/view`, `docs.google.com/...` -> Native DrivePlaybackResolver / DrivePublicResolver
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
                    registerHeaders(driveHdrs, for: primaryStr)
                    for m in extraMirrors {
                        registerHeaders(driveHdrs, for: m)
                    }
                    return VBookResolvedTrack(
                        streamURL: primaryStr,
                        headers: driveHdrs,
                        mirrors: mergeWithLazyMirrors(extraMirrors, excluding: primaryStr),
                        mirrorHeaders: mirrorHeaders,
                        subtitles: subtitles,
                        webCandidates: webCandidates,
                        prefersWebView: false,
                        skipMarkers: skipMarkers
                    )
                }
                if let dlURL = DrivePublicResolver.directDownload(fileID: fileID, resourceKey: rk) ?? URL(string: urlString) {
                    let direct = await DrivePublicResolver.resolveDirectPlayableURL(for: dlURL, playIntent: true)
                    if direct.errorMessage == nil {
                        let directStr = direct.url.absoluteString
                        registerHeaders(driveHdrs, for: directStr)
                        return VBookResolvedTrack(
                            streamURL: directStr,
                            headers: driveHdrs,
                            mirrors: mergeWithLazyMirrors([], excluding: directStr),
                            mirrorHeaders: mirrorHeaders,
                            subtitles: subtitles,
                            webCandidates: webCandidates,
                            prefersWebView: false,
                            skipMarkers: skipMarkers
                        )
                    }
                }
            }

            // 2) Direct `.mp4` or `.m3u8` URL wrapped in `type: "webview"` or `<iframe src="...">`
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

            // 3) Known native embed extractors (YouTube, Abyss/Hydrax, StreamVSMov, StreamC)
            if let known = await VaxUpstreamEngine.resolveKnownEmbedHostIfMatched(urlString, headers: baseHdrs, skipMarkers: skipMarkers),
               !known.streamURL.isEmpty,
               !LiveMangaSourceEngine.isBlockedSentinelStreamURL(known.streamURL) {
                var mergedHdrs = baseHdrs
                for (k, v) in known.headers where !v.isEmpty {
                    mergedHdrs[k] = v
                }
                for sub in known.subtitles where !sub.url.isEmpty {
                    if !subtitles.contains(where: { $0.url == sub.url }) {
                        subtitles.append((label: sub.label.isEmpty ? "Phụ đề" : sub.label, url: sub.url))
                    }
                }
                registerHeaders(mergedHdrs, for: known.streamURL)
                return VBookResolvedTrack(
                    streamURL: known.streamURL,
                    headers: mergedHdrs,
                    mirrors: mergeWithLazyMirrors([], excluding: known.streamURL),
                    mirrorHeaders: mirrorHeaders,
                    subtitles: subtitles,
                    webCandidates: webCandidates,
                    prefersWebView: false,
                    skipMarkers: known.skipMarkers ?? skipMarkers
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

    private static func unpackChapScheme(_ schemeURL: String) async -> (LoadedVBookPackage, String, String, String)? {
        guard schemeURL.hasPrefix("vbook://") else { return nil }
        let stripped = String(schemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "chap" else { return nil }
        let zipURL = parts[1]
        guard let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else { return nil }
        let effectiveHost = VBookDomainOverrideRegistry.shared.effectiveBaseHost(for: pkg, zipURL: zipURL)
        let rewrittenChapURL = VBookDomainOverrideRegistry.rewriteString(
            parts[2],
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
            guard let rawName = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !rawName.isEmpty,
                  let rawLink = row["link"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !rawLink.isEmpty else {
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
