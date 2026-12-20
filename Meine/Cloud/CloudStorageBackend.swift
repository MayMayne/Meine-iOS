import AuthenticationServices
import CryptoKit
import Foundation
import Security
import UIKit

// MARK: - Unified Cloud Vault Models

struct CloudStorageItem: Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var path: String
    var isFolder: Bool
    var sizeBytes: Int64
    var modifiedAt: Date?
    var mimeType: String?
    var thumbnailURL: String?
    var mediaKind: MediaKind?
    var profileID: String
    var extraID: String?

    var inferredMediaKind: MediaKind? {
        if let mediaKind { return mediaKind }
        if isFolder { return nil }
        return Self.classifyMediaKind(name: name, mimeType: mimeType)
    }

    var isPlayableMedia: Bool { !isFolder && inferredMediaKind != nil }

    static func classifyMediaKind(name: String, mimeType: String?) -> MediaKind? {
        let ext = (name as NSString).pathExtension.lowercased()
        let mime = (mimeType ?? "").lowercased()
        if ["mp4", "mkv", "mov", "m4v", "webm", "avi", "ts", "m3u8", "flv", "wmv"].contains(ext) || mime.hasPrefix("video/") {
            return .cinema
        }
        if ["mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "aiff", "alac"].contains(ext) || mime.hasPrefix("audio/") {
            return .music
        }
        if ["cbz", "cbr", "cb7", "cbt", "zip", "pdf"].contains(ext) {
            return .manga
        }
        if ["epub", "mobi", "azw", "azw3", "kf8", "fb2", "txt", "md", "html", "rtf"].contains(ext) || mime.hasPrefix("text/") {
            return .novel
        }
        return nil
    }
}

struct CloudStorageQuota: Sendable, Equatable {
    var usedBytes: Int64
    var totalBytes: Int64?
    var accountLabel: String?
}

struct CloudStorageStreamTicket: Sendable, Equatable {
    var url: URL
    var headers: [String: String]
    var suggestedFilename: String?
    var expiresAt: Date?
}

// MARK: - Secretless OAuth 2.0 PKCE Helper (Google Drive / OneDrive / Dropbox)

@MainActor
final class CloudOAuthPKCECoordinator: NSObject, ASWebAuthenticationPresentationContextProviding {
    static let shared = CloudOAuthPKCECoordinator()
    private var activeSession: ASWebAuthenticationSession?

    struct OAuthResult: Sendable {
        var accessToken: String
        var refreshToken: String?
        var expiresAt: Date?
        var accountEmail: String?
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        if let keyWindow = scenes.flatMap(\.windows).first(where: \.isKeyWindow) {
            return keyWindow
        }
        if let first = scenes.flatMap(\.windows).first {
            return first
        }
        return ASPresentationAnchor()
    }

    private func makePKCE() -> (verifier: String, challenge: String) {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        let verifier = Data(bytes).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = Data(digest).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        return (verifier, challenge)
    }

    private func runAuthSession(url: URL, callbackScheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { cont in
            let session = ASWebAuthenticationSession(url: url, callbackURLScheme: callbackScheme) { [weak self] callbackURL, error in
                Task { @MainActor in self?.activeSession = nil }
                if let error {
                    cont.resume(throwing: error)
                } else if let callbackURL {
                    cont.resume(returning: callbackURL)
                } else {
                    cont.resume(throwing: LinkedStorageExporter.ExportError.missingCredentials("Người dùng đã huỷ đăng nhập OAuth"))
                }
            }
            session.presentationContextProvider = self
            session.prefersEphemeralWebBrowserSession = false
            self.activeSession = session
            session.start()
        }
    }

    /// Runs interactive PKCE OAuth 2.0 sign-in for Google Drive, OneDrive, or Dropbox using the user's Client ID / App Key.
    func authorize(kind: LinkedStorageTargetKind, clientID: String, includeReadAllGoogleDrive: Bool = true) async throws -> OAuthResult {
        let cleanClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanClientID.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Nhập Client ID / App Key")
        }
        let pkce = makePKCE()
        let state = UUID().uuidString.replacingOccurrences(of: "-", with: "")

        let authURL: URL
        let callbackScheme: String
        let redirectURI: String
        let tokenEndpoint: URL

        switch kind {
        case .googleDrive:
            // Google iOS OAuth Client ID reversed scheme: com.googleusercontent.apps.<prefix>:/oauth2redirect
            let prefix = cleanClientID.components(separatedBy: ".apps.googleusercontent.com").first ?? cleanClientID
            callbackScheme = "com.googleusercontent.apps.\(prefix)"
            redirectURI = "\(callbackScheme):/oauth2redirect"
            let scopes = includeReadAllGoogleDrive
                ? "https://www.googleapis.com/auth/drive.file https://www.googleapis.com/auth/drive.readonly email"
                : "https://www.googleapis.com/auth/drive.file email"
            guard var comps = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("Google OAuth")
            }
            comps.queryItems = [
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: scopes),
                URLQueryItem(name: "code_challenge", value: pkce.challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "access_type", value: "offline"),
                URLQueryItem(name: "prompt", value: "consent"),
                URLQueryItem(name: "state", value: state)
            ]
            guard let builtAuth = comps.url,
                  let builtToken = URL(string: "https://oauth2.googleapis.com/token") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("Google OAuth")
            }
            authURL = builtAuth
            tokenEndpoint = builtToken

        case .oneDrive:
            callbackScheme = "meine"
            redirectURI = "meine://oauth/callback"
            guard var comps = URLComponents(string: "https://login.microsoftonline.com/common/oauth2/v2.0/authorize") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("OneDrive OAuth")
            }
            comps.queryItems = [
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "scope", value: "Files.ReadWrite offline_access User.Read"),
                URLQueryItem(name: "code_challenge", value: pkce.challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state)
            ]
            guard let builtAuth = comps.url,
                  let builtToken = URL(string: "https://login.microsoftonline.com/common/oauth2/v2.0/token") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("OneDrive OAuth")
            }
            authURL = builtAuth
            tokenEndpoint = builtToken

        case .dropbox:
            callbackScheme = "meine"
            redirectURI = "meine://oauth/callback"
            guard var comps = URLComponents(string: "https://www.dropbox.com/oauth2/authorize") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("Dropbox OAuth")
            }
            comps.queryItems = [
                URLQueryItem(name: "client_id", value: cleanClientID),
                URLQueryItem(name: "redirect_uri", value: redirectURI),
                URLQueryItem(name: "response_type", value: "code"),
                URLQueryItem(name: "token_access_type", value: "offline"),
                URLQueryItem(name: "code_challenge", value: pkce.challenge),
                URLQueryItem(name: "code_challenge_method", value: "S256"),
                URLQueryItem(name: "state", value: state)
            ]
            guard let builtAuth = comps.url,
                  let builtToken = URL(string: "https://api.dropboxapi.com/oauth2/token") else {
                throw LinkedStorageExporter.ExportError.invalidEndpoint("Dropbox OAuth")
            }
            authURL = builtAuth
            tokenEndpoint = builtToken

        default:
            throw LinkedStorageExporter.ExportError.missingCredentials("Nhà cung cấp này không dùng OAuth PKCE")
        }

        let callbackURL = try await runAuthSession(url: authURL, callbackScheme: callbackScheme)
        let queryItems = URLComponents(url: callbackURL, resolvingAgainstBaseURL: false)?.queryItems ?? []
        if let err = queryItems.first(where: { $0.name == "error" })?.value {
            let desc = queryItems.first(where: { $0.name == "error_description" })?.value ?? err
            throw LinkedStorageExporter.ExportError.missingCredentials("OAuth lỗi: \(desc)")
        }
        guard let code = queryItems.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Không nhận được mã xác thực OAuth")
        }
        if let returnedState = queryItems.first(where: { $0.name == "state" })?.value, returnedState != state {
            throw LinkedStorageExporter.ExportError.missingCredentials("Sai mã bảo mật OAuth state")
        }

        var tokenReq = URLRequest(url: tokenEndpoint)
        tokenReq.httpMethod = "POST"
        tokenReq.timeoutInterval = 25
        tokenReq.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var bodyComps = URLComponents()
        bodyComps.queryItems = [
            URLQueryItem(name: "grant_type", value: "authorization_code"),
            URLQueryItem(name: "code", value: code),
            URLQueryItem(name: "client_id", value: cleanClientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI),
            URLQueryItem(name: "code_verifier", value: pkce.verifier)
        ]
        tokenReq.httpBody = Data((bodyComps.percentEncodedQuery ?? "").utf8)

        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: tokenReq)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status),
              let json = JSONValue.decodeFast(from: data),
              let accessToken = json["access_token"]?.string, !accessToken.isEmpty else {
            let snippet = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw LinkedStorageExporter.ExportError.remoteRejected(status, snippet)
        }
        let refreshToken = json["refresh_token"]?.string
        let expiresIn = json["expires_in"]?.double ?? 3600
        let expiresAt = Date().addingTimeInterval(max(120, expiresIn - 60))
        return OAuthResult(accessToken: accessToken, refreshToken: refreshToken, expiresAt: expiresAt, accountEmail: nil)
    }
}

// MARK: - Streaming Disk Download Delegate (Zero-RAM Cross-Server & Cloud Downloads)

private final class CloudRouterDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private let destinationURL: URL
    private let onProgress: (@Sendable (Double) -> Void)?
    private var continuation: CheckedContinuation<URLResponse?, Error>?
    private var pendingResult: Result<URLResponse?, Error>?
    private var moveError: Error?
    private var lastReported: Double = -1

    init(destinationURL: URL, onProgress: (@Sendable (Double) -> Void)?) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
    }

    func attach(_ cont: CheckedContinuation<URLResponse?, Error>) {
        let immediate: Result<URLResponse?, Error>? = lock.withLock {
            if let ready = pendingResult {
                pendingResult = nil
                return ready
            }
            continuation = cont
            return nil
        }
        if let immediate {
            cont.resume(with: immediate)
        }
    }

    private func finish(_ result: Result<URLResponse?, Error>) {
        let cont: CheckedContinuation<URLResponse?, Error>? = lock.withLock {
            if let c = continuation {
                continuation = nil
                return c
            }
            if pendingResult == nil {
                pendingResult = result
            }
            return nil
        }
        cont?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        guard totalBytesExpectedToWrite > 0 else { return }
        let frac = min(0.99, max(0, Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)))
        let shouldSend = lock.withLock { () -> Bool in
            if abs(frac - lastReported) >= 0.02 || frac >= 0.99 {
                lastReported = frac
                return true
            }
            return false
        }
        if shouldSend {
            onProgress?(frac)
        }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
        } catch {
            lock.withLock { moveError = error }
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            finish(.failure(error))
            return
        }
        if let moveErr = lock.withLock({ moveError }) {
            finish(.failure(moveErr))
            return
        }
        finish(.success(task.response))
    }
}

// MARK: - Unified Cloud Storage Router Actor (Browse, Stream, Upload, Download, Mkdir, Rename, Delete, Quota)

actor CloudStorageRouter {
    static let shared = CloudStorageRouter()

    private var refreshInFlight: [String: Task<String, Error>] = [:]

    // MARK: - Safe URL Builders (Zero Force-Unwraps)

    private nonisolated static func requireURL(_ raw: String) throws -> URL {
        guard let url = URL(string: raw) else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint(raw)
        }
        return url
    }

    private nonisolated static func requireURLComponents(_ raw: String) throws -> URLComponents {
        guard let comps = URLComponents(string: raw) else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint(raw)
        }
        return comps
    }

    private nonisolated static func requireURLComponents(url: URL) throws -> URLComponents {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint(url.absoluteString)
        }
        return comps
    }

    private nonisolated static func finalizeURL(_ comps: URLComponents, label: String) throws -> URL {
        guard let url = comps.url else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint(label)
        }
        return url
    }

    // MARK: - Deferred Linked Stream URL Builder (`meine-cloud://linked?profileID=...&path=...`)

    nonisolated static func deferredLinkedURL(profileID: String, remotePath: String, extraID: String? = nil, name: String? = nil) -> String {
        var comps = URLComponents()
        comps.scheme = "meine-cloud"
        comps.host = "linked"
        var items = [
            URLQueryItem(name: "profileID", value: profileID),
            URLQueryItem(name: "path", value: remotePath)
        ]
        if let extraID, !extraID.isEmpty {
            items.append(URLQueryItem(name: "extraID", value: extraID))
        }
        if let name, !name.isEmpty {
            items.append(URLQueryItem(name: "name", value: name))
        }
        comps.queryItems = items
        return comps.url?.absoluteString ?? "meine-cloud://linked"
    }

    nonisolated static func parseDeferredLinkedURL(_ url: URL) -> (profileID: String, remotePath: String, extraID: String?, name: String?)? {
        guard url.scheme?.lowercased() == "meine-cloud",
              url.host?.lowercased() == "linked",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let pid = items.first(where: { $0.name == "profileID" })?.value, !pid.isEmpty else {
            return nil
        }
        let path = items.first(where: { $0.name == "path" })?.value ?? ""
        let extra = items.first(where: { $0.name == "extraID" })?.value
        let name = items.first(where: { $0.name == "name" })?.value
        return (pid, path, extra, name)
    }

    // MARK: - OAuth Access Token Refresh (Coalesced)

    func validOAuthAccessToken(profile: LinkedStorageProfile, secret: LinkedStorageSecret?, forceRefresh: Bool = false) async throws -> String {
        let currentSecret = LinkedStorageVault.load(for: profile.id) ?? secret
        let rawToken = currentSecret?.token?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let refreshTok = currentSecret?.refreshToken?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let isExpired = currentSecret?.tokenExpiresAt.map { $0 <= Date().addingTimeInterval(60) } ?? false

        if !forceRefresh && !rawToken.isEmpty && (!isExpired || refreshTok.isEmpty) {
            return rawToken
        }
        guard !refreshTok.isEmpty else {
            if !rawToken.isEmpty { return rawToken }
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu Access Token hoặc phiên OAuth \(profile.kind.shortTitle)")
        }
        let clientID = (currentSecret?.oauthClientID ?? profile.oauthClientID ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clientID.isEmpty else {
            if !rawToken.isEmpty { return rawToken }
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu Client ID để làm mới token \(profile.kind.shortTitle)")
        }

        if let existing = refreshInFlight[profile.id] {
            return try await existing.value
        }

        let kind = profile.kind
        let profileID = profile.id
        let task = Task<String, Error> {
            let tokenURL: URL
            switch kind {
            case .googleDrive: tokenURL = try Self.requireURL("https://oauth2.googleapis.com/token")
            case .oneDrive: tokenURL = try Self.requireURL("https://login.microsoftonline.com/common/oauth2/v2.0/token")
            case .dropbox: tokenURL = try Self.requireURL("https://api.dropboxapi.com/oauth2/token")
            default:
                throw LinkedStorageExporter.ExportError.missingCredentials("Không hỗ trợ làm mới OAuth")
            }
            var req = URLRequest(url: tokenURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
            var body = URLComponents()
            body.queryItems = [
                URLQueryItem(name: "grant_type", value: "refresh_token"),
                URLQueryItem(name: "refresh_token", value: refreshTok),
                URLQueryItem(name: "client_id", value: clientID)
            ]
            req.httpBody = Data((body.percentEncodedQuery ?? "").utf8)
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code),
                  let json = JSONValue.decodeFast(from: data),
                  let newAccess = json["access_token"]?.string, !newAccess.isEmpty else {
                let snippet = String(data: data.prefix(160), encoding: .utf8) ?? ""
                throw LinkedStorageExporter.ExportError.remoteRejected(code, snippet)
            }
            var updated = currentSecret ?? LinkedStorageSecret()
            updated.token = newAccess
            if let nextRefresh = json["refresh_token"]?.string, !nextRefresh.isEmpty {
                updated.refreshToken = nextRefresh
            }
            let expiresIn = json["expires_in"]?.double ?? 3600
            updated.tokenExpiresAt = Date().addingTimeInterval(max(120, expiresIn - 60))
            updated.oauthClientID = clientID
            LinkedStorageVault.save(updated, for: profileID)
            return newAccess
        }

        refreshInFlight[profile.id] = task
        defer { refreshInFlight.removeValue(forKey: profile.id) }
        return try await task.value
    }

    // MARK: - List Directory

    func list(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        switch profile.kind {
        case .localDocuments:
            return try listLocalDocuments(path: path, profile: profile)
        case .localBookmark:
            return try listLocalBookmark(path: path, profile: profile)
        case .pikpak:
            let page = try await PikPakEngine.shared.listFiles(parentID: path, limit: 150)
            return page.files.map { f in
                CloudStorageItem(
                    id: f.id,
                    name: f.name,
                    path: f.id,
                    isFolder: f.isFolder,
                    sizeBytes: f.sizeBytes,
                    modifiedAt: nil,
                    mimeType: f.mimeType,
                    thumbnailURL: f.thumbnailURL,
                    mediaKind: f.isFolder ? nil : CloudStorageItem.classifyMediaKind(name: f.name, mimeType: f.mimeType),
                    profileID: profile.id,
                    extraID: f.id
                )
            }
            .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
        case .googleDrive:
            return try await listGoogleDrive(folderID: path.isEmpty || path == "/" ? "root" : path, profile: profile, secret: secret)
        case .oneDrive:
            return try await listOneDrive(path: path, profile: profile, secret: secret)
        case .dropbox:
            return try await listDropbox(path: path, profile: profile, secret: secret)
        case .yandexDisk:
            if isYandexREST(profile: profile, secret: secret) {
                return try await listYandexREST(path: path, profile: profile, secret: secret)
            }
            return try await listWebDAV(path: path, profile: profile, secret: secret)
        case .pcloud:
            if isPCloudREST(profile: profile, secret: secret) {
                return try await listPCloudREST(folderID: path, profile: profile, secret: secret)
            }
            return try await listWebDAV(path: path, profile: profile, secret: secret)
        case .webdav, .nextcloud:
            return try await listWebDAV(path: path, profile: profile, secret: secret)
        case .alist, .megaAlist:
            return try await listAlist(path: path, profile: profile, secret: secret)
        case .s3:
            return try await listS3(prefix: path, profile: profile, secret: secret)
        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.list(path: path.isEmpty ? "/" : path, profileID: profile.id)
        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.list(path: path.isEmpty ? "/" : path, profileID: profile.id)
        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.list(path: path.isEmpty ? "/" : path, profileID: profile.id)
        }
    }

    // MARK: - Upload File (Cloud Native Backends)

    func upload(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> String {
        switch profile.kind {
        case .googleDrive:
            return try await uploadGoogleDrive(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        case .oneDrive:
            return try await uploadOneDrive(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        case .dropbox:
            return try await uploadDropbox(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        case .yandexDisk:
            if isYandexREST(profile: profile, secret: secret) {
                return try await uploadYandexREST(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
            }
            return try await LinkedStorageExporter.shared.uploadWebDAV(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        case .pcloud:
            if isPCloudREST(profile: profile, secret: secret) {
                return try await uploadPCloudREST(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
            }
            return try await LinkedStorageExporter.shared.uploadWebDAV(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        case .pikpak:
            throw LinkedStorageExporter.ExportError.remoteRejected(501, "PikPak chỉ nhận Magnet / .torrent trong Kho Cloud.")
        case .sftp, .ftp, .nfs, .s3, .webdav, .nextcloud, .alist, .megaAlist, .localDocuments, .localBookmark:
            return try await LinkedStorageExporter.shared.upload(localFileURL: localFileURL, relativePath: relativePath, profile: profile, secret: secret, onProgress: onProgress)
        }
    }

    // MARK: - Download File (All Backends — Used by Cross-Server Copy/Move & Offline Export)

    func download(
        item: CloudStorageItem,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        to destinationURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        let targetPath = (item.extraID?.isEmpty == false ? item.extraID : nil) ?? item.path
        switch profile.kind {
        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.download(remotePath: item.path.isEmpty ? targetPath : item.path, to: destinationURL, onProgress: onProgress)
            return

        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.download(remotePath: item.path.isEmpty ? targetPath : item.path, to: destinationURL, onProgress: onProgress)
            return

        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.download(remotePath: item.path.isEmpty ? targetPath : item.path, to: destinationURL, onProgress: onProgress)
            return

        case .localDocuments, .localBookmark:
            let ticket = try await resolveStream(item: item, profile: profile, secret: secret)
            let accessed = ticket.url.startAccessingSecurityScopedResource()
            defer { if accessed { ticket.url.stopAccessingSecurityScopedResource() } }
            let fm = FileManager.default
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destinationURL.path) {
                try fm.removeItem(at: destinationURL)
            }
            try fm.copyItem(at: ticket.url, to: destinationURL)
            onProgress?(1.0)
            return

        case .googleDrive, .oneDrive, .dropbox, .pikpak, .yandexDisk, .pcloud, .webdav, .nextcloud, .alist, .megaAlist, .s3:
            for attempt in 0..<2 {
                let ticket = try await resolveStream(
                    item: item,
                    profile: profile,
                    secret: secret,
                    forceRefresh: attempt > 0
                )
                if ticket.url.isFileURL {
                    let accessed = ticket.url.startAccessingSecurityScopedResource()
                    defer { if accessed { ticket.url.stopAccessingSecurityScopedResource() } }
                    let fm = FileManager.default
                    try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: destinationURL.path) {
                        try fm.removeItem(at: destinationURL)
                    }
                    try fm.copyItem(at: ticket.url, to: destinationURL)
                    onProgress?(1.0)
                    return
                }

                var req = URLRequest(url: ticket.url)
                req.timeoutInterval = 600
                for (k, v) in ticket.headers {
                    req.setValue(v, forHTTPHeaderField: k)
                }

                let delegate = CloudRouterDownloadDelegate(destinationURL: destinationURL, onProgress: onProgress)
                let cfg = URLSessionConfiguration.ephemeral
                cfg.timeoutIntervalForRequest = 60
                cfg.timeoutIntervalForResource = 3600
                let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
                defer { session.invalidateAndCancel() }

                let task = session.downloadTask(with: req)
                let resp = try await withTaskCancellationHandler {
                    try await withCheckedThrowingContinuation { cont in
                        delegate.attach(cont)
                        task.resume()
                    }
                } onCancel: {
                    task.cancel()
                }
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
                if attempt == 0 && (code == 401 || code == 403) {
                    try? FileManager.default.removeItem(at: destinationURL)
                    continue
                }
                guard (200..<300).contains(code) else {
                    try? FileManager.default.removeItem(at: destinationURL)
                    throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không tải được tệp từ \(profile.name)")
                }
                onProgress?(1.0)
                return
            }
        }
    }

    // MARK: - Resolve Playable Stream URL

    func resolveStream(item: CloudStorageItem, profile: LinkedStorageProfile, secret: LinkedStorageSecret?, forceRefresh: Bool = false) async throws -> CloudStorageStreamTicket {
        try await resolveStream(
            remotePath: item.path,
            extraID: item.extraID,
            suggestedName: item.name,
            profile: profile,
            secret: secret,
            forceRefresh: forceRefresh,
            knownSize: item.sizeBytes > 0 ? item.sizeBytes : nil
        )
    }

    func resolveStream(
        remotePath: String,
        extraID: String? = nil,
        suggestedName: String? = nil,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        forceRefresh: Bool = false,
        knownSize: Int64? = nil
    ) async throws -> CloudStorageStreamTicket {
        switch profile.kind {
        case .localDocuments:
            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
                throw LinkedStorageExporter.ExportError.localWriteFailed("Không tìm thấy thư mục Tài liệu")
            }
            let clean = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let url = clean.hasPrefix("Documents/")
                ? docs.appendingPathComponent(String(clean.dropFirst("Documents/".count)))
                : docs.appendingPathComponent(clean)
            return CloudStorageStreamTicket(url: url, headers: [:], suggestedFilename: suggestedName ?? url.lastPathComponent, expiresAt: nil)

        case .localBookmark:
            guard let b64 = profile.bookmarkBase64, let data = Data(base64Encoded: b64) else {
                throw LinkedStorageExporter.ExportError.invalidBookmark
            }
            var stale = false
            guard let root = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                throw LinkedStorageExporter.ExportError.invalidBookmark
            }
            let prefix = root.lastPathComponent + "/"
            let rel = remotePath.hasPrefix(prefix) ? String(remotePath.dropFirst(prefix.count)) : remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let target = rel.isEmpty ? root : root.appendingPathComponent(rel)
            return CloudStorageStreamTicket(url: target, headers: [:], suggestedFilename: suggestedName ?? target.lastPathComponent, expiresAt: nil)

        case .pikpak:
            let fid = (extraID?.isEmpty == false ? extraID : nil) ?? remotePath
            let resolved = try await PikPakEngine.shared.resolvePlayableStream(fileID: fid, forceRefresh: forceRefresh)
            return CloudStorageStreamTicket(url: resolved.url, headers: resolved.headers, suggestedFilename: suggestedName ?? resolved.item?.name, expiresAt: Date().addingTimeInterval(45 * 60))

        case .googleDrive:
            let fid = (extraID?.isEmpty == false ? extraID : nil) ?? remotePath
            let encodedFID = AWSSigV4Signer.awsEncodeComponent(fid)
            let token = try await validOAuthAccessToken(profile: profile, secret: secret, forceRefresh: forceRefresh)
            let url = try Self.requireURL("https://www.googleapis.com/drive/v3/files/\(encodedFID)?alt=media&supportsAllDrives=true&acknowledgeAbuse=true")
            let headers = ["Authorization": "Bearer \(token)"]
            CloudHTTPAuthRegistry.shared.register(urlPrefix: url.absoluteString, headers: headers, sourceID: "linked::\(profile.id)")
            return CloudStorageStreamTicket(url: url, headers: headers, suggestedFilename: suggestedName, expiresAt: Date().addingTimeInterval(45 * 60))

        case .oneDrive:
            return try await resolveOneDriveStream(remotePath: remotePath, itemID: extraID, suggestedName: suggestedName, profile: profile, secret: secret)

        case .dropbox:
            return try await resolveDropboxStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .yandexDisk:
            if isYandexREST(profile: profile, secret: secret) {
                return try await resolveYandexRESTStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)
            }
            return try await resolveWebDAVStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .pcloud:
            if isPCloudREST(profile: profile, secret: secret) {
                return try await resolvePCloudRESTStream(fileID: extraID ?? remotePath, suggestedName: suggestedName, profile: profile, secret: secret)
            }
            return try await resolveWebDAVStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .webdav, .nextcloud:
            return try await resolveWebDAVStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .alist, .megaAlist:
            return try await resolveAlistStream(remotePath: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .s3:
            return try await resolveS3Stream(canonicalKey: remotePath, suggestedName: suggestedName, profile: profile, secret: secret)

        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let targetPath = remotePath.isEmpty ? (extraID ?? "/") : remotePath
            let fallbackName = (targetPath as NSString).lastPathComponent
            let fileName = (suggestedName?.isEmpty == false ? suggestedName : nil) ?? (fallbackName.isEmpty ? "media.bin" : fallbackName)
            return try await RemoteProtocolLoopbackProxy.shared.registerStream(
                backend: .sftp(cfg),
                remotePath: targetPath,
                fileName: fileName,
                knownSize: knownSize
            )

        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let targetPath = remotePath.isEmpty ? (extraID ?? "/") : remotePath
            let fallbackName = (targetPath as NSString).lastPathComponent
            let fileName = (suggestedName?.isEmpty == false ? suggestedName : nil) ?? (fallbackName.isEmpty ? "media.bin" : fallbackName)
            return try await RemoteProtocolLoopbackProxy.shared.registerStream(
                backend: .ftp(cfg),
                remotePath: targetPath,
                fileName: fileName,
                knownSize: knownSize
            )

        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let targetPath = remotePath.isEmpty ? (extraID ?? "/") : remotePath
            let fallbackName = (targetPath as NSString).lastPathComponent
            let fileName = (suggestedName?.isEmpty == false ? suggestedName : nil) ?? (fallbackName.isEmpty ? "media.bin" : fallbackName)
            return try await RemoteProtocolLoopbackProxy.shared.registerStream(
                backend: .nfs(cfg),
                remotePath: targetPath,
                fileName: fileName,
                knownSize: knownSize
            )
        }
    }

    // MARK: - Quota

    func quota(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async -> CloudStorageQuota? {
        switch profile.kind {
        case .pikpak:
            guard let q = try? await PikPakEngine.shared.fetchQuota() else { return nil }
            return CloudStorageQuota(usedBytes: q.usageBytes, totalBytes: q.limitBytes, accountLabel: profile.accountEmail)
        case .googleDrive:
            guard let token = try? await validOAuthAccessToken(profile: profile, secret: secret),
                  let url = URL(string: "https://www.googleapis.com/drive/v3/about?fields=storageQuota,user") else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = JSONValue.decodeFast(from: data) else { return nil }
            let usage = Int64(json["storageQuota"]?["usage"]?.string ?? "") ?? 0
            let limit = Int64(json["storageQuota"]?["limit"]?.string ?? "")
            let email = json["user"]?["emailAddress"]?.string
            return CloudStorageQuota(usedBytes: usage, totalBytes: limit, accountLabel: email)
        case .oneDrive:
            guard let token = try? await validOAuthAccessToken(profile: profile, secret: secret),
                  let url = URL(string: "https://graph.microsoft.com/v1.0/me/drive") else { return nil }
            var req = URLRequest(url: url)
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = JSONValue.decodeFast(from: data) else { return nil }
            let used = Int64(json["quota"]?["used"]?.double ?? 0)
            let total = json["quota"]?["total"]?.double.map(Int64.init)
            let email = json["owner"]?["user"]?["displayName"]?.string
            return CloudStorageQuota(usedBytes: used, totalBytes: total, accountLabel: email)
        case .dropbox:
            guard let token = try? await validOAuthAccessToken(profile: profile, secret: secret),
                  let url = URL(string: "https://api.dropboxapi.com/2/users/get_space_usage") else { return nil }
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.timeoutInterval = 15
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            guard let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
                  (resp as? HTTPURLResponse)?.statusCode == 200,
                  let json = JSONValue.decodeFast(from: data) else { return nil }
            let used = Int64(json["used"]?.double ?? 0)
            let total = json["allocation"]?["allocated"]?.double.map(Int64.init)
            return CloudStorageQuota(usedBytes: used, totalBytes: total, accountLabel: profile.accountEmail)
        case .nfs:
            guard let cfg = try? LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret) else { return nil }
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try? await client.quota()
        case .localDocuments:
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first,
               let vals = try? docs.resourceValues(forKeys: [.volumeTotalCapacityKey, .volumeAvailableCapacityForImportantUsageKey]) {
                let total = Int64(vals.volumeTotalCapacity ?? 0)
                let avail = vals.volumeAvailableCapacityForImportantUsage ?? 0
                return CloudStorageQuota(usedBytes: max(0, total - avail), totalBytes: total > 0 ? total : nil, accountLabel: "Bộ nhớ iPhone")
            }
            return nil
        case .sftp, .ftp, .s3, .webdav, .nextcloud, .alist, .megaAlist, .yandexDisk, .pcloud, .localBookmark:
            return nil
        }
    }

    // MARK: - Create Folder / Delete / Rename

    func createFolder(name: String, inPath: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        let cleanName = LinkedStoragePathBuilder.sanitizeSegment(name, fallback: "Folder")
        switch profile.kind {
        case .pikpak:
            _ = try await PikPakEngine.shared.createFolder(name: cleanName, parentID: inPath)
        case .googleDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            _ = try await createGoogleDriveFolder(name: cleanName, parentID: inPath.isEmpty || inPath == "/" ? "root" : inPath, token: token)
        case .oneDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let endpoint = oneDriveChildrenEndpoint(path: inPath)
            let url = try Self.requireURL(endpoint)
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "name": cleanName,
                "folder": [:],
                "@microsoft.graph.conflictBehavior": "rename"
            ])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
        case .dropbox:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let cleanBase = inPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let targetPath = cleanBase.isEmpty ? "/\(cleanName)" : "/\(cleanBase)/\(cleanName)"
            let url = try Self.requireURL("https://api.dropboxapi.com/2/files/create_folder_v2")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": targetPath, "autorename": true])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
        case .webdav, .nextcloud, .yandexDisk, .pcloud:
            if profile.kind == .yandexDisk && isYandexREST(profile: profile, secret: secret) {
                let target = joinPath(inPath, cleanName)
                var comps = try Self.requireURLComponents("https://cloud-api.yandex.net/v1/disk/resources")
                comps.queryItems = [URLQueryItem(name: "path", value: target)]
                let reqURL = try Self.finalizeURL(comps, label: target)
                var req = URLRequest(url: reqURL)
                req.httpMethod = "PUT"
                req.setValue("OAuth \(secret?.token ?? "")", forHTTPHeaderField: "Authorization")
                let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
                let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(code) || code == 409 else {
                    throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không tạo được thư mục Yandex")
                }
                return
            }
            let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
            let url = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: inPath, relativePath: cleanName)
            var req = URLRequest(url: url)
            req.httpMethod = "MKCOL"
            await LinkedStorageExporter.shared.applyWebDAVAuth(to: &req, secret: secret)
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) || code == 405 else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "MKCOL thất bại")
            }
        case .alist, .megaAlist:
            let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
            let origin = await LinkedStorageExporter.shared.alistOrigin(from: endpoint)
            let token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
            let target = joinPath(inPath, cleanName)
            let mkdirURL = try Self.requireURL("\(origin)/api/fs/mkdir")
            var req = URLRequest(url: mkdirURL)
            req.httpMethod = "POST"
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": target])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(120), encoding: .utf8) ?? "")
            }
        case .s3:
            try await createS3Folder(name: cleanName, inPath: inPath, profile: profile, secret: secret)
        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let target = joinPath(inPath, cleanName)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.createFolder(path: target)
        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let target = joinPath(inPath, cleanName)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.createFolder(path: target)
        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let target = joinPath(inPath, cleanName)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.createFolder(path: target)
        case .localDocuments:
            guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return }
            let defaultSub = LinkedStoragePathBuilder.normalizeBasePath(profile.relativeDocumentsSubpath ?? "MeineDownloads")
                .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let rel = inPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let effectiveBase = rel.isEmpty ? (defaultSub.isEmpty ? "MeineDownloads" : defaultSub) : rel
            let base = docs.appendingPathComponent(effectiveBase, isDirectory: true)
            try FileManager.default.createDirectory(at: base.appendingPathComponent(cleanName, isDirectory: true), withIntermediateDirectories: true)
        case .localBookmark:
            guard let b64 = profile.bookmarkBase64, let data = Data(base64Encoded: b64) else {
                throw LinkedStorageExporter.ExportError.invalidBookmark
            }
            var stale = false
            guard let root = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
                throw LinkedStorageExporter.ExportError.invalidBookmark
            }
            let accessed = root.startAccessingSecurityScopedResource()
            defer { if accessed { root.stopAccessingSecurityScopedResource() } }
            let rel = inPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let base = rel.isEmpty ? root : root.appendingPathComponent(rel, isDirectory: true)
            try FileManager.default.createDirectory(at: base.appendingPathComponent(cleanName, isDirectory: true), withIntermediateDirectories: true)
        }
    }

    func delete(item: CloudStorageItem, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        try await deleteRemotePath(item.extraID ?? item.path, profile: profile, secret: secret, isDirectory: item.isFolder)
    }

    func deleteRemotePath(
        _ remotePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        isDirectory: Bool = false
    ) async throws {
        switch profile.kind {
        case .pikpak:
            try await PikPakEngine.shared.deleteFiles(ids: [remotePath], permanently: false)
        case .googleDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let encodedID = AWSSigV4Signer.awsEncodeComponent(remotePath)
            let url = try Self.requireURL("https://www.googleapis.com/drive/v3/files/\(encodedID)?supportsAllDrives=true")
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) || code == 404 else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không xoá được tệp Google Drive")
            }
        case .oneDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let clean = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            let urlStr = remotePath.contains("/") || clean.contains(".")
                ? "https://graph.microsoft.com/v1.0/me/drive/root:/\(AWSSigV4Signer.awsEncodePath(clean))"
                : "https://graph.microsoft.com/v1.0/me/drive/items/\(AWSSigV4Signer.awsEncodeComponent(clean))"
            let url = try Self.requireURL(urlStr)
            var req = URLRequest(url: url)
            req.httpMethod = "DELETE"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) || code == 404 else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không xoá được tệp OneDrive")
            }
        case .dropbox:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let path = remotePath.hasPrefix("/") ? remotePath : "/\(remotePath)"
            let url = try Self.requireURL("https://api.dropboxapi.com/2/files/delete_v2")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": path])
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không xoá được tệp Dropbox")
            }
        case .yandexDisk:
            if isYandexREST(profile: profile, secret: secret) {
                var comps = try Self.requireURLComponents("https://cloud-api.yandex.net/v1/disk/resources")
                comps.queryItems = [URLQueryItem(name: "path", value: remotePath.hasPrefix("/") ? remotePath : "/\(remotePath)")]
                let url = try Self.finalizeURL(comps, label: remotePath)
                var req = URLRequest(url: url)
                req.httpMethod = "DELETE"
                req.setValue("OAuth \(secret?.token ?? "")", forHTTPHeaderField: "Authorization")
                _ = try? await MeineNetwork.ephemeralSession.data(for: req)
                return
            }
            let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
            let url = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: "", relativePath: remotePath)
            var del = URLRequest(url: url)
            del.httpMethod = "DELETE"
            await LinkedStorageExporter.shared.applyWebDAVAuth(to: &del, secret: secret)
            _ = try? await MeineNetwork.ephemeralSession.data(for: del)
        case .pcloud:
            if isPCloudREST(profile: profile, secret: secret) {
                let host = pcloudAPIHost(profile: profile)
                let endpointPath = isDirectory ? "deletefolderrecursive" : "deletefile"
                let idParam = isDirectory ? "folderid" : "fileid"
                var comps = try Self.requireURLComponents("https://\(host)/\(endpointPath)")
                comps.queryItems = [
                    URLQueryItem(name: "access_token", value: secret?.token ?? ""),
                    URLQueryItem(name: idParam, value: remotePath)
                ]
                let url = try Self.finalizeURL(comps, label: "pCloud \(endpointPath)")
                _ = try? await MeineNetwork.ephemeralSession.data(from: url)
                return
            }
            let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
            let url = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: "", relativePath: remotePath)
            var del = URLRequest(url: url)
            del.httpMethod = "DELETE"
            await LinkedStorageExporter.shared.applyWebDAVAuth(to: &del, secret: secret)
            _ = try? await MeineNetwork.ephemeralSession.data(for: del)
        case .webdav, .nextcloud:
            let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
            let url = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: "", relativePath: remotePath)
            var del = URLRequest(url: url)
            del.httpMethod = "DELETE"
            await LinkedStorageExporter.shared.applyWebDAVAuth(to: &del, secret: secret)
            _ = try? await MeineNetwork.ephemeralSession.data(for: del)
        case .alist, .megaAlist:
            let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
            let origin = await LinkedStorageExporter.shared.alistOrigin(from: endpoint)
            let token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
            let ns = remotePath as NSString
            let dir = ns.deletingLastPathComponent.isEmpty ? "/" : ns.deletingLastPathComponent
            let name = ns.lastPathComponent
            let rmURL = try Self.requireURL("\(origin)/api/fs/remove")
            var req = URLRequest(url: rmURL)
            req.httpMethod = "POST"
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["dir": dir, "names": [name]])
            _ = try? await MeineNetwork.ephemeralSession.data(for: req)
        case .s3:
            try await deleteS3Path(remotePath, isDirectory: isDirectory, profile: profile, secret: secret)
        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: isDirectory)
        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: isDirectory)
        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: isDirectory)
        case .localDocuments:
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let clean = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let target = clean.hasPrefix("Documents/")
                    ? docs.appendingPathComponent(String(clean.dropFirst("Documents/".count)))
                    : docs.appendingPathComponent(clean)
                if FileManager.default.fileExists(atPath: target.path) {
                    try await MainActor.run {
                        _ = try LocalTrashManager.shared.moveToTrash(at: target)
                    }
                }
            }
        case .localBookmark:
            break
        }
    }

    func rename(item: CloudStorageItem, to newName: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        let cleanName = LinkedStoragePathBuilder.sanitizeSegment(newName, fallback: item.name)
        switch profile.kind {
        case .pikpak:
            _ = try await PikPakEngine.shared.renameFile(fileID: item.extraID ?? item.id, newName: cleanName)
        case .googleDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let fid = item.extraID ?? item.id
            let encodedFID = AWSSigV4Signer.awsEncodeComponent(fid)
            let url = try Self.requireURL("https://www.googleapis.com/drive/v3/files/\(encodedFID)?supportsAllDrives=true")
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": cleanName])
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không đổi tên được trên Google Drive")
            }
        case .oneDrive:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let iid = item.extraID ?? item.id
            let encodedIID = AWSSigV4Signer.awsEncodeComponent(iid)
            let url = try Self.requireURL("https://graph.microsoft.com/v1.0/me/drive/items/\(encodedIID)")
            var req = URLRequest(url: url)
            req.httpMethod = "PATCH"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["name": cleanName])
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không đổi tên được trên OneDrive")
            }
        case .dropbox:
            let token = try await validOAuthAccessToken(profile: profile, secret: secret)
            let parent = (item.path as NSString).deletingLastPathComponent
            let dest = parent == "/" || parent.isEmpty ? "/\(cleanName)" : "\(parent)/\(cleanName)"
            let url = try Self.requireURL("https://api.dropboxapi.com/2/files/move_v2")
            var req = URLRequest(url: url)
            req.httpMethod = "POST"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["from_path": item.path, "to_path": dest, "autorename": true])
            let (_, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không đổi tên được trên Dropbox")
            }
        case .alist, .megaAlist:
            let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
            let origin = await LinkedStorageExporter.shared.alistOrigin(from: endpoint)
            let token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
            let renameURL = try Self.requireURL("\(origin)/api/fs/rename")
            var req = URLRequest(url: renameURL)
            req.httpMethod = "POST"
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": item.path, "name": cleanName])
            _ = try? await MeineNetwork.ephemeralSession.data(for: req)
        case .s3:
            try await renameS3Item(item: item, to: cleanName, profile: profile, secret: secret)
        case .sftp:
            let cfg = try LinkedStorageExporter.makeSFTPConfig(profile: profile, secret: secret)
            let parent = (item.path as NSString).deletingLastPathComponent
            let dest = (parent == "/" || parent.isEmpty) ? "/\(cleanName)" : "\(parent)/\(cleanName)"
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.rename(from: item.path, to: dest)
        case .ftp:
            let cfg = try LinkedStorageExporter.makeFTPConfig(profile: profile, secret: secret)
            let parent = (item.path as NSString).deletingLastPathComponent
            let dest = (parent == "/" || parent.isEmpty) ? "/\(cleanName)" : "\(parent)/\(cleanName)"
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.rename(from: item.path, to: dest)
        case .nfs:
            let cfg = try LinkedStorageExporter.makeNFSConfig(profile: profile, secret: secret)
            let parent = (item.path as NSString).deletingLastPathComponent
            let dest = (parent == "/" || parent.isEmpty) ? "/\(cleanName)" : "\(parent)/\(cleanName)"
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.rename(from: item.path, to: dest)
        case .localDocuments:
            if let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let clean = item.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                let sourceURL = clean.hasPrefix("Documents/")
                    ? docs.appendingPathComponent(String(clean.dropFirst("Documents/".count)))
                    : docs.appendingPathComponent(clean)
                let destURL = sourceURL.deletingLastPathComponent().appendingPathComponent(cleanName, isDirectory: item.isFolder)
                if sourceURL.path != destURL.path {
                    try FileManager.default.moveItem(at: sourceURL, to: destURL)
                }
            }
        case .webdav, .nextcloud, .yandexDisk, .pcloud, .localBookmark:
            break
        }
    }

    // MARK: - Provider 1: Google Drive API v3

    private func listGoogleDrive(folderID: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        var token = try await validOAuthAccessToken(profile: profile, secret: secret)
        for attempt in 0..<2 {
            var comps = try Self.requireURLComponents("https://www.googleapis.com/drive/v3/files")
            comps.queryItems = [
                URLQueryItem(name: "q", value: "'\(folderID)' in parents and trashed = false"),
                URLQueryItem(name: "fields", value: "files(id,name,mimeType,size,modifiedTime,thumbnailLink)"),
                URLQueryItem(name: "orderBy", value: "folder,name_natural"),
                URLQueryItem(name: "pageSize", value: "200"),
                URLQueryItem(name: "supportsAllDrives", value: "true"),
                URLQueryItem(name: "includeItemsFromAllDrives", value: "true")
            ]
            let url = try Self.finalizeURL(comps, label: "Google Drive list")
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if attempt == 0 && code == 401 {
                token = try await validOAuthAccessToken(profile: profile, secret: secret, forceRefresh: true)
                continue
            }
            guard (200..<300).contains(code), let json = JSONValue.decodeFast(from: data) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
            let files = json["files"]?.array ?? []
            return files.compactMap { f -> CloudStorageItem? in
                guard let id = f["id"]?.string, let name = f["name"]?.string else { return nil }
                let mime = f["mimeType"]?.string
                let isFolder = mime == "application/vnd.google-apps.folder"
                let size = Int64(f["size"]?.string ?? "") ?? 0
                return CloudStorageItem(
                    id: id,
                    name: name,
                    path: id,
                    isFolder: isFolder,
                    sizeBytes: size,
                    modifiedAt: nil,
                    mimeType: mime,
                    thumbnailURL: f["thumbnailLink"]?.string,
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: mime),
                    profileID: profile.id,
                    extraID: id
                )
            }
        }
        return []
    }

    private func findOrCreateGoogleDriveFolder(name: String, parentID: String, token: String) async throws -> String {
        let escaped = name.replacingOccurrences(of: "'", with: "\\'")
        var comps = try Self.requireURLComponents("https://www.googleapis.com/drive/v3/files")
        comps.queryItems = [
            URLQueryItem(name: "q", value: "name = '\(escaped)' and '\(parentID)' in parents and mimeType = 'application/vnd.google-apps.folder' and trashed = false"),
            URLQueryItem(name: "fields", value: "files(id)"),
            URLQueryItem(name: "pageSize", value: "1")
        ]
        let url = try Self.finalizeURL(comps, label: "Google Drive folder lookup")
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if let (data, resp) = try? await MeineNetwork.ephemeralSession.data(for: req),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let existing = JSONValue.decodeFast(from: data)?["files"]?.array?.first?["id"]?.string,
           !existing.isEmpty {
            return existing
        }
        return try await createGoogleDriveFolder(name: name, parentID: parentID, token: token)
    }

    private func createGoogleDriveFolder(name: String, parentID: String, token: String) async throws -> String {
        let url = try Self.requireURL("https://www.googleapis.com/drive/v3/files?fields=id")
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: [
            "name": name,
            "mimeType": "application/vnd.google-apps.folder",
            "parents": [parentID]
        ])
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let id = JSONValue.decodeFast(from: data)?["id"]?.string else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
        }
        return id
    }

    /// Google Drive v3 Resumable Upload (256 KiB-aligned 4 MiB chunks -> zero OOM even on 4 GB movies).
    private func uploadGoogleDrive(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let token = try await validOAuthAccessToken(profile: profile, secret: secret)
        onProgress?(0.05)

        let baseSegs = LinkedStoragePathBuilder.normalizeBasePath(profile.remoteBasePath).split(separator: "/").map(String.init)
        let relSegs = relativePath.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        guard let fileName = relSegs.last else {
            throw LinkedStorageExporter.ExportError.localWriteFailed("Tên tệp không hợp lệ")
        }
        let dirSegs = baseSegs + relSegs.dropLast()
        var parentID = "root"
        for seg in dirSegs {
            parentID = try await findOrCreateGoogleDriveFolder(name: seg, parentID: parentID, token: token)
        }

        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localFileURL.path)[.size] as? Int64) ?? 0
        let initURL = try Self.requireURL("https://www.googleapis.com/upload/drive/v3/files?uploadType=resumable&fields=id")
        var initReq = URLRequest(url: initURL)
        initReq.httpMethod = "POST"
        initReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        initReq.setValue("application/json; charset=UTF-8", forHTTPHeaderField: "Content-Type")
        initReq.setValue("application/octet-stream", forHTTPHeaderField: "X-Upload-Content-Type")
        if fileSize > 0 { initReq.setValue("\(fileSize)", forHTTPHeaderField: "X-Upload-Content-Length") }
        initReq.httpBody = try? JSONSerialization.data(withJSONObject: [
            "name": fileName,
            "parents": [parentID]
        ])
        let (initData, initResp) = try await MeineNetwork.ephemeralSession.data(for: initReq)
        guard let http = initResp as? HTTPURLResponse,
              (200..<300).contains(http.statusCode),
              let sessionStr = http.value(forHTTPHeaderField: "Location"),
              let sessionURL = URL(string: sessionStr) else {
            let code = (initResp as? HTTPURLResponse)?.statusCode ?? 0
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: initData.prefix(160), encoding: .utf8) ?? "")
        }

        let chunkSize = 4 * 1024 * 1024 // Multiple of 256 KiB required by Google Drive resumable upload
        let fh = try FileHandle(forReadingFrom: localFileURL)
        defer { try? fh.close() }

        var offset: Int64 = 0
        var uploadedID: String?
        while offset < max(fileSize, 1) {
            let chunk = try fh.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty && fileSize > 0 { break }
            let endByte = offset + Int64(chunk.count) - 1
            var putReq = URLRequest(url: sessionURL)
            putReq.httpMethod = "PUT"
            putReq.timeoutInterval = 180
            putReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            if fileSize > 0 {
                putReq.setValue("bytes \(offset)-\(endByte)/\(fileSize)", forHTTPHeaderField: "Content-Range")
            }
            let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: putReq, from: chunk)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code == 308 {
                offset += Int64(chunk.count)
                onProgress?(min(0.96, 0.10 + 0.86 * (Double(offset) / Double(max(1, fileSize)))))
                continue
            }
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: respData.prefix(160), encoding: .utf8) ?? "")
            }
            uploadedID = JSONValue.decodeFast(from: respData)?["id"]?.string
            break
        }
        onProgress?(1.0)
        return uploadedID ?? relativePath
    }

    // MARK: - Provider 2: OneDrive / Microsoft Graph

    private func oneDriveChildrenEndpoint(path: String) -> String {
        let clean = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if clean.isEmpty {
            return "https://graph.microsoft.com/v1.0/me/drive/root/children?$top=200"
        }
        let encoded = AWSSigV4Signer.awsEncodePath(clean)
        return "https://graph.microsoft.com/v1.0/me/drive/root:/\(encoded):/children?$top=200"
    }

    private func listOneDrive(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        var token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let endpoint = oneDriveChildrenEndpoint(path: path)
        let url = try Self.requireURL(endpoint)
        for attempt in 0..<2 {
            var req = URLRequest(url: url)
            req.timeoutInterval = 20
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if attempt == 0 && code == 401 {
                token = try await validOAuthAccessToken(profile: profile, secret: secret, forceRefresh: true)
                continue
            }
            guard (200..<300).contains(code), let json = JSONValue.decodeFast(from: data) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
            let values = json["value"]?.array ?? []
            return values.compactMap { v -> CloudStorageItem? in
                guard let id = v["id"]?.string, let name = v["name"]?.string else { return nil }
                let isFolder = v["folder"] != nil
                let size = Int64(v["size"]?.double ?? 0)
                let mime = v["file"]?["mimeType"]?.string
                let fullPath = joinPath(path, name)
                return CloudStorageItem(
                    id: id,
                    name: name,
                    path: fullPath,
                    isFolder: isFolder,
                    sizeBytes: size,
                    modifiedAt: nil,
                    mimeType: mime,
                    thumbnailURL: nil,
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: mime),
                    profileID: profile.id,
                    extraID: id
                )
            }
            .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
        }
        return []
    }

    private func resolveOneDriveStream(remotePath: String, itemID: String?, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        let token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let urlStr: String
        if let itemID, !itemID.isEmpty {
            urlStr = "https://graph.microsoft.com/v1.0/me/drive/items/\(AWSSigV4Signer.awsEncodeComponent(itemID))"
        } else {
            let clean = remotePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            urlStr = "https://graph.microsoft.com/v1.0/me/drive/root:/\(AWSSigV4Signer.awsEncodePath(clean))"
        }
        let url = try Self.requireURL(urlStr)
        var req = URLRequest(url: url)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              let dlStr = json["@microsoft.graph.downloadUrl"]?.string,
              let dlURL = URL(string: dlStr) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không lấy được link phát OneDrive")
        }
        return CloudStorageStreamTicket(url: dlURL, headers: [:], suggestedFilename: suggestedName ?? json["name"]?.string, expiresAt: Date().addingTimeInterval(45 * 60))
    }

    /// OneDrive upload session (320 KiB-aligned 3.2 MiB chunks; strips Authorization on pre-authenticated uploadUrl per MS Graph spec).
    private func uploadOneDrive(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let cleanFull = joinPath(profile.remoteBasePath, relativePath).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let encoded = AWSSigV4Signer.awsEncodePath(cleanFull)
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localFileURL.path)[.size] as? Int64) ?? 0

        if fileSize <= 4 * 1024 * 1024 {
            let putURL = try Self.requireURL("https://graph.microsoft.com/v1.0/me/drive/root:/\(encoded):/content")
            var req = URLRequest(url: putURL)
            req.httpMethod = "PUT"
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            let delegate = StreamingUploadProgressDelegate(range: 0.1...0.98, onProgress: onProgress)
            let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: respData.prefix(160), encoding: .utf8) ?? "")
            }
            onProgress?(1.0)
            return "/" + cleanFull
        }

        let sessionInitURL = try Self.requireURL("https://graph.microsoft.com/v1.0/me/drive/root:/\(encoded):/createUploadSession")
        var initReq = URLRequest(url: sessionInitURL)
        initReq.httpMethod = "POST"
        initReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        initReq.setValue("application/json", forHTTPHeaderField: "Content-Type")
        initReq.httpBody = try? JSONSerialization.data(withJSONObject: [
            "item": ["@microsoft.graph.conflictBehavior": "replace"]
        ])
        let (initData, initResp) = try await MeineNetwork.ephemeralSession.data(for: initReq)
        let initCode = (initResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(initCode),
              let uploadURLStr = JSONValue.decodeFast(from: initData)?["uploadUrl"]?.string,
              let uploadURL = URL(string: uploadURLStr) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(initCode, String(data: initData.prefix(160), encoding: .utf8) ?? "")
        }

        let chunkSize = 320 * 1024 * 10 // 3.2 MiB (exact multiple of 320 KiB)
        let fh = try FileHandle(forReadingFrom: localFileURL)
        defer { try? fh.close() }
        var offset: Int64 = 0

        while offset < fileSize {
            let chunk = try fh.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            let endByte = offset + Int64(chunk.count) - 1
            var putReq = URLRequest(url: uploadURL)
            putReq.httpMethod = "PUT"
            putReq.timeoutInterval = 180
            // CRITICAL: MS Graph uploadUrl is pre-authenticated; sending Authorization causes HTTP 401!
            putReq.setValue("bytes \(offset)-\(endByte)/\(fileSize)", forHTTPHeaderField: "Content-Range")
            let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: putReq, from: chunk)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: respData.prefix(160), encoding: .utf8) ?? "")
            }
            offset += Int64(chunk.count)
            onProgress?(min(0.98, Double(offset) / Double(max(1, fileSize))))
        }
        onProgress?(1.0)
        return "/" + cleanFull
    }

    // MARK: - Provider 3: Dropbox API v2 (Strict ASCII `\uXXXX` `Dropbox-API-Arg` Headers)

    private func listDropbox(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        var token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let dbxPath = (path.isEmpty || path == "/") ? "" : (path.hasPrefix("/") ? path : "/\(path)")
        let listURL = try Self.requireURL("https://api.dropboxapi.com/2/files/list_folder")
        for attempt in 0..<2 {
            var req = URLRequest(url: listURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": dbxPath, "limit": 200])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if attempt == 0 && code == 401 {
                token = try await validOAuthAccessToken(profile: profile, secret: secret, forceRefresh: true)
                continue
            }
            guard (200..<300).contains(code), let json = JSONValue.decodeFast(from: data) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
            let entries = json["entries"]?.array ?? []
            return entries.compactMap { e -> CloudStorageItem? in
                guard let name = e["name"]?.string, let pathDisp = e["path_display"]?.string ?? e["path_lower"]?.string else { return nil }
                let isFolder = e[".tag"]?.string == "folder"
                let size = Int64(e["size"]?.double ?? 0)
                let id = e["id"]?.string ?? pathDisp
                return CloudStorageItem(
                    id: id,
                    name: name,
                    path: pathDisp,
                    isFolder: isFolder,
                    sizeBytes: size,
                    modifiedAt: nil,
                    mimeType: nil,
                    thumbnailURL: nil,
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                    profileID: profile.id,
                    extraID: pathDisp
                )
            }
            .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
        }
        return []
    }

    private func resolveDropboxStream(remotePath: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        let token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let dbxPath = remotePath.hasPrefix("/") ? remotePath : "/\(remotePath)"
        let linkURL = try Self.requireURL("https://api.dropboxapi.com/2/files/get_temporary_link")
        var req = URLRequest(url: linkURL)
        req.httpMethod = "POST"
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": dbxPath])
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              let link = json["link"]?.string,
              let url = URL(string: link) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không lấy được link phát Dropbox")
        }
        return CloudStorageStreamTicket(url: url, headers: [:], suggestedFilename: suggestedName ?? json["metadata"]?["name"]?.string, expiresAt: Date().addingTimeInterval(3 * 3600))
    }

    private func uploadDropbox(
        localFileURL: URL,
        relativePath: String,
        profile: LinkedStorageProfile,
        secret: LinkedStorageSecret?,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> String {
        let token = try await validOAuthAccessToken(profile: profile, secret: secret)
        let targetPath = joinPath(profile.remoteBasePath, relativePath)
        let fileSize = (try? FileManager.default.attributesOfItem(atPath: localFileURL.path)[.size] as? Int64) ?? 0

        if fileSize <= 100 * 1024 * 1024 {
            let uploadURL = try Self.requireURL("https://content.dropboxapi.com/2/files/upload")
            var req = URLRequest(url: uploadURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 600
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            req.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
            req.setValue(
                DropboxAPIArgEncoder.encode([
                    "path": targetPath,
                    "mode": "overwrite",
                    "autorename": false,
                    "mute": true
                ]),
                forHTTPHeaderField: "Dropbox-API-Arg"
            )
            let delegate = StreamingUploadProgressDelegate(range: 0.1...0.98, onProgress: onProgress)
            let (respData, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: respData.prefix(160), encoding: .utf8) ?? "")
            }
            onProgress?(1.0)
            return targetPath
        }

        // Chunked upload session for files > 100 MB (8 MB chunks)
        let chunkSize = 8 * 1024 * 1024
        let fh = try FileHandle(forReadingFrom: localFileURL)
        defer { try? fh.close() }
        let firstChunk = try fh.read(upToCount: chunkSize) ?? Data()

        let startURL = try Self.requireURL("https://content.dropboxapi.com/2/files/upload_session/start")
        var startReq = URLRequest(url: startURL)
        startReq.httpMethod = "POST"
        startReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        startReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
        startReq.setValue(DropboxAPIArgEncoder.encode(["close": false]), forHTTPHeaderField: "Dropbox-API-Arg")
        let (startData, startResp) = try await MeineNetwork.ephemeralSession.upload(for: startReq, from: firstChunk)
        let startCode = (startResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(startCode),
              let sessionID = JSONValue.decodeFast(from: startData)?["session_id"]?.string else {
            throw LinkedStorageExporter.ExportError.remoteRejected(startCode, "Không khởi tạo được phiên tải lên Dropbox")
        }

        var offset = Int64(firstChunk.count)
        onProgress?(min(0.95, Double(offset) / Double(max(1, fileSize))))

        let finishURL = try Self.requireURL("https://content.dropboxapi.com/2/files/upload_session/finish")
        let appendURL = try Self.requireURL("https://content.dropboxapi.com/2/files/upload_session/append_v2")

        while offset < fileSize {
            let chunk = try fh.read(upToCount: chunkSize) ?? Data()
            if chunk.isEmpty { break }
            let isLast = (offset + Int64(chunk.count)) >= fileSize
            if isLast {
                var finishReq = URLRequest(url: finishURL)
                finishReq.httpMethod = "POST"
                finishReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                finishReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                finishReq.setValue(
                    DropboxAPIArgEncoder.encode([
                        "cursor": ["session_id": sessionID, "offset": offset],
                        "commit": ["path": targetPath, "mode": "overwrite", "mute": true]
                    ]),
                    forHTTPHeaderField: "Dropbox-API-Arg"
                )
                let (finData, finResp) = try await MeineNetwork.ephemeralSession.upload(for: finishReq, from: chunk)
                let finCode = (finResp as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(finCode) else {
                    throw LinkedStorageExporter.ExportError.remoteRejected(finCode, String(data: finData.prefix(160), encoding: .utf8) ?? "")
                }
                offset += Int64(chunk.count)
                break
            } else {
                var appReq = URLRequest(url: appendURL)
                appReq.httpMethod = "POST"
                appReq.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
                appReq.setValue("application/octet-stream", forHTTPHeaderField: "Content-Type")
                appReq.setValue(
                    DropboxAPIArgEncoder.encode([
                        "cursor": ["session_id": sessionID, "offset": offset],
                        "close": false
                    ]),
                    forHTTPHeaderField: "Dropbox-API-Arg"
                )
                let (appData, appResp) = try await MeineNetwork.ephemeralSession.upload(for: appReq, from: chunk)
                let appCode = (appResp as? HTTPURLResponse)?.statusCode ?? 0
                guard (200..<300).contains(appCode) else {
                    throw LinkedStorageExporter.ExportError.remoteRejected(appCode, String(data: appData.prefix(160), encoding: .utf8) ?? "")
                }
                offset += Int64(chunk.count)
                onProgress?(min(0.95, Double(offset) / Double(max(1, fileSize))))
            }
        }
        onProgress?(1.0)
        return targetPath
    }

    // MARK: - Provider 4: Yandex Disk (REST Token or 1-Tap Official WebDAV)

    private func isYandexREST(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) -> Bool {
        if profile.providerRegion?.lowercased() == "rest" { return true }
        let hasToken = !(secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasBasic = !(secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasToken && !hasBasic
    }

    private func listYandexREST(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Cần OAuth Token Yandex Disk hoặc dùng WebDAV + App Password")
        }
        let target = path.isEmpty ? "/" : (path.hasPrefix("/") ? path : "/\(path)")
        var comps = try Self.requireURLComponents("https://cloud-api.yandex.net/v1/disk/resources")
        comps.queryItems = [
            URLQueryItem(name: "path", value: target),
            URLQueryItem(name: "limit", value: "200")
        ]
        let reqURL = try Self.finalizeURL(comps, label: "Yandex list")
        var req = URLRequest(url: reqURL)
        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code), let json = JSONValue.decodeFast(from: data) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
        }
        let items = json["_embedded"]?["items"]?.array ?? []
        return items.compactMap { it -> CloudStorageItem? in
            guard let name = it["name"]?.string, let rawPath = it["path"]?.string else { return nil }
            let cleanPath = rawPath.replacingOccurrences(of: "disk:", with: "")
            let isFolder = it["type"]?.string == "dir"
            let size = Int64(it["size"]?.double ?? 0)
            let mime = it["mime_type"]?.string
            return CloudStorageItem(
                id: cleanPath,
                name: name,
                path: cleanPath,
                isFolder: isFolder,
                sizeBytes: size,
                modifiedAt: nil,
                mimeType: mime,
                thumbnailURL: it["preview"]?.string,
                mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: mime),
                profileID: profile.id,
                extraID: cleanPath
            )
        }
        .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private func resolveYandexRESTStream(remotePath: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu OAuth Token Yandex")
        }
        var comps = try Self.requireURLComponents("https://cloud-api.yandex.net/v1/disk/resources/download")
        comps.queryItems = [URLQueryItem(name: "path", value: remotePath.hasPrefix("/") ? remotePath : "/\(remotePath)")]
        let reqURL = try Self.finalizeURL(comps, label: "Yandex download")
        var req = URLRequest(url: reqURL)
        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let href = JSONValue.decodeFast(from: data)?["href"]?.string,
              let url = URL(string: href) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không lấy được link phát Yandex Disk")
        }
        return CloudStorageStreamTicket(url: url, headers: [:], suggestedFilename: suggestedName, expiresAt: Date().addingTimeInterval(30 * 60))
    }

    private func uploadYandexREST(localFileURL: URL, relativePath: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?, onProgress: (@Sendable (Double) -> Void)?) async throws -> String {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu OAuth Token Yandex")
        }
        let target = joinPath(profile.remoteBasePath, relativePath)
        // Ensure parent folders exist
        let segs = target.split(separator: "/").map(String.init)
        if segs.count > 1 {
            var cur = ""
            for s in segs.dropLast() {
                cur += "/\(s)"
                if var mk = URLComponents(string: "https://cloud-api.yandex.net/v1/disk/resources") {
                    mk.queryItems = [URLQueryItem(name: "path", value: cur)]
                    if let mkURL = mk.url {
                        var req = URLRequest(url: mkURL)
                        req.httpMethod = "PUT"
                        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
                        _ = try? await MeineNetwork.ephemeralSession.data(for: req)
                    }
                }
            }
        }
        var comps = try Self.requireURLComponents("https://cloud-api.yandex.net/v1/disk/resources/upload")
        comps.queryItems = [
            URLQueryItem(name: "path", value: target),
            URLQueryItem(name: "overwrite", value: "true")
        ]
        let uploadInitURL = try Self.finalizeURL(comps, label: "Yandex upload")
        var req = URLRequest(url: uploadInitURL)
        req.setValue("OAuth \(token)", forHTTPHeaderField: "Authorization")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let href = JSONValue.decodeFast(from: data)?["href"]?.string,
              let putURL = URL(string: href) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Yandex từ chối tạo phiên tải lên")
        }
        var putReq = URLRequest(url: putURL)
        putReq.httpMethod = "PUT"
        putReq.timeoutInterval = 600
        let delegate = StreamingUploadProgressDelegate(range: 0.15...0.98, onProgress: onProgress)
        let (uData, uResp) = try await MeineNetwork.ephemeralSession.upload(for: putReq, fromFile: localFileURL, delegate: delegate)
        let uCode = (uResp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(uCode) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(uCode, String(data: uData.prefix(160), encoding: .utf8) ?? "")
        }
        onProgress?(1.0)
        return target
    }

    // MARK: - Provider 5: pCloud (REST Token or WebDAV)

    private func isPCloudREST(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) -> Bool {
        let hasToken = !(secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        let hasBasic = !(secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
        return hasToken && !hasBasic
    }

    private func pcloudAPIHost(profile: LinkedStorageProfile) -> String {
        (profile.providerRegion?.lowercased() == "eu") ? "eapi.pcloud.com" : "api.pcloud.com"
    }

    private func listPCloudREST(folderID: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Cần Access Token pCloud hoặc WebDAV")
        }
        let host = pcloudAPIHost(profile: profile)
        var comps = try Self.requireURLComponents("https://\(host)/listfolder")
        let fid = (folderID.isEmpty || folderID == "/") ? "0" : folderID
        comps.queryItems = [
            URLQueryItem(name: "access_token", value: token),
            URLQueryItem(name: "folderid", value: fid)
        ]
        let listURL = try Self.finalizeURL(comps, label: "pCloud listfolder")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(from: listURL)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              (json["result"]?.int ?? -1) == 0 else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "pCloud listfolder lỗi")
        }
        let contents = json["metadata"]?["contents"]?.array ?? []
        return contents.compactMap { item -> CloudStorageItem? in
            guard let name = item["name"]?.string else { return nil }
            let isFolder = item["isfolder"]?.bool ?? false
            let idVal = isFolder
                ? String(item["folderid"]?.int ?? 0)
                : String(item["fileid"]?.int ?? 0)
            let size = Int64(item["size"]?.double ?? 0)
            let mime = item["contenttype"]?.string
            return CloudStorageItem(
                id: idVal,
                name: name,
                path: idVal,
                isFolder: isFolder,
                sizeBytes: size,
                modifiedAt: nil,
                mimeType: mime,
                thumbnailURL: nil,
                mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: mime),
                profileID: profile.id,
                extraID: idVal
            )
        }
        .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private func resolvePCloudRESTStream(fileID: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu Access Token pCloud")
        }
        let host = pcloudAPIHost(profile: profile)
        var comps = try Self.requireURLComponents("https://\(host)/getfilelink")
        comps.queryItems = [
            URLQueryItem(name: "access_token", value: token),
            URLQueryItem(name: "fileid", value: fileID)
        ]
        let linkURL = try Self.finalizeURL(comps, label: "pCloud getfilelink")
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(from: linkURL)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              let firstHost = json["hosts"]?.array?.first?.string,
              let path = json["path"]?.string,
              let url = URL(string: "https://\(firstHost)\(path)") else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không lấy được link phát pCloud")
        }
        return CloudStorageStreamTicket(url: url, headers: [:], suggestedFilename: suggestedName, expiresAt: Date().addingTimeInterval(3 * 3600))
    }

    private func uploadPCloudREST(localFileURL: URL, relativePath: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?, onProgress: (@Sendable (Double) -> Void)?) async throws -> String {
        guard let token = secret?.token?.trimmingCharacters(in: .whitespacesAndNewlines), !token.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Thiếu Access Token pCloud")
        }
        let host = pcloudAPIHost(profile: profile)
        let filename = (relativePath as NSString).lastPathComponent
        var comps = try Self.requireURLComponents("https://\(host)/uploadfile")
        comps.queryItems = [
            URLQueryItem(name: "access_token", value: token),
            URLQueryItem(name: "folderid", value: "0"),
            URLQueryItem(name: "filename", value: filename),
            URLQueryItem(name: "nopartial", value: "1")
        ]
        let uploadURL = try Self.finalizeURL(comps, label: "pCloud uploadfile")
        var req = URLRequest(url: uploadURL)
        req.httpMethod = "PUT"
        req.timeoutInterval = 600
        let delegate = StreamingUploadProgressDelegate(range: 0.1...0.98, onProgress: onProgress)
        let (data, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, fromFile: localFileURL, delegate: delegate)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              let fid = json["metadata"]?.array?.first?["fileid"]?.int else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Tải lên pCloud thất bại")
        }
        onProgress?(1.0)
        return "\(fid)"
    }

    // MARK: - Provider 6: WebDAV / Nextcloud (Auto-DAV + PROPFIND XML Parser)

    private func listWebDAV(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
        let dirURL = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: path, relativePath: "")
        var req = URLRequest(url: dirURL)
        req.httpMethod = "PROPFIND"
        req.timeoutInterval = 25
        req.setValue("1", forHTTPHeaderField: "Depth")
        req.setValue("application/xml; charset=utf-8", forHTTPHeaderField: "Content-Type")
        req.httpBody = Data("""
        <?xml version="1.0" encoding="utf-8"?>
        <d:propfind xmlns:d="DAV:">
          <d:prop>
            <d:displayname/>
            <d:getcontentlength/>
            <d:getcontenttype/>
            <d:resourcetype/>
          </d:prop>
        </d:propfind>
        """.utf8)
        await LinkedStorageExporter.shared.applyWebDAVAuth(to: &req, secret: secret)
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) || code == 207 else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
        }
        let xml = String(data: data, encoding: .utf8) ?? ""
        return parseWebDAVPropfind(xml: xml, baseEndpointPath: endpoint.path, currentRelativeDir: path, profileID: profile.id)
    }

    private func resolveWebDAVStream(remotePath: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        let endpoint = try await LinkedStorageExporter.shared.resolvedWebDAVEndpoint(profile: profile, secret: secret)
        let targetURL = await LinkedStorageExporter.shared.buildWebDAVURL(endpoint: endpoint, basePath: "", relativePath: remotePath)
        var req = URLRequest(url: targetURL)
        await LinkedStorageExporter.shared.applyWebDAVAuth(to: &req, secret: secret)
        let headers = req.allHTTPHeaderFields ?? [:]
        if !headers.isEmpty {
            CloudHTTPAuthRegistry.shared.register(urlPrefix: targetURL.absoluteString, headers: headers, sourceID: "linked::\(profile.id)")
        }
        return CloudStorageStreamTicket(url: targetURL, headers: headers, suggestedFilename: suggestedName ?? targetURL.lastPathComponent, expiresAt: nil)
    }

    private func parseWebDAVPropfind(xml: String, baseEndpointPath: String, currentRelativeDir: String, profileID: String) -> [CloudStorageItem] {
        let responseRegex = try? NSRegularExpression(pattern: #"<(?:\w+:)?response\b[^>]*>([\s\S]*?)</(?:\w+:)?response>"#, options: [.caseInsensitive])
        let nsXML = xml as NSString
        let matches = responseRegex?.matches(in: xml, range: NSRange(location: 0, length: nsXML.length)) ?? []
        let cleanEndpoint = baseEndpointPath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let cleanCurDir = currentRelativeDir.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        var out: [CloudStorageItem] = []

        for m in matches where m.numberOfRanges > 1 {
            let block = nsXML.substring(with: m.range(at: 1))
            guard let rawHref = firstXMLTagValue(in: block, localName: "href") else { continue }
            let decodedHref = (URL(string: rawHref)?.path ?? rawHref).removingPercentEncoding ?? rawHref
            let trimmedHref = decodedHref.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            var rel = trimmedHref
            if !cleanEndpoint.isEmpty && rel.lowercased().hasPrefix(cleanEndpoint.lowercased()) {
                rel = String(rel.dropFirst(cleanEndpoint.count)).trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            }
            // Skip the directory itself
            if rel.caseInsensitiveCompare(cleanCurDir) == .orderedSame || rel.isEmpty { continue }

            let isFolder = block.range(of: #"<(?:\w+:)?collection\b"#, options: [.regularExpression, .caseInsensitive]) != nil
                || rawHref.hasSuffix("/")
            let name = firstXMLTagValue(in: block, localName: "displayname")
                .flatMap { $0.isEmpty ? nil : $0 }
                ?? (rel as NSString).lastPathComponent
            let size = Int64(firstXMLTagValue(in: block, localName: "getcontentlength") ?? "") ?? 0
            let mime = firstXMLTagValue(in: block, localName: "getcontenttype")
            let fullRel = "/" + rel
            out.append(
                CloudStorageItem(
                    id: fullRel,
                    name: name,
                    path: fullRel,
                    isFolder: isFolder,
                    sizeBytes: size,
                    modifiedAt: nil,
                    mimeType: mime,
                    thumbnailURL: nil,
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: mime),
                    profileID: profileID,
                    extraID: fullRel
                )
            )
        }
        return out.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    // MARK: - Provider 7: Alist / OpenList & MEGA / TeraBox Bridge

    private func listAlist(path: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
        let origin = await LinkedStorageExporter.shared.alistOrigin(from: endpoint)
        var token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
        let targetDir = path.isEmpty ? "/" : (path.hasPrefix("/") ? path : "/\(path)")
        let listURL = try Self.requireURL("\(origin)/api/fs/list")

        for attempt in 0..<2 {
            var req = URLRequest(url: listURL)
            req.httpMethod = "POST"
            req.timeoutInterval = 20
            req.setValue(token, forHTTPHeaderField: "Authorization")
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
            req.httpBody = try? JSONSerialization.data(withJSONObject: [
                "path": targetDir,
                "page": 1,
                "per_page": 200,
                "refresh": false
            ])
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            let json = JSONValue.decodeFast(from: data)
            let apiCode = json?["code"]?.int
            if attempt == 0 && (code == 401 || apiCode == 401) {
                await AlistTokenStore.shared.invalidate(origin: origin, username: secret?.username)
                token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret, forceRefresh: true)
                continue
            }
            guard (200..<300).contains(code), let json, (apiCode ?? 200) == 200 else {
                throw LinkedStorageExporter.ExportError.remoteRejected(apiCode ?? code, json?["message"]?.string ?? "Alist list lỗi")
            }
            let content = json["data"]?["content"]?.array ?? []
            return content.compactMap { entry -> CloudStorageItem? in
                guard let name = entry["name"]?.string else { return nil }
                let isFolder = entry["is_dir"]?.bool ?? false
                let size = Int64(entry["size"]?.double ?? 0)
                let fullPath = joinPath(targetDir, name)
                return CloudStorageItem(
                    id: fullPath,
                    name: name,
                    path: fullPath,
                    isFolder: isFolder,
                    sizeBytes: size,
                    modifiedAt: nil,
                    mimeType: nil,
                    thumbnailURL: entry["thumb"]?.string.flatMap { $0.isEmpty ? nil : $0 },
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                    profileID: profile.id,
                    extraID: fullPath
                )
            }
            .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
        }
        return []
    }

    private func resolveAlistStream(remotePath: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
        let origin = await LinkedStorageExporter.shared.alistOrigin(from: endpoint)
        let token = try await AlistTokenStore.shared.resolveToken(origin: origin, secret: secret)
        let getURL = try Self.requireURL("\(origin)/api/fs/get")
        var req = URLRequest(url: getURL)
        req.httpMethod = "POST"
        req.setValue(token, forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["path": remotePath.hasPrefix("/") ? remotePath : "/\(remotePath)"])
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code),
              let json = JSONValue.decodeFast(from: data),
              let rawStr = json["data"]?["raw_url"]?.string,
              let url = URL(string: rawStr) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, "Không lấy được raw_url từ Alist")
        }
        return CloudStorageStreamTicket(url: url, headers: [:], suggestedFilename: suggestedName ?? json["data"]?["name"]?.string, expiresAt: Date().addingTimeInterval(30 * 60))
    }

    // MARK: - Provider 8: S3 / Cloudflare R2 / MinIO (Paginated ListObjectsV2, Full CRUD + SigV4 Presigned GET)

    private struct S3ResolvedCredentials {
        let endpoint: URL
        let bucket: String
        let region: String
        let accessKey: String
        let secretKey: String
        let virtualHostedStyle: Bool
    }

    private func resolveS3Credentials(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> S3ResolvedCredentials {
        let endpoint = try await LinkedStorageExporter.shared.validatedRemoteURL(from: profile.endpointURL)
        let bucket = (profile.bucket ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard !bucket.isEmpty else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint("Thiếu tên Bucket S3")
        }
        guard let ak = secret?.accessKeyID?.trimmingCharacters(in: .whitespacesAndNewlines), !ak.isEmpty,
              let sk = secret?.secretAccessKey?.trimmingCharacters(in: .whitespacesAndNewlines), !sk.isEmpty else {
            throw LinkedStorageExporter.ExportError.missingCredentials("Cần Access Key và Secret Key")
        }
        let region = (profile.region ?? "auto").trimmingCharacters(in: .whitespacesAndNewlines)
        return S3ResolvedCredentials(
            endpoint: endpoint,
            bucket: bucket,
            region: region.isEmpty ? "auto" : region,
            accessKey: ak,
            secretKey: sk,
            virtualHostedStyle: profile.s3VirtualHostedStyle
        )
    }

    private func normalizeS3Key(_ rawKey: String, bucket: String) -> String {
        var cleanKey = rawKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleanKey.hasPrefix("s3://") {
            cleanKey = String(cleanKey.dropFirst("s3://".count))
            if cleanKey.hasPrefix("\(bucket)/") {
                cleanKey = String(cleanKey.dropFirst(bucket.count + 1))
            }
        }
        cleanKey = cleanKey.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if cleanKey.hasPrefix("\(bucket)/") {
            cleanKey = String(cleanKey.dropFirst(bucket.count + 1))
        }
        return cleanKey
    }

    private func listS3(prefix: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> [CloudStorageItem] {
        let creds = try await resolveS3Credentials(profile: profile, secret: secret)
        let cleanPrefix = prefix.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let s3Prefix = cleanPrefix.isEmpty ? "" : "\(cleanPrefix)/"
        let baseBuilt = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: "",
            relativePath: "",
            virtualHostedStyle: creds.virtualHostedStyle
        )
        let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())

        var out: [CloudStorageItem] = []
        var seenFolderPaths = Set<String>()
        var seenFileKeys = Set<String>()
        var continuationToken: String? = nil

        for _ in 0..<50 {
            try Task.checkCancellation()
            var comps = try Self.requireURLComponents(url: baseBuilt.url)
            var q = [
                URLQueryItem(name: "delimiter", value: "/"),
                URLQueryItem(name: "list-type", value: "2"),
                URLQueryItem(name: "max-keys", value: "1000")
            ]
            if !s3Prefix.isEmpty {
                q.append(URLQueryItem(name: "prefix", value: s3Prefix))
            }
            if let token = continuationToken, !token.isEmpty {
                q.append(URLQueryItem(name: "continuation-token", value: token))
            }
            comps.queryItems = q
            let listURL = try Self.finalizeURL(comps, label: creds.endpoint.absoluteString)

            var req = URLRequest(url: listURL)
            req.timeoutInterval = 25
            for (k, v) in AWSSigV4Signer.signedHeaders(
                method: "GET",
                url: listURL,
                region: creds.region,
                accessKey: creds.accessKey,
                secretKey: creds.secretKey,
                payloadSHA256: emptyHash
            ) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
            let xml = String(data: data, encoding: .utf8) ?? ""

            // Parse folders (<CommonPrefixes><Prefix>...</Prefix></CommonPrefixes>)
            for block in allXMLBlocks(in: xml, localName: "CommonPrefixes") {
                if let p = firstXMLTagValue(in: block, localName: "Prefix") {
                    let trimmed = p.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                    if trimmed == cleanPrefix || trimmed.isEmpty { continue }
                    guard seenFolderPaths.insert(trimmed).inserted else { continue }
                    let name = (trimmed as NSString).lastPathComponent
                    out.append(
                        CloudStorageItem(
                            id: trimmed,
                            name: name,
                            path: trimmed,
                            isFolder: true,
                            sizeBytes: 0,
                            modifiedAt: nil,
                            mimeType: nil,
                            thumbnailURL: nil,
                            mediaKind: nil,
                            profileID: profile.id,
                            extraID: trimmed
                        )
                    )
                }
            }
            // Parse files (<Contents><Key>...</Key><Size>...</Size></Contents>)
            for block in allXMLBlocks(in: xml, localName: "Contents") {
                guard let key = firstXMLTagValue(in: block, localName: "Key"), !key.hasSuffix("/"), key != s3Prefix else { continue }
                guard seenFileKeys.insert(key).inserted else { continue }
                let name = (key as NSString).lastPathComponent
                let size = Int64(firstXMLTagValue(in: block, localName: "Size") ?? "") ?? 0
                out.append(
                    CloudStorageItem(
                        id: key,
                        name: name,
                        path: key,
                        isFolder: false,
                        sizeBytes: size,
                        modifiedAt: nil,
                        mimeType: nil,
                        thumbnailURL: nil,
                        mediaKind: CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                        profileID: profile.id,
                        extraID: key
                    )
                )
            }

            let isTruncated = firstXMLTagValue(in: xml, localName: "IsTruncated")?.lowercased() == "true"
            let nextToken = firstXMLTagValue(in: xml, localName: "NextContinuationToken")
            if isTruncated, let nextToken, !nextToken.isEmpty {
                continuationToken = nextToken
            } else {
                break
            }
        }
        return out.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private func createS3Folder(name: String, inPath: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        let creds = try await resolveS3Credentials(profile: profile, secret: secret)
        let built = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: inPath,
            relativePath: name,
            virtualHostedStyle: creds.virtualHostedStyle,
            isFolder: true
        )
        let emptyData = Data()
        let emptyHash = AWSSigV4Signer.sha256Hex(of: emptyData)
        var req = URLRequest(url: built.url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 30
        for (k, v) in AWSSigV4Signer.signedHeaders(
            method: "PUT",
            url: built.url,
            region: creds.region,
            accessKey: creds.accessKey,
            secretKey: creds.secretKey,
            payloadSHA256: emptyHash,
            extraHeaders: ["content-type": "application/x-directory"]
        ) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, from: emptyData)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "Không tạo được thư mục S3")
        }
    }

    private func listAllS3Keys(under prefix: String, creds: S3ResolvedCredentials) async throws -> [String] {
        let baseBuilt = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: "",
            relativePath: "",
            virtualHostedStyle: creds.virtualHostedStyle
        )
        let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())
        var keys: [String] = []
        var continuationToken: String? = nil

        for _ in 0..<50 {
            try Task.checkCancellation()
            var comps = try Self.requireURLComponents(url: baseBuilt.url)
            var q = [
                URLQueryItem(name: "list-type", value: "2"),
                URLQueryItem(name: "max-keys", value: "1000"),
                URLQueryItem(name: "prefix", value: prefix)
            ]
            if let token = continuationToken, !token.isEmpty {
                q.append(URLQueryItem(name: "continuation-token", value: token))
            }
            comps.queryItems = q
            let listURL = try Self.finalizeURL(comps, label: creds.endpoint.absoluteString)
            var req = URLRequest(url: listURL)
            req.timeoutInterval = 25
            for (k, v) in AWSSigV4Signer.signedHeaders(
                method: "GET",
                url: listURL,
                region: creds.region,
                accessKey: creds.accessKey,
                secretKey: creds.secretKey,
                payloadSHA256: emptyHash
            ) {
                req.setValue(v, forHTTPHeaderField: k)
            }
            let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard (200..<300).contains(code) else {
                throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "")
            }
            let xml = String(data: data, encoding: .utf8) ?? ""
            for block in allXMLBlocks(in: xml, localName: "Contents") {
                if let key = firstXMLTagValue(in: block, localName: "Key"), !key.isEmpty {
                    keys.append(key)
                }
            }
            let isTruncated = firstXMLTagValue(in: xml, localName: "IsTruncated")?.lowercased() == "true"
            let nextToken = firstXMLTagValue(in: xml, localName: "NextContinuationToken")
            if isTruncated, let nextToken, !nextToken.isEmpty {
                continuationToken = nextToken
            } else {
                break
            }
        }
        return keys
    }

    private func copyS3Object(sourceKey: String, destKey: String, isFolder: Bool, creds: S3ResolvedCredentials) async throws {
        let destBuilt = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: "",
            relativePath: destKey,
            virtualHostedStyle: creds.virtualHostedStyle,
            isFolder: isFolder
        )
        let trimmedSource = sourceKey.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let fullSourceKey = isFolder ? "\(trimmedSource)/" : trimmedSource
        let encodedBucket = AWSSigV4Signer.awsEncodeComponent(creds.bucket)
        let copySourceHeader = "/\(encodedBucket)/\(AWSSigV4Signer.awsEncodePath(fullSourceKey))"
        let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())

        var req = URLRequest(url: destBuilt.url)
        req.httpMethod = "PUT"
        req.timeoutInterval = 120
        for (k, v) in AWSSigV4Signer.signedHeaders(
            method: "PUT",
            url: destBuilt.url,
            region: creds.region,
            accessKey: creds.accessKey,
            secretKey: creds.secretKey,
            payloadSHA256: emptyHash,
            extraHeaders: ["x-amz-copy-source": copySourceHeader]
        ) {
            req.setValue(v, forHTTPHeaderField: k)
        }
        let (data, resp) = try await MeineNetwork.ephemeralSession.upload(for: req, from: Data())
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        let body = String(data: data.prefix(400), encoding: .utf8) ?? ""
        guard (200..<300).contains(code), !body.contains("<Error>") else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, body.isEmpty ? "S3 CopyObject thất bại" : body)
        }
    }

    private func deleteS3SingleObject(key: String, isFolder: Bool, creds: S3ResolvedCredentials) async throws {
        let built = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: "",
            relativePath: key,
            virtualHostedStyle: creds.virtualHostedStyle,
            isFolder: isFolder
        )
        var del = URLRequest(url: built.url)
        del.httpMethod = "DELETE"
        del.timeoutInterval = 30
        let emptyHash = AWSSigV4Signer.sha256Hex(of: Data())
        for (k, v) in AWSSigV4Signer.signedHeaders(
            method: "DELETE",
            url: built.url,
            region: creds.region,
            accessKey: creds.accessKey,
            secretKey: creds.secretKey,
            payloadSHA256: emptyHash
        ) {
            del.setValue(v, forHTTPHeaderField: k)
        }
        let (data, resp) = try await MeineNetwork.ephemeralSession.data(for: del)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) || code == 404 else {
            throw LinkedStorageExporter.ExportError.remoteRejected(code, String(data: data.prefix(160), encoding: .utf8) ?? "Không xoá được đối tượng S3")
        }
    }

    private func deleteS3Path(_ remotePath: String, isDirectory: Bool, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        let creds = try await resolveS3Credentials(profile: profile, secret: secret)
        let cleanKey = normalizeS3Key(remotePath, bucket: creds.bucket)
        guard !cleanKey.isEmpty else { return }

        if !isDirectory {
            try await deleteS3SingleObject(key: cleanKey, isFolder: false, creds: creds)
            return
        }

        let folderPrefix = "\(cleanKey)/"
        let childKeys = try await listAllS3Keys(under: folderPrefix, creds: creds)
        for key in childKeys {
            try await deleteS3SingleObject(key: key, isFolder: key.hasSuffix("/"), creds: creds)
        }
        try? await deleteS3SingleObject(key: cleanKey, isFolder: true, creds: creds)
    }

    private func renameS3Item(item: CloudStorageItem, to newName: String, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws {
        let creds = try await resolveS3Credentials(profile: profile, secret: secret)
        let oldKey = normalizeS3Key(item.path, bucket: creds.bucket)
        guard !oldKey.isEmpty else { return }
        let parent = (oldKey as NSString).deletingLastPathComponent
        let newKey = (parent.isEmpty || parent == "/" || parent == ".") ? newName : "\(parent)/\(newName)"
        guard oldKey != newKey else { return }

        if !item.isFolder {
            try await copyS3Object(sourceKey: oldKey, destKey: newKey, isFolder: false, creds: creds)
            try await deleteS3SingleObject(key: oldKey, isFolder: false, creds: creds)
            return
        }

        let oldPrefix = "\(oldKey)/"
        let newPrefix = "\(newKey)/"
        let childKeys = try await listAllS3Keys(under: oldPrefix, creds: creds)
        if childKeys.isEmpty {
            try await createS3Folder(name: newName, inPath: (parent == "/" || parent == ".") ? "" : parent, profile: profile, secret: secret)
            try? await deleteS3SingleObject(key: oldKey, isFolder: true, creds: creds)
            return
        }
        for key in childKeys {
            let suffix = key.hasPrefix(oldPrefix) ? String(key.dropFirst(oldPrefix.count)) : key
            let destObjKey = newPrefix + suffix
            let isMarker = key.hasSuffix("/")
            try await copyS3Object(sourceKey: key, destKey: destObjKey, isFolder: isMarker, creds: creds)
            try await deleteS3SingleObject(key: key, isFolder: isMarker, creds: creds)
        }
    }

    private func resolveS3Stream(canonicalKey: String, suggestedName: String?, profile: LinkedStorageProfile, secret: LinkedStorageSecret?) async throws -> CloudStorageStreamTicket {
        let creds = try await resolveS3Credentials(profile: profile, secret: secret)
        let cleanKey = normalizeS3Key(canonicalKey, bucket: creds.bucket)
        let built = AWSSigV4Signer.buildS3ObjectURL(
            endpoint: creds.endpoint,
            bucket: creds.bucket,
            basePath: "",
            relativePath: cleanKey,
            virtualHostedStyle: creds.virtualHostedStyle
        )
        guard let signed = AWSSigV4Signer.presignedGetURL(
            url: built.url,
            region: creds.region,
            accessKey: creds.accessKey,
            secretKey: creds.secretKey,
            expiresSeconds: 7200
        ) else {
            throw LinkedStorageExporter.ExportError.invalidEndpoint(built.url.absoluteString)
        }
        return CloudStorageStreamTicket(url: signed, headers: [:], suggestedFilename: suggestedName ?? (cleanKey as NSString).lastPathComponent, expiresAt: Date().addingTimeInterval(7000))
    }

    // MARK: - Provider 9 & 10: Local Documents & Security-Scoped Bookmark

    private func listLocalDocuments(path: String, profile: LinkedStorageProfile) throws -> [CloudStorageItem] {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
        let defaultSub = LinkedStoragePathBuilder.normalizeBasePath(profile.relativeDocumentsSubpath ?? "MeineDownloads")
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let targetRel = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let effectiveRel = targetRel.isEmpty ? (defaultSub.isEmpty ? "MeineDownloads" : defaultSub) : targetRel
        let dirURL = docs.appendingPathComponent(effectiveRel, isDirectory: true)
        try? FileManager.default.createDirectory(at: dirURL, withIntermediateDirectories: true)
        return listLocalDirectory(dirURL, relativePrefix: effectiveRel, profileID: profile.id)
    }

    private func listLocalBookmark(path: String, profile: LinkedStorageProfile) throws -> [CloudStorageItem] {
        guard let b64 = profile.bookmarkBase64, let data = Data(base64Encoded: b64) else {
            throw LinkedStorageExporter.ExportError.invalidBookmark
        }
        var stale = false
        guard let root = try? URL(resolvingBookmarkData: data, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) else {
            throw LinkedStorageExporter.ExportError.invalidBookmark
        }
        let accessed = root.startAccessingSecurityScopedResource()
        defer { if accessed { root.stopAccessingSecurityScopedResource() } }
        let rel = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let dirURL = rel.isEmpty ? root : root.appendingPathComponent(rel, isDirectory: true)
        return listLocalDirectory(dirURL, relativePrefix: rel, profileID: profile.id)
    }

    private func listLocalDirectory(_ dirURL: URL, relativePrefix: String, profileID: String) -> [CloudStorageItem] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let showHidden = UserDefaults.standard.bool(forKey: "meine.files.showHidden")
        let options: FileManager.DirectoryEnumerationOptions = showHidden ? [] : [.skipsHiddenFiles]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dirURL, includingPropertiesForKeys: keys, options: options) else {
            return []
        }
        return urls.map { u in
            let vals = try? u.resourceValues(forKeys: Set(keys))
            let isDir = vals?.isDirectory ?? false
            let size = Int64(vals?.fileSize ?? 0)
            let name = u.lastPathComponent
            let rel = relativePrefix.isEmpty ? name : "\(relativePrefix)/\(name)"
            return CloudStorageItem(
                id: rel,
                name: name,
                path: rel,
                isFolder: isDir,
                sizeBytes: size,
                modifiedAt: vals?.contentModificationDate,
                mimeType: nil,
                thumbnailURL: nil,
                mediaKind: isDir ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                profileID: profileID,
                extraID: rel
            )
        }
        .sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    // MARK: - Helpers

    private func joinPath(_ a: String, _ b: String) -> String {
        let left = LinkedStoragePathBuilder.normalizeBasePath(a)
        let right = b.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        if right.isEmpty { return left.isEmpty ? "/" : left }
        return (left.isEmpty ? "" : left) + "/" + right
    }

    private func firstXMLTagValue(in xml: String, localName: String) -> String? {
        let pattern = "<(?:\\w+:)?\(localName)\\b[^>]*>([\\s\\S]*?)</(?:\\w+:)?\(localName)>"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let match = re.firstMatch(in: xml, range: NSRange(location: 0, length: (xml as NSString).length)),
              match.numberOfRanges > 1 else {
            return nil
        }
        return decodeXMLEntities((xml as NSString).substring(with: match.range(at: 1)).trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func allXMLBlocks(in xml: String, localName: String) -> [String] {
        let pattern = "<(?:\\w+:)?\(localName)\\b[^>]*>([\\s\\S]*?)</(?:\\w+:)?\(localName)>"
        guard let re = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = xml as NSString
        return re.matches(in: xml, range: NSRange(location: 0, length: ns.length)).compactMap { m in
            m.numberOfRanges > 1 ? ns.substring(with: m.range(at: 1)) : nil
        }
    }

    private func decodeXMLEntities(_ s: String) -> String {
        s.replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
    }
}
