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
        if lower.contains("/vbook.json") || lower.contains("/tyt.json") || (lower.contains("tyt") && lower.hasSuffix(".json")) { return true }
        if lower.hasSuffix("/plugin.json") || lower.hasSuffix("/video_plugin.json")
            || lower.hasSuffix("/audio.json") || lower.hasSuffix("/chinese_plugin.json") {
            return true
        }
        return false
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
                    return rawPath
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
        let clean = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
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
                for cand in MeineFastCDN.edgeAcceleratedURLs(for: clean, preferOrigin: false) {
                    guard let candURL = URL(string: cand) else { continue }
                    var req = URLRequest(url: candURL)
                    req.timeoutInterval = 15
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
            var scripts: [String: String] = [:]
            let srcDir = dir.appendingPathComponent("src", isDirectory: true)
            try? FileManager.default.createDirectory(at: srcDir, withIntermediateDirectories: true)

            for item in rawScripts {
                let rawText = String(data: item.data, encoding: .utf8) ?? String(data: item.data, encoding: .isoLatin1) ?? ""
                let code = Self.decryptEncryptedVBookScriptIfNeeded(rawText, source: srcURL, author: author)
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
        var scripts: [String: String] = [:]
        let srcDir = dir.appendingPathComponent("src", isDirectory: true)
        for scanDir in [srcDir, dir] {
            if let files = try? FileManager.default.contentsOfDirectory(at: scanDir, includingPropertiesForKeys: nil) {
                for file in files where file.pathExtension.lowercased() == "js" {
                    if let rawText = try? String(contentsOf: file, encoding: .utf8) {
                        let code = decryptEncryptedVBookScriptIfNeeded(rawText, source: srcURL, author: author)
                        scripts[file.lastPathComponent] = code
                        scripts["src/\(file.lastPathComponent)"] = code
                    }
                }
            }
        }
        guard !scripts.isEmpty else { return nil }
        return LoadedVBookPackage(pluginID: pluginID, manifest: manifest, scripts: scripts)
    }

    nonisolated static func decryptEncryptedVBookScriptIfNeeded(_ rawText: String, source: String, author: String) -> String {
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.contains("x0P1Xx") || trimmed.contains("x0P2Xx") || trimmed.contains("x0P3Xx") else {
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
            if let pt = decryptV2(rawBytes, source: source, author: author) {
                return pt
            }
        }
        if rawBytes.count % 16 == 0 {
            if let pt = decryptV1(rawBytes, source: source, author: author) {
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

    /// Expands `load('config.js')` text substitutions recursively (up to depth 4) per vBook specification.
    static func preprocessLoads(_ source: String, scripts: [String: String], depth: Int = 0) -> String {
        guard depth < 4, let rx = loadDirectiveRegex else { return source }
        let ns = source as NSString
        let matches = rx.matches(in: source, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return source }

        var result = source
        for m in matches.reversed() where m.numberOfRanges >= 2 {
            let fileName = ns.substring(with: m.range(at: 1))
            let rawReplacement = lookupScript(fileName, in: scripts) ?? ""
            let replacement = rawReplacement.isEmpty ? "" : preprocessLoads(rawReplacement, scripts: scripts, depth: depth + 1)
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

            guard var comps = URLComponents(string: targetStr) else {
                return #"{"ok":false,"status":400,"url":"","headers":{},"bodyBase64":""}"#
            }
            if let queries = parsedOpts["queries"] as? [String: Any], !queries.isEmpty {
                var items = comps.queryItems ?? []
                for (k, v) in queries {
                    items.append(URLQueryItem(name: k, value: "\(v)"))
                }
                comps.queryItems = items
            }
            guard let finalURL = comps.url else {
                return #"{"ok":false,"status":400,"url":"","headers":{},"bodyBase64":""}"#
            }

            var req = URLRequest(url: finalURL)
            let method = (parsedOpts["method"] as? String ?? "GET").uppercased()
            req.httpMethod = method
            let timeoutMs = (parsedOpts["timeout"] as? Double) ?? 12_000
            req.timeoutInterval = min(max(timeoutMs / 1000.0, 4.0), 20.0)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")

            if let hdrs = parsedOpts["headers"] as? [String: Any] {
                for (k, v) in hdrs {
                    req.setValue("\(v)", forHTTPHeaderField: k)
                }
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
                if let respURL = http?.url ?? comps.url {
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
                           timeout: 14.0
                       ),
                       !jsonData.isEmpty {
                        cfBox.status = 200
                        cfBox.url = finalURL.absoluteString
                        cfBox.data = jsonData
                    } else if case .html(let renderedHTML, let navURL) = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(
                        url: finalURL,
                        referer: refererHeader,
                        timeout: 14.0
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
                _ = cfSem.wait(timeout: .now() + 16.0)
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
                return s
            }
            return #"{"ok":false,"status":500,"url":"","headers":{},"bodyBase64":""}"#
        }
        ctx.setObject(nativeFetch, forKeyedSubscript: "__nativeFetch" as NSString)

        // 2) Native Base64 <-> UTF-8 decode bridge
        let nativeDecodeBase64: @convention(block) (String, String) -> String = { b64, charset in
            guard let data = Data(base64Encoded: b64) else { return "" }
            let cs = charset.lowercased()
            if cs.contains("gb") || cs.contains("18030") {
                let enc = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue))
                if let s = String(data: data, encoding: String.Encoding(rawValue: enc)) { return s }
            }
            if cs.contains("latin") || cs.contains("iso-8859") {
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

        // 5) Inject vBook JS Standard Library Prelude (`Response`, `Html`, `fetch`, `Http`, `UserAgent`, `Console`, `Log`, `localStorage`, `Base64`, `sleep`, `Engine`)
        ctx.evaluateScript(Self.vbookPreludeJS)
        for (cfgKey, cfgVal) in configDefaults {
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

    private static let vbookPreludeJS: String = """
    var BASE_URL = __baseHost || "";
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

    function __VElement(id) {
        this._id = id;
    }
    __VElement.prototype.text = function() { return this._id ? __htmlText(this._id) : ""; };
    __VElement.prototype.ownText = function() { return this._id ? __htmlOwnText(this._id) : ""; };
    __VElement.prototype.data = function() { return this._id ? __htmlData(this._id) : ""; };
    __VElement.prototype.tagName = function() { return this._id ? __htmlTagName(this._id) : ""; };
    __VElement.prototype.html = function() { return this._id ? __htmlInner(this._id) : ""; };
    __VElement.prototype.outerHtml = function() { return this._id ? __htmlOuter(this._id) : ""; };
    __VElement.prototype.attr = function(name) { return this._id ? __htmlAttr(this._id, String(name || "")) : ""; };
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
            var excluded = {};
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
    __VElements.prototype.attr = function(name) {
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
            return {
                setUserAgent: function() { return this; },
                block: function() { return this; },
                urls: function() { return []; },
                launch: function(url, timeout) {
                    _url = String(url || "");
                    var res = fetch(_url, { method: "GET", headers: { "Accept": "text/html,application/xhtml+xml,application/json,*/*" }, timeout: timeout || 12000 });
                    _html = res.text("utf-8") || "";
                    _doc = Html.parse(_html, res.url || _url);
                    return this;
                },
                launchAsync: function(url) { return this.launch(url, 12000); },
                callJs: function() { return ""; },
                waitUrl: function() { return _url; },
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
        this._timeout = 12000;
    }
    __HttpReq.prototype.headers = function(h) { this._headers = h || {}; return this; };
    __HttpReq.prototype.params = function(q) { this._params = q || {}; return this; };
    __HttpReq.prototype.queries = function(q) { this._queries = q || {}; return this; };
    __HttpReq.prototype.body = function(b) { this._body = b; return this; };
    __HttpReq.prototype.timeout = function(t) { this._timeout = t || 12000; return this; };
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

        return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Plugin vBook chưa khai báo home/explore.")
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

    /// Resolves comic page URLs from `vbook://chap|<zipURL>|<chapURL>`
    static func resolveComicPages(detailSchemeURL: String) async -> [String] {
        guard let (pkg, chapURL) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return [] }
        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL])
        guard res.ok else { return [] }
        let origin = URL(string: chapURL).flatMap { URL(string: originPrefix(for: $0.absoluteString) ?? "") } ?? URL(string: pkg.baseHost)
        var out: [String] = []
        if let arr = res.dataJSON.array {
            for entry in arr {
                let rawLink = entry.string ?? entry["link"]?.string ?? entry["url"]?.string ?? entry["src"]?.string
                guard let rawLink, !rawLink.isEmpty else { continue }
                let cleanLink = rawLink.components(separatedBy: "#").first ?? rawLink
                if let resolved = DynamicAPIMapper.resolveAssetURL(cleanLink, baseURL: nil, fallbackOrigin: origin) {
                    out.append(resolved)
                }
            }
        } else if let htmlOrText = res.dataJSON.string, !htmlOrText.isEmpty, let pageOrigin = origin {
            let doc = HTMLParser.parse(htmlOrText, baseURL: pageOrigin)
            out = CSSWebScraperEngine.extractChapterImages(doc: doc, originURL: pageOrigin, selector: "")
        }
        if !out.isEmpty {
            registerImageHostHeaders(out, refererBase: pkg.baseHost)
        }
        return out
    }

    /// Resolves novel chapter text from `vbook://chap|<zipURL>|<chapURL>`
    static func resolveNovelChapter(detailSchemeURL: String) async -> (title: String?, body: String)? {
        guard let (pkg, chapURL) = await unpackChapScheme(detailSchemeURL),
              let chapFile = pkg.manifest.script["chap"] else { return nil }
        let res = await VBookJSRuntime.executeScript(named: chapFile, in: pkg, arguments: [chapURL])
        guard res.ok, let rawHTML = res.dataJSON.string, !rawHTML.isEmpty else { return nil }
        let cleanText = HTMLParser.parse(rawHTML).text()
        guard !cleanText.isEmpty else { return nil }
        return (res.data2, cleanText)
    }

    /// Resolves playable video/audio stream URL + headers via `chap.js` -> `track.js`
    static func resolvePlayableTrack(detailSchemeURL: String) async -> (streamURL: String, headers: [String: String], mirrors: [String])? {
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
        var firstHeaders: [String: String] = [:]

        for tr in tracks.prefix(4) {
            let directTrackURL = tr["url"]?.string ?? tr["file"]?.string ?? tr["src"]?.string ?? tr["data"]?.string ?? tr.string ?? ""
            let trackData = tr["data"]?.string ?? tr.string ?? directTrackURL
            guard !trackData.isEmpty else { continue }
            if let trackFile, !trackData.hasSuffix(".m3u8") && !trackData.hasSuffix(".mp4") {
                let trRes = await VBookJSRuntime.executeScript(named: trackFile, in: pkg, arguments: [trackData])
                if trRes.ok {
                    if case .object(let obj) = trRes.dataJSON,
                       let stream = obj["data"]?.string ?? obj["url"]?.string ?? obj["file"]?.string ?? obj["src"]?.string,
                       stream.hasPrefix("http") {
                        if resolvedURLs.isEmpty, let hdrs = obj["headers"]?.object {
                            for (k, v) in hdrs {
                                if let s = v.stringified { firstHeaders[k] = s }
                            }
                        }
                        resolvedURLs.append(stream)
                    } else if let stream = trRes.dataJSON.string, stream.hasPrefix("http") {
                        resolvedURLs.append(stream)
                    }
                }
            } else if directTrackURL.hasPrefix("http") {
                if resolvedURLs.isEmpty, let hdrs = tr["headers"]?.object {
                    for (k, v) in hdrs {
                        if let s = v.stringified { firstHeaders[k] = s }
                    }
                }
                resolvedURLs.append(directTrackURL)
            }
        }
        guard let first = resolvedURLs.first else { return nil }
        if !firstHeaders.isEmpty {
            let prefix = originPrefix(for: first) ?? first
            CloudHTTPAuthRegistry.shared.register(urlPrefix: prefix, headers: firstHeaders)
            if prefix != first {
                CloudHTTPAuthRegistry.shared.register(urlPrefix: first, headers: firstHeaders)
            }
        }
        return (first, firstHeaders, Array(resolvedURLs.dropFirst()))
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
