import CommonCrypto
import CoreGraphics
import CryptoKit
import Foundation
import Security

enum KeychainStore {
    static func set(_ data: Data, account: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.meine.ios",
            kSecAttrAccount as String: account
        ]
        let attrsToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let updateStatus = SecItemUpdate(baseQuery as CFDictionary, attrsToUpdate as CFDictionary)
        if updateStatus == errSecSuccess { return }
        if updateStatus != errSecItemNotFound {
            SecItemDelete(baseQuery as CFDictionary)
        }
        var next = baseQuery
        next[kSecValueData as String] = data
        next[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        SecItemAdd(next as CFDictionary, nil)
    }

    static func get(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: "app.meine.ios",
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess else { return nil }
        return item as? Data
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
    static let iterations = 120_000

    static func make(password: String, salt: Data = randomSalt()) -> PasswordHash {
        let hash = pbkdf2(password: password, salt: salt, iterations: iterations)
        return PasswordHash(salt: salt, hash: hash, iterations: iterations)
    }

    static func verify(password: String, stored: PasswordHash) -> Bool {
        let hash = pbkdf2(password: password, salt: stored.salt, iterations: stored.iterations)
        return hash == stored.hash
    }

    static func randomSalt() -> Data {
        var bytes = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return Data(bytes)
    }

    static func pbkdf2(password: String, salt: Data, iterations: Int) -> Data {
        let passwordData = Data(password.utf8)
        var derived = [UInt8](repeating: 0, count: 32)
        let status = salt.withUnsafeBytes { saltBytes in
            passwordData.withUnsafeBytes { passwordBytes in
                CCKeyDerivationPBKDF(
                    CCPBKDFAlgorithm(kCCPBKDF2),
                    passwordBytes.bindMemory(to: Int8.self).baseAddress,
                    passwordData.count,
                    saltBytes.bindMemory(to: UInt8.self).baseAddress,
                    salt.count,
                    CCPseudoRandomAlgorithm(kCCPRFHmacAlgSHA256),
                    UInt32(iterations),
                    &derived,
                    derived.count
                )
            }
        }
        if status != kCCSuccess {
            var material = Data(password.utf8)
            material.append(salt)
            for _ in 0..<max(1, iterations / 1000) {
                material = Data(SHA256.hash(data: material))
            }
            return material
        }
        return Data(derived)
    }
}

enum StableHash {
    /// Deterministic SHA-256 hex digest (safe for persistent disk cache filenames across launches, unlike Swift's per-process randomized `String.hashValue`).
    static func sha256Hex(of input: String) -> String {
        sha256Hex(of: Data(input.utf8))
    }

    static func sha256Hex(of data: Data) -> String {
        let digest = SHA256.hash(data: data)
        return digest.map { String(format: "%02x", $0) }.joined()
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
        guard let data = try? Data(contentsOf: url) else { return nil }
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
    static func seal(plaintext: Data, key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.seal(plaintext, using: key)
        guard let combined = box.combined else { throw MeineError.transport("seal") }
        return combined
    }

    static func open(combined: Data, key: SymmetricKey) throws -> Data {
        let box = try AES.GCM.SealedBox(combined: combined)
        return try AES.GCM.open(box, using: key)
    }

    static func key(from pin: String, salt: Data) -> SymmetricKey {
        let hash = SourcePasswordHasher.pbkdf2(password: pin, salt: salt, iterations: 50_000)
        return SymmetricKey(data: hash)
    }

    /// Generates or retrieves a persistent device-bound AES-256 key in Keychain for Private Vault encryption.
    static func devicePrivateVaultKey() -> SymmetricKey {
        let account = "vault.private.aes256"
        if let existing = KeychainStore.get(account: account), existing.count == 32 {
            return SymmetricKey(data: existing)
        }
        let fresh = SymmetricKey(size: .bits256)
        let raw = fresh.withUnsafeBytes { Data($0) }
        KeychainStore.set(raw, account: account)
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
        phoneticRules: [PhoneticRule]? = nil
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
    }
}

enum BackupCodec {
    static let schema = "meine.backup.v2"

    static func export(payload: MeineBackupPayload, pin: String) throws -> Data {
        let json = try JSONEncoder().encode(payload)
        let salt = SourcePasswordHasher.randomSalt()
        let key = VaultCrypto.key(from: pin, salt: salt)
        let sealed = try VaultCrypto.seal(plaintext: json, key: key)
        var out = Data("MEINE1".utf8)
        out.append(salt)
        out.append(sealed)
        return out
    }

    static func restore(data: Data, pin: String) throws -> MeineBackupPayload {
        guard data.count > 6 + 16 else { throw MeineError.invalidSource }
        let magic = data.prefix(6)
        guard magic == Data("MEINE1".utf8) else { throw MeineError.invalidSource }
        let salt = data.subdata(in: 6..<22)
        let sealed = data.subdata(in: 22..<data.count)
        let key = VaultCrypto.key(from: pin, salt: salt)
        let json = try VaultCrypto.open(combined: sealed, key: key)
        return try JSONDecoder().decode(MeineBackupPayload.self, from: json)
    }
}
