import CommonCrypto
import CryptoKit
import Foundation
import Security
import WebKit

// MARK: - Hentai-Park Catalog & Repo Parser

struct HentaiParkSourceEntry: Identifiable, Hashable, Codable, Sendable {
    var key: String
    var name: String
    var version: String
    var type: String       // comic | video | novel | voice | article
    var category: String   // doujin | anime | jav | adult | asmr | shortvideo | recording | live | gallery | illustration | novel | feed | aiDrama | other
    var file: String       // e.g. "nhentai.js"
    var description: String

    var id: String { key }

    var mediaKind: MediaKind {
        switch type.lowercased() {
        case "comic": return .manga
        case "video": return .cinema
        case "voice": return .music
        case "novel", "article": return .novel
        default: return .manga
        }
    }

    var isNSFW: Bool {
        let lowerKey = key.lowercased()
        // Flagship booru / illustration sites that carry SFW content by default
        if ["danbooru", "gelbooru", "yandere", "pixiv", "konachan"].contains(lowerKey) {
            return false
        }
        return true
    }

    var categoryLabel: String {
        switch category.lowercased() {
        case "doujin": return "Doujinshi / Manga"
        case "anime": return "Hentai Anime"
        case "aidrama": return "AI Drama"
        case "jav": return "JAV"
        case "adult": return "Video 18+"
        case "asmr": return "ASMR / Voice"
        case "shortvideo": return "Short Video"
        case "recording": return "Recording"
        case "live": return "Live"
        case "gallery": return "Gallery / Cosplay"
        case "illustration": return "Booru / Illustration"
        case "novel": return "Tiểu thuyết"
        case "feed": return "Tin tức / Ảnh"
        default: return type.capitalized
        }
    }

    var badgeText: String {
        switch type.lowercased() {
        case "comic": return "COMIC"
        case "video": return category.lowercased() == "live" ? "LIVE" : "VIDEO"
        case "voice": return "AUDIO"
        case "novel": return "NOVEL"
        case "article": return "ARTICLE"
        default: return "PARK"
        }
    }

    func scriptURL(rawBase: String = ParkRuntimeBundle.defaultRepoRawBaseURL) -> String {
        let trimmedBase = rawBase.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if file.hasPrefix("http://") || file.hasPrefix("https://") {
            return file
        }
        return "\(trimmedBase)/\(file)"
    }

    func makeUpstreamDescriptor(rawBase: String = ParkRuntimeBundle.defaultRepoRawBaseURL) -> UpstreamDescriptor {
        UpstreamDescriptor(
            id: "hp.\(key)",
            kind: .hentaiPark,
            config: .object([
                "key": .string(key),
                "name": .string(name),
                "type": .string(type),
                "category": .string(category),
                "file": .string(file),
                "scriptURL": .string(scriptURL(rawBase: rawBase)),
                "repoRawBase": .string(rawBase),
                "description": .string(description),
                "version": .string(version),
                "nsfw": .bool(isNSFW)
            ]),
            name: name,
            category: categoryLabel,
            isNSFW: isNSFW,
            enabled: true
        )
    }
}

struct HentaiParkRepoIndex: Sendable {
    var name: String
    var apiVersion: Int
    var repoURL: String
    var rawBaseURL: String
    var sources: [HentaiParkSourceEntry]
}

enum HentaiParkRepoParser {
    private static let reverseSearchOnlyKeys: Set<String> = [
        "google_lens", "yandex", "baidu", "trace_moe", "anime_trace",
        "iqdb", "ehentai_reverse", "avscan"
    ]
    private static let supportedMediaTypes: Set<String> = [
        "comic", "video", "novel", "voice", "article"
    ]

    static func isHentaiParkRepoURL(_ raw: String) -> Bool {
        let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return lower.contains("twobirdsfly/hentai-park")
            || lower.contains("hentai-park/main/assets/sources")
            || lower.contains("hentai-park/blob/main/assets/sources")
            || (lower.contains("hentai-park") && lower.contains("index.json"))
    }

    static func normalizedIndexURL(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.lowercased().hasSuffix("index.json") {
            return trimmed
                .replacingOccurrences(of: "github.com/", with: "raw.githubusercontent.com/")
                .replacingOccurrences(of: "/blob/", with: "/")
        }
        return ParkRuntimeBundle.defaultRepoIndexURL
    }

    static func rawBaseURL(from indexURL: String) -> String {
        guard let url = URL(string: indexURL) else { return ParkRuntimeBundle.defaultRepoRawBaseURL }
        return url.deletingLastPathComponent().absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
    }

    static func parse(data: Data, repoURL: String = ParkRuntimeBundle.defaultRepoIndexURL) -> HentaiParkRepoIndex? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rawSources = root["sources"] as? [[String: Any]] else {
            return nil
        }
        let repoName = (root["name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "Hentai-Park Sources"
        let apiVersion = (root["apiVersion"] as? Int) ?? ParkRuntimeBundle.bundledAPIVersion
        var entries: [HentaiParkSourceEntry] = []
        entries.reserveCapacity(rawSources.count)
        for item in rawSources {
            guard let key = item["key"] as? String, !key.isEmpty,
                  let name = item["name"] as? String, !name.isEmpty,
                  let type = item["type"] as? String,
                  supportedMediaTypes.contains(type.lowercased()),
                  !reverseSearchOnlyKeys.contains(key.lowercased()) else {
                continue
            }
            let version = (item["version"] as? String) ?? "0.0.1"
            let category = (item["category"] as? String) ?? type
            let file = (item["file"] as? String) ?? "\(key).js"
            let desc = (item["description"] as? String) ?? ""
            entries.append(HentaiParkSourceEntry(
                key: key,
                name: name,
                version: version,
                type: type,
                category: category,
                file: file,
                description: desc
            ))
        }
        guard !entries.isEmpty else { return nil }
        return HentaiParkRepoIndex(
            name: repoName,
            apiVersion: apiVersion,
            repoURL: repoURL,
            rawBaseURL: rawBaseURL(from: repoURL),
            sources: entries
        )
    }

    static func bundledIndex() -> HentaiParkRepoIndex {
        HentaiParkRepoIndex(
            name: "Hentai-Park Official",
            apiVersion: ParkRuntimeBundle.bundledAPIVersion,
            repoURL: ParkRuntimeBundle.defaultRepoIndexURL,
            rawBaseURL: ParkRuntimeBundle.defaultRepoRawBaseURL,
            sources: ParkRuntimeBundle.bundledSources
        )
    }

    static func fetchIndex(from rawURL: String = ParkRuntimeBundle.defaultRepoIndexURL) async -> HentaiParkRepoIndex {
        let indexURLStr = normalizedIndexURL(from: rawURL)
        guard let url = URL(string: indexURLStr) else { return bundledIndex() }
        var req = URLRequest(url: url, timeoutInterval: 8.5)
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
           let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
           let parsed = parse(data: data, repoURL: indexURLStr) {
            return parsed
        }
        return bundledIndex()
    }
}

// MARK: - Native Crypto Bridge for Park.crypto (CryptoKit + CommonCrypto AES-ECB)

enum ParkCryptoNative {
    static func execute(op: String, args: [String: Any]) -> Any? {
        switch op {
        case "md5Hex":
            if let text = args["text"] as? String {
                return md5Hex(Data(text.utf8))
            }
            if let arr = args["text"] as? [String] {
                return arr.map { md5Hex(Data($0.utf8)) }
            }
            return ""

        case "sha256Hex":
            let text = (args["text"] as? String) ?? ""
            return sha256Hex(Data(text.utf8))

        case "hmacSha256Hex":
            let keyStr = (args["key"] as? String) ?? ""
            let text = (args["text"] as? String) ?? ""
            let key = SymmetricKey(data: Data(keyStr.utf8))
            let mac = HMAC<SHA256>.authenticationCode(for: Data(text.utf8), using: key)
            return mac.map { String(format: "%02x", $0) }.joined()

        case "aesEcbDecrypt":
            let b64 = (args["base64"] as? String) ?? ""
            let keyStr = (args["key"] as? String) ?? ""
            return aesEcbDecrypt(base64: b64, key: keyStr) ?? ""

        case "aesGcmEncrypt":
            let pt = (args["plaintext"] as? String) ?? ""
            let keyStr = (args["key"] as? String) ?? ""
            let ivStr = (args["iv"] as? String) ?? ""
            let aadStr = (args["aad"] as? String) ?? ""
            return aesGcmEncrypt(plaintext: pt, key: keyStr, iv: ivStr, aad: aadStr) ?? ""

        case "aesGcmDecrypt":
            let ct = (args["ciphertext"] as? String) ?? ""
            let keyStr = (args["key"] as? String) ?? ""
            let ivStr = (args["iv"] as? String) ?? ""
            let aadStr = (args["aad"] as? String) ?? ""
            let tagStr = (args["tag"] as? String) ?? ""
            let wantsBytes = (args["returnBytes"] as? Bool) == true
            return aesGcmDecryptFlexible(
                ciphertext: ct,
                key: keyStr,
                iv: ivStr,
                aad: aadStr,
                tag: tagStr,
                returnBytes: wantsBytes
            ) ?? (wantsBytes ? ([Int]() as Any) : ("" as Any))

        case "uuid":
            return UUID().uuidString.lowercased()

        case "digestBytes":
            let alg = ((args["algorithm"] as? String) ?? "sha256").lowercased()
            let nums = (args["bytes"] as? [Int]) ?? []
            let bytes = Data(nums.map { UInt8(clamping: $0) })
            switch alg {
            case "md5": return md5Hex(bytes)
            case "sha1":
                return Insecure.SHA1.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            case "sha512":
                return SHA512.hash(data: bytes).map { String(format: "%02x", $0) }.joined()
            default:
                return sha256Hex(bytes)
            }

        case "randomBytes":
            let len = min(max((args["length"] as? Int) ?? 16, 1), 1024)
            var buf = [UInt8](repeating: 0, count: len)
            _ = SecRandomCopyBytes(kSecRandomDefault, len, &buf)
            return buf.map { Int($0) }

        default:
            return nil
        }
    }

    static func md5Hex(_ data: Data) -> String {
        Insecure.MD5.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    static func aesEcbDecrypt(base64: String, key: String) -> String? {
        guard let cipher = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
              !cipher.isEmpty else { return nil }
        let keyData = Data(key.utf8)
        let validKeyLengths = [kCCKeySizeAES128, kCCKeySizeAES192, kCCKeySizeAES256]
        guard validKeyLengths.contains(keyData.count) else { return nil }

        var outBuffer = Data(count: cipher.count + kCCBlockSizeAES128)
        let outCapacity = outBuffer.count
        var outMoved: size_t = 0
        let status: CCCryptorStatus = outBuffer.withUnsafeMutableBytes { outPtr in
            cipher.withUnsafeBytes { inPtr in
                keyData.withUnsafeBytes { keyPtr in
                    CCCrypt(
                        CCOperation(kCCDecrypt),
                        CCAlgorithm(kCCAlgorithmAES),
                        CCOptions(kCCOptionECBMode | kCCOptionPKCS7Padding),
                        keyPtr.baseAddress, keyData.count,
                        nil,
                        inPtr.baseAddress, cipher.count,
                        outPtr.baseAddress, outCapacity,
                        &outMoved
                    )
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        outBuffer.removeSubrange(outMoved..<outBuffer.count)
        return String(data: outBuffer, encoding: .utf8)
    }

    private static func decodeHexData(_ raw: String) -> Data? {
        let s = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard s.count >= 24, s.count % 2 == 0 else { return nil }
        var out = Data(capacity: s.count / 2)
        var idx = s.startIndex
        while idx < s.endIndex {
            let next = s.index(idx, offsetBy: 2)
            guard let byte = UInt8(s[idx..<next], radix: 16) else { return nil }
            out.append(byte)
            idx = next
        }
        return out
    }

    private static func decodeAESKey(_ key: String) -> (data: Data, wasHex: Bool)? {
        if [32, 48, 64].contains(key.count), let hex = decodeHexData(key), [16, 24, 32].contains(hex.count) {
            return (hex, true)
        }
        if let b64 = Data(base64Encoded: key), [16, 24, 32].contains(b64.count) {
            return (b64, false)
        }
        let utf8 = Data(key.utf8)
        if [16, 24, 32].contains(utf8.count) {
            return (utf8, false)
        }
        return nil
    }

    private static func decodeGCMIV(_ iv: String) -> (data: Data, wasHex: Bool)? {
        if iv.count == 24, let hex = decodeHexData(iv), hex.count == 12 {
            return (hex, true)
        }
        if let b64 = Data(base64Encoded: iv), b64.count == 12 {
            return (b64, false)
        }
        let utf8 = Data(iv.utf8)
        if utf8.count >= 12 {
            return (utf8, false)
        }
        if let b64 = Data(base64Encoded: iv), !b64.isEmpty {
            return (b64, false)
        }
        return nil
    }

    static func aesGcmEncrypt(plaintext: String, key: String, iv: String, aad: String) -> String? {
        guard let keyInfo = decodeAESKey(key),
              let ivInfo = decodeGCMIV(iv), !ivInfo.data.isEmpty,
              let nonce = try? AES.GCM.Nonce(data: ivInfo.data) else { return nil }
        let symKey = SymmetricKey(data: keyInfo.data)
        let sealed: AES.GCM.SealedBox?
        if aad.isEmpty {
            sealed = try? AES.GCM.seal(Data(plaintext.utf8), using: symKey, nonce: nonce)
        } else {
            sealed = try? AES.GCM.seal(Data(plaintext.utf8), using: symKey, nonce: nonce, authenticating: Data(aad.utf8))
        }
        guard let box = sealed else { return nil }
        var combined = Data()
        combined.append(box.ciphertext)
        combined.append(box.tag)
        return combined.base64EncodedString()
    }

    static func aesGcmDecrypt(ciphertext: String, key: String, iv: String, aad: String) -> String? {
        aesGcmDecryptFlexible(ciphertext: ciphertext, key: key, iv: iv, aad: aad, tag: "", returnBytes: false) as? String
    }

    static func aesGcmDecryptFlexible(
        ciphertext: String,
        key: String,
        iv: String,
        aad: String,
        tag: String,
        returnBytes: Bool
    ) -> Any? {
        var ctWasHex = false
        let rawPayload: Data? = {
            if let hex = decodeHexData(ciphertext), hex.count >= 16 {
                ctWasHex = true
                return hex
            }
            return Data(base64Encoded: ciphertext, options: .ignoreUnknownCharacters)
        }()
        guard var raw = rawPayload,
              let keyInfo = decodeAESKey(key),
              let ivInfo = decodeGCMIV(iv), !ivInfo.data.isEmpty,
              let nonce = try? AES.GCM.Nonce(data: ivInfo.data) else { return nil }
        if !tag.isEmpty {
            if let tagHex = decodeHexData(tag) {
                raw.append(tagHex)
            } else if let tagB64 = Data(base64Encoded: tag) {
                raw.append(tagB64)
            }
        }
        guard raw.count > 16 else { return nil }
        let ct = raw.prefix(raw.count - 16)
        let gcmTag = raw.suffix(16)
        guard let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: gcmTag) else { return nil }
        let symKey = SymmetricKey(data: keyInfo.data)
        let opened: Data?
        if aad.isEmpty {
            opened = try? AES.GCM.open(box, using: symKey)
        } else {
            let aadData = decodeHexData(aad) ?? Data(aad.utf8)
            opened = try? AES.GCM.open(box, using: symKey, authenticating: aadData)
        }
        guard let decrypted = opened else { return nil }
        if returnBytes || (ctWasHex && keyInfo.wasHex) {
            return decrypted.map { Int($0) }
        }
        if let utf8 = String(data: decrypted, encoding: .utf8) {
            return utf8
        }
        return decrypted.map { Int($0) }
    }
}

// MARK: - Weak WKScriptMessageHandler Proxy (Prevents WKUserContentController Retain Cycles)

private final class WeakScriptMessageHandlerProxy: NSObject, WKScriptMessageHandler {
    weak var delegate: WKScriptMessageHandler?

    init(delegate: WKScriptMessageHandler) {
        self.delegate = delegate
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        delegate?.userContentController(userContentController, didReceive: message)
    }
}

// MARK: - Park JS Runtime Host (Full apiVersion: 2 WKWebView Sandbox)

private final class ParkOnceBox<T: Sendable>: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<T, Never>?
    private var pendingValue: T?
    private var finished = false

    func install(_ cont: CheckedContinuation<T, Never>) {
        let immediate: T? = lock.withLock {
            if finished {
                let val = pendingValue
                pendingValue = nil
                return val
            }
            continuation = cont
            return nil
        }
        if let immediate {
            cont.resume(returning: immediate)
        }
    }

    func finish(_ value: T) {
        let cont: CheckedContinuation<T, Never>? = lock.withLock {
            guard !finished else { return nil }
            finished = true
            let c = continuation
            continuation = nil
            if c == nil {
                pendingValue = value
            }
            return c
        }
        cont?.resume(returning: value)
    }
}

private struct ParkAnyBox: @unchecked Sendable {
    let value: Any?
}

// MARK: - Hentai-Park Domain Override Registry (User-Swapped Domains Across Scripts, Requests & WebView)

final class HentaiParkDomainOverrideRegistry: @unchecked Sendable {
    static let shared = HentaiParkDomainOverrideRegistry()

    private static let persistenceKey = "meine.hentaipark.domainOverrides.v1"

    private let lock = NSLock()
    private var overrideByKey: [String: String] = [:]
    private var originalByKey: [String: String] = [:]

    private init() {
        if let saved = UserDefaults.standard.dictionary(forKey: Self.persistenceKey) {
            if let ov = saved["override"] as? [String: String] {
                overrideByKey = ov
            }
            if let orig = saved["original"] as? [String: String] {
                originalByKey = orig
            }
        }
    }

    private func persistLocked() {
        UserDefaults.standard.set([
            "override": overrideByKey,
            "original": originalByKey
        ], forKey: Self.persistenceKey)
    }

    static func sanitizeURL(_ raw: String?) -> String {
        guard var s = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !s.isEmpty else { return "" }
        while s.hasSuffix("/") { s.removeLast() }
        if !s.contains("://") {
            s = "https://\(s)"
        }
        guard let u = URL(string: s), let host = u.host, !host.isEmpty else { return "" }
        return s
    }

    private static func bareHost(of host: String) -> String {
        let low = host.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return low.hasPrefix("www.") ? String(low.dropFirst(4)) : low
    }

    func setOverride(_ rawOverride: String?, forKey rawKey: String, originalURL: String? = nil) {
        let lowKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowKey.isEmpty else { return }
        let sanitized = Self.sanitizeURL(rawOverride)
        if sanitized.isEmpty {
            clearOverride(forKey: lowKey)
            return
        }
        let origSanitized = Self.sanitizeURL(originalURL ?? HentaiParkUpstreamEngine.knownHomepage(for: lowKey))
        lock.lock()
        let prev = overrideByKey[lowKey]
        overrideByKey[lowKey] = sanitized
        if originalByKey[lowKey] == nil, !origSanitized.isEmpty {
            originalByKey[lowKey] = origSanitized
        }
        if prev != sanitized {
            persistLocked()
        }
        lock.unlock()
        SharedDeadHostCache.shared.clearHost(sanitized)
    }

    func clearOverride(forKey rawKey: String) {
        let lowKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowKey.isEmpty else { return }
        lock.lock()
        let removed = overrideByKey.removeValue(forKey: lowKey) != nil
        if removed {
            persistLocked()
        }
        lock.unlock()
    }

    func overrideURL(forKey rawKey: String) -> String? {
        let lowKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowKey.isEmpty else { return nil }
        lock.lock()
        defer { lock.unlock() }
        if let v = overrideByKey[lowKey], !v.isEmpty { return v }
        return nil
    }

    func originalURL(forKey rawKey: String) -> String? {
        let lowKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowKey.isEmpty else { return nil }
        lock.lock()
        let saved = originalByKey[lowKey]
        lock.unlock()
        if let saved, !saved.isEmpty { return saved }
        return HentaiParkUpstreamEngine.knownHomepage(for: lowKey)
    }

    private func hostPair(forKey rawKey: String) -> (oldBare: String, newHost: String, newScheme: String)? {
        let lowKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !lowKey.isEmpty else { return nil }
        lock.lock()
        let ovStr = overrideByKey[lowKey]
        let savedOrig = originalByKey[lowKey]
        lock.unlock()
        guard let ovStr, !ovStr.isEmpty,
              let newURL = URL(string: ovStr),
              let newHost = newURL.host?.lowercased(), !newHost.isEmpty else {
            return nil
        }
        let origStr = (savedOrig?.isEmpty == false ? savedOrig : nil) ?? HentaiParkUpstreamEngine.knownHomepage(for: lowKey)
        guard let origStr,
              let oldURL = URL(string: Self.sanitizeURL(origStr)),
              let oldHost = oldURL.host?.lowercased(), !oldHost.isEmpty else {
            return nil
        }
        let oldBare = Self.bareHost(of: oldHost)
        let newBare = Self.bareHost(of: newHost)
        guard !oldBare.isEmpty, oldBare != newBare || oldHost != newHost else { return nil }
        return (oldBare, newHost, newURL.scheme?.lowercased() ?? "https")
    }

    func rewriteScript(_ script: String, forKey rawKey: String) -> String {
        guard !script.isEmpty, let pair = hostPair(forKey: rawKey) else { return script }
        var out = script
        // 1) Rewrite regex-escaped domain occurrences first (e.g. `supjav\.com` -> `supjav\.to`)
        let oldEscapedForJS = pair.oldBare.replacingOccurrences(of: ".", with: "\\.")
        let newEscapedForJS = pair.newHost.replacingOccurrences(of: ".", with: "\\.")
        let regexLiteralPat = "(?<![A-Za-z0-9.-])(?:www\\\\\\.)?" + NSRegularExpression.escapedPattern(for: oldEscapedForJS) + "(?![A-Za-z0-9.-])"
        if let rx = try? NSRegularExpression(pattern: regexLiteralPat, options: [.caseInsensitive]) {
            let tpl = NSRegularExpression.escapedTemplate(for: newEscapedForJS)
            out = rx.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: tpl)
        }
        // 2) Rewrite plain domain occurrences (e.g. `https://supjav.com`, `'www.supjav.com'`, `'supjav.com'`)
        let plainPat = "(?<![A-Za-z0-9.-])(?:www\\.)?" + NSRegularExpression.escapedPattern(for: pair.oldBare) + "(?![A-Za-z0-9.-])"
        if let rx = try? NSRegularExpression(pattern: plainPat, options: [.caseInsensitive]) {
            let tpl = NSRegularExpression.escapedTemplate(for: pair.newHost)
            out = rx.stringByReplacingMatches(in: out, range: NSRange(out.startIndex..., in: out), withTemplate: tpl)
        }
        return out
    }

    func rewriteURL(_ url: URL, forKey rawKey: String) -> URL {
        guard let pair = hostPair(forKey: rawKey),
              let host = url.host?.lowercased(),
              Self.bareHost(of: host) == pair.oldBare,
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return url
        }
        comps.host = pair.newHost
        comps.scheme = pair.newScheme
        return comps.url ?? url
    }

    func rewriteHeaderValue(_ value: String, forKey rawKey: String) -> String {
        guard let u = URL(string: value.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = u.scheme?.lowercased(), scheme == "http" || scheme == "https" else {
            return value
        }
        let rewritten = rewriteURL(u, forKey: rawKey)
        return rewritten == u ? value : rewritten.absoluteString
    }
}

@MainActor
final class ParkJSRuntimeHost: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = ParkJSRuntimeHost()

    private static let baseOriginURL = URL(string: "https://park.meine.local/")!
    private static let invokeTimeoutSeconds: TimeInterval = 15.0

    private final class NoRedirectDelegate: NSObject, URLSessionTaskDelegate, Sendable {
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

    private var _noRedirectSession: URLSession?
    private func currentNoRedirectSession() -> URLSession {
        if let existing = _noRedirectSession { return existing }
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 30
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.waitsForConnectivity = false
        MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
        let created = URLSession(configuration: cfg, delegate: NoRedirectDelegate(), delegateQueue: nil)
        _noRedirectSession = created
        return created
    }

    private var webView: WKWebView?
    private var isBooted = false
    private var bootNavContinuation: CheckedContinuation<Bool, Never>?
    private var bootContinuations: [CheckedContinuation<Bool, Never>] = []
    private var bootWatchdogTask: Task<Void, Never>?
    private var isBooting = false
    private var loadedSourceKeys: Set<String> = []
    private var manifestCache: [String: [String: Any]] = [:]
    private var vpnHintSourceKeys: Set<String> = []
    private var cookieJarBySource: [String: [String: [String: String]]] = [:] // sourceKey -> host -> name:value
    private var pendingInvocations: [String: CheckedContinuation<[String: Any]?, Never>] = [:]
    private var pendingTimeoutTasks: [String: Task<Void, Never>] = [:]
    private var activeNativeTasksByInvocation: [String: [UUID: Task<Void, Never>]] = [:]
    private var cancelledInvocations: Set<String> = []
    private var getResponseCache: [String: (value: [String: Any], expiresAt: Date, byteCost: Int)] = [:]
    private var getResponseCacheBytes: Int = 0
    private static let getResponseCacheTTL: TimeInterval = 30.0
    private static let maxGetResponseCacheBytes: Int = 8 * 1024 * 1024
    private static let maxSingleCachedBodyBytes: Int = 512 * 1024
    private var invocationGeneration: UInt64 = 0
    private var lastActivityAt: Date = .distantPast
    private var idleRecycleTask: Task<Void, Never>?

    private let pluginCacheDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineHentaiPark/plugins", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private let storeCacheDir: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineHentaiPark/store", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    private override init() {
        super.init()
        MeineNetworkRoutingManager.shared.registerSessionRebuildHandler { [weak self] in
            Task { @MainActor [weak self] in
                guard let self else { return }
                if let old = self._noRedirectSession {
                    self._noRedirectSession = nil
                    MeineNetwork.retireSessionGracefully(old)
                }
            }
        }
        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.clearTransientResponseCache()
                if (didEnterBackground || tier >= .throttled),
                   self.pendingInvocations.isEmpty,
                   !self.isBooting {
                    self.recycleWebView()
                }
            }
        }
    }

    func clearTransientResponseCache() {
        getResponseCache.removeAll()
        getResponseCacheBytes = 0
    }

    func evictPlugin(key rawKey: String) {
        let key = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        loadedSourceKeys.remove(key)
        manifestCache.removeValue(forKey: key)
        let prefix = "\(key)|"
        for k in Array(getResponseCache.keys) where k.hasPrefix(prefix) {
            if let removed = getResponseCache.removeValue(forKey: k) {
                getResponseCacheBytes = max(0, getResponseCacheBytes - removed.byteCost)
            }
        }
        if let activeWV = webView, isBooted {
            let safeKeyJSON = (try? String(data: JSONSerialization.data(withJSONObject: [key]), encoding: .utf8)) ?? "[\"\(key)\"]"
            let js = "if (window.__parkLoaded) { delete window.__parkLoaded[\(safeKeyJSON)[0]]; }"
            activeWV.evaluateJavaScript(js, completionHandler: nil)
        }
    }

    func isPluginLoaded(_ key: String) -> Bool {
        loadedSourceKeys.contains(key)
    }

    func purgeClearanceCookiesInMemory(forHost rawHost: String?) {
        guard let host = rawHost?.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines)).lowercased(),
              !host.isEmpty else { return }
        for srcKey in Array(cookieJarBySource.keys) {
            guard var srcJar = cookieJarBySource[srcKey] else { continue }
            var changed = false
            for jarHost in Array(srcJar.keys) {
                let cleanJar = jarHost.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                guard !cleanJar.isEmpty,
                      host == cleanJar || host.hasSuffix(".\(cleanJar)") || cleanJar.hasSuffix(".\(host)") else { continue }
                guard var hostCookies = srcJar[jarHost] else { continue }
                let before = hostCookies.count
                for name in Array(hostCookies.keys) {
                    let low = name.lowercased()
                    if low == "cf_clearance" || low == "__cf_bm" || low.hasPrefix("cf_chl_") {
                        hostCookies.removeValue(forKey: name)
                    }
                }
                if hostCookies.count != before {
                    changed = true
                    if hostCookies.isEmpty {
                        srcJar.removeValue(forKey: jarHost)
                    } else {
                        srcJar[jarHost] = hostCookies
                    }
                }
            }
            if changed {
                if srcJar.isEmpty {
                    cookieJarBySource.removeValue(forKey: srcKey)
                } else {
                    cookieJarBySource[srcKey] = srcJar
                }
            }
        }
    }

    private func cancelNativeTasks(forInvocation invID: String) {
        guard let tasks = activeNativeTasksByInvocation.removeValue(forKey: invID) else { return }
        for (_, task) in tasks {
            task.cancel()
        }
    }

    private func finishBoot(success: Bool) {
        bootWatchdogTask?.cancel()
        bootWatchdogTask = nil
        if let navCont = bootNavContinuation {
            bootNavContinuation = nil
            navCont.resume(returning: success)
        }
        isBooting = false
        isBooted = success
        let waiting = bootContinuations
        bootContinuations.removeAll()
        for cont in waiting {
            cont.resume(returning: success)
        }
    }

    private func evaluateJSWithTimeout(_ wv: WKWebView, _ js: String, timeoutSeconds: Double) async throws -> Any? {
        if Task.isCancelled { throw CancellationError() }
        let clamped = max(0.2, timeoutSeconds)
        let box = ParkOnceBox<Result<ParkAnyBox, Error>>()
        let result: Result<ParkAnyBox, Error> = await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                box.install(cont)
                let timer = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
                    box.finish(.failure(NSError(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)))
                }
                wv.evaluateJavaScript(js) { value, error in
                    timer.cancel()
                    if let error {
                        box.finish(.failure(error))
                    } else {
                        box.finish(.success(ParkAnyBox(value: value)))
                    }
                }
            }
        } onCancel: {
            box.finish(.failure(CancellationError()))
        }
        return try result.get().value
    }

    private func armIdleWebViewTeardown() {
        lastActivityAt = Date()
        idleRecycleTask?.cancel()
        let idleLimit: Double = ThermalGovernor.currentTier >= .moderate ? 15.0 : 60.0
        idleRecycleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: UInt64(idleLimit * 1_000_000_000))
            guard let self,
                  !Task.isCancelled,
                  self.pendingInvocations.isEmpty,
                  !self.isBooting,
                  Date().timeIntervalSince(self.lastActivityAt) >= max(5.0, idleLimit - 1.0) else {
                return
            }
            self.recycleWebView()
        }
    }

    // MARK: - Lifecycle & Crash Recovery

    private func recycleWebView() {
        idleRecycleTask?.cancel()
        idleRecycleTask = nil
        for (_, task) in pendingTimeoutTasks {
            task.cancel()
        }
        pendingTimeoutTasks.removeAll()
        for (_, tasksByID) in activeNativeTasksByInvocation {
            for (_, task) in tasksByID {
                task.cancel()
            }
        }
        activeNativeTasksByInvocation.removeAll()
        cancelledInvocations.removeAll()
        let pending = pendingInvocations
        pendingInvocations.removeAll()
        for (_, cont) in pending {
            cont.resume(returning: nil)
        }
        finishBoot(success: false)
        if let wv = webView {
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "parkNative")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "parkResult")
            wv.navigationDelegate = nil
            wv.stopLoading()
            wv.loadHTMLString("", baseURL: nil)
        }
        webView = nil
        isBooted = false
        loadedSourceKeys.removeAll()
        getResponseCache.removeAll()
        getResponseCacheBytes = 0
    }

    private func isJSThreadResponsive(timeoutSeconds: Double = 1.5) async -> Bool {
        guard let wv = webView else { return false }
        let clamped = max(0.2, timeoutSeconds)
        let box = ParkOnceBox<Bool>()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                box.install(cont)
                let timer = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: UInt64(clamped * 1_000_000_000))
                    box.finish(false)
                }
                wv.evaluateJavaScript("1 + 1") { value, _ in
                    timer.cancel()
                    box.finish((value as? Int) == 2 || (value as? NSNumber)?.intValue == 2)
                }
            }
        } onCancel: {
            box.finish(false)
        }
    }

    private func ensureBooted() async -> Bool {
        armIdleWebViewTeardown()
        if isBooted, webView != nil { return true }
        if isBooting {
            return await withCheckedContinuation { cont in
                bootContinuations.append(cont)
            }
        }
        guard !ParkRuntimeBundle.runtimeScript.isEmpty else { return false }
        isBooting = true

        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()
        let ucc = WKUserContentController()
        let proxy = WeakScriptMessageHandlerProxy(delegate: self)
        ucc.add(proxy, name: "parkNative")
        ucc.add(proxy, name: "parkResult")
        cfg.userContentController = ucc

        let wv = WKWebView(frame: CGRect(x: 0, y: 0, width: 320, height: 240), configuration: cfg)
        MeineSecurityHardening.hardenWebView(wv)
        wv.navigationDelegate = self
        wv.customUserAgent = LiveMangaSourceEngine.browserUA
        self.webView = wv

        bootWatchdogTask?.cancel()
        bootWatchdogTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 8_000_000_000)
            guard let self, self.isBooting, self.webView === wv else { return }
            self.recycleWebView()
        }

        let bridgeJS = """
        window.__parkCallbacks = Object.create(null);
        window.__parkCallSeq = 1;
        window.__parkLoaded = Object.create(null);
        function __parkBridgeCall(kind, payload) {
            return new Promise(function(resolve, reject) {
                var id = 'c' + (window.__parkCallSeq++);
                window.__parkCallbacks[id] = { resolve: resolve, reject: reject };
                window.webkit.messageHandlers.parkNative.postMessage({ id: id, kind: kind, payload: payload || {} });
            });
        }
        window.__parkResolveNative = function(id, ok, value) {
            var cb = window.__parkCallbacks[id];
            if (!cb) return;
            delete window.__parkCallbacks[id];
            if (ok) cb.resolve(value);
            else if (value && typeof value === 'object' && typeof value.message === 'string') {
                var e = new Error(value.message);
                if (value.code) e.code = value.code;
                if (value.diagnostics) e.diagnostics = value.diagnostics;
                cb.reject(e);
            } else {
                cb.reject(new Error(typeof value === 'string' ? value : JSON.stringify(value)));
            }
        };
        window.Park = window.Park || {};
        window.Park.__native = {
            request: function(opts) { return __parkBridgeCall('request', opts); },
            chatRequest: function(opts) { return __parkBridgeCall('request', opts); },
            crypto: function(op, args) { return __parkBridgeCall('crypto', { op: op, args: args || {} }); },
            cookies: function(op, args) { return __parkBridgeCall('cookies', { op: op, args: args || {} }); },
            persist: function(sourceKey, data, flush) { return __parkBridgeCall('persist', { sourceKey: sourceKey, data: data, flush: !!flush }); },
            log: function() {}
        };
        """

        let html = "<!doctype html><html><head><meta charset=\"utf-8\"></head><body></body></html>"
        let navOK: Bool = await withCheckedContinuation { cont in
            bootNavContinuation?.resume(returning: false)
            bootNavContinuation = cont
            // Always load against a real HTTPS baseURL — NEVER `about:blank` (preserves DOM/URL/Storage semantics!)
            wv.loadHTMLString(html, baseURL: Self.baseOriginURL)
        }
        guard navOK, let activeWV = webView, activeWV === wv, isBooting else {
            if self.webView === wv {
                recycleWebView()
            }
            return false
        }

        do {
            _ = try await evaluateJSWithTimeout(activeWV, bridgeJS, timeoutSeconds: 4.0)
            _ = try await evaluateJSWithTimeout(activeWV, ParkRuntimeBundle.runtimeScript, timeoutSeconds: 5.0)
            guard self.webView === wv, self.isBooting else {
                if self.webView === wv {
                    recycleWebView()
                }
                return false
            }
            finishBoot(success: true)
            armIdleWebViewTeardown()
            return true
        } catch {
            if self.webView === wv {
                recycleWebView()
            }
            return false
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard webView === self.webView, isBooting else { return }
        if let navCont = bootNavContinuation {
            bootNavContinuation = nil
            navCont.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, isBooting else { return }
        if let navCont = bootNavContinuation {
            bootNavContinuation = nil
            navCont.resume(returning: false)
        }
    }

    func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) {
        guard webView === self.webView, isBooting else { return }
        finishBoot(success: false)
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recycleWebView()
    }

    // MARK: - Plugin Script Loading & 0ms Disk SWR Cache

    func ensurePluginLoaded(key: String, scriptURL: String) async -> Bool {
        guard await ensureBooted(), webView != nil else { return false }
        if loadedSourceKeys.contains(key) { return true }

        let rawScriptCode: String? = await loadPluginScript(key: key, scriptURL: scriptURL)
        guard let rawScriptCode, !rawScriptCode.isEmpty else { return false }
        let scriptCode = HentaiParkDomainOverrideRegistry.shared.rewriteScript(rawScriptCode, forKey: key)
        guard let activeWV = webView, isBooted else { return false }
        if loadedSourceKeys.contains(key) { return true }

        // Restore any previously persisted settings for this source
        let storedJSON = loadPersistedStoreJSON(for: key) ?? "{}"
        let safeKeyJSON = (try? String(data: JSONSerialization.data(withJSONObject: [key]), encoding: .utf8)) ?? "[\"\(key)\"]"
        let wrappedJS = """
        (function() {
            var __k = \(safeKeyJSON)[0];
            if (window.__parkLoaded[__k]) return true;
            \(scriptCode)
            if (typeof Park.setup === 'function') {
                Park.setup(__k, { settings: {}, data: \(storedJSON) }, { waitForInit: false });
            }
            window.__parkLoaded[__k] = true;
            return true;
        })();
        """

        do {
            _ = try await evaluateJSWithTimeout(activeWV, wrappedJS, timeoutSeconds: 6.0)
            guard self.webView === activeWV, isBooted else { return false }
            loadedSourceKeys.insert(key)
            return true
        } catch {
            return false
        }
    }

    private func loadPluginScript(key: String, scriptURL: String) async -> String? {
        let safeName = key.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        let cacheFile = pluginCacheDir.appendingPathComponent("\(safeName).js")
        if let diskHit = await Task.detached(priority: .userInitiated, operation: { () -> (text: String, age: TimeInterval)? in
            guard let data = try? Data(contentsOf: cacheFile),
                  let text = String(data: data, encoding: .utf8),
                  text.contains("Park.register") else { return nil }
            let mod = (try? FileManager.default.attributesOfItem(atPath: cacheFile.path)[.modificationDate] as? Date) ?? .distantPast
            return (text, Date().timeIntervalSince(mod))
        }).value {
            // 0ms SWR: return cached script immediately and refresh silently in background if older than 24h!
            if diskHit.age >= 86_400, let url = URL(string: scriptURL) {
                Task.detached(priority: .utility) {
                    var req = URLRequest(url: url, timeoutInterval: 12.0)
                    req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                    MeineFastCDN.applyFastTransport(to: &req)
                    if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                       let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
                       let text = String(data: data, encoding: .utf8),
                       text.contains("Park.register") {
                        try? data.write(to: cacheFile, options: .atomic)
                    }
                }
            }
            return diskHit.text
        }

        guard let url = URL(string: scriptURL) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 12.0)
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        MeineFastCDN.applyFastTransport(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8),
              text.contains("Park.register") else {
            return nil
        }

        Task.detached(priority: .utility) {
            try? data.write(to: cacheFile, options: .atomic)
        }
        return text
    }

    // MARK: - Method Invocation (15s Timeout + Heartbeat-Guarded Auto-Recycle)

    func manifest(key: String, scriptURL: String) async -> [String: Any]? {
        if let cached = manifestCache[key] {
            return cached
        }
        guard await ensurePluginLoaded(key: key, scriptURL: scriptURL) else { return nil }
        guard let activeWV = webView, isBooted else { return nil }
        if let cached = manifestCache[key] {
            return cached
        }
        let safeKeyJSON = (try? String(data: JSONSerialization.data(withJSONObject: [key]), encoding: .utf8)) ?? "[\"\(key)\"]"
        let js = "JSON.stringify(Park.manifest(\(safeKeyJSON)[0]) || null)"
        guard let raw = try? await evaluateJSWithTimeout(activeWV, js, timeoutSeconds: 6.0) as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        manifestCache[key] = obj
        if let net = obj["network"] as? [String: Any], (net["vpnHint"] as? Bool) == true {
            vpnHintSourceKeys.insert(key)
            var domains: [String] = []
            if let list = obj["domains"] as? [String] { domains.append(contentsOf: list) }
            if let hp = obj["homepage"] as? String { domains.append(hp) }
            if let origin = net["origin"] as? String { domains.append(origin) }
            if let media = obj["media"] as? [String: Any], let mOrigin = media["origin"] as? String {
                domains.append(mOrigin)
            }
            if !domains.isEmpty {
                MeineNetworkRoutingManager.shared.registerBlockedDomains(domains)
            }
        }
        return obj
    }

    /// Swift 6 Sendable wrapper for comic page token resolution (supports retry > 0 for E-Hentai `nl` server hop).
    func resolveImageToken(
        key: String,
        scriptURL: String,
        workID: String,
        chapterID: String,
        index: Int,
        token: String,
        retry: Int = 0,
        timeoutSeconds: TimeInterval = 12.0
    ) async -> (url: String, headers: [String: String]?)? {
        guard !Task.isCancelled,
              let rResp = await invoke(
            key: key,
            scriptURL: scriptURL,
            path: "resolveImage",
            args: [["id": workID, "chapterId": chapterID, "index": index, "token": token, "retry": retry]],
            timeoutSeconds: timeoutSeconds
        ),
              (rResp["ok"] as? Bool) == true,
              let rVal = rResp["value"] as? [String: Any],
              let resolvedURL = rVal["url"] as? String, !resolvedURL.isEmpty else {
            return nil
        }
        return (resolvedURL, rVal["headers"] as? [String: String])
    }

    func invoke(key: String, scriptURL: String, path: String, args: [Any] = [], timeoutSeconds: TimeInterval? = nil) async -> [String: Any]? {
        if Task.isCancelled { return nil }
        guard await ensurePluginLoaded(key: key, scriptURL: scriptURL),
              let wv = webView,
              isBooted else { return nil }
        if Task.isCancelled { return nil }
        armIdleWebViewTeardown()
        invocationGeneration &+= 1
        let invID = "inv_\(invocationGeneration)_\(UUID().uuidString.prefix(8))"
        let payloadObj: [String: Any] = ["key": key, "path": path, "args": args, "invID": invID]
        guard let payloadData = try? JSONSerialization.data(withJSONObject: payloadObj),
              let payloadJSON = String(data: payloadData, encoding: .utf8) else { return nil }

        let js = """
        (function() {
            var p = \(payloadJSON);
            Promise.resolve()
                .then(function() { return Park.invoke(p.key, p.path, p.args, p.invID); })
                .then(function(res) {
                    window.webkit.messageHandlers.parkResult.postMessage({ invID: p.invID, json: JSON.stringify(res || null) });
                })
                .catch(function(err) {
                    window.webkit.messageHandlers.parkResult.postMessage({ invID: p.invID, json: JSON.stringify({ ok: false, error: { message: String(err) } }) });
                });
        })();
        """

        let effectiveTimeout = max(1.0, timeoutSeconds ?? Self.invokeTimeoutSeconds)
        return await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                if Task.isCancelled || cancelledInvocations.remove(invID) != nil {
                    cancelNativeTasks(forInvocation: invID)
                    cont.resume(returning: nil)
                    return
                }
                pendingInvocations[invID] = cont
                let timeoutTask = Task { @MainActor [weak self] in
                    try? await Task.sleep(nanoseconds: UInt64(effectiveTimeout * 1_000_000_000))
                    guard let self, let timedOut = self.pendingInvocations.removeValue(forKey: invID) else { return }
                    self.pendingTimeoutTasks.removeValue(forKey: invID)
                    self.cancelNativeTasks(forInvocation: invID)
                    timedOut.resume(returning: nil)
                    let responsive = await self.isJSThreadResponsive(timeoutSeconds: 1.5)
                    if !responsive {
                        self.recycleWebView()
                    } else {
                        self.armIdleWebViewTeardown()
                    }
                }
                pendingTimeoutTasks[invID] = timeoutTask
                wv.evaluateJavaScript(js) { [weak self] _, err in
                    if err != nil {
                        timeoutTask.cancel()
                        Task { @MainActor [weak self] in
                            guard let self else { return }
                            self.pendingTimeoutTasks.removeValue(forKey: invID)
                            self.cancelNativeTasks(forInvocation: invID)
                            if let c = self.pendingInvocations.removeValue(forKey: invID) {
                                c.resume(returning: nil)
                            }
                            self.armIdleWebViewTeardown()
                        }
                    }
                }
            }
        } onCancel: {
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.pendingTimeoutTasks.removeValue(forKey: invID)?.cancel()
                self.cancelNativeTasks(forInvocation: invID)
                if let c = self.pendingInvocations.removeValue(forKey: invID) {
                    c.resume(returning: nil)
                    self.armIdleWebViewTeardown()
                } else {
                    self.cancelledInvocations.insert(invID)
                    if self.cancelledInvocations.count > 128 {
                        self.cancelledInvocations.removeAll(keepingCapacity: true)
                    }
                }
            }
        }
    }

    // MARK: - WKScriptMessageHandler

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage) {
        guard let dict = message.body as? [String: Any] else { return }
        if message.name == "parkResult" {
            guard let invID = dict["invID"] as? String,
                  let cont = pendingInvocations.removeValue(forKey: invID) else { return }
            pendingTimeoutTasks.removeValue(forKey: invID)?.cancel()
            cancelNativeTasks(forInvocation: invID)
            cancelledInvocations.remove(invID)
            armIdleWebViewTeardown()
            if let jsonStr = dict["json"] as? String,
               let data = jsonStr.data(using: .utf8),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                cont.resume(returning: obj)
            } else {
                cont.resume(returning: nil)
            }
            return
        }

        if message.name == "parkNative" {
            guard let callID = dict["id"] as? String,
                  let kind = dict["kind"] as? String else { return }
            let payload = (dict["payload"] as? [String: Any]) ?? [:]
            let invKey = (payload["invocation"] as? String) ?? "global"
            let taskID = UUID()
            let nativeTask = Task { @MainActor [weak self] in
                defer {
                    if let self {
                        self.activeNativeTasksByInvocation[invKey]?.removeValue(forKey: taskID)
                        if self.activeNativeTasksByInvocation[invKey]?.isEmpty == true {
                            self.activeNativeTasksByInvocation.removeValue(forKey: invKey)
                        }
                    }
                }
                guard let self else { return }
                if Task.isCancelled {
                    self.resolveBridge(callID: callID, ok: false, value: "Request cancelled")
                    return
                }
                await self.handleNativeCall(callID: callID, kind: kind, payload: payload)
            }
            activeNativeTasksByInvocation[invKey, default: [:]][taskID] = nativeTask
        }
    }

    private func handleNativeCall(callID: String, kind: String, payload: [String: Any]) async {
        switch kind {
        case "crypto":
            let op = (payload["op"] as? String) ?? ""
            let args = (payload["args"] as? [String: Any]) ?? [:]
            let result = await Task.detached(priority: .userInitiated) {
                ParkCryptoNative.execute(op: op, args: args)
            }.value
            resolveBridge(callID: callID, ok: true, value: result ?? NSNull())

        case "cookies":
            let op = (payload["op"] as? String) ?? ""
            let args = (payload["args"] as? [String: Any]) ?? [:]
            let result = handleCookies(op: op, args: args)
            resolveBridge(callID: callID, ok: true, value: result)

        case "persist":
            let sourceKey = (payload["sourceKey"] as? String) ?? ""
            let dataObj = payload["data"] ?? [:]
            if !sourceKey.isEmpty,
               let raw = try? JSONSerialization.data(withJSONObject: dataObj) {
                let file = storeCacheDir.appendingPathComponent("\(sourceKey).json")
                await Task.detached(priority: .utility) {
                    try? raw.write(to: file, options: .atomic)
                }.value
            }
            resolveBridge(callID: callID, ok: true, value: NSNull())

        case "request":
            let result = await handleNetworkRequest(payload: payload)
            resolveBridge(callID: callID, ok: result.ok, value: result.value)

        default:
            resolveBridge(callID: callID, ok: true, value: NSNull())
        }
    }

    private func resolveBridge(callID: String, ok: Bool, value: Any) {
        guard let wv = webView else { return }
        let safeIDJSON = (try? String(data: JSONSerialization.data(withJSONObject: [callID]), encoding: .utf8)) ?? "[\"\(callID)\"]"
        let fallbackJS = "(function(a){ if (window.__parkResolveNative) window.__parkResolveNative(a[0], false, \"Serialization error\"); })(\(safeIDJSON));"
        let wrapper: [String: Any] = ["id": callID, "ok": ok, "value": value]
        guard JSONSerialization.isValidJSONObject(wrapper),
              let data = try? JSONSerialization.data(withJSONObject: wrapper),
              let json = String(data: data, encoding: .utf8) else {
            wv.evaluateJavaScript(fallbackJS) { _, _ in }
            return
        }
        wv.evaluateJavaScript("(function(m){ if (window.__parkResolveNative) window.__parkResolveNative(m.id, m.ok, m.value); })(\(json));") { [weak wv] _, err in
            if err != nil {
                wv?.evaluateJavaScript(fallbackJS) { _, _ in }
            }
        }
    }

    private func handleCookies(op: String, args: [String: Any]) -> Any {
        let sourceKey = (args["source"] as? String) ?? "default"
        let urlStr = (args["url"] as? String) ?? ""
        let host = URL(string: urlStr)?.host?.lowercased() ?? "default"

        switch op {
        case "get":
            return cookieJarBySource[sourceKey]?[host] ?? [:]
        case "set":
            if let dict = args["cookies"] as? [String: String] {
                var hostJar = cookieJarBySource[sourceKey]?[host] ?? [:]
                for (k, v) in dict { hostJar[k] = v }
                var srcJar = cookieJarBySource[sourceKey] ?? [:]
                srcJar[host] = hostJar
                cookieJarBySource[sourceKey] = srcJar
            }
            return NSNull()
        case "clear":
            cookieJarBySource[sourceKey]?.removeValue(forKey: host)
            return NSNull()
        default:
            return [:]
        }
    }

    private func loadPersistedStoreJSON(for key: String) -> String? {
        let file = storeCacheDir.appendingPathComponent("\(key).json")
        guard let data = try? Data(contentsOf: file),
              let str = String(data: data, encoding: .utf8),
              !str.isEmpty else { return nil }
        return str
    }

    private func cachedGETResponse(for key: String) -> [String: Any]? {
        guard let hit = getResponseCache[key] else { return nil }
        if Date() >= hit.expiresAt {
            if let removed = getResponseCache.removeValue(forKey: key) {
                getResponseCacheBytes = max(0, getResponseCacheBytes - removed.byteCost)
            }
            return nil
        }
        return hit.value
    }

    private func storeGETResponse(_ value: [String: Any], for key: String, byteCost: Int) {
        guard byteCost <= Self.maxSingleCachedBodyBytes else { return }
        let now = Date()
        if let old = getResponseCache.removeValue(forKey: key) {
            getResponseCacheBytes = max(0, getResponseCacheBytes - old.byteCost)
        }
        if getResponseCache.count >= 24 || (getResponseCacheBytes + byteCost) > Self.maxGetResponseCacheBytes {
            for (k, entry) in getResponseCache where entry.expiresAt <= now {
                getResponseCache.removeValue(forKey: k)
                getResponseCacheBytes = max(0, getResponseCacheBytes - entry.byteCost)
            }
            if getResponseCache.count >= 24 || (getResponseCacheBytes + byteCost) > Self.maxGetResponseCacheBytes {
                getResponseCache.removeAll(keepingCapacity: true)
                getResponseCacheBytes = 0
            }
        }
        getResponseCache[key] = (value, now.addingTimeInterval(Self.getResponseCacheTTL), byteCost)
        getResponseCacheBytes += byteCost
    }

    /// Unwraps `<pre>{...}</pre>` or `<pre>[...]</pre>` when `WKWebView` renders a raw JSON API payload as HTML.
    private static func unwrapPreformattedJSONIfPresent(_ html: String) -> (body: String, isJSON: Bool) {
        let trimmed = html.trimmingCharacters(in: .whitespacesAndNewlines)
        if (trimmed.hasPrefix("{") && trimmed.hasSuffix("}")) || (trimmed.hasPrefix("[") && trimmed.hasSuffix("]")) {
            return (trimmed, true)
        }
        if let preOpen = trimmed.range(of: #"<pre[^>]*>"#, options: [.regularExpression, .caseInsensitive]),
           let preClose = trimmed.range(of: "</pre>", options: [.caseInsensitive, .backwards]),
           preOpen.upperBound < preClose.lowerBound {
            let inner = String(trimmed[preOpen.upperBound..<preClose.lowerBound])
                .replacingOccurrences(of: "&quot;", with: "\"")
                .replacingOccurrences(of: "&amp;", with: "&")
                .replacingOccurrences(of: "&lt;", with: "<")
                .replacingOccurrences(of: "&gt;", with: ">")
                .replacingOccurrences(of: "&#39;", with: "'")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if (inner.hasPrefix("{") && inner.hasSuffix("}")) || (inner.hasPrefix("[") && inner.hasSuffix("]")) {
                return (inner, true)
            }
        }
        return (html, false)
    }

    private func handleNetworkRequest(payload: [String: Any]) async -> (ok: Bool, value: Any) {
        guard let urlStr = payload["url"] as? String,
              let rawURL = URL(string: urlStr),
              let rawScheme = rawURL.scheme?.lowercased(),
              rawScheme == "http" || rawScheme == "https" else {
            return (false, "Invalid request URL")
        }

        let method = ((payload["method"] as? String) ?? "GET").uppercased()
        let mode = ((payload["mode"] as? String) ?? "auto").lowercased()
        let sourceKey = (payload["source"] as? String) ?? ""
        let url = sourceKey.isEmpty ? rawURL : HentaiParkDomainOverrideRegistry.shared.rewriteURL(rawURL, forKey: sourceKey)
        let scheme = url.scheme?.lowercased() ?? rawScheme
        var headers: [String: String] = [:]
        if let rawHeaders = payload["headers"] as? [String: Any] {
            for (k, v) in rawHeaders {
                var val: String?
                if let s = v as? String {
                    val = s
                } else if v is NSNull {
                    continue
                } else if let n = v as? NSNumber, CFGetTypeID(n) == CFBooleanGetTypeID() {
                    val = n.boolValue ? "true" : "false"
                } else {
                    val = String(describing: v)
                }
                if let val {
                    if !sourceKey.isEmpty, (k.caseInsensitiveCompare("Referer") == .orderedSame || k.caseInsensitiveCompare("Origin") == .orderedSame) {
                        headers[k] = HentaiParkDomainOverrideRegistry.shared.rewriteHeaderValue(val, forKey: sourceKey)
                    } else {
                        headers[k] = val
                    }
                }
            }
        }
        let bodyStr = payload["body"] as? String
        let bodyBase64 = payload["bodyBase64"] as? String
        let followRedirects = (payload["followRedirects"] as? Bool) ?? true
        let wantsBase64 = ((payload["responseType"] as? String) ?? "").lowercased() == "base64"
        let payloadTimeoutMs = (payload["timeout"] as? Double) ?? (payload["timeout"] as? Int).map(Double.init)
        let timeoutSec = min(16.0, max(6.0, (payloadTimeoutMs ?? 10_000.0) / 1000.0))
        let referer = headers["Referer"] ?? headers["referer"] ?? (url.scheme.map { "\($0)://\(url.host ?? "")/" })

        let hasSensitiveHeader = headers.keys.contains { k in
            let lk = k.lowercased()
            return lk == "authorization" || lk == "cookie"
        }
        let cacheableGET = (method == "GET") && !hasSensitiveHeader && followRedirects && !wantsBase64
        let cacheKey = "\(sourceKey)|\(mode)|\(url.absoluteString)"
        if cacheableGET, let cached = cachedGETResponse(for: cacheKey) {
            return (true, cached)
        }

        if SharedDeadHostCache.shared.isDeadHost(url.host) {
            return (false, "Host temporarily unreachable")
        }

        // Fast Native-First execution (passes CF on av123/eporner/redgifs/rouvideo in <1s
        // and preserves raw JSON without WKWebView `<pre>` wrapping), then escalates to
        // HeadlessWebViewFetcher preserving `cf_clearance` cookies and surfacing interactive challenges.
        var req = URLRequest(url: url, timeoutInterval: timeoutSec)
        req.httpMethod = method
        MeineFastCDN.applyFastTransport(to: &req)
        let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: url.host)
        req.setValue(syncedUA ?? LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            let trimmedVal = v.trimmingCharacters(in: .whitespacesAndNewlines)
            if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
               trimmedVal.lowercased() != "identity" {
                continue
            }
            // Filter bogus truncated UAs on GET (e.g. camwhoresbay_recording sends `'Mozilla/5.0'`, triggering HTTP 403),
            // while preserving explicit User-Agent on POST/non-GET requests (e.g. 123AV rec2 API signs with `'Mozilla/5.0'`).
            if method == "GET",
               k.caseInsensitiveCompare("User-Agent") == .orderedSame,
               (trimmedVal.count < 24 || trimmedVal.lowercased() == "mozilla/5.0") {
                continue
            }
            req.setValue(v, forHTTPHeaderField: k)
        }
        let explicitNonGetUA: String? = (method != "GET")
            ? headers.first(where: { $0.key.caseInsensitiveCompare("User-Agent") == .orderedSame })?.value
            : nil
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if let explicitNonGetUA, !explicitNonGetUA.isEmpty {
            req.setValue(explicitNonGetUA, forHTTPHeaderField: "User-Agent")
        } else if let syncedUA, !syncedUA.isEmpty {
            req.setValue(syncedUA, forHTTPHeaderField: "User-Agent")
        }
        // Attach domain-scoped cookies deduplicated by name (later/live entries win), matching parent-domain keys in cookieJarBySource
        if let host = url.host?.lowercased() {
            var cookieOrder: [String] = []
            var cookieValues: [String: String] = [:]
            func setCookie(_ rawName: String, _ rawVal: String) {
                let name = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                if cookieValues[name] == nil {
                    cookieOrder.append(name)
                }
                cookieValues[name] = rawVal.trimmingCharacters(in: .whitespacesAndNewlines)
            }
            func parseCookieHeader(_ header: String) {
                for part in header.split(separator: ";") {
                    if let eq = part.firstIndex(of: "=") {
                        setCookie(String(part[..<eq]), String(part[part.index(after: eq)...]))
                    }
                }
            }
            if let existing = req.value(forHTTPHeaderField: "Cookie"), !existing.isEmpty {
                parseCookieHeader(existing)
            }
            if let sharedCookies = HTTPCookieStorage.shared.cookies(for: url), !sharedCookies.isEmpty {
                for c in sharedCookies {
                    setCookie(c.name, c.value)
                }
            }
            if let srcJar = cookieJarBySource[sourceKey], !srcJar.isEmpty {
                let matchingHosts = srcJar.keys.compactMap { rawKey -> (key: String, clean: String)? in
                    let clean = rawKey.trimmingCharacters(in: CharacterSet(charactersIn: ".")).lowercased()
                    guard !clean.isEmpty, host == clean || host.hasSuffix(".\(clean)") else { return nil }
                    return (rawKey, clean)
                }.sorted { $0.clean.count < $1.clean.count }
                for match in matchingHosts {
                    if let hostCookies = srcJar[match.key] {
                        for name in hostCookies.keys.sorted() {
                            if let val = hostCookies[name] {
                                setCookie(name, val)
                            }
                        }
                    }
                }
            }
            if !cookieOrder.isEmpty {
                let merged = cookieOrder.compactMap { k in cookieValues[k].map { "\(k)=\($0)" } }.joined(separator: "; ")
                if !merged.isEmpty {
                    req.setValue(merged, forHTTPHeaderField: "Cookie")
                }
            }
        }
        if method != "GET" && method != "HEAD" {
            if let bodyBase64, !bodyBase64.isEmpty, let decoded = Data(base64Encoded: bodyBase64) {
                req.httpBody = decoded
            } else if let bodyStr {
                req.httpBody = Data(bodyStr.utf8)
            }
        }

        let relayedViaWorker = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
        if relayedViaWorker && !followRedirects {
            req.setValue("manual", forHTTPHeaderField: "X-Meine-Redirect")
        }
        let targetSession = followRedirects ? MeineNetwork.apiSession : currentNoRedirectSession()

        do {
            let (data, resp) = try await targetSession.data(for: req)
            let http = resp as? HTTPURLResponse
            if let http {
                SharedDeadHostCache.shared.recordHealthyHost(relayedViaWorker ? url.host : (http.url?.host ?? url.host))
            }
            let status = http?.statusCode ?? 200
            let finalURL = relayedViaWorker ? url.absoluteString : (http?.url?.absoluteString ?? url.absoluteString)

            // Store response Set-Cookie into source's domain-scoped cookie jar
            if !sourceKey.isEmpty, let http, let respURL = relayedViaWorker ? Optional(url) : (http.url ?? Optional(url)), let host = respURL.host?.lowercased(),
               let allHeaders = http.allHeaderFields as? [String: String] {
                let cookies = HTTPCookie.cookies(withResponseHeaderFields: allHeaders, for: respURL)
                if !cookies.isEmpty {
                    var srcJar = cookieJarBySource[sourceKey] ?? [:]
                    var hostJar = srcJar[host] ?? [:]
                    for c in cookies { hostJar[c.name] = c.value }
                    srcJar[host] = hostJar
                    cookieJarBySource[sourceKey] = srcJar
                }
            }

            let responseBody: String = wantsBase64
                ? data.base64EncodedString()
                : (String(data: data, encoding: .utf8) ?? String(data: data, encoding: .isoLatin1) ?? "")

            let cfMitigatedHeader = (http?.value(forHTTPHeaderField: "cf-mitigated") ?? "").lowercased().contains("challenge")
            let looksChallenge = !wantsBase64 && (cfMitigatedHeader || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: responseBody, title: ""))

            // Strictly honor `mode == "native"` and `followRedirects == false`;
            // escalate GET 403/503/CF challenges (never 429 rate-limit!) preserving valid `cf_clearance` cookies first.
            let shouldEscalate = status != 429 && (
                status == 403
                || status == 503
                || cfMitigatedHeader
                || (status == 200 && responseBody.count < 60_000 && looksChallenge)
                || (status != 200 && looksChallenge)
            )
            if mode != "native", followRedirects, !wantsBase64, method == "GET", shouldEscalate {
                let escalationDeadline = Date().addingTimeInterval(min(max(timeoutSec, 8.0), 12.0))
                if Task.isCancelled {
                    return (false, "Request cancelled")
                }
                let acceptVal = (req.value(forHTTPHeaderField: "Accept") ?? "").lowercased()
                let lowPath = url.path.lowercased()
                let lowHost = (url.host ?? "").lowercased()
                let wantsJSON = acceptVal.contains("json")
                    || lowPath.contains("/api/")
                    || lowPath.hasSuffix(".json")
                    || lowHost.hasPrefix("api.")

                if wantsJSON,
                   let originURL = URL(string: "\(scheme)://\(url.host ?? "")/") {
                    let jsonBudget = min(7.0, max(1.5, escalationDeadline.timeIntervalSinceNow))
                    if let jsonData = await HeadlessWebViewFetcher.shared.fetchJSONViaWebView(url: url, origin: originURL, timeout: jsonBudget),
                       let jsonText = String(data: jsonData, encoding: .utf8),
                       !jsonText.isEmpty {
                        SharedDeadHostCache.shared.recordHealthyHost(url.host)
                        let resDict: [String: Any] = [
                            "status": 200,
                            "headers": ["content-type": "application/json; charset=utf-8"],
                            "body": jsonText,
                            "url": url.absoluteString
                        ]
                        if cacheableGET {
                            storeGETResponse(resDict, for: cacheKey, byteCost: jsonData.count)
                        }
                        return (true, resDict)
                    }
                }

                // Attempt 1: keep existing WKWebView `cf_clearance` cookies from Mở Web intact!
                let htmlRemaining = escalationDeadline.timeIntervalSinceNow
                if !Task.isCancelled && htmlRemaining >= 2.0 {
                    var wvRes = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: referer, timeout: min(7.5, htmlRemaining))
                    // Only purge clearance cookies if WebView genuinely failed (non-challenge) and budget remains
                    if case .failed = wvRes, !Task.isCancelled, escalationDeadline.timeIntervalSinceNow >= 3.0 {
                        purgeClearanceCookiesInMemory(forHost: url.host)
                        await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: url.host)
                        wvRes = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: referer, timeout: min(5.5, escalationDeadline.timeIntervalSinceNow))
                    }
                    switch wvRes {
                    case .html(let rendered, let wvFinal) where !rendered.isEmpty:
                        let unwrapped = Self.unwrapPreformattedJSONIfPresent(rendered)
                        let stillChallenge = !unwrapped.isJSON && HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: unwrapped.body, title: "")
                        if stillChallenge {
                            return (true, [
                                "status": 403,
                                "headers": ["cf-mitigated": "challenge", "content-type": "text/html; charset=utf-8"],
                                "body": unwrapped.body,
                                "url": wvFinal.absoluteString,
                                "confirmationRequired": true
                            ])
                        }
                        SharedDeadHostCache.shared.recordHealthyHost(wvFinal.host ?? url.host)
                        let ct = unwrapped.isJSON ? "application/json; charset=utf-8" : "text/html; charset=utf-8"
                        let resDict: [String: Any] = [
                            "status": 200,
                            "headers": ["content-type": ct],
                            "body": unwrapped.body,
                            "url": wvFinal.absoluteString
                        ]
                        if cacheableGET {
                            storeGETResponse(resDict, for: cacheKey, byteCost: unwrapped.body.utf8.count)
                        }
                        return (true, resDict)
                    case .needsInteractiveChallenge(let challengeURL):
                        return (true, [
                            "status": 403,
                            "headers": ["cf-mitigated": "challenge", "content-type": "text/html; charset=utf-8"],
                            "body": "",
                            "url": challengeURL.absoluteString,
                            "confirmationRequired": true
                        ])
                    default:
                        break
                    }
                }
            }

            var respHeaders: [String: String] = [:]
            if let all = http?.allHeaderFields {
                for (k, v) in all {
                    respHeaders[String(describing: k).lowercased()] = String(describing: v)
                }
            }
            var resultDict: [String: Any] = [
                "status": status,
                "headers": respHeaders,
                "body": responseBody,
                "url": finalURL
            ]
            if looksChallenge && (status == 403 || status == 503 || cfMitigatedHeader) {
                resultDict["confirmationRequired"] = true
            }
            if cacheableGET && (200..<300).contains(status) && !looksChallenge && respHeaders["set-cookie"] == nil {
                storeGETResponse(resultDict, for: cacheKey, byteCost: data.count)
            }
            return (true, resultDict)
        } catch {
            let code = (error as NSError).code
            if code != NSURLErrorCancelled && !(error is CancellationError) {
                SharedDeadHostCache.shared.recordTransportError(error, for: url)
            }
            let reason: String
            switch code {
            case NSURLErrorCannotFindHost, NSURLErrorDNSLookupFailed:
                reason = "DNS"
            case NSURLErrorTimedOut:
                reason = "CONNECT_TIMEOUT"
            case NSURLErrorCannotConnectToHost, NSURLErrorNetworkConnectionLost:
                reason = "CONNECTION"
            case NSURLErrorSecureConnectionFailed, NSURLErrorServerCertificateHasBadDate,
                 NSURLErrorServerCertificateUntrusted, NSURLErrorServerCertificateHasUnknownRoot,
                 NSURLErrorServerCertificateNotYetValid:
                reason = "TLS_HANDSHAKE"
            default:
                reason = "NETWORK"
            }
            let isLikelyBlockedCode = code == NSURLErrorCannotConnectToHost
                || code == NSURLErrorCannotFindHost
                || code == NSURLErrorDNSLookupFailed
                || code == NSURLErrorTimedOut
                || code == NSURLErrorNetworkConnectionLost
                || code == NSURLErrorSecureConnectionFailed
            let msg: String
            if isLikelyBlockedCode,
               (vpnHintSourceKeys.contains(sourceKey) || MeineNetworkRoutingManager.shared.isKnownBlockedHost(url.host)) {
                msg = "\(error.localizedDescription) (Có thể bị nhà mạng chặn — bật DNS/Proxy trong Cài đặt → Mạng hoặc 1.1.1.1/VPN.)"
            } else {
                msg = error.localizedDescription
            }
            var diagnostics: [String: Any] = [
                "transport": mode == "browser" ? "browser" : "native",
                "reason": reason
            ]
            if let host = url.host, !host.isEmpty {
                diagnostics["host"] = host.lowercased()
            }
            return (false, [
                "code": "NETWORK",
                "message": msg,
                "diagnostics": diagnostics
            ])
        }
    }
}

// MARK: - Hentai-Park Upstream Engine (Fast Native Swift Flagship Paths + Universal ParkJS Runtime)

enum HentaiParkUpstreamEngine {
    static let detailSchemePrefix = "hentaipark://detail|"
    static let chapSchemePrefix = "hentaipark://chap|"
    static let videoSchemePrefix = "hentaipark://video|"
    static let audioSchemePrefix = "hentaipark://audio|"
    static let novelSchemePrefix = "hentaipark://novel|"

    static func makeDetailScheme(sourceKey: String, workID: String, scriptURL: String) -> String {
        "\(detailSchemePrefix)\(sourceKey)|\(workID)|\(scriptURL)"
    }

    static func makeChapScheme(sourceKey: String, workID: String, chapterID: String, scriptURL: String) -> String {
        "\(chapSchemePrefix)\(sourceKey)|\(workID)|\(chapterID)|\(scriptURL)"
    }

    static func makeVideoScheme(sourceKey: String, workID: String, episodeID: String, scriptURL: String) -> String {
        "\(videoSchemePrefix)\(sourceKey)|\(workID)|\(episodeID)|\(scriptURL)"
    }

    static func makeAudioScheme(sourceKey: String, workID: String, trackID: String, scriptURL: String) -> String {
        "\(audioSchemePrefix)\(sourceKey)|\(workID)|\(trackID)|\(scriptURL)"
    }

    static func makeNovelScheme(sourceKey: String, workID: String, chapterID: String, scriptURL: String) -> String {
        "\(novelSchemePrefix)\(sourceKey)|\(workID)|\(chapterID)|\(scriptURL)"
    }

    static func parseScheme(_ raw: String) -> (kind: String, sourceKey: String, workID: String, subID: String, scriptURL: String)? {
        guard raw.hasPrefix("hentaipark://") else { return nil }
        let body = String(raw.dropFirst("hentaipark://".count))
        let parts = body.split(separator: "|", omittingEmptySubsequences: false).map(String.init)
        guard parts.count >= 3 else { return nil }
        let kind = parts[0]
        let sourceKey = parts[1]
        if kind == "detail" {
            let workID = parts[2]
            let script = parts.count >= 4 ? parts[3...].joined(separator: "|") : defaultScriptURL(for: sourceKey)
            return (kind, sourceKey, workID, "_", script)
        } else {
            guard parts.count >= 4 else { return nil }
            let workID = parts[2]
            let subID = parts[3]
            let script = parts.count >= 5 ? parts[4...].joined(separator: "|") : defaultScriptURL(for: sourceKey)
            return (kind, sourceKey, workID, subID, script)
        }
    }

    static func defaultScriptURL(for key: String) -> String {
        if let entry = ParkRuntimeBundle.bundledSources.first(where: { $0.key == key }) {
            return entry.scriptURL()
        }
        return "\(ParkRuntimeBundle.defaultRepoRawBaseURL)/\(key).js"
    }

    static func resolvedMediaKind(for config: JSONValue) -> MediaKind {
        let defaultKindStr = (config["defaultKind"]?.string ?? "").lowercased()
        let catStr = (config["category"]?.string ?? "").lowercased()
        if defaultKindStr == "shorts" || catStr == "shortvideo" || catStr == "aidrama" {
            return .shorts
        }
        let typeStr = (config["type"]?.string ?? "comic").lowercased()
        switch typeStr {
        case "comic": return .manga
        case "video": return .cinema
        case "voice": return .music
        case "novel", "article": return .novel
        default: return .manga
        }
    }

    static func webURL(forUpstream upstream: UpstreamDescriptor) -> URL? {
        let key = upstream.config["key"]?.string ?? ""
        if let userOv = upstream.config["userOverrideURL"]?.string,
           let u = URL(string: HentaiParkDomainOverrideRegistry.sanitizeURL(userOv)),
           !UpstreamRunner.isNonWebManifestURL(u) {
            return u
        }
        if !key.isEmpty,
           let regOv = HentaiParkDomainOverrideRegistry.shared.overrideURL(forKey: key),
           let u = URL(string: regOv),
           !UpstreamRunner.isNonWebManifestURL(u) {
            return u
        }
        if let homepage = upstream.config["homepage"]?.string,
           let u = URL(string: homepage),
           !UpstreamRunner.isNonWebManifestURL(u) {
            return u
        }
        return knownHomepage(for: key).flatMap(URL.init(string:))
    }

    static func knownHomepage(for key: String) -> String? {
        switch key.lowercased() {
        case "asmrgay": return "https://www.asmrgay.com"
        case "asmrhoney": return "https://asmrhoney.com"
        case "asmrmoon": return "https://asmrmoon.com"
        case "av123": return "https://123av.com"
        case "book18": return "https://www.book18.org"
        case "cam4": return "https://www.cam4.com"
        case "camwhoresbay_recording": return "https://www.camwhoresbay.com"
        case "canovel": return "https://canovel.com"
        case "catalog-dlsite": return "https://www.dlsite.com"
        case "catalog-fanza": return "https://www.dmm.co.jp"
        case "catalog-fc2": return "https://adult.contents.fc2.com"
        case "catalog-javmenu": return "https://javmenu.com"
        case "catalog-mgs": return "https://www.mgstage.com"
        case "catalog-studios": return "https://www.dmm.co.jp"
        case "catalog-toranoana": return "https://ec.toranoana.jp"
        case "cool18": return "https://www.cool18.com"
        case "cosplaytele": return "https://cosplaytele.com"
        case "danbooru": return "https://danbooru.donmai.us"
        case "drama91": return "https://91crdjai.com"
        case "ehentai": return "https://e-hentai.org"
        case "eporner": return "https://www.eporner.com"
        case "eroasmr": return "https://eroasmr.com"
        case "fanbox": return "https://www.fanbox.cc"
        case "fansly": return "https://fansly.com/explore/foryou"
        case "feed51cg": return "https://51cg1.com"
        case "feedheiliao": return "https://155.fun"
        case "feedmrds": return "https://mrdsk.com"
        case "fyptt": return "https://fyptt.to"
        case "gelbooru": return "https://gelbooru.com"
        case "hanime": return "https://hanime.tv"
        case "hanime1": return "https://hanime1.me"
        case "hentaiasmr": return "https://hentaiasmr.moe"
        case "hentaihaven": return "https://hentaihaven.xxx"
        case "huangdou": return "https://aihuangdou.com"
        case "huangguo": return "https://huangguoai.com"
        case "iwara": return "https://www.iwara.tv"
        case "ixxx": return "https://www.ixxx.com"
        case "jable": return "https://jable.tv"
        case "jasmr": return "https://www.jasmr.net"
        case "jm": return "https://18comic.vip"
        case "koreanbj_recording": return "https://ww1.koreanbj.club"
        case "literotica", "literotica_audio": return "https://www.literotica.com"
        case "lushstories": return "https://www.lushstories.com"
        case "metadata-javbus": return "https://www.javbus.com"
        case "metadata-javdb": return "https://javdb.com"
        case "missav": return "https://missav.ai"
        case "myfans": return "https://myfans.jp"
        case "nhentai": return "https://nhentai.net"
        case "nudecosplay": return "https://nudecosplay.biz"
        case "pica": return "https://manhuabika.com"
        case "pixibb": return "https://hub.pixibb.com"
        case "pixiv": return "https://www.pixiv.net"
        case "popkontv_recording": return "https://www.popkontv.com/vod"
        case "popkontv_shortvideo": return "https://www.popkontv.com"
        case "porn91": return "https://91porn.com"
        case "pornhub": return "https://www.pornhub.com"
        case "pornpics": return "https://www.pornpics.com"
        case "reddit": return "https://www.reddit.com"
        case "redgifs": return "https://www.redgifs.com"
        case "rouvideo": return "https://rou.video"
        case "rouvideo-drama": return "https://rou.video/series"
        case "rule34video": return "https://rule34video.com"
        case "shorties": return "https://www.pornhub.com/shorties"
        case "sinparty": return "https://sinparty.com"
        case "soop": return "https://www.sooplive.co.kr"
        case "soop_recording", "soop_shortvideo": return "https://vod.sooplive.co.kr"
        case "spankbang": return "https://spankbang.com"
        case "storiesonline": return "https://storiesonline.net"
        case "story69": return "https://69story.com"
        case "stripchat_asia": return "https://zh.stripchat.com"
        case "supjav": return "https://supjav.com"
        case "swag_shortvideo": return "https://swag.live"
        case "telegram": return "https://t.me"
        case "thumbzilla": return "https://www.thumbzilla.com"
        case "tikporn": return "https://tik.porn"
        case "tubesafari": return "https://tubesafari.com"
        case "wnacg": return "https://www.wnacg.com"
        case "x": return "https://x.com"
        case "xhamster": return "https://xhamster.com"
        case "xiuren": return "https://xiuren.biz"
        case "xlovecam": return "https://www.xlovecam.com/en/"
        case "xvideos": return "https://www.xvideos.com"
        case "yandere": return "https://yande.re"
        default: return nil
        }
    }

    // MARK: - Catalog Browse & Search (Cursor-Preserving Pagination + JM Sections Support)

    struct ResolvedHentaiParkVideo: Sendable {
        let streamURL: String?
        let mirrors: [String]
        let headers: [String: String]
        let webCandidates: [String]
        let prefersWebView: Bool
    }

    private static let cursorLock = NSLock()
    private static var nextCursorByFeedPage: [String: String] = [:]

    static func clearTransientCaches() {
        cursorLock.withLock {
            nextCursorByFeedPage.removeAll(keepingCapacity: true)
        }
        Task { @MainActor in
            ParkJSRuntimeHost.shared.clearTransientResponseCache()
        }
    }

    /// Formats creator queries into site-native artist/tag syntax so Danbooru/Yande.re/nHentai/E-Hentai
    /// return exact author/artist works instead of 0 hits on space-separated names like `nagita tooko`.
    static func formatCreatorSearchQuery(_ rawQuery: String, siteKey: String, role: CreatorRole?) -> String {
        let trimmed = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let role else { return trimmed }
        let lowerKey = siteKey.lowercased()
        let lowerQ = trimmed.lowercased()
        if lowerQ.contains(":") { return trimmed }

        switch lowerKey {
        case "danbooru", "yandere", "gelbooru", "rule34", "safebooru", "konachan", "sankaku":
            let normalized = lowerQ
                .split(whereSeparator: { $0.isWhitespace })
                .joined(separator: "_")
            return normalized.isEmpty ? trimmed : normalized
        case "nhentai":
            if role == .author || role == .artist || role == .studio {
                let ns = role == .studio ? "group" : "artist"
                let escaped = trimmed.replacingOccurrences(of: "\"", with: "")
                return "\(ns):\"\(escaped)\""
            }
            return trimmed
        case "ehentai", "exhentai", "e-hentai", "e_hentai":
            if role == .author || role == .artist || role == .studio {
                let ns = role == .studio ? "group" : "artist"
                let escaped = trimmed.replacingOccurrences(of: "\"", with: "")
                return "\(ns):\"\(escaped)\"$"
            }
            return trimmed
        default:
            return trimmed
        }
    }

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        query: String? = nil,
        genre: SourceGenre? = nil,
        creatorRole: CreatorRole? = nil
    ) async -> CatalogPageResult {
        let key = config["key"]?.string ?? ""
        let scriptURL = config["scriptURL"]?.string ?? defaultScriptURL(for: key)
        let siteName = config["name"]?.string ?? key
        let kind = resolvedMediaKind(for: config)
        let categoryHint = config["category"]?.string
        guard !key.isEmpty else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Thiếu key nguồn Hentai-Park")
        }
        if let userOv = config["userOverrideURL"]?.string, !userOv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            HentaiParkDomainOverrideRegistry.shared.setOverride(
                userOv,
                forKey: key,
                originalURL: config["originalBaseURL"]?.string ?? config["homepage"]?.string ?? knownHomepage(for: key)
            )
        }
        let hasDomainOverride = HentaiParkDomainOverrideRegistry.shared.overrideURL(forKey: key) != nil

        let rawEffectiveQuery = [query, genre?.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let effectiveQuery = Self.formatCreatorSearchQuery(rawEffectiveQuery, siteKey: key, role: creatorRole)

        // 1) Fast Native Swift Flagship Paths (Zero-WebKit latency for Danbooru, Yande.re, nHentai — bypassed when user swaps domain)
        if !hasDomainOverride,
           let nativePage = await tryFastNativeBrowse(
            key: key,
            siteName: siteName,
            scriptURL: scriptURL,
            upstreamID: upstreamID,
            page: page,
            query: effectiveQuery,
            rawQuery: rawEffectiveQuery,
            creatorRole: creatorRole
        ) {
            return nativePage
        }

        // 2) Universal ParkJS apiVersion: 2 Execution for ALL 85 Hentai-Park plugins!
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: key, scriptURL: scriptURL)
        if manifest == nil, await !host.isPluginLoaded(key) {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được nguồn \(siteName)")
        }
        registerImageHeaders(from: manifest, sourceKey: key)

        let clampedPage = max(1, page)
        let feedKey = pickFeedKey(from: manifest, sort: sort)
        let scopeKey = "\(upstreamID)|\(key)|\(effectiveQuery.isEmpty ? "feed:\(feedKey)" : "q:\(effectiveQuery)")"
        let savedCursor: String? = (clampedPage > 1) ? cursorLock.withLock {
            nextCursorByFeedPage["\(scopeKey)|\(clampedPage)"]
        } : nil

        func invokeParkSearch(keyword: String) async -> [String: Any]? {
            var searchReq: [String: Any] = ["keyword": keyword, "page": clampedPage, "filters": [:]]
            if let savedCursor, !savedCursor.isEmpty {
                searchReq["cursor"] = savedCursor
            }
            return await host.invoke(
                key: key,
                scriptURL: scriptURL,
                path: "search",
                args: [searchReq]
            )
        }

        var usedStructuredCreatorQuery = (creatorRole != nil && effectiveQuery != rawEffectiveQuery)
        var rawResponse: [String: Any]?
        if !effectiveQuery.isEmpty {
            rawResponse = await invokeParkSearch(keyword: effectiveQuery)
            if usedStructuredCreatorQuery,
               let resp = rawResponse,
               (resp["ok"] as? Bool) == true,
               let val = resp["value"] as? [String: Any] {
                let directItems = (val["items"] as? [[String: Any]]) ?? []
                if directItems.isEmpty && !rawEffectiveQuery.isEmpty {
                    usedStructuredCreatorQuery = false
                    rawResponse = await invokeParkSearch(keyword: rawEffectiveQuery)
                }
            }
        } else {
            var feedReq: [String: Any] = ["page": clampedPage]
            if let savedCursor, !savedCursor.isEmpty {
                feedReq["cursor"] = savedCursor
            }
            rawResponse = await host.invoke(
                key: key,
                scriptURL: scriptURL,
                path: "feed",
                args: [feedKey, feedReq]
            )
        }

        guard let resp = rawResponse else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được nguồn \(siteName)")
        }
        guard (resp["ok"] as? Bool) == true,
              let value = resp["value"] as? [String: Any] else {
            let errObj = resp["error"] as? [String: Any]
            let errCode = (errObj?["code"] as? String)?.uppercased() ?? ""
            var errMsg = (errObj?["message"] as? String) ?? "Nguồn \(siteName) tạm không phản hồi"
            if let params = errObj?["params"] as? [String: Any] {
                for (pk, pv) in params {
                    errMsg = errMsg.replacingOccurrences(of: "{\(pk)}", with: String(describing: pv))
                }
            }
            if errCode == "CONFIRM_REQUIRED" || errCode == "CLOUDFLARE" || errMsg.contains("站点验证") {
                errMsg = "Nguồn \(siteName) yêu cầu xác thực Cloudflare — bấm Mở Web để vượt kiểm tra rồi quay lại bấm Thử lại."
            }
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: errMsg)
        }

        let rawItems: [[String: Any]] = {
            if let direct = value["items"] as? [[String: Any]], !direct.isEmpty {
                return direct
            }
            if let sections = value["sections"] as? [[String: Any]] {
                let flattened = sections.flatMap { ($0["items"] as? [[String: Any]]) ?? [] }
                if !flattened.isEmpty { return flattened }
            }
            return (value["items"] as? [[String: Any]]) ?? []
        }()

        if let nextCursor = stringVal(value["cursor"])?.trimmingCharacters(in: .whitespacesAndNewlines),
           !nextCursor.isEmpty {
            cursorLock.withLock {
                if nextCursorByFeedPage.count > 512 {
                    nextCursorByFeedPage.removeAll(keepingCapacity: true)
                }
                nextCursorByFeedPage["\(scopeKey)|\(clampedPage + 1)"] = nextCursor
            }
        }

        var seenItemIDs = Set<String>()
        var mapped: [CatalogItem] = []
        mapped.reserveCapacity(rawItems.count)
        for entry in rawItems {
            if var item = mapWorkItem(
                entry,
                sourceKey: key,
                siteName: siteName,
                scriptURL: scriptURL,
                upstreamID: upstreamID,
                defaultKind: kind,
                category: categoryHint
            ), seenItemIDs.insert(item.id).inserted {
                if usedStructuredCreatorQuery && !rawEffectiveQuery.isEmpty {
                    if (item.author?.isEmpty ?? true) && (item.artist?.isEmpty ?? true) {
                        item.author = rawEffectiveQuery
                        item.artist = rawEffectiveQuery
                    }
                    if !item.tags.contains("meine:creator-hit") {
                        item.tags.append("meine:creator-hit")
                    }
                }
                mapped.append(item)
            }
        }

        let hasCursor = !(stringVal(value["cursor"])?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty
        let hasMore = (value["hasNext"] as? Bool)
            ?? (value["hasMore"] as? Bool)
            ?? (hasCursor || mapped.count >= 12)
        return CatalogPageResult(items: mapped, hasNextPage: hasMore && !mapped.isEmpty, nextPage: clampedPage + 1, error: nil)
    }

    static func search(
        upstreamID: String,
        config: JSONValue,
        query: String,
        page: Int = 1,
        creatorRole: CreatorRole? = nil
    ) async -> (items: [CatalogItem], error: String?) {
        let res = await fetchCatalogPage(
            upstreamID: upstreamID,
            config: config,
            sort: .popular,
            page: page,
            query: query,
            creatorRole: creatorRole
        )
        return (res.items, res.error)
    }

    // MARK: - Detail Hydration

    private struct VoiceTrackDescriptor: Sendable {
        let id: String
        let title: String
        let mediaType: String
        let directURL: String?
    }

    private static func collectVoiceDirectoryTracks(
        host: ParkJSRuntimeHost,
        key: String,
        scriptURL: String,
        workID: String,
        dirID: String,
        depth: Int
    ) async -> [VoiceTrackDescriptor] {
        guard depth <= 2 else { return [] }
        guard let resp = await host.invoke(
            key: key,
            scriptURL: scriptURL,
            path: "voiceDirectory",
            args: [workID, dirID, ["page": 1]]
        ),
              (resp["ok"] as? Bool) == true,
              let val = resp["value"] as? [String: Any] else {
            return []
        }
        let entries = (val["items"] as? [[String: Any]])
            ?? (val["entries"] as? [[String: Any]])
            ?? (val["children"] as? [[String: Any]])
            ?? []
        var collected: [VoiceTrackDescriptor] = []
        for entry in entries {
            guard let eid = stringVal(entry["id"]), !eid.isEmpty else { continue }
            let eTitle = ((entry["title"] as? String) ?? (entry["name"] as? String) ?? eid)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let eType = ((entry["type"] as? String) ?? "audio").lowercased()
            if eType == "directory" || eType == "folder" {
                if depth < 2 {
                    let sub = await collectVoiceDirectoryTracks(
                        host: host,
                        key: key,
                        scriptURL: scriptURL,
                        workID: workID,
                        dirID: eid,
                        depth: depth + 1
                    )
                    collected.append(contentsOf: sub)
                }
            } else if eType == "audio" || eType == "voice" || eType == "video" || eType == "track" || eType == "file" {
                let direct = (entry["url"] as? String) ?? (entry["mediaUrl"] as? String) ?? (entry["streamUrl"] as? String)
                collected.append(VoiceTrackDescriptor(id: eid, title: eTitle, mediaType: eType, directURL: direct))
            }
        }
        return collected
    }

    static func fetchWorkDetail(work: CatalogWork, detailSchemeURL: String, source: SourceManifest) async -> CatalogWork? {
        guard let parsed = parseScheme(detailSchemeURL), parsed.kind == "detail" else { return nil }
        let key = parsed.sourceKey
        let workID = parsed.workID
        let scriptURL = parsed.scriptURL

        if let nativeWork = await tryFastNativeDetail(key: key, workID: workID, scriptURL: scriptURL, work: work) {
            return nativeWork
        }

        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: key, scriptURL: scriptURL)
        registerImageHeaders(from: manifest, sourceKey: key)

        let caps = manifest?["capabilities"] as? [String: Any]
        let supportsDetail = (caps?["detail"] as? Bool) ?? true
        let previewArg: [String: Any] = [
            "id": workID,
            "title": work.title,
            "cover": work.coverURL ?? ""
        ]

        let resp: [String: Any]? = supportsDetail
            ? await host.invoke(key: key, scriptURL: scriptURL, path: "detail", args: [workID, previewArg])
            : nil

        guard let resp,
              (resp["ok"] as? Bool) == true,
              let val = resp["value"] as? [String: Any] else {
            // Inline feed-media fallback (e.g. myfans.jp where capabilities.detail == false and feed items embed media directly)
            let primary = work.primaryItem
            if !primary.pageURLs.isEmpty || (primary.streamURL != nil && !(primary.streamURL ?? "").isEmpty) {
                var inlineEp = primary
                inlineEp.id = "\(work.id)::ep::1"
                if let stream = primary.streamURL, !stream.isEmpty {
                    inlineEp.kind = (work.kind == .shorts) ? .shorts : .cinema
                    inlineEp.detailURL = stream
                } else {
                    inlineEp.kind = .manga
                }
                return CatalogWork(
                    id: work.id,
                    sourceID: work.sourceID,
                    title: work.title,
                    subtitle: work.subtitle,
                    kind: inlineEp.kind,
                    coverURL: work.coverURL,
                    backdropURL: work.backdropURL,
                    synopsis: work.synopsis,
                    year: work.year,
                    status: work.status,
                    rating: work.rating,
                    director: work.director,
                    author: work.author,
                    cast: work.cast,
                    genres: work.genres,
                    tags: work.tags,
                    episodes: [inlineEp],
                    detailURL: detailSchemeURL
                )
            }
            return nil
        }

        let title = (val["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? work.title
        let cover = (val["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? work.coverURL
        let synopsis = (val["description"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? work.synopsis
        let author = (val["author"] as? String)
            ?? (val["artist"] as? String)
            ?? ((val["authors"] as? [String])?.joined(separator: ", "))
            ?? work.author
        var tags: [String] = work.tags
        if let rawTags = val["tags"] as? [[String: Any]] {
            let names = rawTags.compactMap { ($0["label"] as? String) ?? ($0["name"] as? String) }
            if !names.isEmpty { tags = Array(Set(names)).sorted() }
        } else if let strTags = val["tags"] as? [String], !strTags.isEmpty {
            tags = strTags
        }

        var kind = work.kind
        let rawChapters = (val["chapters"] as? [[String: Any]])
            ?? (val["episodes"] as? [[String: Any]])
            ?? (val["tracks"] as? [[String: Any]])
            ?? []

        var episodes: [CatalogItem] = []
        if !rawChapters.isEmpty {
            for (idx, ch) in rawChapters.enumerated() {
                let chID = stringVal(ch["id"]) ?? "\(idx + 1)"
                let chTitle = (ch["title"] as? String) ?? (ch["name"] as? String) ?? "Phần \(idx + 1)"
                let rawChapterURL = (ch["url"] as? String) ?? (ch["mediaUrl"] as? String) ?? (ch["streamUrl"] as? String)
                let directMedia: String? = {
                    guard let candidate = rawChapterURL?.trimmingCharacters(in: .whitespacesAndNewlines), !candidate.isEmpty else {
                        return nil
                    }
                    let lower = candidate.lowercased()
                    let path = URL(string: candidate)?.path.lowercased() ?? lower
                    let isDirectMediaFile = path.hasSuffix(".m3u8") || path.hasSuffix(".mp4") || path.hasSuffix(".mkv")
                        || path.hasSuffix(".webm") || path.hasSuffix(".ts") || path.hasSuffix(".mp3")
                        || path.hasSuffix(".m4a") || path.hasSuffix(".flac") || path.hasSuffix(".aac")
                        || path.hasSuffix(".ogg") || path.hasSuffix(".wav") || lower.contains("mime=video")
                        || lower.contains("mime=audio")
                    return isDirectMediaFile ? candidate : nil
                }()
                let schemeDetail: String
                switch kind {
                case .manga:
                    schemeDetail = makeChapScheme(sourceKey: key, workID: workID, chapterID: chID, scriptURL: scriptURL)
                case .cinema, .shortFilm, .shorts:
                    schemeDetail = makeVideoScheme(sourceKey: key, workID: workID, episodeID: chID, scriptURL: scriptURL)
                case .music:
                    schemeDetail = makeAudioScheme(sourceKey: key, workID: workID, trackID: chID, scriptURL: scriptURL)
                case .novel:
                    schemeDetail = makeNovelScheme(sourceKey: key, workID: workID, chapterID: chID, scriptURL: scriptURL)
                }
                episodes.append(CatalogItem(
                    id: "\(work.id)::ep::\(chID)",
                    title: chTitle,
                    subtitle: work.subtitle,
                    kind: kind,
                    symbol: kind.symbol,
                    streamURL: (kind == .cinema || kind == .music || kind == .shorts || kind == .shortFilm) ? directMedia : nil,
                    coverURL: cover,
                    backdropURL: work.backdropURL,
                    synopsis: synopsis,
                    author: author,
                    genres: work.genres,
                    badge: work.primaryItem.badge,
                    tags: tags,
                    artist: author,
                    seriesID: work.id,
                    seriesTitle: title,
                    episode: idx + 1,
                    episodeTotal: rawChapters.count,
                    detailURL: schemeDetail
                ))
            }
        } else if let voiceRoot = val["voiceRoot"] as? [String: Any],
                  let rootID = stringVal(voiceRoot["id"]), !rootID.isEmpty {
            // Hydrate hierarchical ASMR voiceDirectory trees (hentaiasmr, asmrgay)
            let voiceTracks = await collectVoiceDirectoryTracks(
                host: host,
                key: key,
                scriptURL: scriptURL,
                workID: workID,
                dirID: rootID,
                depth: 0
            )
            if !voiceTracks.isEmpty {
                for (idx, tr) in voiceTracks.enumerated() {
                    let isVideoTrack = tr.mediaType == "video"
                    let epKind: MediaKind = isVideoTrack ? .cinema : .music
                    let schemeDetail = isVideoTrack
                        ? makeVideoScheme(sourceKey: key, workID: workID, episodeID: tr.id, scriptURL: scriptURL)
                        : makeAudioScheme(sourceKey: key, workID: workID, trackID: tr.id, scriptURL: scriptURL)
                    episodes.append(CatalogItem(
                        id: "\(work.id)::ep::\(tr.id)",
                        title: tr.title,
                        subtitle: work.subtitle,
                        kind: epKind,
                        symbol: epKind.symbol,
                        streamURL: tr.directURL,
                        coverURL: cover,
                        backdropURL: work.backdropURL,
                        synopsis: synopsis,
                        author: author,
                        genres: work.genres,
                        badge: work.primaryItem.badge,
                        tags: tags,
                        artist: author,
                        seriesID: work.id,
                        seriesTitle: title,
                        episode: idx + 1,
                        episodeTotal: voiceTracks.count,
                        detailURL: schemeDetail
                    ))
                }
            }
        }

        if episodes.isEmpty, (manifest?["metadataOnly"] as? Bool) == true {
            // Encyclopedia / metadataOnly catalogs (JavDB, JavBus, DLsite, FANZA, MGStage):
            // expose sample preview screenshot gallery cleanly so items never dead-end on broken stream extraction!
            var previewImages: [String] = []
            if let strPrev = val["previews"] as? [String] {
                previewImages = strPrev.filter { !$0.isEmpty }
            } else if let objPrev = val["previews"] as? [[String: Any]] {
                previewImages = objPrev.compactMap { ($0["url"] as? String) ?? ($0["src"] as? String) }.filter { !$0.isEmpty }
            }
            if previewImages.isEmpty, let cover, !cover.isEmpty {
                previewImages = [cover]
            }
            if !previewImages.isEmpty {
                kind = .manga
                episodes.append(CatalogItem(
                    id: "\(work.id)::ep::preview",
                    title: "Ảnh xem trước (\(previewImages.count) ảnh)",
                    subtitle: work.subtitle,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: cover,
                    backdropURL: work.backdropURL,
                    synopsis: synopsis,
                    author: author,
                    genres: work.genres,
                    badge: "METADATA",
                    tags: tags,
                    pageURLs: previewImages,
                    artist: author,
                    seriesID: work.id,
                    seriesTitle: title,
                    episode: 1,
                    episodeTotal: 1
                ))
            }
        }

        if episodes.isEmpty {
            let singleID = stringVal(val["singleChapterId"]) ?? "_"
            let schemeDetail: String
            switch kind {
            case .manga:
                schemeDetail = makeChapScheme(sourceKey: key, workID: workID, chapterID: singleID, scriptURL: scriptURL)
            case .cinema, .shortFilm, .shorts:
                schemeDetail = makeVideoScheme(sourceKey: key, workID: workID, episodeID: singleID, scriptURL: scriptURL)
            case .music:
                schemeDetail = makeAudioScheme(sourceKey: key, workID: workID, trackID: singleID, scriptURL: scriptURL)
            case .novel:
                schemeDetail = makeNovelScheme(sourceKey: key, workID: workID, chapterID: singleID, scriptURL: scriptURL)
            }
            episodes.append(CatalogItem(
                id: "\(work.id)::ep::\(singleID)",
                title: title,
                subtitle: work.subtitle,
                kind: kind,
                symbol: kind.symbol,
                streamURL: nil,
                coverURL: cover,
                backdropURL: work.backdropURL,
                synopsis: synopsis,
                author: author,
                genres: work.genres,
                badge: work.primaryItem.badge,
                tags: tags,
                artist: author,
                seriesID: work.id,
                seriesTitle: title,
                episode: 1,
                episodeTotal: 1,
                detailURL: schemeDetail
            ))
        }

        return CatalogWork(
            id: work.id,
            sourceID: work.sourceID,
            title: title,
            subtitle: work.subtitle,
            kind: kind,
            coverURL: cover,
            backdropURL: work.backdropURL,
            synopsis: synopsis,
            year: work.year,
            status: work.status,
            rating: work.rating,
            director: work.director,
            author: author,
            cast: work.cast,
            genres: work.genres,
            tags: tags,
            episodes: episodes,
            detailURL: detailSchemeURL
        )
    }

    // MARK: - Media Resolvers (Comic Pages, Video Streams, Audio Streams, Novel Text)

    private static func applyComicPageTransformIfNeeded(_ rawURL: String, pageDict: [String: Any]) -> String {
        guard let transform = pageDict["transform"] as? [String: Any],
              (transform["type"] as? String) == "unscramble-strips" else {
            return rawURL
        }
        let segs = (transform["segments"] as? Int) ?? Int(stringVal(transform["segments"]) ?? "") ?? 0
        guard segs > 1 else { return rawURL }
        return CuuTruyenDRMDescrambler.attachDRM("jm_strips:\(segs)", to: rawURL)
    }

    static func fetchComicPages(chapSchemeURL: String) async -> [String] {
        guard let parsed = parseScheme(chapSchemeURL), parsed.kind == "chap" else { return [] }
        let key = parsed.sourceKey
        let workID = parsed.workID
        let chapterID = parsed.subID
        let scriptURL = parsed.scriptURL

        if let nativePages = await tryFastNativeComicPages(key: key, workID: workID, chapterID: chapterID, scriptURL: scriptURL) {
            return nativePages
        }

        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: key, scriptURL: scriptURL)
        let defaultHeaders = registerImageHeaders(from: manifest, sourceKey: key)

        guard let resp = await host.invoke(key: key, scriptURL: scriptURL, path: "chapter", args: [workID, chapterID]),
              (resp["ok"] as? Bool) == true,
              let val = resp["value"] as? [String: Any] else {
            return []
        }

        if let strPages = (val["pages"] as? [String]) ?? (val["images"] as? [String]), !strPages.isEmpty {
            let valid = strPages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
            for u in valid {
                registerHeadersIfPresent(defaultHeaders, forURL: u)
            }
            return valid
        }

        guard let rawPages = (val["pages"] as? [[String: Any]]) ?? (val["images"] as? [[String: Any]]) else {
            return []
        }

        var orderedSlots = Array<String?>(repeating: nil, count: rawPages.count)
        for (idx, p) in rawPages.enumerated() {
            let direct = ((p["url"] as? String) ?? (p["src"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let direct, !direct.isEmpty {
                registerHeadersIfPresent(p["headers"] as? [String: String] ?? defaultHeaders, forURL: direct)
                orderedSlots[idx] = applyComicPageTransformIfNeeded(direct, pageDict: p)
            } else if let token = p["token"] as? String, !token.isEmpty {
                let segs: Int = {
                    guard let transform = p["transform"] as? [String: Any],
                          (transform["type"] as? String) == "unscramble-strips" else { return 0 }
                    return (transform["segments"] as? Int) ?? Int(stringVal(transform["segments"]) ?? "") ?? 0
                }()
                let desc = HentaiParkLazyPageDescriptor(
                    sourceKey: key,
                    workID: workID,
                    chapterID: chapterID,
                    index: idx,
                    token: token,
                    jmSegments: segs,
                    scriptURL: scriptURL,
                    headers: (p["headers"] as? [String: String]) ?? (defaultHeaders.isEmpty ? nil : defaultHeaders)
                )
                orderedSlots[idx] = makeLazyComicPageURL(desc)
            }
        }

        return orderedSlots.compactMap { $0 }
    }

    private static func tryNativeAdultVideoFallback(
        key: String,
        workID: String
    ) async -> (streamURL: String, mirrors: [String], headers: [String: String])? {
        let lowKey = key.lowercased()
        if lowKey == "xhamster" {
            let cleanID = workID.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !cleanID.isEmpty,
                  let pageURL = URL(string: "https://xhamster.com/videos/\(cleanID)") else { return nil }
            var html: String = ""
            var finalPageURL = pageURL.absoluteString
            if !SharedDeadHostCache.shared.isDeadHost(pageURL.host) {
                var req = URLRequest(url: pageURL, timeoutInterval: 14.0)
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("https://xhamster.com/", forHTTPHeaderField: "Referer")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                let relayed = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
                do {
                    let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                    if let http = resp as? HTTPURLResponse {
                        SharedDeadHostCache.shared.recordHealthyHost(relayed ? pageURL.host : (http.url?.host ?? pageURL.host))
                        if (200..<300).contains(http.statusCode),
                           let text = String(data: data, encoding: .utf8), !text.isEmpty {
                            html = text
                            finalPageURL = relayed ? pageURL.absoluteString : (http.url?.absoluteString ?? finalPageURL)
                        }
                    }
                } catch {
                    if (error as NSError).code != NSURLErrorCancelled && !(error is CancellationError) {
                        SharedDeadHostCache.shared.recordTransportError(error, for: pageURL)
                    }
                }
            }
            if html.isEmpty || HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: html, title: "") {
                let wv = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: pageURL, referer: "https://xhamster.com/", timeout: 9.0)
                if case .html(let rendered, let wvURL) = wv {
                    html = rendered
                    finalPageURL = wvURL.absoluteString
                }
            }
            guard !html.isEmpty else { return nil }
            let unescaped = html.replacingOccurrences(of: "\\/", with: "/").replacingOccurrences(of: "&amp;", with: "&")
            var foundURLs: [String] = []
            func appendUnique(_ u: String) {
                let trimmed = u.trimmingCharacters(in: .whitespacesAndNewlines)
                guard trimmed.hasPrefix("https://"), !foundURLs.contains(trimmed) else { return }
                foundURLs.append(trimmed)
            }
            // 1) Signed unencrypted HLS master playlist in `<link rel="preload" href="https://video..._TPL_.h264.mp4.m3u8">`
            let preloadPatterns = [
                #"<link[^>]+rel=["']preload["'][^>]+href=["'](https://[^"']+\.m3u8[^"']*)["']"#,
                #"<link[^>]+href=["'](https://[^"']+\.m3u8[^"']*)["'][^>]+rel=["']preload["']"#,
                #"https://video[^"'\s<>\\]+\.m3u8(?:\?[^"'\s<>\\]*)?"#
            ]
            for pat in preloadPatterns {
                if let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) {
                    let ns = unescaped as NSString
                    for m in rx.matches(in: unescaped, range: NSRange(location: 0, length: ns.length)) {
                        let r = m.numberOfRanges > 1 ? m.range(at: 1) : m.range(at: 0)
                        if r.location != NSNotFound {
                            appendUnique(ns.substring(with: r))
                        }
                    }
                }
            }
            // 2) Signed direct MP4 fallbacks (`https://video*.xhcdn.com/.../720p.h264.mp4`)
            if let mp4Rx = try? NSRegularExpression(pattern: #"https://video[^"'\s<>\\]+\.mp4(?:\?[^"'\s<>\\]*)?"#, options: [.caseInsensitive]) {
                let ns = unescaped as NSString
                for m in mp4Rx.matches(in: unescaped, range: NSRange(location: 0, length: ns.length)) {
                    let candidate = ns.substring(with: m.range(at: 0))
                    if !candidate.lowercased().contains("thumb") && !candidate.lowercased().contains("preview") {
                        appendUnique(candidate)
                    }
                }
            }
            guard let primary = foundURLs.first else { return nil }
            let hdrs: [String: String] = [
                "User-Agent": LiveMangaSourceEngine.browserUA,
                "Referer": finalPageURL,
                "Origin": "https://xhamster.com"
            ]
            registerHeadersIfPresent(hdrs, forURL: primary)
            for m in foundURLs.dropFirst() { registerHeadersIfPresent(hdrs, forURL: m) }
            return (primary, Array(foundURLs.dropFirst()), hdrs)
        }

        if lowKey == "xvideos" {
            let cleanID = workID.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !cleanID.isEmpty else { return nil }
            let candidatePages = [
                "https://www.xvideos.com/video.\(cleanID)/_",
                "https://www.xvideos.com/video\(cleanID)/_"
            ]
            for pageStr in candidatePages {
                guard let pageURL = URL(string: pageStr),
                      !SharedDeadHostCache.shared.isDeadHost(pageURL.host) else { continue }
                var req = URLRequest(url: pageURL, timeoutInterval: 14.0)
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                req.setValue("https://www.xvideos.com/", forHTTPHeaderField: "Referer")
                CloudHTTPAuthRegistry.shared.apply(to: &req)
                let relayed = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
                let data: Data
                let resp: URLResponse
                do {
                    (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                } catch {
                    if (error as NSError).code != NSURLErrorCancelled && !(error is CancellationError) {
                        SharedDeadHostCache.shared.recordTransportError(error, for: pageURL)
                    }
                    continue
                }
                guard let http = resp as? HTTPURLResponse else { continue }
                SharedDeadHostCache.shared.recordHealthyHost(relayed ? pageURL.host : (http.url?.host ?? pageURL.host))
                guard (200..<300).contains(http.statusCode),
                      let html = String(data: data, encoding: .utf8), !html.isEmpty else {
                    continue
                }
                let finalPageURL = relayed ? pageStr : (http.url?.absoluteString ?? pageStr)
                func extractSetter(_ fn: String) -> String? {
                    let pat = fn + #"\(\s*['"](https?://[^'"]+)['"]\s*\)"#
                    guard let rx = try? NSRegularExpression(pattern: pat, options: [.caseInsensitive]) else { return nil }
                    let ns = html as NSString
                    guard let m = rx.firstMatch(in: html, range: NSRange(location: 0, length: ns.length)),
                          m.numberOfRanges > 1 else { return nil }
                    return ns.substring(with: m.range(at: 1))
                }
                var urls: [String] = []
                if let hls = extractSetter("setVideoHLS"), !hls.isEmpty { urls.append(hls) }
                if let high = extractSetter("setVideoUrlHigh"), !high.isEmpty, !urls.contains(high) { urls.append(high) }
                if let low = extractSetter("setVideoUrlLow"), !low.isEmpty, !urls.contains(low) { urls.append(low) }
                if let primary = urls.first {
                    let hdrs: [String: String] = [
                        "User-Agent": LiveMangaSourceEngine.browserUA,
                        "Referer": finalPageURL,
                        "Origin": "https://www.xvideos.com"
                    ]
                    registerHeadersIfPresent(hdrs, forURL: primary)
                    for m in urls.dropFirst() { registerHeadersIfPresent(hdrs, forURL: m) }
                    return (primary, Array(urls.dropFirst()), hdrs)
                }
            }
        }
        return nil
    }

    static func resolveVideoStream(videoSchemeURL: String) async -> (streamURL: String, mirrors: [String], headers: [String: String])? {
        guard let detailed = await resolveVideoStreamDetailed(videoSchemeURL: videoSchemeURL),
              let streamURL = detailed.streamURL, !streamURL.isEmpty else {
            return nil
        }
        return (streamURL, detailed.mirrors, detailed.headers)
    }

    static func resolveVideoStreamDetailed(videoSchemeURL: String) async -> ResolvedHentaiParkVideo? {
        guard let parsed = parseScheme(videoSchemeURL), parsed.kind == "video" else { return nil }
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: parsed.sourceKey, scriptURL: parsed.scriptURL)
        let defaultHeaders = extractDefaultHeaders(from: manifest)

        var entries: [[String: Any]] = []
        if let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: "videos", args: [parsed.workID, parsed.subID]),
           (resp["ok"] as? Bool) == true {
            if let list = resp["value"] as? [[String: Any]] {
                entries = list
            } else if let obj = resp["value"] as? [String: Any], let list = obj["videos"] as? [[String: Any]] {
                entries = list
            }
        }

        func parseQuality(_ raw: Any?) -> Int {
            if let i = raw as? Int { return i }
            if let d = raw as? Double { return Int(d) }
            if let n = raw as? NSNumber { return n.intValue }
            guard let s = raw as? String else { return 0 }
            let low = s.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if low.contains("4k") || low.contains("uhd") { return 2160 }
            if low.contains("2k") || low.contains("qhd") { return 1440 }
            if low.contains("fhd") { return 1080 }
            if low == "hd" { return 720 }
            if let rx = try? NSRegularExpression(pattern: #"\d{3,4}"#),
               let m = rx.firstMatch(in: low, range: NSRange(location: 0, length: (low as NSString).length)) {
                return Int((low as NSString).substring(with: m.range)) ?? 0
            }
            return Int(low) ?? 0
        }

        let sorted = entries.sorted { a, b in
            let pA = (a["preferred"] as? Bool) == true ? 1 : 0
            let pB = (b["preferred"] as? Bool) == true ? 1 : 0
            if pA != pB { return pA > pB }
            let qA = parseQuality(a["quality"])
            let qB = parseQuality(b["quality"])
            return qA > qB
        }

        func mergeEntryHeaders(_ entry: [String: Any]) -> [String: String] {
            var merged = defaultHeaders
            if let entryHdrs = entry["headers"] as? [String: Any] {
                for (hk, rawV) in entryHdrs {
                    let hv = (rawV as? String) ?? String(describing: rawV)
                    if !hv.isEmpty && !(rawV is NSNull) {
                        merged[hk] = hv
                    }
                }
            }
            return merged
        }

        // Handle inline HLS manifests (`swag_shortvideo`: `entry["hls"] = ["manifest": "#EXTM3U...", "keys": [uri: [Int]|base64]]`)
        for entry in sorted {
            if let hlsObj = entry["hls"] as? [String: Any],
               var manifestText = (hlsObj["manifest"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
               manifestText.hasPrefix("#EXTM3U") {
                let mergedHeaders = mergeEntryHeaders(entry)
                if let keysMap = hlsObj["keys"] as? [String: Any] {
                    for (keyURI, rawKeyVal) in keysMap {
                        var keyData: Data? = nil
                        if let byteNums = rawKeyVal as? [Int] {
                            keyData = Data(byteNums.map { UInt8(clamping: $0) })
                        } else if let b64 = rawKeyVal as? String {
                            keyData = Data(base64Encoded: b64)
                        }
                        if let keyData, !keyData.isEmpty {
                            let dataURI = "data:application/octet-stream;base64,\(keyData.base64EncodedString())"
                            manifestText = manifestText.replacingOccurrences(of: "URI=\"\(keyURI)\"", with: "URI=\"\(dataURI)\"")
                        }
                    }
                }
                let baseOrigin = (defaultHeaders["Origin"] ?? defaultHeaders["Referer"]).flatMap(URL.init(string:))
                if let inlineURL = await LocalHLSProxyServer.shared.registerInlinePlaylist(
                    m3u8Text: manifestText,
                    baseURL: baseOrigin,
                    headers: mergedHeaders
                ) {
                    return ResolvedHentaiParkVideo(
                        streamURL: inlineURL.absoluteString,
                        mirrors: [],
                        headers: mergedHeaders,
                        webCandidates: [],
                        prefersWebView: false
                    )
                }
            }
        }

        typealias VideoCandidate = (url: String, type: String, headers: [String: String])
        let candidates: [VideoCandidate] = sorted.compactMap { entry in
            guard let u = (entry["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else {
                return nil
            }
            let rawType = (entry["type"] as? String) ?? (entry["format"] as? String) ?? ""
            let t = rawType.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            return (u, t, mergeEntryHeaders(entry))
        }

        func registerCandidateHeaders(primaryURL: String, primaryHeaders: [String: String], otherCandidates: [VideoCandidate]) {
            let primaryHost = URL(string: primaryURL)?.host?.lowercased()
            let sourceHost = URL(string: knownHomepage(for: parsed.sourceKey) ?? "")?.host?.lowercased()
            let parentBlocked = sourceHost.map { MeineNetworkRoutingManager.shared.shouldRouteHostThroughProxy($0) } ?? false
            if parentBlocked, let primaryHost {
                MeineNetworkRoutingManager.shared.registerRuntimeBlockedHost(primaryHost)
            }
            for other in otherCandidates {
                let otherHost = URL(string: other.url)?.host?.lowercased()
                if parentBlocked, let otherHost {
                    MeineNetworkRoutingManager.shared.registerRuntimeBlockedHost(otherHost)
                }
                if let primaryHost, let otherHost, otherHost == primaryHost {
                    continue
                }
                registerHeadersIfPresent(other.headers, forURL: other.url)
            }
            registerHeadersIfPresent(primaryHeaders, forURL: primaryURL)
        }

        if !candidates.isEmpty {
            for cand in candidates.prefix(5) {
                let otherCands = candidates.filter { $0.url != cand.url }
                let otherMirrors = otherCands.map(\.url)
                let isWebOrIframe = (cand.type == "web" || cand.type == "iframe")
                let candPath = URL(string: cand.url)?.path.lowercased() ?? ""
                let isAlreadyDirect = !isWebOrIframe && (
                    candPath.contains(".m3u8")
                    || candPath.contains(".mp4")
                    || cand.type == "hls"
                    || cand.type == "m3u8"
                    || cand.type == "mp4"
                    || cand.url.lowercased().contains("mime=video")
                )
                if isAlreadyDirect && !LiveMangaSourceEngine.isBlockedSentinelStreamURL(cand.url) {
                    registerCandidateHeaders(primaryURL: cand.url, primaryHeaders: cand.headers, otherCandidates: otherCands)
                    return ResolvedHentaiParkVideo(
                        streamURL: cand.url,
                        mirrors: otherMirrors,
                        headers: cand.headers,
                        webCandidates: [],
                        prefersWebView: false
                    )
                }

                // 1) Specialized native embed host extractors (Streamfree, Abyss/Hydrax, StreamVSMov, StreamC, YouTube, OK.ru)
                if let known = await VaxUpstreamEngine.resolveKnownEmbedHostIfMatched(cand.url, headers: cand.headers),
                   !known.streamURL.isEmpty,
                   !known.prefersWebView,
                   !LiveMangaSourceEngine.isBlockedSentinelStreamURL(known.streamURL) {
                    var mergedHdrs = cand.headers
                    for (k, v) in known.headers where !v.isEmpty { mergedHdrs[k] = v }
                    registerCandidateHeaders(primaryURL: known.streamURL, primaryHeaders: mergedHdrs, otherCandidates: otherCands)
                    return ResolvedHentaiParkVideo(
                        streamURL: known.streamURL,
                        mirrors: otherMirrors,
                        headers: mergedHdrs,
                        webCandidates: [],
                        prefersWebView: false
                    )
                }

                // 2) Universal native stream decryptor (skip pure MSE-only web embeds)
                if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(cand.url),
                   let unwrapped = await UniversalNativeStreamDecryptor.shared.unwrapEmbedURL(cand.url, headers: cand.headers),
                   !unwrapped.streamURL.isEmpty,
                   !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.streamURL) {
                    var mergedHdrs = cand.headers
                    for (k, v) in unwrapped.headers where !v.isEmpty { mergedHdrs[k] = v }
                    registerCandidateHeaders(primaryURL: unwrapped.streamURL, primaryHeaders: mergedHdrs, otherCandidates: otherCands)
                    return ResolvedHentaiParkVideo(
                        streamURL: unwrapped.streamURL,
                        mirrors: otherMirrors,
                        headers: mergedHdrs,
                        webCandidates: [],
                        prefersWebView: false
                    )
                }
            }
        }

        // 3) Native HTML Fallback Extractor (xHamster signed `<link rel="preload" href="...m3u8">` + XVideos `setVideoHLS`)
        if let nativeAdult = await tryNativeAdultVideoFallback(key: parsed.sourceKey, workID: parsed.workID) {
            return ResolvedHentaiParkVideo(
                streamURL: nativeAdult.streamURL,
                mirrors: nativeAdult.mirrors,
                headers: nativeAdult.headers,
                webCandidates: [],
                prefersWebView: false
            )
        }

        // 4) `webVideo` capability fallback (activates CinemaPlayerView's ad-shielded embedded WebPlayer instead of dead-ending!)
        let caps = manifest?["capabilities"] as? [String: Any]
        if (caps?["webVideo"] as? Bool) == true,
           let webResp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: "webVideo", args: [parsed.workID]),
           (webResp["ok"] as? Bool) == true,
           let webVal = webResp["value"] as? [String: Any],
           let webURL = (webVal["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !webURL.isEmpty {
            let webHeaders = mergeEntryHeaders(webVal)
            return ResolvedHentaiParkVideo(
                streamURL: nil,
                mirrors: [],
                headers: webHeaders,
                webCandidates: [webURL],
                prefersWebView: true
            )
        }

        let webFallbackURLs = candidates.prefix(5).map(\.url).filter { !LiveMangaSourceEngine.isBlockedSentinelStreamURL($0) }
        if let firstCand = candidates.first, !webFallbackURLs.isEmpty {
            registerCandidateHeaders(primaryURL: firstCand.url, primaryHeaders: firstCand.headers, otherCandidates: Array(candidates.dropFirst().prefix(4)))
            return ResolvedHentaiParkVideo(
                streamURL: nil,
                mirrors: [],
                headers: firstCand.headers,
                webCandidates: webFallbackURLs,
                prefersWebView: true
            )
        }

        return nil
    }

    static func resolveAudioStream(audioSchemeURL: String) async -> (streamURL: String, headers: [String: String])? {
        guard let parsed = parseScheme(audioSchemeURL), parsed.kind == "audio" else { return nil }
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: parsed.sourceKey, scriptURL: parsed.scriptURL)
        let defaultHeaders = extractDefaultHeaders(from: manifest)

        let invokeArgs: [Any] = (parsed.subID.isEmpty || parsed.subID == "_")
            ? [parsed.workID]
            : [parsed.workID, parsed.subID]

        for method in ["videos", "voiceResource", "audio", "resolveTrack"] {
            if let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: method, args: invokeArgs),
               (resp["ok"] as? Bool) == true {
                if let list = resp["value"] as? [[String: Any]],
                   let first = list.first,
                   let urlStr = (first["url"] as? String) ?? (first["streamUrl"] as? String), !urlStr.isEmpty {
                    var hdrs = defaultHeaders
                    if let eh = first["headers"] as? [String: String] {
                        for (k, v) in eh where !v.isEmpty { hdrs[k] = v }
                    }
                    registerHeadersIfPresent(hdrs, forURL: urlStr)
                    return (urlStr, hdrs)
                }
                if let obj = resp["value"] as? [String: Any],
                   let urlStr = (obj["url"] as? String) ?? (obj["streamUrl"] as? String) ?? (obj["mediaUrl"] as? String), !urlStr.isEmpty {
                    var hdrs = defaultHeaders
                    if let eh = obj["headers"] as? [String: String] {
                        for (k, v) in eh where !v.isEmpty { hdrs[k] = v }
                    }
                    registerHeadersIfPresent(hdrs, forURL: urlStr)
                    return (urlStr, hdrs)
                }
            }
        }
        return nil
    }

    static func extractNovelText(from value: Any) -> String? {
        if let str = value as? String {
            let clean = str.contains("<") ? VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs(str) : str.trimmingCharacters(in: .whitespacesAndNewlines)
            return clean.isEmpty ? nil : clean
        }
        guard let obj = value as? [String: Any] else { return nil }
        if let paragraphs = obj["paragraphs"] as? [String] {
            let joined = paragraphs.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: "\n\n")
            if !joined.isEmpty { return joined }
        }
        if let rawText = (obj["text"] as? String) ?? (obj["content"] as? String) ?? (obj["html"] as? String) {
            let clean = rawText.contains("<") ? VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs(rawText) : rawText.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { return clean }
        }
        if let blocks = obj["blocks"] as? [[String: Any]] {
            var parts: [String] = []
            for block in blocks {
                if let txt = (block["text"] as? String) ?? (block["content"] as? String) ?? (block["body"] as? String) ?? (block["caption"] as? String) ?? (block["title"] as? String) {
                    let clean = txt.contains("<") ? VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs(txt) : txt.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !clean.isEmpty { parts.append(clean) }
                } else if let nested = block["paragraphs"] as? [String] {
                    parts.append(contentsOf: nested.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty })
                }
            }
            if !parts.isEmpty { return parts.joined(separator: "\n\n") }
        }
        if let desc = obj["description"] as? String {
            let clean = desc.contains("<") ? VBookUpstreamEngine.formatNovelHTMLPreservingParagraphs(desc) : desc.trimmingCharacters(in: .whitespacesAndNewlines)
            if !clean.isEmpty { return clean }
        }
        return nil
    }

    static func fetchNovelText(novelSchemeURL: String) async -> String? {
        guard let parsed = parseScheme(novelSchemeURL), parsed.kind == "novel" else { return nil }
        let host = await MainActor.run { ParkJSRuntimeHost.shared }

        for method in ["textChapter", "chapter"] {
            if let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: method, args: [parsed.workID, parsed.subID]),
               (resp["ok"] as? Bool) == true,
               let val = resp["value"],
               let extracted = extractNovelText(from: val) {
                return extracted
            }
        }
        // Feed / article plugins (`feedmrds`, `feed51cg`, `feedheiliao`) deliver rich `blocks` directly inside `detail`.
        if let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: "detail", args: [parsed.workID]),
           (resp["ok"] as? Bool) == true,
           let val = resp["value"],
           let extracted = extractNovelText(from: val) {
            return extracted
        }
        return nil
    }

    // MARK: - Fast Native Swift Flagship Paths (Zero-WebKit Instant Load)

    private static func tryFastNativeBrowse(
        key: String,
        siteName: String,
        scriptURL: String,
        upstreamID: String,
        page: Int,
        query: String,
        rawQuery: String = "",
        creatorRole: CreatorRole? = nil
    ) async -> CatalogPageResult? {
        func reversedTwoWordBooruTag(_ raw: String) -> String? {
            let parts = raw.lowercased().split(whereSeparator: { $0.isWhitespace || $0 == "_" }).map(String.init)
            guard parts.count == 2, parts[0] != parts[1] else { return nil }
            return "\(parts[1])_\(parts[0])"
        }

        switch key.lowercased() {
        case "danbooru":
            func fetchDanbooru(tagQuery: String) async -> [[String: Any]]? {
                var comps = URLComponents(string: "https://danbooru.donmai.us/posts.json")
                var qItems = [
                    URLQueryItem(name: "limit", value: "24"),
                    URLQueryItem(name: "page", value: "\(max(1, page))")
                ]
                if !tagQuery.isEmpty {
                    qItems.append(URLQueryItem(name: "tags", value: tagQuery))
                }
                comps?.queryItems = qItems
                guard let url = comps?.url else { return nil }
                var req = URLRequest(url: url, timeoutInterval: 8)
                req.setValue("Meine/6.9 (iOS)", forHTTPHeaderField: "User-Agent")
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      let posts = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
                return posts
            }
            guard var posts = await fetchDanbooru(tagQuery: query) else { return nil }
            if posts.isEmpty, creatorRole != nil, let rev = reversedTwoWordBooruTag(rawQuery.isEmpty ? query : rawQuery), rev != query {
                if let revPosts = await fetchDanbooru(tagQuery: rev), !revPosts.isEmpty {
                    posts = revPosts
                }
            }
            let items: [CatalogItem] = posts.compactMap { p in
                guard let idNum = p["id"] else { return nil }
                let idStr = "\(idNum)"
                let preview = (p["large_file_url"] as? String) ?? (p["preview_file_url"] as? String) ?? (p["file_url"] as? String)
                let full = (p["file_url"] as? String) ?? preview
                guard let cover = preview, !cover.isEmpty else { return nil }
                let artist = (p["tag_string_artist"] as? String)?.replacingOccurrences(of: "_", with: " ")
                let chars = (p["tag_string_character"] as? String)?.replacingOccurrences(of: "_", with: " ")
                let title = (chars?.isEmpty == false ? chars! : "Danbooru #\(idStr)")
                var tags = ((p["tag_string_general"] as? String) ?? "").split(separator: " ").prefix(8).map(String.init)
                if creatorRole != nil { tags.append("meine:creator-hit") }
                return CatalogItem(
                    id: "\(upstreamID)::danbooru::\(idStr)",
                    title: title,
                    subtitle: siteName,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: cover,
                    author: artist ?? (creatorRole != nil && !rawQuery.isEmpty ? rawQuery : nil),
                    badge: "DANBOORU",
                    tags: tags,
                    pageURLs: full.map { [$0] } ?? [cover],
                    artist: artist ?? (creatorRole != nil && !rawQuery.isEmpty ? rawQuery : nil),
                    seriesID: "\(upstreamID)::danbooru::\(idStr)",
                    seriesTitle: title,
                    detailURL: makeDetailScheme(sourceKey: "danbooru", workID: idStr, scriptURL: scriptURL)
                )
            }
            return CatalogPageResult(items: items, hasNextPage: items.count >= 16, nextPage: page + 1, error: nil)

        case "yandere":
            func fetchYandere(tagQuery: String) async -> [[String: Any]]? {
                var comps = URLComponents(string: "https://yande.re/post.json")
                var qItems = [
                    URLQueryItem(name: "limit", value: "24"),
                    URLQueryItem(name: "page", value: "\(max(1, page))")
                ]
                if !tagQuery.isEmpty {
                    qItems.append(URLQueryItem(name: "tags", value: tagQuery))
                }
                comps?.queryItems = qItems
                guard let url = comps?.url else { return nil }
                var req = URLRequest(url: url, timeoutInterval: 8)
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      let posts = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
                return posts
            }
            guard var posts = await fetchYandere(tagQuery: query) else { return nil }
            if posts.isEmpty, creatorRole != nil, let rev = reversedTwoWordBooruTag(rawQuery.isEmpty ? query : rawQuery), rev != query {
                if let revPosts = await fetchYandere(tagQuery: rev), !revPosts.isEmpty {
                    posts = revPosts
                }
            }
            let items: [CatalogItem] = posts.compactMap { p in
                guard let idNum = p["id"] else { return nil }
                let idStr = "\(idNum)"
                let cover = (p["sample_url"] as? String) ?? (p["preview_url"] as? String) ?? (p["file_url"] as? String)
                let full = (p["file_url"] as? String) ?? cover
                guard let cover, !cover.isEmpty else { return nil }
                var tags = ((p["tags"] as? String) ?? "").split(separator: " ").prefix(8).map(String.init)
                let title = tags.prefix(2).joined(separator: " · ").isEmpty ? "Yande.re #\(idStr)" : tags.prefix(2).joined(separator: " · ")
                let author = (creatorRole != nil && !rawQuery.isEmpty) ? rawQuery : (p["author"] as? String)
                if creatorRole != nil { tags.append("meine:creator-hit") }
                return CatalogItem(
                    id: "\(upstreamID)::yandere::\(idStr)",
                    title: title,
                    subtitle: siteName,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: cover,
                    author: author,
                    badge: "YANDE.RE",
                    tags: tags,
                    pageURLs: full.map { [$0] } ?? [cover],
                    artist: author,
                    seriesID: "\(upstreamID)::yandere::\(idStr)",
                    seriesTitle: title,
                    detailURL: makeDetailScheme(sourceKey: "yandere", workID: idStr, scriptURL: scriptURL)
                )
            }
            return CatalogPageResult(items: items, hasNextPage: items.count >= 16, nextPage: page + 1, error: nil)

        case "nhentai":
            func fetchNHentai(q: String) async -> (galleries: [[String: Any]], numPages: Int)? {
                let url: URL?
                if q.isEmpty {
                    url = URL(string: "https://nhentai.net/api/galleries/all?page=\(max(1, page))")
                } else {
                    var comps = URLComponents(string: "https://nhentai.net/api/galleries/search")
                    comps?.queryItems = [
                        URLQueryItem(name: "query", value: q),
                        URLQueryItem(name: "page", value: "\(max(1, page))")
                    ]
                    url = comps?.url
                }
                guard let url else { return nil }
                var req = URLRequest(url: url, timeoutInterval: 8)
                req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (resp as? HTTPURLResponse)?.statusCode == 200,
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let galleries = root["result"] as? [[String: Any]] else { return nil }
                let numPages = (root["num_pages"] as? Int) ?? (page + 1)
                return (galleries, numPages)
            }
            guard var fetched = await fetchNHentai(q: query) else { return nil }
            var usedCreatorSyntax = (creatorRole != nil && query != rawQuery)
            if fetched.galleries.isEmpty, usedCreatorSyntax, !rawQuery.isEmpty {
                if let fallback = await fetchNHentai(q: rawQuery) {
                    fetched = fallback
                    usedCreatorSyntax = false
                }
            }
            let items: [CatalogItem] = fetched.galleries.compactMap { g in
                guard let idNum = g["id"], let mediaID = g["media_id"] else { return nil }
                let idStr = "\(idNum)"
                let titles = g["title"] as? [String: Any] ?? [:]
                let title = (titles["pretty"] as? String) ?? (titles["english"] as? String) ?? (titles["japanese"] as? String) ?? "#\(idStr)"
                let images = g["images"] as? [String: Any] ?? [:]
                let coverObj = images["cover"] as? [String: Any] ?? [:]
                let ext = nhentaiExt(coverObj["t"] as? String)
                let coverURL = "https://t3.nhentai.net/galleries/\(mediaID)/cover.\(ext)"
                let rawTags = g["tags"] as? [[String: Any]] ?? []
                var tags = Array(rawTags.filter { ($0["type"] as? String) == "tag" }.compactMap { $0["name"] as? String }.prefix(12))
                let artist = rawTags.first(where: { ($0["type"] as? String) == "artist" })?["name"] as? String
                    ?? (usedCreatorSyntax && !rawQuery.isEmpty ? rawQuery : nil)
                if usedCreatorSyntax { tags.append("meine:creator-hit") }
                return CatalogItem(
                    id: "\(upstreamID)::nhentai::\(idStr)",
                    title: title,
                    subtitle: siteName,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: coverURL,
                    author: artist,
                    badge: "NHENTAI",
                    tags: tags,
                    artist: artist,
                    seriesID: "\(upstreamID)::nhentai::\(idStr)",
                    seriesTitle: title,
                    detailURL: makeDetailScheme(sourceKey: "nhentai", workID: idStr, scriptURL: scriptURL)
                )
            }
            return CatalogPageResult(items: items, hasNextPage: page < fetched.numPages, nextPage: page + 1, error: nil)

        default:
            return nil
        }
    }

    private static func tryFastNativeDetail(key: String, workID: String, scriptURL: String, work: CatalogWork) async -> CatalogWork? {
        switch key.lowercased() {
        case "danbooru", "yandere":
            if !work.primaryItem.pageURLs.isEmpty {
                var ep = work.primaryItem
                ep.id = "\(work.id)::ep::1"
                ep.detailURL = makeChapScheme(sourceKey: key, workID: workID, chapterID: "1", scriptURL: scriptURL)
                return CatalogWork(
                    id: work.id,
                    sourceID: work.sourceID,
                    title: work.title,
                    subtitle: work.subtitle,
                    kind: .manga,
                    coverURL: work.coverURL,
                    backdropURL: work.backdropURL,
                    synopsis: work.synopsis,
                    year: work.year,
                    status: work.status,
                    rating: work.rating,
                    director: work.director,
                    author: work.author,
                    cast: work.cast,
                    genres: work.genres,
                    tags: work.tags,
                    episodes: [ep],
                    detailURL: work.detailURL
                )
            }
            return nil

        case "nhentai":
            guard let url = URL(string: "https://nhentai.net/api/gallery/\(workID)") else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let g = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let mediaID = g["media_id"] else { return nil }
            let images = g["images"] as? [String: Any] ?? [:]
            let pageObjs = images["pages"] as? [[String: Any]] ?? []
            let pageURLs: [String] = pageObjs.enumerated().map { idx, obj in
                "https://i3.nhentai.net/galleries/\(mediaID)/\(idx + 1).\(nhentaiExt(obj["t"] as? String))"
            }
            guard !pageURLs.isEmpty else { return nil }
            var ep = work.primaryItem
            ep.id = "\(work.id)::ep::1"
            ep.pageURLs = pageURLs
            ep.detailURL = makeChapScheme(sourceKey: "nhentai", workID: workID, chapterID: "1", scriptURL: scriptURL)
            return CatalogWork(
                id: work.id,
                sourceID: work.sourceID,
                title: work.title,
                subtitle: "\(pageURLs.count) trang · nHentai",
                kind: .manga,
                coverURL: work.coverURL,
                backdropURL: work.backdropURL,
                synopsis: work.synopsis,
                year: work.year,
                status: work.status,
                rating: work.rating,
                director: work.director,
                author: work.author,
                cast: work.cast,
                genres: work.genres,
                tags: work.tags,
                episodes: [ep],
                detailURL: work.detailURL
            )

        default:
            return nil
        }
    }

    private static func tryFastNativeComicPages(key: String, workID: String, chapterID: String, scriptURL: String) async -> [String]? {
        let lowKey = key.lowercased()
        if lowKey == "ehentai" {
            if let count = await EHentaiNativeGalleryResolver.shared.fetchGalleryPageCountAndPrewarm(workID: workID),
               count > 0 {
                let defaultHdrs = [
                    "Referer": "https://e-hentai.org/",
                    "User-Agent": LiveMangaSourceEngine.browserUA
                ]
                var out: [String] = []
                out.reserveCapacity(count)
                for idx in 0..<count {
                    let desc = HentaiParkLazyPageDescriptor(
                        sourceKey: key,
                        workID: workID,
                        chapterID: chapterID,
                        index: idx,
                        token: "\(idx)",
                        jmSegments: 0,
                        scriptURL: scriptURL,
                        headers: defaultHdrs
                    )
                    if let lazyURL = makeLazyComicPageURL(desc) {
                        out.append(lazyURL)
                    }
                }
                return out.isEmpty ? nil : out
            }
            return nil
        }

        guard lowKey == "nhentai",
              let url = URL(string: "https://nhentai.net/api/gallery/\(workID)") else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10)
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let g = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let mediaID = g["media_id"],
              let images = g["images"] as? [String: Any],
              let pageObjs = images["pages"] as? [[String: Any]] else { return nil }
        let urls = pageObjs.enumerated().map { idx, obj in
            "https://i3.nhentai.net/galleries/\(mediaID)/\(idx + 1).\(nhentaiExt(obj["t"] as? String))"
        }
        return urls.isEmpty ? nil : urls
    }

    private static func nhentaiExt(_ code: String?) -> String {
        switch code {
        case "p": return "png"
        case "g": return "gif"
        case "w": return "webp"
        default: return "jpg"
        }
    }

    // MARK: - Helpers

    private static func pickFeedKey(from manifest: [String: Any]?, sort: SourceBrowseSort) -> String {
        guard let manifest else { return "latest" }
        let feeds = (manifest["feeds"] as? [[String: Any]]) ?? []
        let keys = feeds.compactMap { $0["key"] as? String }
        switch sort {
        case .latest:
            if let latest = keys.first(where: { ["latest", "recent", "new", "newest"].contains($0.lowercased()) }) {
                return latest
            }
        case .popular:
            let preferredPopular = ["popular", "hot", "trending", "ranking", "top", "most_viewed", "most-viewed"]
            for candidate in preferredPopular {
                if let match = keys.first(where: { $0.lowercased() == candidate }) {
                    return match
                }
            }
            if let anon = manifest["anonymousDefaultFeed"] as? String, !anon.isEmpty { return anon }
            if let def = manifest["defaultFeed"] as? String, !def.isEmpty { return def }
            if let rec = keys.first(where: { ["recommend", "recommended"].contains($0.lowercased()) }) {
                return rec
            }
        }
        return keys.first ?? "latest"
    }

    private static func mapWorkItem(
        _ entry: [String: Any],
        sourceKey: String,
        siteName: String,
        scriptURL: String,
        upstreamID: String,
        defaultKind: MediaKind,
        category: String? = nil
    ) -> CatalogItem? {
        guard let workID = stringVal(entry["id"]), !workID.isEmpty else { return nil }
        let title = (entry["title"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "#\(workID)"
        let cover = (entry["cover"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let subtitle = (entry["subtitle"] as? String) ?? siteName
        let artist = (entry["author"] as? String) ?? (entry["artist"] as? String)
        var tags = (entry["tags"] as? [String]) ?? []
        let upTag = "up:\(upstreamID)"
        if !tags.contains(upTag) {
            tags.append(upTag)
        }
        let duration = (entry["duration"] as? Double) ?? (entry["duration"] as? Int).map(Double.init)
        let isLive = category?.lowercased() == "live"

        // Extract inline feed media (`myfans.jp` embeds `media: [{ type: "video"|"image", url }]` directly on feed items)
        var inlineVideoURL: String? = nil
        var inlinePageURLs: [String] = []
        if let mediaArr = entry["media"] as? [[String: Any]] {
            for m in mediaArr {
                guard let mURL = (m["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !mURL.isEmpty else { continue }
                let mType = ((m["type"] as? String) ?? "").lowercased()
                if mType == "video" && inlineVideoURL == nil {
                    inlineVideoURL = mURL
                } else if mType == "image" || mType == "photo" {
                    inlinePageURLs.append(mURL)
                }
            }
        }

        return CatalogItem(
            id: "\(upstreamID)::\(sourceKey)::\(workID)",
            title: title,
            subtitle: subtitle,
            kind: defaultKind,
            symbol: defaultKind.symbol,
            streamURL: inlineVideoURL,
            coverURL: cover ?? inlinePageURLs.first,
            author: artist,
            badge: isLive ? "LIVE" : siteName.uppercased(),
            tags: tags,
            pageURLs: inlinePageURLs,
            duration: duration,
            artist: artist,
            seriesID: "\(upstreamID)::\(sourceKey)::\(workID)",
            seriesTitle: title,
            detailURL: makeDetailScheme(sourceKey: sourceKey, workID: workID, scriptURL: scriptURL)
        )
    }

    private static let sharedThirdPartyCDNs: [String] = [
        "xhcdn.com", "phncdn.com", "cloudfront.net", "googleapis.com"
    ]

    private static func isSharedThirdPartyCDN(_ rawHost: String) -> Bool {
        let clean = rawHost.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines)).lowercased()
        guard !clean.isEmpty else { return true }
        if CloudHTTPAuthRegistry.isPublicMultiTenantImageHost(clean) { return true }
        return sharedThirdPartyCDNs.contains { clean == $0 || clean.hasSuffix(".\($0)") }
    }

    @discardableResult
    private static func registerImageHeaders(from manifest: [String: Any]?, sourceKey: String) -> [String: String] {
        let mediaOriginRaw = (manifest?["media"] as? [String: Any])?["origin"] as? String
        let mediaOriginTrimmed = mediaOriginRaw?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let mediaOriginHost = !mediaOriginTrimmed.isEmpty ? URL(string: mediaOriginTrimmed)?.host?.lowercased() : nil

        // 1) Register explicit `imageHeaders` only on homepage + non-shared image CDN/source hosts (never tainted by `media.origin`).
        var imageHeaders = (manifest?["imageHeaders"] as? [String: String]) ?? [:]
        if !imageHeaders.isEmpty && imageHeaders["User-Agent"] == nil && imageHeaders["user-agent"] == nil {
            imageHeaders["User-Agent"] = LiveMangaSourceEngine.browserUA
        }
        if !imageHeaders.isEmpty {
            var targetHosts: [String] = []
            var homepageHost: String? = nil
            func appendHost(_ raw: String) {
                let candidate = URL(string: raw)?.host ?? raw
                let clean = candidate.trimmingCharacters(in: CharacterSet(charactersIn: ".").union(.whitespacesAndNewlines)).lowercased()
                guard !clean.isEmpty,
                      !isSharedThirdPartyCDN(clean),
                      clean != mediaOriginHost || clean == homepageHost,
                      !targetHosts.contains(clean) else { return }
                targetHosts.append(clean)
            }
            if let homepage = manifest?["homepage"] as? String,
               let host = URL(string: homepage)?.host?.lowercased() {
                homepageHost = host
                appendHost(host)
            }
            if let image = manifest?["image"] as? [String: Any] {
                if let origin = image["origin"] as? String { appendHost(origin) }
                if let domains = image["domains"] as? [String] {
                    for d in domains { appendHost(d) }
                }
                if let hosts = image["hosts"] as? [String] {
                    for h in hosts { appendHost(h) }
                }
            }
            if let domains = manifest?["domains"] as? [String] {
                for d in domains where !d.isEmpty {
                    appendHost(d)
                }
            }
            for host in targetHosts {
                CloudHTTPAuthRegistry.shared.register(host: host, headers: imageHeaders)
            }
        }

        // 2) Register `media.origin` as `Origin` only on the `media.origin` host itself (never on homepage/API hosts).
        if !mediaOriginTrimmed.isEmpty,
           let originHost = mediaOriginHost,
           !isSharedThirdPartyCDN(originHost) {
            let cleanOrigin = mediaOriginTrimmed.hasSuffix("/") ? String(mediaOriginTrimmed.dropLast()) : mediaOriginTrimmed
            let mediaHeaders: [String: String] = [
                "Origin": cleanOrigin,
                "Referer": cleanOrigin + "/",
                "User-Agent": imageHeaders["User-Agent"] ?? imageHeaders["user-agent"] ?? LiveMangaSourceEngine.browserUA
            ]
            CloudHTTPAuthRegistry.shared.register(host: originHost, headers: mediaHeaders)
        }

        return extractDefaultHeaders(from: manifest)
    }

    private static func extractDefaultHeaders(from manifest: [String: Any]?) -> [String: String] {
        var hdrs = (manifest?["imageHeaders"] as? [String: String]) ?? [:]
        if let media = manifest?["media"] as? [String: Any],
           let origin = (media["origin"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
           !origin.isEmpty {
            let cleanOrigin = origin.hasSuffix("/") ? String(origin.dropLast()) : origin
            if hdrs["Origin"] == nil && hdrs["origin"] == nil {
                hdrs["Origin"] = cleanOrigin
            }
            if hdrs["Referer"] == nil && hdrs["referer"] == nil {
                hdrs["Referer"] = cleanOrigin + "/"
            }
        }
        if hdrs["User-Agent"] == nil && hdrs["user-agent"] == nil {
            hdrs["User-Agent"] = LiveMangaSourceEngine.browserUA
        }
        return hdrs
    }

    private static func registerHeadersIfPresent(_ headers: [String: String], forURL rawURL: String) {
        guard !headers.isEmpty, let url = URL(string: rawURL), let host = url.host else { return }
        CloudHTTPAuthRegistry.shared.register(host: host, headers: headers)
    }

    private static func stringVal(_ raw: Any?) -> String? {
        if let s = raw as? String { return s }
        if let i = raw as? Int { return "\(i)" }
        if let n = raw as? NSNumber { return n.stringValue }
        return nil
    }

    // MARK: - Lazy Comic Page URL Scheme (`meine-hp-page://`)

    static let lazyComicPageSchemePrefix = "meine-hp-page://"

    static func isLazyComicPageURL(_ raw: String) -> Bool {
        raw.hasPrefix(lazyComicPageSchemePrefix)
    }

    static func makeLazyComicPageURL(_ descriptor: HentaiParkLazyPageDescriptor) -> String? {
        guard let data = try? JSONEncoder().encode(descriptor) else { return nil }
        let b64 = data.base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return lazyComicPageSchemePrefix + b64
    }

    static func parseLazyComicPageURL(_ raw: String) -> HentaiParkLazyPageDescriptor? {
        guard isLazyComicPageURL(raw) else { return nil }
        var b64 = String(raw.dropFirst(lazyComicPageSchemePrefix.count))
            .replacingOccurrences(of: "-", with: "+")
            .replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem != 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return try? JSONDecoder().decode(HentaiParkLazyPageDescriptor.self, from: data)
    }

    /// Resolves a `meine-hp-page://` virtual URL into a direct downloadable image URL (plus optional `#drm=` suffix)
    /// and registers required HTTP headers on `CloudHTTPAuthRegistry`.
    static func resolveLazyComicPageURL(_ raw: String, retry: Int = 0) async -> String? {
        guard let desc = parseLazyComicPageURL(raw) else { return nil }
        return await HentaiParkLazyPageResolver.shared.resolve(descriptor: desc, rawKey: raw, retry: retry)
    }

    fileprivate static func registerResolvedHeaders(_ headers: [String: String], forURL rawURL: String) {
        registerHeadersIfPresent(headers, forURL: rawURL)
    }
}

struct HentaiParkLazyPageDescriptor: Codable, Hashable, Sendable {
    var sourceKey: String
    var workID: String
    var chapterID: String
    var index: Int
    var token: String
    var jmSegments: Int
    var scriptURL: String
    var headers: [String: String]?
}

/// High-speed, rate-limit-safe native Swift resolver for E-Hentai / ExHentai galleries.
/// Avoids blocking on 500+ page galleries upfront, injects `Cookie: nw=1` to bypass Content Warning gates,
/// caches gallery index pages + `showkey` + `nl` tokens, and auto-hops nodes on retry.
actor EHentaiNativeGalleryResolver {
    static let shared = EHentaiNativeGalleryResolver()

    struct GalleryRef: Hashable, Sendable {
        var gid: Int
        var token: String
        var base: String // "https://e-hentai.org" or "https://exhentai.org"
        var key: String { "\(base)/\(gid)/\(token)" }
        var apiURL: String { base == "https://exhentai.org" ? "https://exhentai.org/api.php" : "https://api.e-hentai.org/api.php" }
    }

    private struct GalleryState {
        var totalPages: Int = 0
        var perPage: Int = 20
        var loadedIndexPages: Set<Int> = []
        var pageLinks: [Int: String] = [:] // 0-based pageIndex -> full `/s/<imgkey>/<gid>-<page>` URL
        var showkey: String?
        var nlByPage: [Int: String] = [:]
    }

    private var galleries: [String: GalleryState] = [:]
    private var resolvedURLCache: [String: (url: String, headers: [String: String], ts: Date)] = [:]
    private var lastRequestAt: Date = .distantPast
    private let minRequestSpacing: TimeInterval = 0.24

    nonisolated static func parseGalleryRef(from workID: String) -> GalleryRef? {
        let trimmed = workID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let base: String = trimmed.lowercased().contains("exhentai.org") ? "https://exhentai.org" : "https://e-hentai.org"
        if let rx = try? NSRegularExpression(pattern: #"(?:/g/|^)(\d+)[/_ ]([0-9a-fA-F]{10})(?:/|$)"#),
           let m = rx.firstMatch(in: trimmed, range: NSRange(trimmed.startIndex..., in: trimmed)),
           let r1 = Range(m.range(at: 1), in: trimmed),
           let r2 = Range(m.range(at: 2), in: trimmed),
           let gid = Int(trimmed[r1]) {
            return GalleryRef(gid: gid, token: String(trimmed[r2]).lowercased(), base: base)
        }
        return nil
    }

    nonisolated static func parseGalleryHTML(_ html: String, gid: Int, base: String) -> (totalPages: Int?, pageLinks: [Int: String]) {
        var totalPages: Int?
        if let rx = try? NSRegularExpression(pattern: #"Length:\s*</td>\s*<td[^>]*>\s*([\d,]+)\s+pages?\b"#, options: [.caseInsensitive, .dotMatchesLineSeparators]),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let r1 = Range(m.range(at: 1), in: html) {
            totalPages = Int(String(html[r1]).replacingOccurrences(of: ",", with: ""))
        }
        var links: [Int: String] = [:]
        if let rx = try? NSRegularExpression(pattern: #"(?:https?://(?:e-hentai|exhentai)\.org)?(/s/([0-9a-fA-F]{10})/\#(gid)-(\d+))"#) {
            let ns = html as NSString
            for m in rx.matches(in: html, range: NSRange(location: 0, length: ns.length)) {
                let path = ns.substring(with: m.range(at: 1))
                let pageNumStr = ns.substring(with: m.range(at: 3))
                if let pageNum = Int(pageNumStr), pageNum >= 1 {
                    links[pageNum - 1] = "\(base)\(path)"
                }
            }
        }
        return (totalPages, links)
    }

    nonisolated static func parseSingleViewerHTML(_ html: String) -> (url: String?, showkey: String?, nl: String?) {
        var imgURL: String?
        if let rx = try? NSRegularExpression(pattern: #"<img[^>]+id=["']img["'][^>]+src=["']([^"']+)["']"#, options: [.caseInsensitive]),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let r1 = Range(m.range(at: 1), in: html) {
            imgURL = htmlUnescapeBasic(String(html[r1]))
        } else if let rx = try? NSRegularExpression(pattern: #"<img[^>]+src=["']([^"']+)["'][^>]+id=["']img["']"#, options: [.caseInsensitive]),
                  let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
                  let r1 = Range(m.range(at: 1), in: html) {
            imgURL = htmlUnescapeBasic(String(html[r1]))
        }
        var showkey: String?
        if let rx = try? NSRegularExpression(pattern: #"showkey\s*=\s*["']([^"']+)["']"#),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let r1 = Range(m.range(at: 1), in: html) {
            showkey = String(html[r1])
        }
        var nl: String?
        if let rx = try? NSRegularExpression(pattern: #"nl\(\s*['"]([^'"]+)['"]\s*\)"#),
           let m = rx.firstMatch(in: html, range: NSRange(html.startIndex..., in: html)),
           let r1 = Range(m.range(at: 1), in: html) {
            nl = String(html[r1])
        }
        return (imgURL, showkey, nl)
    }

    nonisolated private static func htmlUnescapeBasic(_ raw: String) -> String {
        raw.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
    }

    nonisolated static func isQuota509Image(_ urlString: String) -> Bool {
        let lower = urlString.lowercased()
        return lower.hasSuffix("/509.gif") || lower.hasSuffix("/509s.gif") || lower.contains("/img/509")
    }

    private func paceRequest() async {
        let elapsed = Date().timeIntervalSince(lastRequestAt)
        if elapsed < minRequestSpacing {
            let waitNs = UInt64((minRequestSpacing - elapsed) * 1_000_000_000)
            try? await Task.sleep(nanoseconds: waitNs)
        }
        lastRequestAt = Date()
    }

    private func buildRequest(url: URL, referer: String?, method: String = "GET", jsonBody: [String: Any]? = nil) -> URLRequest {
        var req = URLRequest(url: url, timeoutInterval: 14.0)
        req.httpMethod = method
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        req.setValue("text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8", forHTTPHeaderField: "Accept")
        if let referer, !referer.isEmpty {
            req.setValue(referer, forHTTPHeaderField: "Referer")
        }
        // Merge shared cookies + always include `nw=1` to bypass E-Hentai's Content Warning gate cleanly
        var cookieMap: [String: String] = ["nw": "1"]
        if let shared = HTTPCookieStorage.shared.cookies(for: url) {
            for c in shared {
                cookieMap[c.name] = c.value
            }
        }
        cookieMap["nw"] = "1"
        let cookieHeader = cookieMap.keys.sorted().compactMap { k in cookieMap[k].map { "\(k)=\($0)" } }.joined(separator: "; ")
        req.setValue(cookieHeader, forHTTPHeaderField: "Cookie")
        if let jsonBody, let bodyData = try? JSONSerialization.data(withJSONObject: jsonBody) {
            req.httpBody = bodyData
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.setValue("application/json, text/plain, */*", forHTTPHeaderField: "Accept")
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        _ = MeineNetworkRoutingManager.shared.applyWorkerRelayIfNeeded(to: &req)
        return req
    }

    private func loadGalleryIndexPage(ref: GalleryRef, indexPage p: Int) async -> Bool {
        if let existing = galleries[ref.key], existing.loadedIndexPages.contains(p) { return true }
        var urlStr = "\(ref.base)/g/\(ref.gid)/\(ref.token)/?nw=always"
        if p > 0 { urlStr += "&p=\(p)" }
        guard let url = URL(string: urlStr) else { return false }
        await paceRequest()
        if let existing = galleries[ref.key], existing.loadedIndexPages.contains(p) { return true }
        let req = buildRequest(url: url, referer: "\(ref.base)/")
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let html = String(data: data, encoding: .utf8),
              !html.isEmpty,
              !html.contains("Your IP address has been temporarily banned") else {
            return false
        }
        let parsed = Self.parseGalleryHTML(html, gid: ref.gid, base: ref.base)
        guard !parsed.pageLinks.isEmpty || (parsed.totalPages ?? 0) > 0 else {
            return false
        }
        var state = galleries[ref.key] ?? GalleryState()
        if let total = parsed.totalPages, total > 0 {
            state.totalPages = total
        }
        if p == 0 && !parsed.pageLinks.isEmpty {
            state.perPage = max(1, parsed.pageLinks.count)
        }
        for (idx, link) in parsed.pageLinks {
            state.pageLinks[idx] = link
        }
        state.loadedIndexPages.insert(p)
        galleries[ref.key] = state
        if galleries.count > 40 {
            if let firstKey = galleries.keys.first(where: { $0 != ref.key }) {
                galleries.removeValue(forKey: firstKey)
            }
        }
        return true
    }

    func fetchGalleryPageCountAndPrewarm(workID: String) async -> Int? {
        guard let ref = Self.parseGalleryRef(from: workID) else { return nil }
        if let existing = galleries[ref.key], existing.totalPages > 0 {
            return existing.totalPages
        }
        guard await loadGalleryIndexPage(ref: ref, indexPage: 0),
              let state = galleries[ref.key],
              state.totalPages > 0 else {
            return nil
        }
        return state.totalPages
    }

    func resolveImageURL(workID: String, index: Int, retry: Int = 0) async -> (url: String, headers: [String: String])? {
        guard let ref = Self.parseGalleryRef(from: workID), index >= 0 else { return nil }
        let cacheKey = "\(ref.key)#\(index)"
        if retry == 0,
           let cached = resolvedURLCache[cacheKey],
           Date().timeIntervalSince(cached.ts) < 900 {
            return (cached.url, cached.headers)
        }
        if retry > 0 {
            resolvedURLCache.removeValue(forKey: cacheKey)
        }

        if galleries[ref.key] == nil || galleries[ref.key]?.loadedIndexPages.contains(0) == false {
            guard await loadGalleryIndexPage(ref: ref, indexPage: 0) else { return nil }
        }
        guard var state = galleries[ref.key] else { return nil }
        if state.pageLinks[index] == nil {
            let p = index / max(1, state.perPage)
            _ = await loadGalleryIndexPage(ref: ref, indexPage: p)
            state = galleries[ref.key] ?? state
        }
        guard let pageLink = state.pageLinks[index] else { return nil }

        let galleryReferer = "\(ref.base)/g/\(ref.gid)/\(ref.token)/"
        var parsedResult: (url: String?, showkey: String?, nl: String?) = (nil, nil, nil)
        var invalidateShowkey = false

        // 1) On retry > 0, prefer `?nl=<token>` to hop away from a slow/broken H@H node
        if retry > 0, let nl = state.nlByPage[index], !nl.isEmpty {
            let sep = pageLink.contains("?") ? "&" : "?"
            if let nlURL = URL(string: "\(pageLink)\(sep)nl=\(nl)") {
                await paceRequest()
                let req = buildRequest(url: nlURL, referer: galleryReferer)
                if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                   (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                   let html = String(data: data, encoding: .utf8) {
                    parsedResult = Self.parseSingleViewerHTML(html)
                }
            }
        }

        // 2) Fast JSON `showpage` API when showkey is cached (and retry == 0)
        if parsedResult.url == nil,
           retry == 0,
           let showkey = galleries[ref.key]?.showkey ?? state.showkey, !showkey.isEmpty,
           let apiURL = URL(string: ref.apiURL),
           let imgKeyMatch = try? NSRegularExpression(pattern: #"/s/([0-9a-fA-F]{10})/"#)
                .firstMatch(in: pageLink, range: NSRange(pageLink.startIndex..., in: pageLink)),
           let keyRange = Range(imgKeyMatch.range(at: 1), in: pageLink) {
            let imgkey = String(pageLink[keyRange])
            let prevRef = galleries[ref.key]?.pageLinks[max(0, index - 1)] ?? state.pageLinks[max(0, index - 1)] ?? pageLink
            await paceRequest()
            var req = buildRequest(
                url: apiURL,
                referer: prevRef,
                method: "POST",
                jsonBody: [
                    "method": "showpage",
                    "gid": ref.gid,
                    "page": index + 1,
                    "imgkey": imgkey,
                    "showkey": showkey
                ]
            )
            req.setValue(ref.base, forHTTPHeaderField: "Origin")
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                let fragment = ((obj["i3"] as? String) ?? "") + ((obj["i6"] as? String) ?? "")
                let parsed = Self.parseSingleViewerHTML(fragment)
                if parsed.url != nil {
                    parsedResult = parsed
                } else {
                    invalidateShowkey = true
                }
            }
        }

        // 3) Direct single-page HTML fetch (also initializes `showkey` + `nl` for subsequent pages)
        if parsedResult.url == nil, let pageURL = URL(string: pageLink) {
            await paceRequest()
            let req = buildRequest(url: pageURL, referer: galleryReferer)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
               let html = String(data: data, encoding: .utf8) {
                parsedResult = Self.parseSingleViewerHTML(html)
            }
        }

        var latest = galleries[ref.key] ?? state
        if invalidateShowkey {
            latest.showkey = nil
        }
        if let sk = parsedResult.showkey, !sk.isEmpty {
            latest.showkey = sk
        }
        if let nl = parsedResult.nl, !nl.isEmpty {
            latest.nlByPage[index] = nl
        }
        galleries[ref.key] = latest

        guard let finalURL = parsedResult.url, !finalURL.isEmpty, !Self.isQuota509Image(finalURL) else {
            return nil
        }
        let imgHeaders: [String: String] = [
            "Referer": "\(ref.base)/",
            "User-Agent": LiveMangaSourceEngine.browserUA
        ]
        resolvedURLCache[cacheKey] = (finalURL, imgHeaders, Date())
        if resolvedURLCache.count > 600 {
            let cutoff = Date().addingTimeInterval(-600)
            resolvedURLCache = resolvedURLCache.filter { $0.value.ts > cutoff }
        }
        return (finalURL, imgHeaders)
    }
}

/// Coalesces and caches on-demand lazy resolution of `meine-hp-page://` URLs across reader pages and downloads.
actor HentaiParkLazyPageResolver {
    static let shared = HentaiParkLazyPageResolver()

    private var cache: [String: (url: String, ts: Date)] = [:]
    private var inFlight: [String: Task<String?, Never>] = [:]

    func resolve(descriptor: HentaiParkLazyPageDescriptor, rawKey: String, retry: Int) async -> String? {
        if retry == 0,
           let hit = cache[rawKey],
           Date().timeIntervalSince(hit.ts) < 900 {
            return hit.url
        }
        if retry > 0 {
            cache.removeValue(forKey: rawKey)
        }
        let flightKey = "\(rawKey)#r\(retry)"
        if let existing = inFlight[flightKey] {
            return await existing.value
        }

        let task = Task<String?, Never> {
            let lowKey = descriptor.sourceKey.lowercased()
            // 1) Native Swift E-Hentai / ExHentai fast path (bypasses WKWebView JS queue & Content Warning blocks)
            if lowKey == "ehentai",
               let native = await EHentaiNativeGalleryResolver.shared.resolveImageURL(
                   workID: descriptor.workID,
                   index: descriptor.index,
                   retry: retry
               ) {
                HentaiParkUpstreamEngine.registerResolvedHeaders(native.headers, forURL: native.url)
                return native.url
            }

            // 2) Generic Hentai-Park JS plugin lazy token resolution (`ehentai.js`, `jm.js`, `pica.js`, etc.)
            let host = await MainActor.run { ParkJSRuntimeHost.shared }
            if let resolved = await host.resolveImageToken(
                key: descriptor.sourceKey,
                scriptURL: descriptor.scriptURL,
                workID: descriptor.workID,
                chapterID: descriptor.chapterID,
                index: descriptor.index,
                token: descriptor.token,
                retry: retry,
                timeoutSeconds: 14.0
            ) {
                if lowKey == "ehentai" && EHentaiNativeGalleryResolver.isQuota509Image(resolved.url) {
                    return nil
                }
                let hdrs = resolved.headers ?? descriptor.headers ?? [:]
                if !hdrs.isEmpty {
                    HentaiParkUpstreamEngine.registerResolvedHeaders(hdrs, forURL: resolved.url)
                }
                return descriptor.jmSegments > 1
                    ? CuuTruyenDRMDescrambler.attachDRM("jm_strips:\(descriptor.jmSegments)", to: resolved.url)
                    : resolved.url
            }
            return nil
        }

        inFlight[flightKey] = task
        let result = await task.value
        inFlight.removeValue(forKey: flightKey)
        if let result, !result.isEmpty {
            cache[rawKey] = (result, Date())
            if cache.count > 800 {
                let cutoff = Date().addingTimeInterval(-600)
                cache = cache.filter { $0.value.ts > cutoff }
            }
        }
        return result
    }
}

