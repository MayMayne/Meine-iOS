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
            return aesGcmDecrypt(ciphertext: ct, key: keyStr, iv: ivStr, aad: aadStr) ?? ""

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

    private static func decodeAESKey(_ key: String) -> Data? {
        if let b64 = Data(base64Encoded: key), [16, 24, 32].contains(b64.count) {
            return b64
        }
        let utf8 = Data(key.utf8)
        if [16, 24, 32].contains(utf8.count) {
            return utf8
        }
        return nil
    }

    private static func decodeGCMIV(_ iv: String) -> Data? {
        if let b64 = Data(base64Encoded: iv), b64.count == 12 {
            return b64
        }
        let utf8 = Data(iv.utf8)
        if utf8.count >= 12 {
            return utf8
        }
        return Data(base64Encoded: iv)
    }

    static func aesGcmEncrypt(plaintext: String, key: String, iv: String, aad: String) -> String? {
        guard let keyData = decodeAESKey(key),
              let ivData = decodeGCMIV(iv), !ivData.isEmpty,
              let nonce = try? AES.GCM.Nonce(data: ivData) else { return nil }
        let symKey = SymmetricKey(data: keyData)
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
        guard let raw = Data(base64Encoded: ciphertext, options: .ignoreUnknownCharacters),
              raw.count > 16,
              let keyData = decodeAESKey(key),
              let ivData = decodeGCMIV(iv), !ivData.isEmpty,
              let nonce = try? AES.GCM.Nonce(data: ivData) else { return nil }
        let ct = raw.prefix(raw.count - 16)
        let tag = raw.suffix(16)
        guard let box = try? AES.GCM.SealedBox(nonce: nonce, ciphertext: ct, tag: tag) else { return nil }
        let symKey = SymmetricKey(data: keyData)
        let opened: Data?
        if aad.isEmpty {
            opened = try? AES.GCM.open(box, using: symKey)
        } else {
            opened = try? AES.GCM.open(box, using: symKey, authenticating: Data(aad.utf8))
        }
        return opened.flatMap { String(data: $0, encoding: .utf8) }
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

@MainActor
final class ParkJSRuntimeHost: NSObject, WKNavigationDelegate, WKScriptMessageHandler {
    static let shared = ParkJSRuntimeHost()

    private static let baseOriginURL = URL(string: "https://park.meine.local/")!
    private static let invokeTimeoutSeconds: TimeInterval = 12.0

    private var webView: WKWebView?
    private var isBooted = false
    private var bootContinuations: [CheckedContinuation<Bool, Never>] = []
    private var isBooting = false
    private var loadedSourceKeys: Set<String> = []
    private var manifestCache: [String: [String: Any]] = [:]
    private var cookieJarBySource: [String: [String: [String: String]]] = [:] // sourceKey -> host -> name:value
    private var pendingInvocations: [String: CheckedContinuation<[String: Any]?, Never>] = [:]
    private var pendingTimeoutTasks: [String: Task<Void, Never>] = [:]
    private var getResponseCache: [String: (value: [String: Any], expiresAt: Date)] = [:]
    private static let getResponseCacheTTL: TimeInterval = 30.0
    private var invocationGeneration: UInt64 = 0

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
    }

    // MARK: - Lifecycle & Crash Recovery

    private func recycleWebView() {
        for (_, task) in pendingTimeoutTasks {
            task.cancel()
        }
        pendingTimeoutTasks.removeAll()
        let pending = pendingInvocations
        pendingInvocations.removeAll()
        for (_, cont) in pending {
            cont.resume(returning: nil)
        }
        let boots = bootContinuations
        bootContinuations.removeAll()
        isBooting = false
        for cont in boots {
            cont.resume(returning: false)
        }
        if let wv = webView {
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "parkNative")
            wv.configuration.userContentController.removeScriptMessageHandler(forName: "parkResult")
            wv.navigationDelegate = nil
            wv.stopLoading()
        }
        webView = nil
        isBooted = false
        loadedSourceKeys.removeAll()
        manifestCache.removeAll()
        getResponseCache.removeAll()
    }

    private func isJSThreadResponsive(timeoutSeconds: Double = 1.5) async -> Bool {
        guard let wv = webView else { return false }
        return await withTaskGroup(of: Bool.self) { group in
            group.addTask { @MainActor in
                let probe = try? await wv.evaluateJavaScript("1 + 1") as? Int
                return probe == 2
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: UInt64(timeoutSeconds * 1_000_000_000))
                return false
            }
            let first = await group.next() ?? false
            group.cancelAll()
            return first
        }
    }

    private func ensureBooted() async -> Bool {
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
        wv.navigationDelegate = self
        wv.customUserAgent = LiveMangaSourceEngine.browserUA
        self.webView = wv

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
            else cb.reject(new Error(typeof value === 'string' ? value : JSON.stringify(value)));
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
        let ok: Bool = await withCheckedContinuation { cont in
            bootContinuations.append(cont)
            // Always load against a real HTTPS baseURL — NEVER `about:blank` (preserves DOM/URL/Storage semantics!)
            wv.loadHTMLString(html, baseURL: Self.baseOriginURL)
        }
        guard ok, let activeWV = webView else {
            recycleWebView()
            return false
        }

        do {
            _ = try await activeWV.evaluateJavaScript(bridgeJS)
            _ = try await activeWV.evaluateJavaScript(ParkRuntimeBundle.runtimeScript)
            isBooted = true
            return true
        } catch {
            recycleWebView()
            return false
        }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isBooting else { return }
        isBooting = false
        let waiting = bootContinuations
        bootContinuations.removeAll()
        for cont in waiting {
            cont.resume(returning: true)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        guard isBooting else { return }
        isBooting = false
        let waiting = bootContinuations
        bootContinuations.removeAll()
        for cont in waiting {
            cont.resume(returning: false)
        }
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
        recycleWebView()
    }

    // MARK: - Plugin Script Loading & Disk Cache

    func ensurePluginLoaded(key: String, scriptURL: String) async -> Bool {
        guard await ensureBooted(), let wv = webView else { return false }
        if loadedSourceKeys.contains(key) { return true }

        let scriptCode: String? = await loadPluginScript(key: key, scriptURL: scriptURL)
        guard let scriptCode, !scriptCode.isEmpty else { return false }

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
            _ = try await wv.evaluateJavaScript(wrappedJS)
            loadedSourceKeys.insert(key)
            return true
        } catch {
            return false
        }
    }

    private func loadPluginScript(key: String, scriptURL: String) async -> String? {
        let safeName = key.replacingOccurrences(of: #"[^A-Za-z0-9_-]"#, with: "_", options: .regularExpression)
        let cacheFile = pluginCacheDir.appendingPathComponent("\(safeName).js")
        if let disk = await Task.detached(priority: .utility, operation: { () -> String? in
            guard let attrs = try? FileManager.default.attributesOfItem(atPath: cacheFile.path),
                  let mod = attrs[.modificationDate] as? Date,
                  Date().timeIntervalSince(mod) < 86_400 * 3,
                  let data = try? Data(contentsOf: cacheFile),
                  let text = String(data: data, encoding: .utf8),
                  text.contains("Park.register") else { return nil }
            return text
        }).value {
            return disk
        }

        guard let url = URL(string: scriptURL) else { return nil }
        var req = URLRequest(url: url, timeoutInterval: 10.0)
        req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        MeineFastCDN.applyFastTransport(to: &req)
        guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let text = String(data: data, encoding: .utf8),
              text.contains("Park.register") else {
            // Fall back to stale disk cache if network offline
            return await Task.detached(priority: .utility) {
                (try? Data(contentsOf: cacheFile)).flatMap { String(data: $0, encoding: .utf8) }
            }.value
        }

        Task.detached(priority: .utility) {
            try? data.write(to: cacheFile, options: .atomic)
        }
        return text
    }

    // MARK: - Method Invocation (12s Timeout + Heartbeat-Guarded Auto-Recycle)

    func manifest(key: String, scriptURL: String) async -> [String: Any]? {
        if let cached = manifestCache[key] {
            return cached
        }
        guard await ensurePluginLoaded(key: key, scriptURL: scriptURL), let wv = webView else { return nil }
        if let cached = manifestCache[key] {
            return cached
        }
        let safeKeyJSON = (try? String(data: JSONSerialization.data(withJSONObject: [key]), encoding: .utf8)) ?? "[\"\(key)\"]"
        let js = "JSON.stringify(Park.manifest(\(safeKeyJSON)[0]) || null)"
        guard let raw = try? await wv.evaluateJavaScript(js) as? String,
              let data = raw.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            return nil
        }
        manifestCache[key] = obj
        return obj
    }

    /// Swift 6 Sendable wrapper for parallel comic page token resolution.
    func resolveImageToken(
        key: String,
        scriptURL: String,
        workID: String,
        chapterID: String,
        index: Int,
        token: String
    ) async -> (url: String, headers: [String: String]?)? {
        guard let rResp = await invoke(
            key: key,
            scriptURL: scriptURL,
            path: "resolveImage",
            args: [["id": workID, "chapterId": chapterID, "index": index, "token": token, "retry": 0]]
        ),
              (rResp["ok"] as? Bool) == true,
              let rVal = rResp["value"] as? [String: Any],
              let resolvedURL = rVal["url"] as? String, !resolvedURL.isEmpty else {
            return nil
        }
        return (resolvedURL, rVal["headers"] as? [String: String])
    }

    func invoke(key: String, scriptURL: String, path: String, args: [Any] = []) async -> [String: Any]? {
        guard await ensurePluginLoaded(key: key, scriptURL: scriptURL), let wv = webView else { return nil }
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

        return await withCheckedContinuation { cont in
            pendingInvocations[invID] = cont
            let timeoutTask = Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(Self.invokeTimeoutSeconds * 1_000_000_000))
                guard let self, let timedOut = self.pendingInvocations.removeValue(forKey: invID) else { return }
                self.pendingTimeoutTasks.removeValue(forKey: invID)
                timedOut.resume(returning: nil)
                // Heartbeat-check the JS thread before recycling so one slow network page never nukes healthy concurrent plugins
                let responsive = await self.isJSThreadResponsive(timeoutSeconds: 1.5)
                if !responsive {
                    self.recycleWebView()
                }
            }
            pendingTimeoutTasks[invID] = timeoutTask
            wv.evaluateJavaScript(js) { [weak self] _, err in
                if err != nil {
                    timeoutTask.cancel()
                    Task { @MainActor [weak self] in
                        self?.pendingTimeoutTasks.removeValue(forKey: invID)
                        if let c = self?.pendingInvocations.removeValue(forKey: invID) {
                            c.resume(returning: nil)
                        }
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
            Task { @MainActor [weak self] in
                guard let self else { return }
                await self.handleNativeCall(callID: callID, kind: kind, payload: payload)
            }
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
        let wrapper: [String: Any] = ["id": callID, "ok": ok, "value": value]
        guard let data = try? JSONSerialization.data(withJSONObject: wrapper),
              let json = String(data: data, encoding: .utf8) else { return }
        wv.evaluateJavaScript("(function(m){ window.__parkResolveNative(m.id, m.ok, m.value); })(\(json));")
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
            getResponseCache.removeValue(forKey: key)
            return nil
        }
        return hit.value
    }

    private func storeGETResponse(_ value: [String: Any], for key: String) {
        let now = Date()
        if getResponseCache.count >= 64 {
            getResponseCache = getResponseCache.filter { $0.value.expiresAt > now }
            if getResponseCache.count >= 64 {
                getResponseCache.removeAll(keepingCapacity: true)
            }
        }
        getResponseCache[key] = (value, now.addingTimeInterval(Self.getResponseCacheTTL))
    }

    private func handleNetworkRequest(payload: [String: Any]) async -> (ok: Bool, value: Any) {
        guard let urlStr = payload["url"] as? String,
              let url = URL(string: urlStr),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return (false, "Invalid request URL")
        }

        let method = ((payload["method"] as? String) ?? "GET").uppercased()
        let mode = ((payload["mode"] as? String) ?? "auto").lowercased()
        let sourceKey = (payload["source"] as? String) ?? ""
        let headers = (payload["headers"] as? [String: String]) ?? [:]
        let bodyStr = payload["body"] as? String
        let referer = headers["Referer"] ?? headers["referer"] ?? (url.scheme.map { "\($0)://\(url.host ?? "")/" })

        let hasSensitiveHeader = headers.keys.contains { k in
            let lk = k.lowercased()
            return lk == "authorization" || lk == "cookie"
        }
        let cacheableGET = (method == "GET") && !hasSensitiveHeader
        let cacheKey = "\(sourceKey)|\(mode)|\(url.absoluteString)"
        if cacheableGET, let cached = cachedGETResponse(for: cacheKey) {
            return (true, cached)
        }

        if SharedDeadHostCache.shared.isDeadHost(url.host) {
            return (false, "Host temporarily unreachable")
        }

        // Strict `mode == "browser"` path: NEVER fall through to native + second HeadlessWebViewFetcher waterfall!
        if mode == "browser" && method == "GET" {
            let wvRes = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: referer, timeout: 9.5)
            switch wvRes {
            case .html(let rendered, let finalURL) where !rendered.isEmpty:
                SharedDeadHostCache.shared.recordHealthyHost(finalURL.host ?? url.host)
                let resDict: [String: Any] = [
                    "status": 200,
                    "headers": ["content-type": "text/html; charset=utf-8"],
                    "body": rendered,
                    "url": finalURL.absoluteString
                ]
                if cacheableGET && !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rendered, title: "") {
                    storeGETResponse(resDict, for: cacheKey)
                }
                return (true, resDict)
            case .needsInteractiveChallenge(let challengeURL):
                return (true, [
                    "status": 403,
                    "headers": ["content-type": "text/html; charset=utf-8"],
                    "body": "",
                    "url": challengeURL.absoluteString
                ])
            default:
                return (false, "Headless browser fetch failed")
            }
        }

        var req = URLRequest(url: url, timeoutInterval: 11.0)
        req.httpMethod = method
        MeineFastCDN.applyFastTransport(to: &req)
        let syncedUA = WebViewCookieBridge.syncedUserAgent(forHost: url.host)
        req.setValue(syncedUA ?? LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
        for (k, v) in headers {
            if k.caseInsensitiveCompare("Accept-Encoding") == .orderedSame,
               v.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() != "identity" {
                continue
            }
            req.setValue(v, forHTTPHeaderField: k)
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if let syncedUA, !syncedUA.isEmpty {
            req.setValue(syncedUA, forHTTPHeaderField: "User-Agent")
        }
        // Attach domain-scoped cookies from CloudHTTPAuthRegistry, HTTPCookieStorage.shared, and per-source jar
        if let host = url.host?.lowercased() {
            var cookiePairs: [String] = []
            if let existing = req.value(forHTTPHeaderField: "Cookie"), !existing.isEmpty {
                cookiePairs.append(existing)
            }
            if let sharedCookies = HTTPCookieStorage.shared.cookies(for: url), !sharedCookies.isEmpty,
               let sharedHeader = HTTPCookie.requestHeaderFields(with: sharedCookies)["Cookie"], !sharedHeader.isEmpty {
                cookiePairs.append(sharedHeader)
            }
            if let srcCookies = cookieJarBySource[sourceKey]?[host], !srcCookies.isEmpty {
                cookiePairs.append(srcCookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
            }
            if !cookiePairs.isEmpty {
                req.setValue(cookiePairs.joined(separator: "; "), forHTTPHeaderField: "Cookie")
            }
        }
        if let bodyStr, method != "GET", method != "HEAD" {
            req.httpBody = Data(bodyStr.utf8)
        }

        do {
            let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
            let http = resp as? HTTPURLResponse
            if let http {
                SharedDeadHostCache.shared.recordHealthyHost(http.url?.host ?? url.host)
            }
            let status = http?.statusCode ?? 200
            let finalURL = http?.url?.absoluteString ?? url.absoluteString

            // Store response Set-Cookie into source's domain-scoped cookie jar
            if !sourceKey.isEmpty, let http, let respURL = http.url, let host = respURL.host?.lowercased(),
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

            let responseBody = String(data: data, encoding: .utf8)
                ?? String(data: data, encoding: .isoLatin1)
                ?? data.base64EncodedString()

            let looksChallenge = HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: responseBody, title: "")

            // Strictly honor `mode == "native"` (never launch WebView when native mode requested);
            // escalate GET 403/503/CF challenges at most once when `mode != "native"`.
            if mode != "native", method == "GET", (status == 403 || status == 503 || looksChallenge) {
                await WebViewCookieBridge.purgeClearanceCookiesAsync(forHost: url.host)
                let wvRes = await HeadlessWebViewFetcher.shared.fetchRenderedHTML(url: url, referer: referer, timeout: 9.5)
                if case .html(let rendered, let wvFinal) = wvRes, !rendered.isEmpty {
                    SharedDeadHostCache.shared.recordHealthyHost(wvFinal.host ?? url.host)
                    let resDict: [String: Any] = [
                        "status": 200,
                        "headers": ["content-type": "text/html; charset=utf-8"],
                        "body": rendered,
                        "url": wvFinal.absoluteString
                    ]
                    if cacheableGET && !HeadlessWebViewFetcher.looksLikeInteractiveChallenge(html: rendered, title: "") {
                        storeGETResponse(resDict, for: cacheKey)
                    }
                    return (true, resDict)
                }
            }

            var respHeaders: [String: String] = [:]
            if let all = http?.allHeaderFields {
                for (k, v) in all {
                    respHeaders[String(describing: k).lowercased()] = String(describing: v)
                }
            }
            let resultDict: [String: Any] = [
                "status": status,
                "headers": respHeaders,
                "body": responseBody,
                "url": finalURL
            ]
            if cacheableGET && (200..<300).contains(status) && !looksChallenge && respHeaders["set-cookie"] == nil && data.count <= 2_500_000 {
                storeGETResponse(resultDict, for: cacheKey)
            }
            return (true, resultDict)
        } catch {
            SharedDeadHostCache.shared.recordTransportError(error, for: url)
            return (false, error.localizedDescription)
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
        if let homepage = upstream.config["homepage"]?.string, let u = URL(string: homepage) {
            return u
        }
        return knownHomepage(for: key).flatMap(URL.init(string:))
    }

    private static func knownHomepage(for key: String) -> String? {
        switch key.lowercased() {
        case "danbooru": return "https://danbooru.donmai.us"
        case "gelbooru": return "https://gelbooru.com"
        case "yandere": return "https://yande.re"
        case "nhentai": return "https://nhentai.net"
        case "ehentai": return "https://e-hentai.org"
        case "wnacg": return "https://www.wnacg.com"
        case "hanime1": return "https://hanime1.me"
        case "jasmr": return "https://www.jasmr.net"
        case "book18": return "https://www.book18.org"
        case "literotica": return "https://www.literotica.com"
        case "cosplaytele": return "https://cosplaytele.com"
        case "pornpics": return "https://www.pornpics.com"
        default: return nil
        }
    }

    // MARK: - Catalog Browse & Search

    static func fetchCatalogPage(
        upstreamID: String,
        config: JSONValue,
        sort: SourceBrowseSort,
        page: Int,
        query: String? = nil,
        genre: SourceGenre? = nil
    ) async -> CatalogPageResult {
        let key = config["key"]?.string ?? ""
        let scriptURL = config["scriptURL"]?.string ?? defaultScriptURL(for: key)
        let siteName = config["name"]?.string ?? key
        let kind = resolvedMediaKind(for: config)
        let categoryHint = config["category"]?.string
        guard !key.isEmpty else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Thiếu key nguồn Hentai-Park")
        }

        let effectiveQuery = [query, genre?.name]
            .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")

        // 1) Fast Native Swift Flagship Paths (Zero-WebKit latency for Danbooru, Yande.re, nHentai!)
        if let nativePage = await tryFastNativeBrowse(
            key: key,
            siteName: siteName,
            scriptURL: scriptURL,
            upstreamID: upstreamID,
            page: page,
            query: effectiveQuery
        ) {
            return nativePage
        }

        // 2) Universal ParkJS apiVersion: 2 Execution for ALL 85 Hentai-Park plugins!
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: key, scriptURL: scriptURL)
        registerImageHeaders(from: manifest, sourceKey: key)

        let rawResponse: [String: Any]?
        if !effectiveQuery.isEmpty {
            rawResponse = await host.invoke(
                key: key,
                scriptURL: scriptURL,
                path: "search",
                args: [["keyword": effectiveQuery, "page": max(1, page), "filters": [:]]]
            )
        } else {
            let feedKey = pickFeedKey(from: manifest, sort: sort)
            rawResponse = await host.invoke(
                key: key,
                scriptURL: scriptURL,
                path: "feed",
                args: [feedKey, ["page": max(1, page)]]
            )
        }

        guard let resp = rawResponse else {
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: "Không tải được nguồn \(siteName)")
        }
        guard (resp["ok"] as? Bool) == true,
              let value = resp["value"] as? [String: Any],
              let rawItems = value["items"] as? [[String: Any]] else {
            let errObj = resp["error"] as? [String: Any]
            let errMsg = (errObj?["message"] as? String) ?? "Nguồn \(siteName) tạm không phản hồi"
            return CatalogPageResult(items: [], hasNextPage: false, nextPage: page, error: errMsg)
        }

        let mapped = rawItems.compactMap { entry -> CatalogItem? in
            mapWorkItem(
                entry,
                sourceKey: key,
                siteName: siteName,
                scriptURL: scriptURL,
                upstreamID: upstreamID,
                defaultKind: kind,
                category: categoryHint
            )
        }
        let hasMore = (value["hasNext"] as? Bool)
            ?? (value["hasMore"] as? Bool)
            ?? (mapped.count >= 12)
        return CatalogPageResult(items: mapped, hasNextPage: hasMore, nextPage: page + 1, error: nil)
    }

    static func search(
        upstreamID: String,
        config: JSONValue,
        query: String,
        page: Int = 1
    ) async -> (items: [CatalogItem], error: String?) {
        let res = await fetchCatalogPage(upstreamID: upstreamID, config: config, sort: .popular, page: page, query: query)
        return (res.items, res.error)
    }

    // MARK: - Detail Hydration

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

        guard let resp = await host.invoke(key: key, scriptURL: scriptURL, path: "detail", args: [workID]),
              (resp["ok"] as? Bool) == true,
              let val = resp["value"] as? [String: Any] else {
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

        let kind = work.kind
        let rawChapters = (val["chapters"] as? [[String: Any]])
            ?? (val["episodes"] as? [[String: Any]])
            ?? (val["tracks"] as? [[String: Any]])
            ?? []

        var episodes: [CatalogItem] = []
        if !rawChapters.isEmpty {
            for (idx, ch) in rawChapters.enumerated() {
                let chID = stringVal(ch["id"]) ?? "\(idx + 1)"
                let chTitle = (ch["title"] as? String) ?? (ch["name"] as? String) ?? "Phần \(idx + 1)"
                let directMedia = (ch["url"] as? String) ?? (ch["mediaUrl"] as? String) ?? (ch["streamUrl"] as? String)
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
                    streamURL: (kind == .cinema || kind == .music) ? directMedia : nil,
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
        } else {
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

    static func fetchComicPages(chapSchemeURL: String) async -> [String] {
        guard let parsed = parseScheme(chapSchemeURL), parsed.kind == "chap" else { return [] }
        let key = parsed.sourceKey
        let workID = parsed.workID
        let chapterID = parsed.subID
        let scriptURL = parsed.scriptURL

        if let nativePages = await tryFastNativeComicPages(key: key, workID: workID) {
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

        struct RawPageDescriptor: Sendable {
            let index: Int
            let directURL: String?
            let headers: [String: String]?
            let token: String?
        }

        var orderedSlots = Array<String?>(repeating: nil, count: rawPages.count)
        var tokenDescriptors: [RawPageDescriptor] = []
        for (idx, p) in rawPages.enumerated() {
            let direct = ((p["url"] as? String) ?? (p["src"] as? String))?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let direct, !direct.isEmpty {
                registerHeadersIfPresent(p["headers"] as? [String: String] ?? defaultHeaders, forURL: direct)
                orderedSlots[idx] = direct
            } else if let token = p["token"] as? String, !token.isEmpty {
                tokenDescriptors.append(RawPageDescriptor(
                    index: idx,
                    directURL: nil,
                    headers: p["headers"] as? [String: String],
                    token: token
                ))
            }
        }

        if !tokenDescriptors.isEmpty {
            let resolvedTokens: [(Int, String, [String: String]?)] = await withTaskGroup(of: (Int, String, [String: String]?)?.self) { group in
                let maxConcurrent = 6
                var nextPos = 0
                func enqueueNext() {
                    guard nextPos < tokenDescriptors.count else { return }
                    let desc = tokenDescriptors[nextPos]
                    nextPos += 1
                    guard let tok = desc.token else { return }
                    group.addTask {
                        guard !Task.isCancelled else { return nil }
                        if let resolved = await host.resolveImageToken(
                            key: key,
                            scriptURL: scriptURL,
                            workID: workID,
                            chapterID: chapterID,
                            index: desc.index,
                            token: tok
                        ) {
                            return (desc.index, resolved.url, resolved.headers ?? desc.headers)
                        }
                        return nil
                    }
                }
                for _ in 0..<min(maxConcurrent, tokenDescriptors.count) {
                    enqueueNext()
                }
                var collected: [(Int, String, [String: String]?)] = []
                collected.reserveCapacity(tokenDescriptors.count)
                for await item in group {
                    if let item { collected.append(item) }
                    enqueueNext()
                }
                return collected
            }

            for (idx, resolvedURL, hdrs) in resolvedTokens where orderedSlots.indices.contains(idx) {
                registerHeadersIfPresent(hdrs ?? defaultHeaders, forURL: resolvedURL)
                orderedSlots[idx] = resolvedURL
            }
        }

        return orderedSlots.compactMap { $0 }
    }

    static func resolveVideoStream(videoSchemeURL: String) async -> (streamURL: String, mirrors: [String], headers: [String: String])? {
        guard let parsed = parseScheme(videoSchemeURL), parsed.kind == "video" else { return nil }
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: parsed.sourceKey, scriptURL: parsed.scriptURL)
        let defaultHeaders = extractDefaultHeaders(from: manifest)

        guard let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: "videos", args: [parsed.workID, parsed.subID]),
              (resp["ok"] as? Bool) == true else {
            return nil
        }

        let entries: [[String: Any]]
        if let list = resp["value"] as? [[String: Any]] {
            entries = list
        } else if let obj = resp["value"] as? [String: Any], let list = obj["videos"] as? [[String: Any]] {
            entries = list
        } else {
            return nil
        }

        let sorted = entries.sorted { a, b in
            let pA = (a["preferred"] as? Bool) == true ? 1 : 0
            let pB = (b["preferred"] as? Bool) == true ? 1 : 0
            if pA != pB { return pA > pB }
            let qA = (a["quality"] as? Int) ?? 0
            let qB = (b["quality"] as? Int) ?? 0
            return qA > qB
        }

        let candidates: [(url: String, headers: [String: String])] = sorted.compactMap { entry in
            guard let u = (entry["url"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !u.isEmpty else {
                return nil
            }
            return (u, (entry["headers"] as? [String: String]) ?? defaultHeaders)
        }
        guard let firstCand = candidates.first else { return nil }
        let validURLs = candidates.map(\.url)

        for cand in candidates.prefix(5) {
            let otherMirrors = validURLs.filter { $0 != cand.url }
            let lowCand = cand.url.lowercased()
            let isAlreadyDirect = lowCand.contains(".m3u8") || lowCand.contains(".mp4") || lowCand.contains("mime=video")
            if isAlreadyDirect && !LiveMangaSourceEngine.isBlockedSentinelStreamURL(cand.url) {
                registerHeadersIfPresent(cand.headers, forURL: cand.url)
                for m in otherMirrors { registerHeadersIfPresent(defaultHeaders, forURL: m) }
                return (cand.url, otherMirrors, cand.headers)
            }

            // 1) Specialized native embed host extractors (Streamfree, Abyss/Hydrax, StreamVSMov, StreamC, YouTube, OK.ru)
            if let known = await VaxUpstreamEngine.resolveKnownEmbedHostIfMatched(cand.url, headers: cand.headers),
               !known.streamURL.isEmpty,
               !known.prefersWebView,
               !LiveMangaSourceEngine.isBlockedSentinelStreamURL(known.streamURL) {
                var mergedHdrs = cand.headers
                for (k, v) in known.headers where !v.isEmpty { mergedHdrs[k] = v }
                registerHeadersIfPresent(mergedHdrs, forURL: known.streamURL)
                for m in otherMirrors { registerHeadersIfPresent(defaultHeaders, forURL: m) }
                return (known.streamURL, otherMirrors, mergedHdrs)
            }

            // 2) Universal native stream decryptor (skip pure MSE-only web embeds)
            if !UniversalNativeStreamDecryptor.isMSEOnlyWebEmbedHost(cand.url),
               let unwrapped = await UniversalNativeStreamDecryptor.shared.unwrapEmbedURL(cand.url, headers: cand.headers),
               !unwrapped.streamURL.isEmpty,
               !LiveMangaSourceEngine.isBlockedSentinelStreamURL(unwrapped.streamURL) {
                var mergedHdrs = cand.headers
                for (k, v) in unwrapped.headers where !v.isEmpty { mergedHdrs[k] = v }
                registerHeadersIfPresent(mergedHdrs, forURL: unwrapped.streamURL)
                for m in otherMirrors { registerHeadersIfPresent(defaultHeaders, forURL: m) }
                return (unwrapped.streamURL, otherMirrors, mergedHdrs)
            }
        }

        registerHeadersIfPresent(firstCand.headers, forURL: firstCand.url)
        for m in validURLs.dropFirst() {
            registerHeadersIfPresent(defaultHeaders, forURL: m)
        }
        return (firstCand.url, Array(validURLs.dropFirst()), firstCand.headers)
    }

    static func resolveAudioStream(audioSchemeURL: String) async -> (streamURL: String, headers: [String: String])? {
        guard let parsed = parseScheme(audioSchemeURL), parsed.kind == "audio" else { return nil }
        let host = await MainActor.run { ParkJSRuntimeHost.shared }
        let manifest = await host.manifest(key: parsed.sourceKey, scriptURL: parsed.scriptURL)
        let defaultHeaders = extractDefaultHeaders(from: manifest)

        for method in ["videos", "audio", "resolveTrack"] {
            if let resp = await host.invoke(key: parsed.sourceKey, scriptURL: parsed.scriptURL, path: method, args: [parsed.workID, parsed.subID]),
               (resp["ok"] as? Bool) == true {
                if let list = resp["value"] as? [[String: Any]],
                   let first = list.first,
                   let urlStr = first["url"] as? String, !urlStr.isEmpty {
                    let hdrs = (first["headers"] as? [String: String]) ?? defaultHeaders
                    registerHeadersIfPresent(hdrs, forURL: urlStr)
                    return (urlStr, hdrs)
                }
                if let obj = resp["value"] as? [String: Any],
                   let urlStr = (obj["url"] as? String) ?? (obj["streamUrl"] as? String), !urlStr.isEmpty {
                    let hdrs = (obj["headers"] as? [String: String]) ?? defaultHeaders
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
        query: String
    ) async -> CatalogPageResult? {
        switch key.lowercased() {
        case "danbooru":
            let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = "https://danbooru.donmai.us/posts.json?limit=24&page=\(max(1, page))" + (enc.isEmpty ? "" : "&tags=\(enc)")
            guard let url = URL(string: urlStr) else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.setValue("Meine/5.22 (iOS)", forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let posts = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
            let items: [CatalogItem] = posts.compactMap { p in
                guard let idNum = p["id"] else { return nil }
                let idStr = "\(idNum)"
                let preview = (p["large_file_url"] as? String) ?? (p["preview_file_url"] as? String) ?? (p["file_url"] as? String)
                let full = (p["file_url"] as? String) ?? preview
                guard let cover = preview, !cover.isEmpty else { return nil }
                let artist = (p["tag_string_artist"] as? String)?.replacingOccurrences(of: "_", with: " ")
                let chars = (p["tag_string_character"] as? String)?.replacingOccurrences(of: "_", with: " ")
                let title = (chars?.isEmpty == false ? chars! : "Danbooru #\(idStr)")
                let tags = ((p["tag_string_general"] as? String) ?? "").split(separator: " ").prefix(8).map(String.init)
                return CatalogItem(
                    id: "\(upstreamID)::danbooru::\(idStr)",
                    title: title,
                    subtitle: siteName,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: cover,
                    author: artist,
                    badge: "DANBOORU",
                    tags: tags,
                    pageURLs: full.map { [$0] } ?? [cover],
                    artist: artist,
                    seriesID: "\(upstreamID)::danbooru::\(idStr)",
                    seriesTitle: title,
                    detailURL: makeDetailScheme(sourceKey: "danbooru", workID: idStr, scriptURL: scriptURL)
                )
            }
            return CatalogPageResult(items: items, hasNextPage: items.count >= 16, nextPage: page + 1, error: nil)

        case "yandere":
            let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = "https://yande.re/post.json?limit=24&page=\(max(1, page))" + (enc.isEmpty ? "" : "&tags=\(enc)")
            guard let url = URL(string: urlStr) else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let posts = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { return nil }
            let items: [CatalogItem] = posts.compactMap { p in
                guard let idNum = p["id"] else { return nil }
                let idStr = "\(idNum)"
                let cover = (p["sample_url"] as? String) ?? (p["preview_url"] as? String) ?? (p["file_url"] as? String)
                let full = (p["file_url"] as? String) ?? cover
                guard let cover, !cover.isEmpty else { return nil }
                let tags = ((p["tags"] as? String) ?? "").split(separator: " ").prefix(8).map(String.init)
                let title = tags.prefix(2).joined(separator: " · ").isEmpty ? "Yande.re #\(idStr)" : tags.prefix(2).joined(separator: " · ")
                let author = p["author"] as? String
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
            let enc = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? ""
            let urlStr = enc.isEmpty
                ? "https://nhentai.net/api/galleries/all?page=\(max(1, page))"
                : "https://nhentai.net/api/galleries/search?query=\(enc)&page=\(max(1, page))"
            guard let url = URL(string: urlStr) else { return nil }
            var req = URLRequest(url: url, timeoutInterval: 10)
            req.setValue(LiveMangaSourceEngine.browserUA, forHTTPHeaderField: "User-Agent")
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let galleries = root["result"] as? [[String: Any]] else { return nil }
            let items: [CatalogItem] = galleries.compactMap { g in
                guard let idNum = g["id"], let mediaID = g["media_id"] else { return nil }
                let idStr = "\(idNum)"
                let titles = g["title"] as? [String: Any] ?? [:]
                let title = (titles["pretty"] as? String) ?? (titles["english"] as? String) ?? (titles["japanese"] as? String) ?? "#\(idStr)"
                let images = g["images"] as? [String: Any] ?? [:]
                let coverObj = images["cover"] as? [String: Any] ?? [:]
                let ext = nhentaiExt(coverObj["t"] as? String)
                let coverURL = "https://t3.nhentai.net/galleries/\(mediaID)/cover.\(ext)"
                let rawTags = g["tags"] as? [[String: Any]] ?? []
                let tags = rawTags.filter { ($0["type"] as? String) == "tag" }.compactMap { $0["name"] as? String }
                let artist = rawTags.first(where: { ($0["type"] as? String) == "artist" })?["name"] as? String
                return CatalogItem(
                    id: "\(upstreamID)::nhentai::\(idStr)",
                    title: title,
                    subtitle: siteName,
                    kind: .manga,
                    symbol: MediaKind.manga.symbol,
                    coverURL: coverURL,
                    author: artist,
                    badge: "NHENTAI",
                    tags: Array(tags.prefix(12)),
                    artist: artist,
                    seriesID: "\(upstreamID)::nhentai::\(idStr)",
                    seriesTitle: title,
                    detailURL: makeDetailScheme(sourceKey: "nhentai", workID: idStr, scriptURL: scriptURL)
                )
            }
            let numPages = (root["num_pages"] as? Int) ?? (page + 1)
            return CatalogPageResult(items: items, hasNextPage: page < numPages, nextPage: page + 1, error: nil)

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

    private static func tryFastNativeComicPages(key: String, workID: String) async -> [String]? {
        guard key.lowercased() == "nhentai",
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
        if sort == .latest {
            if let latest = keys.first(where: { ["latest", "recent", "new", "newest"].contains($0.lowercased()) }) {
                return latest
            }
        } else {
            if let anon = manifest["anonymousDefaultFeed"] as? String, !anon.isEmpty { return anon }
            if let def = manifest["defaultFeed"] as? String, !def.isEmpty { return def }
            if let pop = keys.first(where: { ["popular", "hot", "trending", "ranking", "recommend"].contains($0.lowercased()) }) {
                return pop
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

        return CatalogItem(
            id: "\(upstreamID)::\(sourceKey)::\(workID)",
            title: title,
            subtitle: subtitle,
            kind: defaultKind,
            symbol: defaultKind.symbol,
            coverURL: cover,
            author: artist,
            badge: isLive ? "LIVE" : siteName.uppercased(),
            tags: tags,
            duration: duration,
            artist: artist,
            seriesID: "\(upstreamID)::\(sourceKey)::\(workID)",
            seriesTitle: title,
            detailURL: makeDetailScheme(sourceKey: sourceKey, workID: workID, scriptURL: scriptURL)
        )
    }

    @discardableResult
    private static func registerImageHeaders(from manifest: [String: Any]?, sourceKey: String) -> [String: String] {
        let headers = extractDefaultHeaders(from: manifest)
        guard !headers.isEmpty else { return [:] }
        if let domains = manifest?["domains"] as? [String] {
            for d in domains where !d.isEmpty {
                CloudHTTPAuthRegistry.shared.register(host: d, headers: headers)
            }
        }
        if let homepage = manifest?["homepage"] as? String, let host = URL(string: homepage)?.host {
            CloudHTTPAuthRegistry.shared.register(host: host, headers: headers)
        }
        return headers
    }

    private static func extractDefaultHeaders(from manifest: [String: Any]?) -> [String: String] {
        var hdrs = (manifest?["imageHeaders"] as? [String: String]) ?? [:]
        if hdrs["User-Agent"] == nil {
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
}

