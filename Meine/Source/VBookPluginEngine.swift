import CommonCrypto
import CryptoKit
import Foundation
import JavaScriptCore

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
        let lower = type.lowercased()
        switch lower {
        case "comic", "manga", "manhua", "manhwa", "webtoon": return .manga
        case "video", "movie", "anime", "film", "cinema", "short", "drama", "tv": return .cinema
        case "audio", "music", "podcast", "radio": return .music
        default:
            if lower.contains("comic") || lower.contains("manga") { return .manga }
            if lower.contains("video") || lower.contains("movie") || lower.contains("anime") { return .cinema }
            if lower.contains("audio") || lower.contains("music") { return .music }
            return .novel
        }
    }

    var isSupportedContentType: Bool {
        // Keep all valid repo types so Meine does not drop 40+ extensions from mixed vBook repositories.
        let t = type.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !t.isEmpty || t.isEmpty
    }

    var isNSFW: Bool {
        tag?.lowercased().contains("nsfw") == true
            || name.lowercased().contains("hentai")
            || description.lowercased().contains("18+")
    }
}

struct VBookRepoIndex: Sendable {
    var repoURL: String
    var author: String
    var description: String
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
            || lower.contains("/vbook_comic.json")
            || lower.contains("/vbook_novel.json")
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
        return VBookRepoIndex(
            repoURL: repoURL,
            author: meta?["author"]?.string ?? "vBook Repository",
            description: meta?["description"]?.string ?? "",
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

    static func makeManifest(from entry: VBookRepoEntry, repoURL: String? = nil) -> SourceManifest {
        let slug = String(StableHash.sha256Hex(of: "\(entry.path)|\(entry.source)|\(entry.name)").prefix(10))
        let kind = entry.mediaKind
        let accent: String = {
            switch kind {
            case .manga: return "#E11D48"
            case .cinema: return "#2563EB"
            case .music: return "#7C3AED"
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
                eyebrow: "VBOOK · \(entry.type.uppercased())",
                tagline: entry.description.isEmpty ? (URL(string: entry.source)?.host ?? "vBook Extension") : entry.description,
                iconSymbol: kind.symbol,
                accentHex: accent,
                fontStyle: kind == .novel ? "editorialSerif" : "cleanSans",
                cardStyle: "glass",
                defaultLayout: kind == .manga ? "grid3" : (kind == .music ? "trackList" : "grid2")
            ),
            upstreams: [
                UpstreamDescriptor(
                    id: "vbook-\(slug)",
                    kind: .vbookJS,
                    config: .object(cfg)
                )
            ],
            mirrors: [],
            home: nil,
            catalog: []
        )
    }

    static func makeManifestFromPluginZipURL(_ zipURL: URL, customName: String? = nil, defaultKind: MediaKind = .novel) -> SourceManifest {
        let fallbackName = zipURL.deletingLastPathComponent().lastPathComponent
        let title = (customName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false)
            ? customName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : (fallbackName.isEmpty || fallbackName == "/" ? "vBook Plugin" : fallbackName.capitalized)
        let entry = VBookRepoEntry(
            name: title,
            author: "vBook",
            path: zipURL.absoluteString,
            version: 1,
            source: "",
            icon: nil,
            description: "Tiện ích mở rộng vBook (.zip)",
            type: defaultKind == .manga ? "comic" : (defaultKind == .cinema ? "video" : (defaultKind == .music ? "audio" : "novel")),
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

    var baseHost: String {
        (manifest.metadata.source ?? "").trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
    }

    var mediaKind: MediaKind {
        let lower = (manifest.metadata.type ?? "novel").lowercased()
        switch lower {
        case "comic", "manga", "manhua", "manhwa", "webtoon": return .manga
        case "video", "movie", "anime", "film", "cinema", "short", "drama", "tv": return .cinema
        case "audio", "music", "podcast", "radio": return .music
        default:
            if lower.contains("comic") || lower.contains("manga") { return .manga }
            if lower.contains("video") || lower.contains("movie") || lower.contains("anime") { return .cinema }
            if lower.contains("audio") || lower.contains("music") { return .music }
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
        let key = StableHash.sha256Hex(of: zipURL)
        memory.removeValue(forKey: key)
        inFlight[key]?.cancel()
        inFlight.removeValue(forKey: key)
        try? FileManager.default.removeItem(at: rootDir.appendingPathComponent(key, isDirectory: true))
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
                var downloaded: Data? = nil
                var candURLs = MeineFastCDN.edgeAcceleratedURLs(for: clean, preferOrigin: false)
                let trimmedOrig = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmedOrig.isEmpty && !candURLs.contains(trimmedOrig) {
                    candURLs.append(trimmedOrig)
                }
                for cand in candURLs {
                    guard let candURL = URL(string: cand) else { continue }
                    var req = URLRequest(url: candURL)
                    req.timeoutInterval = 12
                    req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    MeineFastCDN.applyFastTransport(to: &req)
                    if let (d, resp) = try? await MeineNetwork.apiSession.data(for: req),
                       (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                       !d.isEmpty {
                        downloaded = d
                        break
                    }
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

// MARK: - Native JavaScriptCore vBook Script Sandbox Runner

enum VBookJSRuntime {
    private static let loadDirectiveRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"load\s*\(\s*['"]([^'"]+)['"]\s*\)\s*;?"#
    )

    private static func lookupScript(_ name: String, in scripts: [String: String]) -> String? {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        if let direct = scripts[clean] { return direct }
        let noDot = clean.hasPrefix("./") ? String(clean.dropFirst(2)) : clean
        if let hit = scripts[noDot] { return hit }
        let base = (noDot as NSString).lastPathComponent
        return scripts[base]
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

    /// Executes a vBook JS script (`execute(arg1, arg2, ...)`) off-MainActor inside an isolated `JSContext`.
    static func executeScript(
        named scriptName: String,
        in package: LoadedVBookPackage,
        arguments: [String] = []
    ) async -> VBookJSResult {
        guard let rawCode = lookupScript(scriptName, in: package.scripts) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không tìm thấy script \(scriptName) trong plugin \(package.manifest.metadata.name).")
        }
        let expandedCode = preprocessLoads(rawCode, scripts: package.scripts)
        return await withCheckedContinuation { cont in
            Self.jsWorkerQueue.async {
                let result = runSynchronously(
                    code: expandedCode,
                    pluginID: package.pluginID,
                    baseHost: package.baseHost,
                    arguments: arguments,
                    configDefaults: package.manifest.defaultConfigValues
                )
                cont.resume(returning: result)
            }
        }
    }

    /// Dedicated concurrent GCD queue for synchronous JavaScriptCore + blocking HTTP bridge calls
    /// so Swift Concurrency's cooperative thread pool is NEVER starved by `DispatchSemaphore.wait`.
    private static let jsWorkerQueue = DispatchQueue(
        label: "app.meine.vbook.js.worker",
        qos: .userInitiated,
        attributes: .concurrent
    )

    /// Pure synchronous `JSContext` execution (runs on `jsWorkerQueue`, also directly unit-testable!).
    static func runSynchronously(
        code: String,
        pluginID: String,
        baseHost: String,
        arguments: [String] = [],
        configDefaults: [String: String] = [:],
        mockFetch: ((String, [String: Any]) -> (status: Int, url: String, headers: [String: String], body: Data))? = nil
    ) -> VBookJSResult {
        guard let vm = JSVirtualMachine(), let ctx = JSContext(virtualMachine: vm) else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Không khởi tạo được JavaScriptCore.")
        }

        var capturedException: String?
        ctx.exceptionHandler = { _, exc in
            capturedException = exc?.toString()
        }

        // Handle-indexed DOM node store (owned solely by this single-run JSContext)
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

        // 1) Native HTTP bridge: __nativeFetch(url, optionsJSON) -> JSON string { ok, status, statusText, url, headers, bodyBase64 }
        let nativeFetch: @convention(block) (String, String) -> String = { rawURL, optsJSON in
            let parsedOpts: [String: Any] = {
                guard let d = optsJSON.data(using: .utf8),
                      let obj = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else { return [:] }
                return obj
            }()

            if let mockFetch {
                let r = mockFetch(rawURL, parsedOpts)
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

            var targetStr = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if targetStr.hasPrefix("//") { targetStr = "https:" + targetStr }
            else if targetStr.hasPrefix("/") && !baseHost.isEmpty { targetStr = baseHost + targetStr }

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

            let method = (parsedOpts["method"] as? String ?? "GET").uppercased()
            let cacheableGET = (method == "GET") && ((parsedOpts["headers"] as? [String: Any])?["Authorization"] == nil)
            let cacheKey = finalURL.absoluteString
            if cacheableGET, let cached = Self.fastFetchCacheGet(cacheKey) {
                return cached
            }

            var req = URLRequest(url: finalURL)
            req.httpMethod = method
            let timeoutMs = (parsedOpts["timeout"] as? Double) ?? 11_000
            req.timeoutInterval = min(max(timeoutMs / 1000.0, 3.5), 18.0)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            req.setValue("vi-VN,vi;q=0.9,zh-CN;q=0.7,en-US;q=0.6", forHTTPHeaderField: "Accept-Language")
            req.setValue("text/html,application/xhtml+xml,application/json,*/*;q=0.8", forHTTPHeaderField: "Accept")
            MeineFastCDN.applyFastTransport(to: &req)

            if let hdrs = parsedOpts["headers"] as? [String: Any] {
                for (k, v) in hdrs {
                    req.setValue("\(v)", forHTTPHeaderField: k)
                }
            }
            if req.value(forHTTPHeaderField: "Referer") == nil, !baseHost.isEmpty {
                req.setValue(baseHost.hasSuffix("/") ? baseHost : (baseHost + "/"), forHTTPHeaderField: "Referer")
            }
            CloudHTTPAuthRegistry.shared.apply(to: &req)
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
            }
            let box = Box()
            let task = MeineNetwork.apiSession.dataTask(with: req) { data, resp, _ in
                box.data = data
                box.response = resp
                sem.signal()
            }
            task.resume()
            let waitRes = sem.wait(timeout: .now() + req.timeoutInterval + 1.0)
            if waitRes == .timedOut {
                task.cancel()
                return #"{"ok":false,"status":504,"statusText":"Timeout","url":"","headers":{},"bodyBase64":""}"#
            }

            // Automatic http -> https upgrade retry if plain http failed without response
            if box.response == nil, finalURL.scheme?.lowercased() == "http",
               var httpsComps = URLComponents(url: finalURL, resolvingAgainstBaseURL: false) {
                httpsComps.scheme = "https"
                if let httpsURL = httpsComps.url {
                    var retryReq = req
                    retryReq.url = httpsURL
                    let retrySem = DispatchSemaphore(value: 0)
                    let retryTask = MeineNetwork.apiSession.dataTask(with: retryReq) { d, r, _ in
                        box.data = d
                        box.response = r
                        retrySem.signal()
                    }
                    retryTask.resume()
                    _ = retrySem.wait(timeout: .now() + min(req.timeoutInterval, 8.0))
                }
            }

            let http = box.response as? HTTPURLResponse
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
            if looksCF, method == "GET" {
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
                Task.detached(priority: .userInitiated) {
                    if wantsJSON,
                       let jsonData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(
                           url: finalURL,
                           origin: sameHostOrigin,
                           timeout: 13.0
                       ),
                       !jsonData.isEmpty {
                        cfBox.status = 200
                        cfBox.url = finalURL.absoluteString
                        cfBox.data = jsonData
                    } else if case .html(let renderedHTML, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                        url: finalURL,
                        referer: refererHeader,
                        timeout: 13.0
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
                _ = cfSem.wait(timeout: .now() + 15.0)
                if let cfStatus = cfBox.status, let cfData = cfBox.data, !cfData.isEmpty {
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

        // 1b) Real Headless WKWebView Bridge for `Engine.newBrowser()` (supports 67+ Cloudflare/SPA/video vBook plugins!)
        let nativeBrowserLaunch: @convention(block) (String, Double) -> String = { rawURL, timeoutMs in
            var targetStr = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
            if targetStr.hasPrefix("//") { targetStr = "https:" + targetStr }
            else if targetStr.hasPrefix("/") && !baseHost.isEmpty { targetStr = baseHost + targetStr }
            guard let targetURL = URL(string: targetStr) ?? targetStr.addingPercentEncoding(withAllowedCharacters: .urlFragmentAllowed).flatMap(URL.init(string:)) else {
                return #"{"ok":false,"url":"","html":"","urls":[]}"#
            }
            let budget = min(max(timeoutMs / 1000.0, 5.0), 15.0)
            let sem = DispatchSemaphore(value: 0)
            final class BrowserBox: @unchecked Sendable {
                var html: String = ""
                var url: String = ""
                var discoveredURLs: [String] = []
            }
            let bBox = BrowserBox()
            bBox.url = targetURL.absoluteString
            let ref = baseHost.isEmpty ? nil : (baseHost.hasSuffix("/") ? baseHost : (baseHost + "/"))
            Task.detached(priority: .userInitiated) {
                if case .html(let rendered, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                    url: targetURL,
                    referer: ref,
                    timeout: budget
                ) {
                    bBox.html = rendered
                    bBox.url = navURL.absoluteString
                    bBox.discoveredURLs = Self.extractEmbeddedMediaAndAPIURLs(fromHTML: rendered, baseURL: navURL)
                }
                sem.signal()
            }
            _ = sem.wait(timeout: .now() + budget + 2.0)
            let out: [String: Any] = [
                "ok": !bBox.html.isEmpty,
                "url": bBox.url,
                "html": bBox.html,
                "urls": bBox.discoveredURLs
            ]
            if let d = try? JSONSerialization.data(withJSONObject: out), let s = String(data: d, encoding: .utf8) {
                return s
            }
            return #"{"ok":false,"url":"","html":"","urls":[]}"#
        }
        ctx.setObject(nativeBrowserLaunch, forKeyedSubscript: "__nativeBrowserLaunch" as NSString)

        // 1c) Native CryptoJS Primitives (MD5, SHA1, SHA256, HMAC-SHA256, AES-CBC/ECB) for 22+ vBook plugins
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
            guard let inData = Data(base64Encoded: cipherOrPlainB64),
                  var keyData = Data(base64Encoded: keyB64), !keyData.isEmpty else { return "" }
            if keyData.count != 16 && keyData.count != 24 && keyData.count != 32 {
                if keyData.count < 16 { keyData.append(Data(count: 16 - keyData.count)) }
                else if keyData.count < 24 { keyData.append(Data(count: 24 - keyData.count)) }
                else if keyData.count < 32 { keyData.append(Data(count: 32 - keyData.count)) }
                else { keyData = keyData.prefix(32) }
            }
            let ivData = Data(base64Encoded: ivB64)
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
        ctx.setObject(nativeCryptoHash, forKeyedSubscript: "__cryptoHash" as NSString)
        ctx.setObject(nativeCryptoHMAC, forKeyedSubscript: "__cryptoHMAC" as NSString)
        ctx.setObject(nativeCryptoAES, forKeyedSubscript: "__cryptoAES" as NSString)

        // 2) Native Base64 <-> Multi-Charset (UTF-8 / GBK / GB18030 / Big5 / Shift_JIS / EUC-KR / Latin1) decode bridge
        let nativeDecodeBase64: @convention(block) (String, String) -> String = { b64, charset in
            guard let data = Data(base64Encoded: b64) else { return "" }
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

        // 3) Native HTML DOM + CSS Selector bridge
        let defaultBaseURL = URL(string: baseHost)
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
            let clamped = max(0, min(ms, 4000))
            Thread.sleep(forTimeInterval: Double(clamped) / 1000.0)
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
        ctx.setObject(baseHost, forKeyedSubscript: "__baseHost" as NSString)

        // 5) Inject vBook JS Standard Library Prelude (`Response`, `Html`, `fetch`, `Http`, `UserAgent`, `Console`, `Log`, `localStorage`, `Base64`, `sleep`, `Engine`, `CryptoJS`)
        ctx.evaluateScript(Self.vbookPreludeJS)
        // Only inject `BASE_URL` and `configDefaults` when the plugin script does not re-declare them with `let`/`const`
        // (ES6/JSC throws `SyntaxError: Can't create duplicate variable that shadows a global property` if a global collides with top-level `let`/`const`!).
        let hasLexicalDecl: (String) -> Bool = { ident in
            let escaped = NSRegularExpression.escapedPattern(for: ident)
            return code.range(of: #"(?:^|[\r\n;{])\s*(?:let|const)\s+"# + escaped + #"\b"#, options: .regularExpression) != nil
        }
        if !hasLexicalDecl("BASE_URL") {
            ctx.setObject(baseHost, forKeyedSubscript: "BASE_URL" as NSString)
        }
        for (cfgKey, cfgVal) in configDefaults where !hasLexicalDecl(cfgKey) {
            ctx.setObject(cfgVal, forKeyedSubscript: cfgKey as NSString)
        }

        // 6) Evaluate plugin script and invoke `execute(...arguments)`
        ctx.evaluateScript(code)
        if let err = capturedException {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Lỗi JS: \(err)")
        }

        guard let executeFn = ctx.objectForKeyedSubscript("execute"), !executeFn.isUndefined else {
            return VBookJSResult(ok: false, dataJSON: .null, data2: nil, error: "Script không định nghĩa hàm execute().")
        }

        let rawReturn = executeFn.call(withArguments: arguments)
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
        let pattern = #"https?:\\?/\\?/[^\s"'<>\\)]+(?:\.m3u8|\.mp4|\.mpd|\.jpg|\.jpeg|\.png|\.webp|/api/|/embed/|/player)[^\s"'<>\\)]*"#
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
        chrome: function() { return "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36"; }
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
    function atob(s) { return __decodeB64(String(s || ""), "utf-8"); }
    function btoa(s) { return __encodeB64(String(s || "")); }
    var Base64 = {
        encode: function(s) { return btoa(s); },
        decode: function(s, charset) { return __decodeB64(String(s || ""), charset || "utf-8"); }
    };
    function sleep(ms) { __sleep(Number(ms || 0) | 0); }

    // Native-accelerated CryptoJS compatibility bridge (MD5, SHA1, SHA256, HMAC, AES CBC/ECB)
    function __WordWrap(b64, hexStr) {
        this._b64 = b64 || "";
        this._hex = hexStr || "";
    }
    __WordWrap.prototype.toString = function(enc) {
        if (!enc) return this._hex || __decodeB64(this._b64, "utf-8");
        if (enc === CryptoJS.enc.Base64) return this._b64 || btoa(this._hex);
        if (enc === CryptoJS.enc.Hex) return this._hex || __b64ToHex(this._b64);
        if (enc === CryptoJS.enc.Latin1) return __decodeB64(this._b64, "latin1");
        return __decodeB64(this._b64, "utf-8");
    };
    function __hexToB64(hex) {
        var h = String(hex || "").replace(/[^0-9a-fA-F]/g, "");
        var raw = "";
        for (var i = 0; i + 1 < h.length; i += 2) raw += String.fromCharCode(parseInt(h.substr(i, 2), 16));
        return btoa(raw);
    }
    function __b64ToHex(b64) {
        var raw = __decodeB64(String(b64 || ""), "latin1");
        var out = "";
        for (var i = 0; i < raw.length; i++) {
            var hx = (raw.charCodeAt(i) & 0xff).toString(16);
            out += (hx.length < 2 ? "0" : "") + hx;
        }
        return out;
    }
    function __toB64Arg(v) {
        if (v instanceof __WordWrap) return v._b64 || __hexToB64(v._hex);
        return btoa(String(v || ""));
    }
    var CryptoJS = {
        enc: {
            Utf8: {
                parse: function(s) { return new __WordWrap(btoa(String(s || "")), ""); },
                stringify: function(w) { return w instanceof __WordWrap ? __decodeB64(w._b64, "utf-8") : String(w || ""); }
            },
            Base64: {
                parse: function(s) { return new __WordWrap(String(s || ""), ""); },
                stringify: function(w) { return w instanceof __WordWrap ? w._b64 : btoa(String(w || "")); }
            },
            Hex: {
                parse: function(s) { return new __WordWrap(__hexToB64(s), String(s || "")); },
                stringify: function(w) { return w instanceof __WordWrap ? (w._hex || __b64ToHex(w._b64)) : String(w || ""); }
            },
            Latin1: {
                parse: function(s) { return new __WordWrap(btoa(String(s || "")), ""); },
                stringify: function(w) { return w instanceof __WordWrap ? __decodeB64(w._b64, "latin1") : String(w || ""); }
            }
        },
        mode: { CBC: "cbc", ECB: "ecb" },
        pad: { Pkcs7: true, NoPadding: false, ZeroPadding: false },
        MD5: function(s) { var h = __cryptoHash("md5", String(s || "")); return new __WordWrap(__hexToB64(h), h); },
        SHA1: function(s) { var h = __cryptoHash("sha1", String(s || "")); return new __WordWrap(__hexToB64(h), h); },
        SHA256: function(s) { var h = __cryptoHash("sha256", String(s || "")); return new __WordWrap(__hexToB64(h), h); },
        HmacSHA256: function(msg, key) { var h = __cryptoHMAC("sha256", String(msg || ""), String(key || "")); return new __WordWrap(__hexToB64(h), h); },
        HmacSHA1: function(msg, key) { var h = __cryptoHMAC("sha1", String(msg || ""), String(key || "")); return new __WordWrap(__hexToB64(h), h); },
        AES: {
            decrypt: function(cipher, key, cfg) {
                var cB64 = (typeof cipher === "string") ? cipher : (cipher && cipher.ciphertext ? __toB64Arg(cipher.ciphertext) : __toB64Arg(cipher));
                var kB64 = __toB64Arg(key);
                var ivB64 = (cfg && cfg.iv) ? __toB64Arg(cfg.iv) : "";
                var mode = (cfg && cfg.mode) ? String(cfg.mode) : (ivB64 ? "cbc" : "ecb");
                var pkcs7 = (cfg && cfg.padding !== undefined) ? !!cfg.padding : true;
                var ptB64 = __cryptoAES("decrypt", cB64, kB64, ivB64, mode, pkcs7);
                return new __WordWrap(ptB64, "");
            },
            encrypt: function(plain, key, cfg) {
                var pB64 = __toB64Arg(plain);
                var kB64 = __toB64Arg(key);
                var ivB64 = (cfg && cfg.iv) ? __toB64Arg(cfg.iv) : "";
                var mode = (cfg && cfg.mode) ? String(cfg.mode) : (ivB64 ? "cbc" : "ecb");
                var pkcs7 = (cfg && cfg.padding !== undefined) ? !!cfg.padding : true;
                var ctB64 = __cryptoAES("encrypt", pB64, kB64, ivB64, mode, pkcs7);
                var wrapped = new __WordWrap(ctB64, "");
                return { ciphertext: wrapped, toString: function(enc) { return enc ? wrapped.toString(enc) : ctB64; } };
            }
        }
    };

    function __VElement(id) {
        this._id = id;
    }
    __VElement.prototype.text = function() { return this._id ? __htmlText(this._id) : ""; };
    __VElement.prototype.ownText = function() { return this._id ? __htmlOwnText(this._id) : ""; };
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
        return new __VElement(pid);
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
        return new __VElement(nid);
    };
    __VElement.prototype.previousElementSibling = function() {
        var pid = this._id ? __htmlPrev(this._id) : 0;
        return new __VElement(pid);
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
        return list.size() > 0 ? list.first() : new __VElement(0);
    };
    __VElement.prototype.first = function() { return this; };
    __VElement.prototype.last = function() { return this; };
    __VElement.prototype.eq = function(i) { return (i === 0) ? this : new __VElement(0); };
    __VElement.prototype.isEmpty = function() { return !this._id; };
    __VElement.prototype.toString = function() { return this.html(); };

    function __VElements(list) {
        this._list = list || [];
        this.length = this._list.length;
        for (var i = 0; i < this._list.length; i++) {
            this[i] = this._list[i];
        }
    }
    __VElements.prototype.size = function() { return this._list.length; };
    __VElements.prototype.isEmpty = function() { return this._list.length === 0; };
    __VElements.prototype.get = function(i) { return (i >= 0 && i < this._list.length) ? this._list[i] : new __VElement(0); };
    __VElements.prototype.eq = function(i) { return this.get(i); };
    __VElements.prototype.first = function() { return this._list.length > 0 ? this._list[0] : new __VElement(0); };
    __VElements.prototype.last = function() { return this._list.length > 0 ? this._list[this._list.length - 1] : new __VElement(0); };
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
    __VElements.prototype.html = function() {
        var parts = [];
        for (var i = 0; i < this._list.length; i++) parts.push(this._list[i].html());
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
        return list.size() > 0 ? list.first() : new __VElement(0);
    };

    var Html = {
        parse: function(str, baseUrl) {
            return new __VElement(__htmlParse(String(str || ""), String(baseUrl || __baseHost || "")));
        },
        clean: function(str, tags) {
            var cleaned = __htmlClean(String(str || ""));
            return cleaned;
        }
    };

    var Engine = {
        newBrowser: function() {
            var _doc = new __VElement(0);
            var _html = "";
            var _url = "";
            var _urls = [];
            return {
                setUserAgent: function() { return this; },
                block: function() { return this; },
                urls: function() { return _urls.slice(); },
                launch: function(url, timeout) {
                    _url = String(url || "");
                    var rawJSON = __nativeBrowserLaunch(_url, Number(timeout || 10000));
                    var res = {};
                    try { res = JSON.parse(rawJSON); } catch (e) {}
                    if (res && res.ok && res.html) {
                        _url = res.url || _url;
                        _html = res.html || "";
                        _urls = Array.isArray(res.urls) ? res.urls : [];
                        _doc = Html.parse(_html, _url);
                    } else {
                        var fallback = fetch(_url, { method: "GET", headers: { "Accept": "text/html,application/xhtml+xml,application/json,*/*" }, timeout: timeout || 11000 });
                        _url = fallback.url || _url;
                        _html = fallback.text("utf-8") || "";
                        _urls = [];
                        _doc = Html.parse(_html, _url);
                    }
                    return _doc;
                },
                launchAsync: function(url) { return this.launch(url, 10000); },
                callJs: function(script, wait) {
                    return _doc;
                },
                waitUrl: function(pattern, timeout) {
                    if (pattern && _urls.length > 0) {
                        try {
                            var rx = new RegExp(String(pattern), "i");
                            for (var i = 0; i < _urls.length; i++) {
                                if (rx.test(_urls[i])) return _urls[i];
                            }
                        } catch (e) {}
                    }
                    return _urls[0] || _url;
                },
                html: function() { return _doc; },
                text: function() { return _html; },
                close: function() {}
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
        this._timeout = 11000;
    }
    __HttpReq.prototype.headers = function(h) { this._headers = h || {}; return this; };
    __HttpReq.prototype.params = function(q) { this._params = q || {}; return this; };
    __HttpReq.prototype.queries = function(q) { this._queries = q || {}; return this; };
    __HttpReq.prototype.body = function(b) { this._body = b; return this; };
    __HttpReq.prototype.timeout = function(t) { this._timeout = t || 11000; return this; };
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

private actor VBookHomeTabCache {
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

    func tabs(for pluginID: String) -> [JSONValue]? {
        guard let hit = cache[pluginID] else { return nil }
        if Date() >= hit.expiresAt {
            cache.removeValue(forKey: pluginID)
            return nil
        }
        return hit.tabs
    }

    func store(_ tabs: [JSONValue], for pluginID: String) {
        cache[pluginID] = Entry(tabs: tabs, expiresAt: Date().addingTimeInterval(600))
    }

    func cachedGenres(for pluginID: String) -> [SourceGenre]? {
        guard let hit = genreCache[pluginID] else { return nil }
        if Date() >= hit.expiresAt {
            genreCache.removeValue(forKey: pluginID)
            return nil
        }
        return hit.genres
    }

    func storeGenres(_ genres: [SourceGenre], for pluginID: String) {
        genreCache[pluginID] = GenreEntry(genres: genres, expiresAt: Date().addingTimeInterval(600))
    }

    func cursor(pluginID: String, scope: String, page: Int) -> String? {
        cursors["\(pluginID)|\(scope)|\(page)"]
    }

    func storeCursor(_ token: String?, pluginID: String, scope: String, page: Int) {
        guard let token, !token.isEmpty else { return }
        if cursors.count >= 400 { cursors.removeAll() }
        cursors["\(pluginID)|\(scope)|\(page)"] = token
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
        let cleanRef = refererBase.hasSuffix("/") ? refererBase : (refererBase + "/")
        let hdrs: [String: String] = [
            "Referer": cleanRef,
            "User-Agent": LiveMangaSourceEngine.browserUA
        ]
        var seenHosts = Set<String>()
        for raw in urls {
            guard let u = URL(string: raw),
                  let host = u.host?.lowercased(),
                  seenHosts.insert(host).inserted else { continue }
            CloudHTTPAuthRegistry.shared.register(
                host: host,
                headers: hdrs,
                allowHTTP: u.scheme?.lowercased() == "http"
            )
        }
    }

    private static func cachedOrFetchedGenres(for pkg: LoadedVBookPackage) async -> [SourceGenre] {
        if let cached = await VBookHomeTabCache.shared.cachedGenres(for: pkg.pluginID) {
            return cached
        }
        guard let genreFile = pkg.manifest.script["genre"] else { return [] }
        let res = await VBookJSRuntime.executeScript(named: genreFile, in: pkg)
        guard res.ok, let arr = res.dataJSON.array else { return [] }
        let mapped: [SourceGenre] = arr.compactMap { row in
            guard let title = row["title"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !title.isEmpty else { return nil }
            let script = row["script"]?.string ?? "gen.js"
            let input = row["input"]?.string ?? ""
            return SourceGenre(id: "\(script)|\(input)", name: title, slug: "\(script)|\(input)")
        }
        if !mapped.isEmpty {
            await VBookHomeTabCache.shared.storeGenres(mapped, for: pkg.pluginID)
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

        let origin = URL(string: pkg.baseHost)
        let kind = pkg.mediaKind

        // 1) Strict per-plugin Genre script if genre selected (NEVER cross-contaminate hosts or silently dump home page!)
        if let genre, !genre.name.isEmpty {
            let pluginGenres = await cachedOrFetchedGenres(for: pkg)
            var matchedScript: String? = nil
            var matchedInput: String? = nil

            let directParts = genre.slug.split(separator: "|", maxSplits: 1).map(String.init)
            if directParts.count == 2 {
                let sFile = directParts[0]
                let iArg = directParts[1]
                let belongsToHost: Bool = {
                    if let u = URL(string: iArg), let h = u.host?.lowercased(), let baseH = origin?.host?.lowercased() {
                        return h == baseH || h.hasSuffix("." + baseH) || baseH.hasSuffix("." + h)
                    }
                    return pluginGenres.contains(where: { $0.slug == genre.slug }) || pkg.manifest.script["genre"] == nil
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
            let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(pluginID: pkg.pluginID, scope: scope, page: page - 1) {
                prevCursor
            } else {
                "\(page)"
            }
            let res = await VBookJSRuntime.executeScript(named: scriptFile, in: pkg, arguments: [inputArg, pageArg])
            await VBookHomeTabCache.shared.storeCursor(res.data2, pluginID: pkg.pluginID, scope: scope, page: page)
            let items = stampDetailScheme(mapBookList(res.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, defaultKind: kind), zipURL: zipURL)
            return CatalogPageResult(items: items, hasNextPage: (res.data2?.isEmpty == false) && !items.isEmpty, nextPage: page + 1, error: res.ok ? nil : res.error)
        }

        // 2) Explore script if declared (page 1)
        if page == 1, let exploreFile = pkg.manifest.script["explore"] {
            let res = await VBookJSRuntime.executeScript(named: exploreFile, in: pkg)
            if res.ok, let sections = res.dataJSON.array {
                var all: [CatalogItem] = []
                for sec in sections {
                    if let itemsVal = sec["items"] {
                        all.append(contentsOf: stampDetailScheme(mapBookList(itemsVal, upstreamID: upstreamID, pkg: pkg, origin: origin, defaultKind: kind), zipURL: zipURL))
                    }
                }
                if !all.isEmpty {
                    return CatalogPageResult(items: all, hasNextPage: false, nextPage: 2, error: nil)
                }
            }
        }

        // 3) Home tabs (10-min cached so pages 2+ skip re-running home.js!) -> pick tab matching sort
        var homeError: String? = nil
        if let homeFile = pkg.manifest.script["home"] {
            let tabs: [JSONValue]?
            if let cached = await VBookHomeTabCache.shared.tabs(for: pkg.pluginID), !cached.isEmpty {
                tabs = cached
            } else {
                let homeRes = await VBookJSRuntime.executeScript(named: homeFile, in: pkg)
                if homeRes.ok, let fresh = homeRes.dataJSON.array, !fresh.isEmpty {
                    await VBookHomeTabCache.shared.store(fresh, for: pkg.pluginID)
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
                let tabInput = chosenTab["input"]?.string ?? ""
                let scope = "home|\(tabScript)|\(tabInput)"
                let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(pluginID: pkg.pluginID, scope: scope, page: page - 1) {
                    prevCursor
                } else {
                    "\(page)"
                }
                let listRes = await VBookJSRuntime.executeScript(named: tabScript, in: pkg, arguments: [tabInput, pageArg])
                await VBookHomeTabCache.shared.storeCursor(listRes.data2, pluginID: pkg.pluginID, scope: scope, page: page)
                let items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, defaultKind: kind), zipURL: zipURL)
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
            let pageArg: String = if page > 1, let prevCursor = await VBookHomeTabCache.shared.cursor(pluginID: pkg.pluginID, scope: scope, page: page - 1) {
                prevCursor
            } else {
                "\(page)"
            }
            let listRes = await VBookJSRuntime.executeScript(named: "gen.js", in: pkg, arguments: ["", pageArg])
            await VBookHomeTabCache.shared.storeCursor(listRes.data2, pluginID: pkg.pluginID, scope: scope, page: page)
            let items = stampDetailScheme(mapBookList(listRes.dataJSON, upstreamID: upstreamID, pkg: pkg, origin: origin, defaultKind: kind), zipURL: zipURL)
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
        let res = await VBookJSRuntime.executeScript(named: searchFile, in: pkg, arguments: [query, "\(page)"])
        let items = stampDetailScheme(mapBookList(res.dataJSON, upstreamID: "\(upstreamID)-s", pkg: pkg, origin: URL(string: pkg.baseHost), defaultKind: pkg.mediaKind), zipURL: zipURL)
        return (items, res.ok ? nil : res.error)
    }

    static func fetchGenres(config: JSONValue) async -> [SourceGenre] {
        guard let zipURL = config["pluginZipURL"]?.string ?? config["url"]?.string,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else {
            return []
        }
        return await cachedOrFetchedGenres(for: pkg)
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        // Format: vbook://detail|<zipURL>|<bookURL>
        let stripped = String(detailSchemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "detail" else { return nil }
        let zipURL = parts[1]
        let bookURL = parts[2].trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bookURL.isEmpty,
              let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: zipURL) else { return nil }
        let origin = URL(string: pkg.baseHost)

        var updated = work
        if let detailFile = pkg.manifest.script["detail"] {
            let detRes = await VBookJSRuntime.executeScript(named: detailFile, in: pkg, arguments: [bookURL])
            if detRes.ok, case .object(let obj) = detRes.dataJSON {
                if let name = obj["name"]?.string, !name.isEmpty { updated.title = name }
                if let author = obj["author"]?.string, !author.isEmpty { updated.author = author }
                if let desc = obj["description"]?.string, !desc.isEmpty {
                    updated.synopsis = DynamicAPIMapper.cleanHTMLText(desc) ?? desc
                }
                if let cover = obj["cover"]?.string,
                   let resolved = DynamicAPIMapper.resolveAssetURL(cover, baseURL: nil, fallbackOrigin: origin) {
                    updated.coverURL = resolved
                }
                if let ongoing = obj["ongoing"]?.bool {
                    updated.status = ongoing ? "Đang ra" : "Hoàn thành"
                }
                if let genres = (obj["genres"]?.array ?? obj["tags"]?.array) {
                    let gNames = genres.compactMap { $0["title"]?.string }.filter { !$0.isEmpty }
                    if !gNames.isEmpty { updated.genres = gNames }
                }
            }
        }

        // Resolve TOC pages (`page.js` optional -> `toc.js`) in bounded parallel waves of 4
        var tocURLs = [bookURL]
        if let pageFile = pkg.manifest.script["page"] {
            let pageRes = await VBookJSRuntime.executeScript(named: pageFile, in: pkg, arguments: [bookURL])
            if pageRes.ok, let arr = pageRes.dataJSON.array {
                let urls = arr.compactMap(\.string).filter { !$0.isEmpty }
                if !urls.isEmpty { tocURLs = Array(urls.prefix(40)) }
            }
        }

        guard let tocFile = pkg.manifest.script["toc"] else { return nil }
        var pageResults: [(pageIdx: Int, rows: [JSONValue])] = []
        pageResults.reserveCapacity(tocURLs.count)

        var waveStart = 0
        while waveStart < tocURLs.count {
            let waveEnd = min(waveStart + 4, tocURLs.count)
            let waveSlice = Array(waveStart..<waveEnd)
            waveStart = waveEnd
            let batch = await withTaskGroup(of: (Int, [JSONValue]).self) { group in
                for pIdx in waveSlice {
                    let targetTOC = tocURLs[pIdx]
                    group.addTask {
                        let tocRes = await VBookJSRuntime.executeScript(named: tocFile, in: pkg, arguments: [targetTOC])
                        return (pIdx, (tocRes.ok ? tocRes.dataJSON.array : nil) ?? [])
                    }
                }
                var out: [(Int, [JSONValue])] = []
                for await r in group { out.append(r) }
                return out
            }
            pageResults.append(contentsOf: batch)
        }
        pageResults.sort { $0.pageIdx < $1.pageIdx }

        var chapters: [CatalogItem] = []
        var chIdx = 0
        for pageBlock in pageResults {
            for row in pageBlock.rows {
                if row["type"]?.string == "section" { continue }
                guard let chName = row["name"]?.string, let rawURL = row["url"]?.string, !rawURL.isEmpty else { continue }
                let rowOrigin = row["host"]?.string.flatMap(URL.init(string:)) ?? origin
                let resolvedURL = DynamicAPIMapper.resolveAssetURL(rawURL, baseURL: nil, fallbackOrigin: rowOrigin) ?? rawURL
                let hash = String(StableHash.sha256Hex(of: resolvedURL).prefix(10))
                let chapScheme = "vbook://chap|\(zipURL)|\(resolvedURL)"
                chapters.append(CatalogItem(
                    id: "\(work.id)-vb-\(hash)-\(chIdx)",
                    title: chName,
                    subtitle: source.name,
                    kind: work.kind,
                    symbol: work.kind.symbol,
                    streamURL: nil,
                    coverURL: updated.coverURL,
                    backdropURL: updated.backdropURL,
                    synopsis: updated.synopsis,
                    author: updated.author,
                    genres: updated.genres,
                    seriesID: work.id,
                    seriesTitle: updated.title,
                    episode: chIdx + 1,
                    detailURL: chapScheme
                ))
                chIdx += 1
                if chapters.count >= 3_500 { break }
            }
            if chapters.count >= 3_500 { break }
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
        return DynamicAPIMapper.resolveAssetURL(cleanToken, baseURL: nil, fallbackOrigin: fallbackOrigin)
    }

    /// Resolves comic page URLs from `vbook://chap|<zipURL>|<chapURL>`
    static func resolveComicPages(detailSchemeURL: String) async -> [String] {
        guard let (pkg, chapURL) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return [] }

        // Native CuuTruyen DRM descrambler fast-path: vBook's CuuTruyen chap.js appends scrambled DRM JSON
        // for its Android-only `image.js` canvas decoder; delegate directly to Meine's native CuuTruyen engine
        // so pages load unscrambled at full speed.
        let lowerChap = chapURL.lowercased()
        if lowerChap.contains("cuutruyen"),
           let rx = try? NSRegularExpression(pattern: #"/chapters/(\d+)"#),
           let m = rx.firstMatch(in: chapURL, range: NSRange(chapURL.startIndex..., in: chapURL)),
           let idRange = Range(m.range(at: 1), in: chapURL) {
            let chapID = String(chapURL[idRange])
            let apiBase = (pkg.baseHost.isEmpty ? "https://cuutruyen.net" : pkg.baseHost).trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/api/v2"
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

        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL])
        let origin = URL(string: chapURL).flatMap { URL(string: originPrefix(for: $0.absoluteString) ?? "") } ?? URL(string: pkg.baseHost)
        var out: [String] = []
        if res.ok {
            if let arr = res.dataJSON.array {
                for entry in arr {
                    let rawLink = entry.string
                        ?? entry["link"]?.string
                        ?? entry["url"]?.string
                        ?? entry["src"]?.string
                        ?? entry["data"]?.string
                        ?? entry["image"]?.string
                    guard let rawLink,
                          let resolved = sanitizeVBookImageURL(rawLink, fallbackOrigin: origin) else { continue }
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
            } else if let htmlOrText = res.dataJSON.string, !htmlOrText.isEmpty, let pageOrigin = origin {
                let doc = HTMLParser.parse(htmlOrText, baseURL: pageOrigin)
                out = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: pageOrigin, selector: "")
            }
        }

        // Fallback: if chap.js failed or returned 0 pages, scrape chapter HTML directly
        if out.isEmpty, let pageURL = URL(string: chapURL), let pageOrigin = origin {
            var req = URLRequest(url: pageURL)
            req.timeoutInterval = 12
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            if !pkg.baseHost.isEmpty {
                req.setValue(pkg.baseHost.hasSuffix("/") ? pkg.baseHost : (pkg.baseHost + "/"), forHTTPHeaderField: "Referer")
            }
            MeineFastCDN.applyFastTransport(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let html = TextEncodingDecoder.decode(data) ?? String(data: data, encoding: .utf8) {
                let doc = HTMLParser.parse(html, baseURL: pageOrigin)
                out = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: pageOrigin, selector: "")
            }
        }

        if !out.isEmpty {
            registerImageHostHeaders(out, refererBase: pkg.baseHost)
        }
        return out
    }

    /// Resolves novel chapter text from `vbook://chap|<zipURL>|<chapURL>` while preserving clean paragraph breaks (`<p>`, `<br>`, `<div>`).
    static func resolveNovelChapter(detailSchemeURL: String) async -> (title: String?, body: String)? {
        guard let (pkg, chapURL) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return nil }
        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL])
        guard res.ok, let rawHTML = res.dataJSON.string, !rawHTML.isEmpty else { return nil }
        let cleanText = formatNovelHTMLPreservingParagraphs(rawHTML)
        guard !cleanText.isEmpty else { return nil }
        return (res.data2, cleanText)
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
        let webCandidates: [VBookWebPlayerCandidate]
        let prefersWebView: Bool
    }

    private static func cleanTrackURL(_ raw: String) -> String {
        var s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("@url:") {
            s = String(s.dropFirst("@url:".count)).trimmingCharacters(in: .whitespacesAndNewlines)
            if s.hasPrefix("`") && s.hasSuffix("`") && s.count >= 2 {
                s = String(s.dropFirst().dropLast())
            }
        }
        s = s.replacingOccurrences(of: "&amp;", with: "&")
        if s.hasPrefix("//") { s = "https:" + s }
        return s
    }

    private static func isDirectPlayableMediaURL(_ raw: String) -> Bool {
        let lower = raw.lowercased()
        guard lower.hasPrefix("http://") || lower.hasPrefix("https://") else { return false }
        let noQuery = lower.components(separatedBy: "?").first?.components(separatedBy: "#").first ?? lower
        let mediaExts = [".m3u8", ".mp4", ".m4v", ".mov", ".mp3", ".m4a", ".aac", ".flac", ".ogg", ".opus", ".wav", ".webm", ".ts", ".mpd"]
        if mediaExts.contains(where: { noQuery.hasSuffix($0) }) { return true }
        if lower.contains(".m3u8?") || lower.contains(".mp4?") || lower.contains("/hls/") || lower.contains("mime=video") || lower.contains("mime=audio") {
            return true
        }
        return false
    }

    /// Full vBook video/audio resolver supporting `native` HLS/MP4, `webview`/`iframe` players (RoPhim, HHPanda, Bilibili TV),
    /// and JSON-wrapped inline HTML embeds (Phim AI Hot), with multi-server selection and clean WebView fallback.
    static func resolvePlayableTrackDetailed(detailSchemeURL: String) async -> VBookResolvedTrack? {
        guard let (pkg, chapURL) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return nil }
        let chapRes = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL])
        guard chapRes.ok else { return nil }

        let tracks: [JSONValue] = {
            if let arr = chapRes.dataJSON.array, !arr.isEmpty { return arr }
            if chapRes.dataJSON != .null { return [chapRes.dataJSON] }
            return []
        }()
        guard !tracks.isEmpty else { return nil }

        let trackFile = pkg.manifest.script["track"]
        var resolvedURLs: [String] = []
        var webCandidates: [VBookWebPlayerCandidate] = []
        var firstHeaders: [String: String] = [:]

        func extractHeaders(from obj: [String: JSONValue]) -> [String: String] {
            var out: [String: String] = [:]
            if let hdrs = obj["headers"]?.object {
                for (k, v) in hdrs {
                    if let s = v.stringified, !s.isEmpty { out[k] = s }
                }
            }
            if out["Referer"] == nil, let host = obj["host"]?.string, host.hasPrefix("http") {
                out["Referer"] = host.hasSuffix("/") ? host : (host + "/")
            } else if out["Referer"] == nil, !pkg.baseHost.isEmpty {
                out["Referer"] = pkg.baseHost.hasSuffix("/") ? pkg.baseHost : (pkg.baseHost + "/")
            }
            return out
        }

        func appendWebCandidate(_ cand: VBookWebPlayerCandidate) {
            if !webCandidates.contains(where: { $0.url == cand.url && $0.html == cand.html }) {
                webCandidates.append(cand)
            }
        }

        func recordResolved(rawData: String, headers: [String: String], declaredType: String?, hostHint: String?, title: String) {
            let trimmed = cleanTrackURL(rawData)
            guard !trimmed.isEmpty else { return }
            let lowerType = (declaredType ?? "").lowercased()
            let isExplicitWV = (lowerType == "webview" || lowerType == "web" || lowerType == "iframe")
            let base = hostHint ?? headers["Referer"] ?? (pkg.baseHost.isEmpty ? nil : (pkg.baseHost + "/"))

            // Handle JSON-wrapped inline HTML/embed payload (e.g. Phim AI Hot: JSON.stringify({ data: "<iframe...>", host, embed }))
            if trimmed.hasPrefix("{"), let parsed = JSONValue.decodeFast(from: Data(trimmed.utf8))?.object {
                let html = parsed["data"]?.string
                let embed = parsed["embed"]?.string.map(cleanTrackURL) ?? parsed["url"]?.string.map(cleanTrackURL)
                let jsonHost = parsed["host"]?.string ?? base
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

            // Handle raw inline HTML (<iframe ...> or <video ...>)
            if trimmed.hasPrefix("<") && (trimmed.lowercased().contains("<iframe") || trimmed.lowercased().contains("<video")) {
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

            guard trimmed.hasPrefix("http://") || trimmed.hasPrefix("https://") else { return }

            if isExplicitWV || (!isDirectPlayableMediaURL(trimmed) && lowerType != "native") {
                appendWebCandidate(VBookWebPlayerCandidate(
                    title: title,
                    url: trimmed,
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
            if !resolvedURLs.contains(trimmed) {
                resolvedURLs.append(trimmed)
            }
        }

        for (idx, tr) in tracks.prefix(6).enumerated() {
            let trackTitle = (tr["title"]?.string ?? tr["name"]?.string)?.trimmingCharacters(in: .whitespacesAndNewlines)
            let serverLabel = (trackTitle?.isEmpty == false) ? trackTitle! : "Server \(idx + 1)"
            let directTrackURL = tr["url"]?.string ?? tr["file"]?.string ?? tr["src"]?.string ?? tr["data"]?.string ?? tr.string ?? ""
            let trackData = tr["data"]?.string ?? tr.string ?? directTrackURL
            let trType = tr["type"]?.string
            guard !trackData.isEmpty else { continue }

            var handledByTrackScript = false
            if let trackFile {
                let trRes = await VBookJSRuntime.executeScript(named: trackFile, in: pkg, arguments: [trackData])
                if trRes.ok {
                    if case .object(let obj) = trRes.dataJSON {
                        let hdrs = extractHeaders(from: obj)
                        let hostHint = obj["host"]?.string
                        if let stream = obj["data"]?.string ?? obj["url"]?.string ?? obj["file"]?.string ?? obj["src"]?.string {
                            recordResolved(rawData: stream, headers: hdrs, declaredType: obj["type"]?.string ?? trType, hostHint: hostHint, title: serverLabel)
                            handledByTrackScript = true
                        } else if let nestedArr = obj["data"]?.array ?? obj["tracks"]?.array ?? obj["sources"]?.array {
                            for (nIdx, item) in nestedArr.enumerated() {
                                let nTitle = item["title"]?.string ?? "\(serverLabel) #\(nIdx + 1)"
                                if let s = item.string ?? item["data"]?.string ?? item["url"]?.string ?? item["file"]?.string {
                                    recordResolved(rawData: s, headers: hdrs, declaredType: item["type"]?.string ?? obj["type"]?.string, hostHint: hostHint, title: nTitle)
                                    handledByTrackScript = true
                                }
                            }
                        }
                    } else if let arr = trRes.dataJSON.array {
                        for (nIdx, item) in arr.enumerated() {
                            let hdrs = item.object.map(extractHeaders) ?? [:]
                            let nTitle = item["title"]?.string ?? "\(serverLabel) #\(nIdx + 1)"
                            if let s = item.string ?? item["data"]?.string ?? item["url"]?.string ?? item["file"]?.string {
                                recordResolved(rawData: s, headers: hdrs, declaredType: item["type"]?.string ?? trType, hostHint: item["host"]?.string, title: nTitle)
                                handledByTrackScript = true
                            }
                        }
                    } else if let stream = trRes.dataJSON.string {
                        let fallbackHdr = pkg.baseHost.isEmpty ? [:] : ["Referer": pkg.baseHost + "/"]
                        recordResolved(rawData: stream, headers: fallbackHdr, declaredType: trType, hostHint: nil, title: serverLabel)
                        handledByTrackScript = true
                    }
                }
            }

            if !handledByTrackScript && directTrackURL.hasPrefix("http") {
                let hdrs = tr.object.map(extractHeaders) ?? (pkg.baseHost.isEmpty ? [:] : ["Referer": pkg.baseHost + "/"])
                recordResolved(rawData: directTrackURL, headers: hdrs, declaredType: trType, hostHint: tr["host"]?.string, title: serverLabel)
            }
        }

        // If native streams exist, register auth headers and return immediately (with webCandidates kept as fallback).
        if let first = resolvedURLs.first {
            if !firstHeaders.isEmpty {
                let prefix = originPrefix(for: first) ?? first
                CloudHTTPAuthRegistry.shared.register(urlPrefix: prefix, headers: firstHeaders)
                if prefix != first {
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: first, headers: firstHeaders)
                }
            }
            return VBookResolvedTrack(
                streamURL: first,
                headers: firstHeaders,
                mirrors: Array(resolvedURLs.dropFirst()),
                webCandidates: webCandidates,
                prefersWebView: false
            )
        }

        // No native stream yet — check webCandidates.
        guard !webCandidates.isEmpty else { return nil }

        // If the plugin explicitly requested `type: "webview"` (e.g. RoPhim AES-GCM/fake-PNG HLS, HHPanda streamfree iframe, Phim AI Hot YouTube),
        // route directly to Meine's inline WebView Video Player — NEVER pass an HTML watch/embed page to AVPlayer or VLC!
        if webCandidates.contains(where: \.isExplicitWebView) {
            return VBookResolvedTrack(
                streamURL: nil,
                headers: webCandidates.first?.headers ?? [:],
                mirrors: [],
                webCandidates: webCandidates,
                prefersWebView: true
            )
        }

        // Untyped embed URLs: try sniffing a clean `.m3u8`/`.mp4` on up to 2 candidates; if none sniff, fall back cleanly to inline WebView Player.
        for cand in webCandidates.prefix(2) {
            guard let urlStr = cand.url, let embedURL = URL(string: urlStr) else { continue }
            if let sniffed = await VaxUpstreamEngine.sniffPlayableMedia(
                embedURL: embedURL,
                headers: cand.headers,
                timeoutSeconds: 5.5
            ) {
                let hdrs = sniffed.headers.isEmpty ? cand.headers : sniffed.headers
                if !hdrs.isEmpty {
                    let prefix = originPrefix(for: sniffed.streamURL) ?? sniffed.streamURL
                    CloudHTTPAuthRegistry.shared.register(urlPrefix: prefix, headers: hdrs)
                    if prefix != sniffed.streamURL {
                        CloudHTTPAuthRegistry.shared.register(urlPrefix: sniffed.streamURL, headers: hdrs)
                    }
                }
                return VBookResolvedTrack(
                    streamURL: sniffed.streamURL,
                    headers: hdrs,
                    mirrors: [],
                    webCandidates: webCandidates,
                    prefersWebView: false
                )
            }
        }

        return VBookResolvedTrack(
            streamURL: nil,
            headers: webCandidates.first?.headers ?? [:],
            mirrors: [],
            webCandidates: webCandidates,
            prefersWebView: true
        )
    }

    /// Legacy tuple adapter (used by AudioPlayerView) returning a native playable URL when available.
    static func resolvePlayableTrack(detailSchemeURL: String) async -> (streamURL: String, headers: [String: String], mirrors: [String])? {
        guard let detailed = await resolvePlayableTrackDetailed(detailSchemeURL: detailSchemeURL),
              let first = detailed.streamURL else { return nil }
        return (first, detailed.headers, detailed.mirrors)
    }

    private static func unpackChapScheme(_ schemeURL: String) async -> (LoadedVBookPackage, String)? {
        guard schemeURL.hasPrefix("vbook://") else { return nil }
        let stripped = String(schemeURL.dropFirst("vbook://".count))
        let parts = stripped.split(separator: "|", maxSplits: 2).map(String.init)
        guard parts.count == 3, parts[0] == "chap" else { return nil }
        guard let pkg = await VBookPackageStore.shared.loadPackage(fromZipURL: parts[1]) else { return nil }
        return (pkg, parts[2])
    }

    private static func mapBookList(
        _ val: JSONValue,
        upstreamID: String,
        pkg: LoadedVBookPackage,
        origin: URL?,
        defaultKind: MediaKind
    ) -> [CatalogItem] {
        guard let arr = val.array else { return [] }
        let zipKey = pkg.pluginID
        var out: [CatalogItem] = []
        out.reserveCapacity(arr.count)

        for (idx, row) in arr.enumerated() {
            guard let name = row["name"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty,
                  let rawLink = row["link"]?.string?.trimmingCharacters(in: .whitespacesAndNewlines), !rawLink.isEmpty else {
                continue
            }
            let rowOrigin = row["host"]?.string.flatMap(URL.init(string:)) ?? origin
            let resolvedLink = DynamicAPIMapper.resolveAssetURL(rawLink, baseURL: nil, fallbackOrigin: rowOrigin) ?? rawLink
            let rawCover = row["cover"]?.string?.components(separatedBy: "#").first
            let resolvedCover = DynamicAPIMapper.resolveAssetURL(rawCover, baseURL: nil, fallbackOrigin: rowOrigin)
            let itemKind: MediaKind = {
                if row["type"]?.string?.lowercased() == "short" { return .shorts }
                return defaultKind
            }()
            let rowGenres: [String] = (row["genres"]?.array ?? row["tags"]?.array ?? []).compactMap {
                $0.string ?? $0["title"]?.string ?? $0["name"]?.string
            }
            let hash = String(StableHash.sha256Hex(of: resolvedLink).prefix(10))
            // Keep zipURL pointer in detailURL so WorkDetailView can execute detail/toc/chap cleanly
            let zipPointer = pkg.manifest.metadata.source ?? zipKey
            _ = zipPointer
            out.append(CatalogItem(
                id: "\(upstreamID)-vb-\(hash)-\(idx)",
                title: name,
                subtitle: row["description"]?.string ?? pkg.manifest.metadata.name,
                kind: itemKind,
                symbol: itemKind.symbol,
                streamURL: nil,
                coverURL: resolvedCover,
                synopsis: row["description"]?.string,
                genres: rowGenres,
                badge: row["tag"]?.string,
                seriesID: "\(upstreamID)-\(hash)",
                seriesTitle: name,
                detailURL: resolvedLink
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
