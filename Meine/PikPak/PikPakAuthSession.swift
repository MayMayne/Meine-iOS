import Foundation
import Security
import WebKit

/// Persistent PikPak session state stored exclusively in iOS Keychain + dedicated `WKWebsiteDataStore`.
/// Never forges CAPTCHA tokens or bypasses PikPak anti-bot gates: all authentication and verification challenges
/// are completed transparently by the human user inside `PikPakSignInSheet` / `PikPakVerificationSheet`.
struct PikPakStoredSession: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String
    var tokenType: String
    var userID: String
    var emailOrLabel: String
    var deviceID: String
    var clientID: String
    var clientVersion: String
    var packageName: String
    var captchaToken: String?
    var captchaTokenExpiresAt: Date?
    var accessTokenExpiresAt: Date?
    var updatedAt: Date

    var authorizationHeader: String {
        let prefix = tokenType.isEmpty ? "Bearer" : tokenType
        return "\(prefix) \(accessToken)"
    }

    var isAccessTokenFresh: Bool {
        guard !accessToken.isEmpty else { return false }
        guard let exp = accessTokenExpiresAt else { return true }
        return exp.timeIntervalSinceNow > 120
    }

    var isCaptchaTokenFresh: Bool {
        guard let tok = captchaToken, !tok.isEmpty else { return false }
        guard let exp = captchaTokenExpiresAt else { return true }
        return exp.timeIntervalSinceNow > 30
    }
}

/// Manages PikPak credentials in Keychain and coordinates a dedicated persistent `WKWebsiteDataStore`
/// so session cookies, `localStorage`, `X-Device-Id`, and human-verified `X-Captcha-Token` stay synchronized.
final class PikPakAuthSession: @unchecked Sendable {
    static let shared = PikPakAuthSession()

    /// Deterministic persistent WKWebsiteDataStore identifier dedicated exclusively to PikPak web login/verification.
    static let webDataStoreUUID = UUID(uuidString: "7B1E4C9A-62F4-4F21-9A3E-51C8E09B32F1")!

    private static let keychainService = "app.meine.pikpak.session.v1"
    private static let keychainAccount = "primary"
    private static let deviceKeychainAccount = "device_id"

    private let lock = NSLock()
    private var cachedSession: PikPakStoredSession?
    private var loaded = false

    private init() {}

    @MainActor
    func persistentWebDataStore() -> WKWebsiteDataStore {
        if #available(iOS 17.0, *) {
            return WKWebsiteDataStore(forIdentifier: Self.webDataStoreUUID)
        }
        return .default()
    }

    var hasSignedInSession: Bool {
        guard let s = currentSession() else { return false }
        return !s.accessToken.isEmpty || !s.refreshToken.isEmpty
    }

    var accountDisplayLabel: String {
        guard let s = currentSession() else { return "Chưa đăng nhập" }
        if !s.emailOrLabel.isEmpty { return s.emailOrLabel }
        if !s.userID.isEmpty { return "PikPak (\(s.userID.prefix(8)))" }
        return "Tài khoản PikPak"
    }

    func stableDeviceID() -> String {
        lock.lock()
        if let s = cachedSession, !s.deviceID.isEmpty {
            let id = s.deviceID
            lock.unlock()
            return id
        }
        lock.unlock()

        if let existing = readKeychainString(account: Self.deviceKeychainAccount), !existing.isEmpty {
            return existing
        }
        let generated = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        writeKeychainString(generated, account: Self.deviceKeychainAccount)
        return generated
    }

    func currentSession() -> PikPakStoredSession? {
        lock.lock()
        if loaded {
            let s = cachedSession
            lock.unlock()
            return s
        }
        lock.unlock()

        let diskSession: PikPakStoredSession?
        if let raw = readKeychainData(account: Self.keychainAccount) {
            diskSession = try? JSONDecoder().decode(PikPakStoredSession.self, from: raw)
        } else {
            diskSession = nil
        }

        lock.lock()
        cachedSession = diskSession
        loaded = true
        lock.unlock()
        return diskSession
    }

    func saveSession(_ session: PikPakStoredSession) {
        var normalized = session
        if normalized.deviceID.isEmpty {
            normalized.deviceID = stableDeviceID()
        } else {
            writeKeychainString(normalized.deviceID, account: Self.deviceKeychainAccount)
        }
        normalized.updatedAt = Date()
        if let data = try? JSONEncoder().encode(normalized) {
            writeKeychainData(data, account: Self.keychainAccount)
        }
        lock.lock()
        cachedSession = normalized
        loaded = true
        lock.unlock()
    }

    func updateTokens(
        accessToken: String? = nil,
        refreshToken: String? = nil,
        expiresInSeconds: TimeInterval? = nil,
        captchaToken: String? = nil,
        captchaExpiresInSeconds: TimeInterval? = nil,
        deviceID: String? = nil,
        clientID: String? = nil,
        clientVersion: String? = nil,
        emailOrLabel: String? = nil,
        userID: String? = nil
    ) {
        var cur = currentSession() ?? PikPakStoredSession(
            accessToken: "",
            refreshToken: "",
            tokenType: "Bearer",
            userID: "",
            emailOrLabel: "",
            deviceID: stableDeviceID(),
            clientID: "YUMx5nI8ZU8Ap8pm",
            clientVersion: "1.47.1",
            packageName: "mypikpak.com",
            captchaToken: nil,
            captchaTokenExpiresAt: nil,
            accessTokenExpiresAt: nil,
            updatedAt: Date()
        )
        if let a = accessToken, !a.isEmpty { cur.accessToken = a }
        if let r = refreshToken, !r.isEmpty { cur.refreshToken = r }
        if let exp = expiresInSeconds, exp > 0 {
            cur.accessTokenExpiresAt = Date().addingTimeInterval(exp)
        }
        if let c = captchaToken, !c.isEmpty {
            cur.captchaToken = c
            cur.captchaTokenExpiresAt = Date().addingTimeInterval(captchaExpiresInSeconds ?? 240)
        }
        if let d = deviceID, !d.isEmpty { cur.deviceID = d }
        if let cid = clientID, !cid.isEmpty { cur.clientID = cid }
        if let cv = clientVersion, !cv.isEmpty { cur.clientVersion = cv }
        if let label = emailOrLabel, !label.isEmpty { cur.emailOrLabel = label }
        if let uid = userID, !uid.isEmpty { cur.userID = uid }
        saveSession(cur)
    }

    func clearCaptchaToken() {
        guard var cur = currentSession() else { return }
        cur.captchaToken = nil
        cur.captchaTokenExpiresAt = nil
        saveSession(cur)
    }

    func signOut() {
        deleteKeychainItem(account: Self.keychainAccount)
        lock.lock()
        cachedSession = nil
        loaded = true
        lock.unlock()
        Task { @MainActor in
            let store = persistentWebDataStore()
            let types = WKWebsiteDataStore.allWebsiteDataTypes()
            let records = await store.dataRecords(ofTypes: types)
            if !records.isEmpty {
                await store.removeData(ofTypes: types, for: records)
            }
        }
    }

    // MARK: - Keychain Helpers

    private func readKeychainData(account: String) -> Data? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess else { return nil }
        return result as? Data
    }

    private func writeKeychainData(_ data: Data, account: String) {
        let base: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: account
        ]
        let attrs: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        ]
        let status = SecItemUpdate(base as CFDictionary, attrs as CFDictionary)
        if status == errSecItemNotFound {
            var add = base
            for (k, v) in attrs { add[k] = v }
            _ = SecItemAdd(add as CFDictionary, nil)
        }
    }

    private func deleteKeychainItem(account: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: Self.keychainService,
            kSecAttrAccount as String: account
        ]
        SecItemDelete(query as CFDictionary)
    }

    private func readKeychainString(account: String) -> String? {
        guard let d = readKeychainData(account: account) else { return nil }
        return String(data: d, encoding: .utf8)
    }

    private func writeKeychainString(_ s: String, account: String) {
        if let d = s.data(using: .utf8) {
            writeKeychainData(d, account: account)
        }
    }
}
