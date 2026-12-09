import CommonCrypto
import CoreGraphics
import CryptoKit
import Foundation
import Security

enum KeychainAccessibility {
    case whenUnlockedThisDeviceOnly
    case afterFirstUnlockThisDeviceOnly

    var secAttrValue: CFString {
        switch self {
        case .whenUnlockedThisDeviceOnly:
            return kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        case .afterFirstUnlockThisDeviceOnly:
            return kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        }
    }
}

enum KeychainStore {
    @discardableResult
    static func set(
        _ data: Data,
        account: String,
        accessibility: KeychainAccessibility = .afterFirstUnlockThisDeviceOnly
    ) -> OSStatus {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.meine.ios",
            kSecAttrAccount as String: account
        ]
        let attrsToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: accessibility.secAttrValue
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attrsToUpdate as CFDictionary)
        if updateStatus == errSecSuccess { return errSecSuccess }
        if updateStatus == errSecInteractionNotAllowed { return updateStatus }
        if updateStatus != errSecItemNotFound {
            SecItemDelete(baseQuery as CFDictionary)
        }
        var next = baseQuery
        next[kSecValueData as String] = data
        next[kSecAttrAccessible as String] = accessibility.secAttrValue
        return SecItemAdd(next as CFDictionary, nil)
    }

    static func getStatus(account: String) -> (data: Data?, status: OSStatus) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.meine.ios",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return (nil, status) }
        return (item as? Data, status)
    }

    static func get(account: String) -> Data? {
        getStatus(account: account).data
    }

    static func remove(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.meine.ios",
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }
}

struct PasswordHash: Codable, Equatable, Sendable {
    var salt: Data
    var hash: Data
    var iterations: Int
}

enum SourcePasswordHasher {
    static let iterations = 310_000

    static func make(password: String, salt: Data = randomSalt()) -> PasswordHash {
        let hash = pbkdf2(password: password, salt: salt, iterations: iterations)
        return PasswordHash(salt: salt, hash: hash, iterations: iterations)
    }

    static func verify(password: String, stored: PasswordHash) -> Bool {
        guard stored.iterations >= 1_000, !stored.salt.isEmpty, !stored.hash.isEmpty else { return false }
        let hash = pbkdf2(password: password, salt: stored.salt, iterations: stored.iterations)
        return constantTimeEqual(hash, stored.hash)
    }

    static func constantTimeEqual(_ lhs: Data, _ rhs: Data) -> Bool {
        guard lhs.count == rhs.count, !lhs.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<lhs.count {
            diff |= lhs[lhs.startIndex + i] ^ rhs[rhs.startIndex + i]
        }
        return diff == 0
    }

    static func randomSalt(count: Int = 16) -> Data {
        let safeCount = max(16, count)
        var bytes = [UInt8](repeating: 0, count: safeCount)
        if SecRandomCopyBytes(kSecRandomDefault, safeCount, &bytes) == errSecSuccess {
            return Data(bytes)
        }
        // Cryptographically strong CryptoKit CSPRNG fallback if SecRandomCopyBytes ever fails
        var fallback = Data()
        fallback.reserveCapacity(safeCount)
        while fallback.count < safeCount {
            let chunk = SymmetricKey(size: .bits256).withUnsafeBytes { Data($0) }
            fallback.append(chunk)
        }
        return Data(fallback.prefix(safeCount))
    }

    static func pbkdf2(password: String, salt: Data, iterations: Int, keyByteCount: Int = 32) -> Data {
        let safeIterations = max(1, min(iterations, 5_000_000))
        let safeKeyLen = max(16, min(keyByteCount, 64))
        let passwordData = Data(password.utf8)
        var derived = [UInt8](repeating: 0, count: safeKeyLen)
        let status: Int32
        if !salt.isEmpty {
            status = salt.withUnsafeBytes { saltBytes in
                passwordData.withUnsafeBytes { passwordBytes in
                    CCKeyDerivationPBKDF(
                        CCPBKDFAlgorithm(kCCPBKDF2),
                        passwordBytes.bindMemory(to: Int8.self).baseAddress,
                        passwordData.count,
                        saltBytes.bindMemory(to: UInt8.self).baseAddress,
                        salt.count,
                        CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                        UInt32(safeIterations),
                        &derived,
                        derived.count
                    )
                }
            }
        } else {
            status = Int32(kCCParamError)
        }
        if status == kCCSuccess {
            return Data(derived)
        }
        return pbkdf2HMACSHA256Fallback(
            passwordData: passwordData,
            salt: salt,
            iterations: safeIterations,
            keyByteCount: safeKeyLen
        )
    }

    /// Pure CryptoKit RFC 2898 PBKDF2-HMAC-SHA256 fallback (cryptographically equivalent to CommonCrypto).
    private static func pbkdf2HMACSHA256Fallback(
        passwordData: Data,
        salt: Data,
        iterations: Int,
        keyByteCount: Int
    ) -> Data {
        let key = SymmetricKey(data: passwordData)
        let blockCount = (keyByteCount + 31) / 32
        var result = Data()
        result.reserveCapacity(blockCount * 32)
        for blockIndex in 1...max(1, blockCount) {
            var saltPlusIdx = salt
            var beIdx = UInt32(blockIndex).bigEndian
            withUnsafeBytes(of: &beIdx) { saltPlusIdx.append(contentsOf: $0) }
            var u = Data(HMAC<SHA256>.authenticationCode(for: saltPlusIdx, using: key))
            var t = u
            if iterations > 1 {
                for _ in 1..<iterations {
                    u = Data(HMAC<SHA256>.authenticationCode(for: u, using: key))
                    for i in 0..<t.count {
                        t[i] ^= u[i]
                    }
                }
            }
            result.append(t)
        }
        return Data(result.prefix(keyByteCount))
    }
}

enum StableHash {
    private static let hexDigits: [UInt8] = Array("0123456789abcdef".utf8)

    /// Deterministic SHA-256 hex digest (safe for persistent disk cache filenames across launches, unlike Swift's per-process randomized `String.hashValue`).
    static func sha256Hex(of input: String) -> String {
        sha256Hex(of: Data(input.utf8))
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        var bytes = [UInt8]()
        bytes.reserveCapacity(64)
        for byte in digest {
            bytes.append(hexDigits[Int(byte >> 4)])
            bytes.append(hexDigits[Int(byte & 0x0F)])
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}

/// Concurrent, actor-free disk cache for pre-downsampled cover thumbnails (`Caches/MeineThumbs/`).
/// Eliminates single-actor disk serialization and multi-MB re-downsampling on cold launches.
enum ThumbnailDiskCache {
    static let root: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineThumbs", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func bucketSize(for maxPixelSize: CGFloat) -> Int {
        if maxPixelSize <= 180 { return 160 }
        if maxPixelSize <= 420 { return 384 }
        return 720
    }

    static func fileURL(for urlString: String, bucket: Int) -> URL {
        let hash = StableHash.sha256Hex(of: urlString)
        return root.appendingPathComponent("\(hash)_\(bucket).jpg")
    }

    static func read(urlString: String, bucket: Int) -> Data? {
        try? Data(contentsOf: fileURL(for: urlString, bucket: bucket), options: .mappedIfSafe)
    }

    static func write(_ data: Data, urlString: String, bucket: Int) {
        let url = fileURL(for: urlString, bucket: bucket)
        try? data.write(to: url, options: .atomic)
    }

    static func usageBytes() -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total = 0
        for u in files {
            total += (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    static func clearAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    static func trimIfNeeded(maxBytes: Int = 180 * 1024 * 1024) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }
        var total = 0
        var meta: [(URL, Int, Date)] = []
        meta.reserveCapacity(files.count)
        for u in files {
            let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = rv?.fileSize ?? 0
            let dt = rv?.contentModificationDate ?? .distantPast
            total += sz
            meta.append((u, sz, dt))
        }
        guard total > maxBytes else { return }
        for (u, sz, _) in meta.sorted(by: { $0.2 < $1.2 }) {
            guard total > maxBytes else { break }
            try? FileManager.default.removeItem(at: u)
            total = max(0, total - sz)
        }
    }
}

/// Concurrent, actor-free disk cache dedicated to Manga pages (`Caches/MeineMangaPages/`).
/// Eliminates `LRUDiskCache` actor contention and duplicate `URLCache` SQLite writes during fast Webtoon scrolling.
enum MangaPageDiskCache {
    static let root: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineMangaPages", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func fileURL(for urlString: String) -> URL {
        let hash = StableHash.sha256Hex(of: urlString)
        return root.appendingPathComponent("\(hash).img")
    }

    static func exists(for urlString: String) -> Bool {
        FileManager.default.fileExists(atPath: fileURL(for: urlString).path)
    }

    static func read(for urlString: String) -> Data? {
        try? Data(contentsOf: fileURL(for: urlString), options: .mappedIfSafe)
    }

    static func isValidImageData(_ data: Data, contentType: String? = nil) -> Bool {
        guard data.count >= 64 else { return false }
        if let ct = contentType?.lowercased(), !ct.isEmpty {
            if ct.contains("text/html") || ct.contains("text/plain")
                || ct.contains("application/json") || ct.contains("application/xml") {
                return false
            }
        }
        let head = String(decoding: data.prefix(64), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if head.hasPrefix("<html") || head.hasPrefix("<!doc") || head.hasPrefix("<?xml")
            || head.hasPrefix("{") || head.hasPrefix("[") {
            return false
        }
        return true
    }

    static func write(_ data: Data, for urlString: String) {
        guard isValidImageData(data) else { return }
        let url = fileURL(for: urlString)
        try? data.write(to: url, options: .atomic)
    }

    static func remove(for urlString: String) {
        try? FileManager.default.removeItem(at: fileURL(for: urlString))
    }

    static func usageBytes() -> Int {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey]
        ) else { return 0 }
        var total = 0
        for u in files {
            total += (try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
        }
        return total
    }

    static func clearAll() {
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for f in files { try? FileManager.default.removeItem(at: f) }
    }

    static func trimIfNeeded(maxBytes: Int = 512 * 1024 * 1024) {
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }
        var total = 0
        var meta: [(URL, Int, Date)] = []
        meta.reserveCapacity(files.count)
        for u in files {
            let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = rv?.fileSize ?? 0
            let dt = rv?.contentModificationDate ?? .distantPast
            total += sz
            meta.append((u, sz, dt))
        }
        guard total > maxBytes else { return }
        for (u, sz, _) in meta.sorted(by: { $0.2 < $1.2 }) {
            guard total > maxBytes else { break }
            try? FileManager.default.removeItem(at: u)
            total = max(0, total - sz)
        }
    }
}

actor LRUDiskCache {
    static let shared: LRUDiskCache = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        return LRUDiskCache(root: caches.appendingPathComponent("MeineLRU", isDirectory: true), quotaBytes: 2 * 1024 * 1024 * 1024)
    }()

    let root: URL
    var quotaBytes: Int
    private var entries: [String: (size: Int, mtime: Date)] = [:]
    private var totalTrackedBytes: Int = 0
    private var hydrated: Bool = false

    init(root: URL, quotaBytes: Int) {
        self.root = root
        self.quotaBytes = quotaBytes
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    private func hydrateIfNeeded() {
        guard !hydrated else { return }
        hydrated = true
        entries.removeAll()
        totalTrackedBytes = 0
        guard let files = try? FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
        ) else { return }
        for url in files {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = values?.fileSize ?? 0
            let mtime = values?.contentModificationDate ?? .distantPast
            entries[url.lastPathComponent] = (size, mtime)
            totalTrackedBytes += size
        }
    }

    func setQuota(gigabytes: Double, enforceImmediately: Bool = false) {
        quotaBytes = max(64 * 1024 * 1024, Int(gigabytes * 1024 * 1024 * 1024))
        if enforceImmediately || hydrated {
            try? enforceQuota()
        }
    }

    func put(key: String, data: Data) throws {
        hydrateIfNeeded()
        let url = fileURL(key)
        try data.write(to: url, options: .atomic)
        let name = url.lastPathComponent
        if let old = entries[name] {
            totalTrackedBytes = max(0, totalTrackedBytes - old.size)
        }
        entries[name] = (data.count, Date())
        totalTrackedBytes += data.count
        if totalTrackedBytes > quotaBytes {
            try enforceQuota()
        }
    }

    func get(key: String) -> Data? {
        let url = fileURL(key)
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        if hydrated {
            let name = url.lastPathComponent
            let size = entries[name]?.size ?? data.count
            entries[name] = (size, Date())
        }
        return data
    }

    func usageBytes() -> Int {
        hydrateIfNeeded()
        return totalTrackedBytes
    }

    func clearAll() {
        ThumbnailDiskCache.clearAll()
        MangaPageDiskCache.clearAll()
        guard let files = try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil) else { return }
        for file in files {
            try? FileManager.default.removeItem(at: file)
        }
        entries.removeAll()
        totalTrackedBytes = 0
        hydrated = true
    }

    func enforceQuota() throws {
        hydrateIfNeeded()
        guard totalTrackedBytes > quotaBytes else { return }
        let sorted = entries.sorted { $0.value.mtime < $1.value.mtime }
        for (name, meta) in sorted {
            guard totalTrackedBytes > quotaBytes else { break }
            let url = root.appendingPathComponent(name)
            try? FileManager.default.removeItem(at: url)
            entries.removeValue(forKey: name)
            totalTrackedBytes = max(0, totalTrackedBytes - meta.size)
        }
    }

    private func fileURL(_ key: String) -> URL {
        let safe = key.replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: ":", with: "_")
        return root.appendingPathComponent(safe)
    }
}

enum VaultCrypto {
    static let privateVaultAAD = Data("meine.private.vault.v2".utf8)

    static func seal(plaintext: Data, key: SymmetricKey, authenticating aad: Data? = nil) throws -> Data {
        let box: AES.GCM.SealedBox
        if let aad {
            box = try AES.GCM.seal(plaintext, using: key, authenticating: aad)
        } else {
            box = try AES.GCM.seal(plaintext, using: key)
        }
        guard let combined = box.combined else { throw MeineError.transport("seal") }
        return combined
    }

    static func open(combined: Data, key: SymmetricKey, authenticating aad: Data? = nil) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: combined)
        if let aad {
            return try AES.GCM.open(box, using: key, authenticating: aad)
        }
        return try AES.GCM.open(box, using: key)
    }

    static func key(from pin: String, salt: Data, iterations: Int = 50_000) -> SymmetricKey {
        let hash = SourcePasswordHasher.pbkdf2(password: pin, salt: salt, iterations: iterations)
        return SymmetricKey(data: hash)
    }

    /// Generates or retrieves a persistent device-bound AES-256 key in Keychain for Private Vault encryption.
    /// Never overwrites an existing key when Keychain returns a transient lock error (e.g. `errSecInteractionNotAllowed`).
    static func devicePrivateVaultKey() throws -> SymmetricKey {
        let account = "vault.private.aes256"
        let lookup = KeychainStore.getStatus(account: account)
        if lookup.status == errSecSuccess, let existing = lookup.data, existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        if lookup.status != errSecItemNotFound {
            throw MeineError.locked
        }
        let fresh = SymmetricKey(size: .bits256)
        let raw = fresh.withUnsafeBytes { Data($0) }
        let saveStatus = KeychainStore.set(raw, account: account, accessibility: .whenUnlockedThisDeviceOnly)
        guard saveStatus == errSecSuccess else {
            throw MeineError.transport("keychain:\(saveStatus)")
        }
        return fresh
    }
}

struct MeineBackupPayload: Codable, Equatable {
    var schema: String
    var sources: [SourceManifest]
    var progress: [ProgressSnapshot]
    var contexts: [StoryAIContext]
    var themeHex: String
    var saturation: Double
    var brightness: Double
    var includeSecrets: Bool
    var apiKeyNote: String
    var vault: [VaultRecord]?
    var collections: [VaultCollection]?
    var phoneticRules: [PhoneticRule]?
    var aiProviderSecrets: [String: AIProviderSecret]?
    var cloudSecrets: [String: CloudAuthCredentials]?
    var linkedStorageProfiles: [LinkedStorageProfile]?
    var linkedStorageSecrets: [String: LinkedStorageSecret]?
    var activeLinkedStorageID: String?
    var themeSnapshot: ThemeBackupSnapshot?

    init(
        schema: String,
        sources: [SourceManifest],
        progress: [ProgressSnapshot],
        contexts: [StoryAIContext],
        themeHex: String,
        saturation: Double,
        brightness: Double,
        includeSecrets: Bool,
        apiKeyNote: String,
        vault: [VaultRecord]? = nil,
        collections: [VaultCollection]? = nil,
        phoneticRules: [PhoneticRule]? = nil,
        aiProviderSecrets: [String: AIProviderSecret]? = nil,
        cloudSecrets: [String: CloudAuthCredentials]? = nil,
        linkedStorageProfiles: [LinkedStorageProfile]? = nil,
        linkedStorageSecrets: [String: LinkedStorageSecret]? = nil,
        activeLinkedStorageID: String? = nil,
        themeSnapshot: ThemeBackupSnapshot? = nil
    ) {
        self.schema = schema
        self.sources = sources
        self.progress = progress
        self.contexts = contexts
        self.themeHex = themeHex
        self.saturation = saturation
        self.brightness = brightness
        self.includeSecrets = includeSecrets
        self.apiKeyNote = apiKeyNote
        self.vault = vault
        self.collections = collections
        self.phoneticRules = phoneticRules
        self.aiProviderSecrets = aiProviderSecrets
        self.cloudSecrets = cloudSecrets
        self.linkedStorageProfiles = linkedStorageProfiles
        self.linkedStorageSecrets = linkedStorageSecrets
        self.activeLinkedStorageID = activeLinkedStorageID
        self.themeSnapshot = themeSnapshot
    }
}

enum BackupCodec {
    static let schema = "meine.backup.v3"
    static let v2Iterations: Int = 600_000
    private static let magicV1 = Data("MEINE1".utf8)
    private static let magicV2 = Data("MEINE2".utf8)

    static func export(payload: MeineBackupPayload, pin: String) throws -> Data {
        let json = try JSONEncoder().encode(payload)
        let salt = SourcePasswordHasher.randomSalt(count: 32)
        var header = Data()
        header.reserveCapacity(42)
        header.append(magicV2)
        var beIterations = UInt32(v2Iterations).bigEndian
        withUnsafeBytes(of: &beIterations) { header.append(contentsOf: $0) }
        header.append(salt)

        let key = VaultCrypto.key(from: pin, salt: salt, iterations: v2Iterations)
        let sealed = try VaultCrypto.seal(plaintext: json, key: key, authenticating: header)
        var out = header
        out.append(sealed)
        return out
    }

    static func restore(data: Data, pin: String) throws -> MeineBackupPayload {
        guard data.count > 6 else { throw MeineError.invalidSource }
        let magic = data.prefix(6)
        if magic == magicV2 {
            // [6B "MEINE2"][4B BE iterations][32B salt][AES-GCM combined]
            guard data.count > 42 + 28 else { throw MeineError.invalidSource }
            let s = data.startIndex
            let header = data.subdata(in: s..<(s + 42))
            let rawIter: UInt32 = (UInt32(data[s + 6]) << 24)
                | (UInt32(data[s + 7]) << 16)
                | (UInt32(data[s + 8]) << 8)
                | UInt32(data[s + 9])
            let iterations = Int(rawIter)
            guard iterations >= 10_000 && iterations <= 5_000_000 else {
                throw MeineError.invalidSource
            }
            let salt = data.subdata(in: (s + 10)..<(s + 42))
            let sealed = data.subdata(in: (s + 42)..<data.endIndex)
            let key = VaultCrypto.key(from: pin, salt: salt, iterations: iterations)
            let json = try VaultCrypto.open(combined: sealed, key: key, authenticating: header)
            return try JSONDecoder().decode(MeineBackupPayload.self, from: json)
        }
        if magic == magicV1 {
            guard data.count > 6 + 16 + 28 else { throw MeineError.invalidSource }
            let salt = data.subdata(in: 6..<22)
            let sealed = data.subdata(in: 22..<data.count)
            let key = VaultCrypto.key(from: pin, salt: salt, iterations: 50_000)
            let json = try VaultCrypto.open(combined: sealed, key: key)
            return try JSONDecoder().decode(MeineBackupPayload.self, from: json)
        }
        throw MeineError.invalidSource
    }
}
