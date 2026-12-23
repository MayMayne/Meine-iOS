import CoreImage
import CoreImage.CIFilterBuiltins
import Darwin
import Foundation
import Network
import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Wi-Fi WebDAV + Browser Transfer Server Models

enum WiFiServerRootFolder: String, CaseIterable, Identifiable, Codable, Sendable {
    case documents
    case downloads
    case studioExports

    var id: String { rawValue }

    var title: String {
        switch self {
        case .documents: return "Documents (Tất cả tệp Meine)"
        case .downloads: return "Downloads (MeineDownloads)"
        case .studioExports: return "StudioExports (Xuất nhạc/video)"
        }
    }

    var shortTitle: String {
        switch self {
        case .documents: return "Documents"
        case .downloads: return "Downloads"
        case .studioExports: return "StudioExports"
        }
    }

    var symbol: String {
        switch self {
        case .documents: return "folder.fill"
        case .downloads: return "arrow.down.circle.fill"
        case .studioExports: return "waveform.badge.plus"
        }
    }

    func resolvedURL() -> URL {
        switch self {
        case .documents:
            return LocalFileManagerView.documentsRootURL()
        case .downloads:
            return LocalFileManagerView.downloadsRootURL()
        case .studioExports:
            return AudioStudioEngine.studioExportsDirectory()
        }
    }
}

struct WiFiTransferLogEntry: Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var timestamp: Date = Date()
    var method: String
    var path: String
    var statusCode: Int
    var byteCount: Int64
    var clientIP: String
}

private struct WebDAVRuntimeConfig: Sendable {
    var rootURL: URL
    var requireAuth: Bool
    var username: String
    var password: String
    var isReadOnly: Bool
    var moveDeletedToTrash: Bool
}

// MARK: - LocalWiFiWebDAVServer (@MainActor @Observable)

@MainActor
final class LocalWiFiWebDAVServer: ObservableObject {
    static let shared = LocalWiFiWebDAVServer()

    private static let portDefaultsKey = "meine.wifi.dav.port"
    private static let rootDefaultsKey = "meine.wifi.dav.root"
    private static let authEnabledDefaultsKey = "meine.wifi.dav.authEnabled"
    private static let authUserDefaultsKey = "meine.wifi.dav.authUser"
    private static let readOnlyDefaultsKey = "meine.wifi.dav.readOnly"
    private static let trashDeleteDefaultsKey = "meine.wifi.dav.trashDelete"
    private static let passwordKeychainAccount = "meine.wifi.dav.password"

    // Configurable settings
    @Published var port: Int {
        didSet {
            let clamped = min(65_535, max(1024, port))
            if clamped != port { port = clamped; return }
            UserDefaults.standard.set(port, forKey: Self.portDefaultsKey)
        }
    }

    @Published var rootFolder: WiFiServerRootFolder {
        didSet {
            UserDefaults.standard.set(rootFolder.rawValue, forKey: Self.rootDefaultsKey)
            syncLiveConfigToEngine()
        }
    }

    @Published var customRootURL: URL? = nil {
        didSet { syncLiveConfigToEngine() }
    }

    @Published var requireAuth: Bool {
        didSet {
            UserDefaults.standard.set(requireAuth, forKey: Self.authEnabledDefaultsKey)
            syncLiveConfigToEngine()
        }
    }

    @Published var authUsername: String {
        didSet {
            UserDefaults.standard.set(authUsername, forKey: Self.authUserDefaultsKey)
            syncLiveConfigToEngine()
        }
    }

    @Published var authPassword: String {
        didSet {
            if authPassword.isEmpty {
                KeychainStore.remove(account: Self.passwordKeychainAccount)
            } else {
                KeychainStore.set(Data(authPassword.utf8), account: Self.passwordKeychainAccount)
            }
            syncLiveConfigToEngine()
        }
    }

    @Published var isReadOnly: Bool {
        didSet {
            UserDefaults.standard.set(isReadOnly, forKey: Self.readOnlyDefaultsKey)
            syncLiveConfigToEngine()
        }
    }

    @Published var moveDeletedToTrash: Bool {
        didSet {
            UserDefaults.standard.set(moveDeletedToTrash, forKey: Self.trashDeleteDefaultsKey)
            syncLiveConfigToEngine()
        }
    }

    // Live runtime state
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var boundPort: UInt16 = 0
    @Published private(set) var localIPAddress: String? = nil
    @Published private(set) var activeConnectionCount: Int = 0
    @Published private(set) var totalBytesServed: Int64 = 0
    @Published private(set) var totalBytesReceived: Int64 = 0
    @Published private(set) var statusError: String? = nil
    @Published private(set) var activityLog: [WiFiTransferLogEntry] = []

    private var engine: WebDAVServerEngine?
    private var backgroundTaskID: UIBackgroundTaskIdentifier = .invalid
    private var bgObserver: NSObjectProtocol?
    private var fgObserver: NSObjectProtocol?

    var effectiveRootURL: URL {
        customRootURL ?? rootFolder.resolvedURL()
    }

    var serverURLString: String? {
        guard isRunning, boundPort > 0 else { return nil }
        let host = localIPAddress ?? "127.0.0.1"
        return "http://\(host):\(boundPort)"
    }

    init() {
        let defaults = UserDefaults.standard
        let savedPort = defaults.integer(forKey: Self.portDefaultsKey)
        self._port = Published(initialValue: (1024...65_535).contains(savedPort) ? savedPort : 8080)
        self._rootFolder = Published(initialValue: defaults.string(forKey: Self.rootDefaultsKey).flatMap(WiFiServerRootFolder.init(rawValue:)) ?? .documents)
        self._requireAuth = Published(initialValue: defaults.bool(forKey: Self.authEnabledDefaultsKey))
        self._authUsername = Published(initialValue: defaults.string(forKey: Self.authUserDefaultsKey) ?? "meine")
        if let pwData = KeychainStore.get(account: Self.passwordKeychainAccount),
           let pw = String(data: pwData, encoding: .utf8) {
            self._authPassword = Published(initialValue: pw)
        } else {
            self._authPassword = Published(initialValue: "")
        }
        self._isReadOnly = Published(initialValue: defaults.bool(forKey: Self.readOnlyDefaultsKey))
        self._moveDeletedToTrash = Published(initialValue: defaults.object(forKey: Self.trashDeleteDefaultsKey) as? Bool ?? true)
        self._localIPAddress = Published(initialValue: Self.discoverLANIPv4())

        registerBackgroundLifecycleObservers()
    }

    // MARK: - Server Lifecycle

    func start() async {
        stop()
        statusError = nil

        let root = effectiveRootURL
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        localIPAddress = Self.discoverLANIPv4()

        let snapshot = currentRuntimeConfig()
        let newEngine = WebDAVServerEngine(
            config: snapshot,
            onConnectionDelta: { [weak self] delta in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.activeConnectionCount = max(0, self.activeConnectionCount + delta)
                }
            },
            onTransferComplete: { [weak self] entry, sentBytes, recvBytes in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.totalBytesServed += max(0, sentBytes)
                    self.totalBytesReceived += max(0, recvBytes)
                    self.activityLog.insert(entry, at: 0)
                    if self.activityLog.count > 100 {
                        self.activityLog.removeLast(self.activityLog.count - 100)
                    }
                }
            },
            onUnexpectedStop: { [weak self] message in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isRunning = false
                    self.boundPort = 0
                    self.statusError = message
                    self.endBackgroundKeepAlive()
                }
            }
        )

        do {
            let assigned = try await newEngine.start(preferredPort: UInt16(clamping: port))
            self.engine = newEngine
            self.boundPort = assigned
            self.isRunning = true
            self.statusError = nil
            beginBackgroundKeepAlive()
            HapticTap.success()
        } catch {
            newEngine.stop()
            self.engine = nil
            self.boundPort = 0
            self.isRunning = false
            self.statusError = error.localizedDescription
            HapticTap.warning()
        }
    }

    func stop() {
        engine?.stop()
        engine = nil
        isRunning = false
        boundPort = 0
        activeConnectionCount = 0
        endBackgroundKeepAlive()
    }

    func restart() async {
        stop()
        await start()
    }

    func refreshNetworkAddress() {
        localIPAddress = Self.discoverLANIPv4()
    }

    func clearLog() {
        activityLog.removeAll()
        totalBytesServed = 0
        totalBytesReceived = 0
    }

    private func currentRuntimeConfig() -> WebDAVRuntimeConfig {
        WebDAVRuntimeConfig(
            rootURL: effectiveRootURL,
            requireAuth: requireAuth,
            username: authUsername.trimmingCharacters(in: .whitespacesAndNewlines),
            password: authPassword,
            isReadOnly: isReadOnly,
            moveDeletedToTrash: moveDeletedToTrash
        )
    }

    private func syncLiveConfigToEngine() {
        engine?.updateConfig(currentRuntimeConfig())
    }

    // MARK: - Background Keep-Alive (`UIApplication.shared.beginBackgroundTask`)

    private func registerBackgroundLifecycleObservers() {
        bgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.isRunning else { return }
                self.beginBackgroundKeepAlive()
            }
        }
        fgObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willEnterForegroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.localIPAddress = Self.discoverLANIPv4()
            }
        }
    }

    private func beginBackgroundKeepAlive() {
        guard backgroundTaskID == .invalid else { return }
        backgroundTaskID = UIApplication.shared.beginBackgroundTask(withName: "MeineWiFiWebDAVServer") { [weak self] in
            Task { @MainActor [weak self] in
                self?.endBackgroundKeepAlive()
            }
        }
    }

    private func endBackgroundKeepAlive() {
        guard backgroundTaskID != .invalid else { return }
        let id = backgroundTaskID
        backgroundTaskID = .invalid
        UIApplication.shared.endBackgroundTask(id)
    }

    // MARK: - LAN IPv4 Discovery (`getifaddrs` prioritizing en0 / en1 / bridge100)

    nonisolated static func discoverLANIPv4() -> String? {
        var ifaddr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddr) == 0, let firstAddr = ifaddr else {
            return nil
        }
        defer { freeifaddrs(ifaddr) }

        var candidates: [(priority: Int, ip: String)] = []
        var ptr: UnsafeMutablePointer<ifaddrs>? = firstAddr

        while let current = ptr {
            defer { ptr = current.pointee.ifa_next }
            let flags = Int32(current.pointee.ifa_flags)
            guard (flags & IFF_UP) != 0,
                  (flags & IFF_RUNNING) != 0,
                  (flags & IFF_LOOPBACK) == 0,
                  let addr = current.pointee.ifa_addr,
                  addr.pointee.sa_family == UInt8(AF_INET) else {
                continue
            }

            var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let res = getnameinfo(
                addr,
                socklen_t(addr.pointee.sa_len),
                &hostname,
                socklen_t(hostname.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            guard res == 0 else { continue }
            let ip = String(cString: hostname)
            guard !ip.isEmpty, !ip.hasPrefix("169.254."), ip != "0.0.0.0" else { continue }

            let name = String(cString: current.pointee.ifa_name)
            let priority: Int
            switch name {
            case "en0": priority = 0        // Primary Wi-Fi
            case "en1": priority = 1        // Secondary Wi-Fi / USB Ethernet
            case "bridge100": priority = 2  // Personal Hotspot
            default:
                priority = name.hasPrefix("en") ? 3 : 10
            }
            candidates.append((priority, ip))
        }
        return candidates.sorted { $0.priority < $1.priority }.first?.ip
    }

    // MARK: - QR Code Generator (`CIQRCodeGenerator`)

    static func generateQRCodeImage(for text: String) -> UIImage? {
        guard !text.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: 10, y: 10))
        let context = CIContext()
        guard let cg = context.createCGImage(scaled, from: scaled.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}

// MARK: - Off-MainActor NWListener WebDAV RFC 4918 + Modern Web UI Engine

private final class WebDAVServerEngine: @unchecked Sendable {
    private let configLock = NSLock()
    private var config: WebDAVRuntimeConfig
    private let queue = DispatchQueue(label: "meine.wifi.webdav.server", attributes: .concurrent)
    private var listener: NWListener?
    private var isStopped = false

    private let onConnectionDelta: @Sendable (Int) -> Void
    private let onTransferComplete: @Sendable (WiFiTransferLogEntry, Int64, Int64) -> Void
    private let onUnexpectedStop: @Sendable (String) -> Void

    init(
        config: WebDAVRuntimeConfig,
        onConnectionDelta: @escaping @Sendable (Int) -> Void,
        onTransferComplete: @escaping @Sendable (WiFiTransferLogEntry, Int64, Int64) -> Void,
        onUnexpectedStop: @escaping @Sendable (String) -> Void
    ) {
        self.config = config
        self.onConnectionDelta = onConnectionDelta
        self.onTransferComplete = onTransferComplete
        self.onUnexpectedStop = onUnexpectedStop
    }

    func updateConfig(_ newConfig: WebDAVRuntimeConfig) {
        configLock.withLock { config = newConfig }
    }

    private func snapshotConfig() -> WebDAVRuntimeConfig {
        configLock.withLock { config }
    }

    func start(preferredPort: UInt16) async throws -> UInt16 {
        // Try preferredPort first, then fallback to preferredPort+1..+5, finally `.any`
        var candidatePorts: [NWEndpoint.Port] = []
        for offset: UInt16 in 0...5 {
            let p = preferredPort &+ offset
            if p >= 1024, let nwPort = NWEndpoint.Port(rawValue: p) {
                candidatePorts.append(nwPort)
            }
        }
        candidatePorts.append(.any)

        var lastError: Error = RemoteProtocolError.connectionFailed("Không thể mở cổng mạng cục bộ.")
        for candidate in candidatePorts {
            do {
                return try await bindListener(on: candidate)
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    private func bindListener(on port: NWEndpoint.Port) async throws -> UInt16 {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let nwListener = try NWListener(using: params, on: port)

        return try await withCheckedThrowingContinuation { cont in
            let lock = NSLock()
            var resumed = false
            func finish(_ result: Result<UInt16, Error>) {
                let shouldResume: Bool = lock.withLock {
                    if resumed { return false }
                    resumed = true
                    return true
                }
                if shouldResume { cont.resume(with: result) }
            }

            nwListener.stateUpdateHandler = { [weak self, weak nwListener] state in
                switch state {
                case .ready:
                    if let assigned = nwListener?.port?.rawValue, assigned > 0 {
                        self?.configLock.withLock {
                            self?.listener = nwListener
                            self?.isStopped = false
                        }
                        finish(.success(assigned))
                    } else {
                        nwListener?.cancel()
                        finish(.failure(RemoteProtocolError.connectionFailed("Không thể gán cổng TCP.")))
                    }
                case .failed(let err):
                    nwListener?.cancel()
                    let alreadyStarted = lock.withLock { resumed }
                    if !alreadyStarted {
                        finish(.failure(err))
                    } else if let self, !self.configLock.withLock({ self.isStopped }) {
                        self.onUnexpectedStop("Máy chủ Wi-Fi bị gián đoạn: \(err.localizedDescription)")
                    }
                case .cancelled:
                    finish(.failure(RemoteProtocolError.cancelled))
                default:
                    break
                }
            }

            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleNewConnection(conn)
            }
            nwListener.start(queue: queue)
        }
    }

    func stop() {
        let oldListener: NWListener? = configLock.withLock {
            isStopped = true
            let l = listener
            listener = nil
            return l
        }
        oldListener?.stateUpdateHandler = nil
        oldListener?.newConnectionHandler = nil
        oldListener?.cancel()
    }

    // MARK: - Connection Lifecycle & HTTP Request Handling

    private func handleNewConnection(_ conn: NWConnection) {
        onConnectionDelta(1)
        let clientIP = Self.extractClientIP(from: conn.endpoint)
        conn.start(queue: queue)

        Task.detached(priority: .userInitiated) { [weak self] in
            defer {
                conn.cancel()
                self?.onConnectionDelta(-1)
            }
            guard let self else { return }
            await self.processHTTPConnection(conn, clientIP: clientIP)
        }
    }

    private struct HTTPRequestHead {
        var method: String
        var rawTarget: String
        var path: String
        var queryItems: [String: String]
        var headers: [String: String] // lowercased keys
        var initialBody: Data
    }

    private func processHTTPConnection(_ conn: NWConnection, clientIP: String) async {
        guard let req = await readHTTPRequestHead(from: conn) else {
            return
        }
        let cfg = snapshotConfig()

        // 1. Optional Basic Auth enforcement (constant-time comparison)
        if cfg.requireAuth && !cfg.username.isEmpty {
            if !Self.verifyBasicAuth(header: req.headers["authorization"], username: cfg.username, password: cfg.password) {
                let resp = "HTTP/1.1 401 Unauthorized\r\nWWW-Authenticate: Basic realm=\"Meine Wi-Fi Drive\", charset=\"UTF-8\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
                _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
                log(method: req.method, path: req.path, status: 401, bytes: 0, sent: 0, recv: 0, ip: clientIP)
                return
            }
        }

        // 2. Read-only mode guard for write methods
        let writeMethods: Set<String> = ["PUT", "POST", "MKCOL", "DELETE", "MOVE", "COPY"]
        if cfg.isReadOnly && writeMethods.contains(req.method) {
            await sendSimpleResponse(conn, status: "403 Forbidden", body: "Máy chủ đang ở chế độ chỉ đọc (Read-Only).")
            log(method: req.method, path: req.path, status: 403, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }

        // 3. Route Web UI upload endpoint (`POST /__upload`)
        if req.method == "POST" && req.path == "/__upload" {
            await handleWebUIUpload(req: req, conn: conn, cfg: cfg, clientIP: clientIP)
            return
        }

        // 4. Resolve and strictly sandbox target filesystem URL
        guard let targetURL = Self.resolveSandboxedURL(requestPath: req.path, rootURL: cfg.rootURL) else {
            await sendSimpleResponse(conn, status: "403 Forbidden", body: "Đường dẫn không hợp lệ.")
            log(method: req.method, path: req.path, status: 403, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }

        // 5. Dispatch HTTP & WebDAV RFC 4918 methods
        switch req.method {
        case "OPTIONS":
            let headers = [
                "HTTP/1.1 200 OK",
                "DAV: 1, 2",
                "MS-Author-Via: DAV",
                "Allow: OPTIONS, GET, HEAD, PUT, POST, DELETE, PROPFIND, MKCOL, MOVE, COPY",
                "Content-Length: 0",
                "Connection: close",
                "", ""
            ].joined(separator: "\r\n")
            _ = try? await sendAll(conn, data: Data(headers.utf8), isFinal: true)
            log(method: "OPTIONS", path: req.path, status: 200, bytes: 0, sent: 0, recv: 0, ip: clientIP)

        case "PROPFIND":
            await handlePropfind(req: req, targetURL: targetURL, cfg: cfg, conn: conn, clientIP: clientIP)

        case "GET", "HEAD":
            await handleGetOrHead(req: req, targetURL: targetURL, cfg: cfg, conn: conn, clientIP: clientIP)

        case "PUT":
            await handlePut(req: req, targetURL: targetURL, conn: conn, clientIP: clientIP)

        case "MKCOL":
            await handleMkcol(targetURL: targetURL, reqPath: req.path, conn: conn, clientIP: clientIP)

        case "DELETE":
            await handleDelete(targetURL: targetURL, reqPath: req.path, cfg: cfg, conn: conn, clientIP: clientIP)

        case "MOVE", "COPY":
            await handleMoveOrCopy(req: req, sourceURL: targetURL, cfg: cfg, conn: conn, clientIP: clientIP)

        default:
            await sendSimpleResponse(conn, status: "405 Method Not Allowed", body: "Phương thức không được hỗ trợ.")
            log(method: req.method, path: req.path, status: 405, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    // MARK: - WebDAV PROPFIND (RFC 4918 Depth 0 & 1)

    private func handlePropfind(
        req: HTTPRequestHead,
        targetURL: URL,
        cfg: WebDAVRuntimeConfig,
        conn: NWConnection,
        clientIP: String
    ) async {
        // Drain small XML request body if present
        if let lenStr = req.headers["content-length"], let len = Int(lenStr), len > req.initialBody.count, len <= 65_536 {
            let remaining = len - req.initialBody.count
            _ = await readExactLimited(from: conn, count: remaining)
        }

        let fm = FileManager.default
        var isDirObj: ObjCBool = false
        guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDirObj) else {
            await sendSimpleResponse(conn, status: "404 Not Found", body: "Not Found")
            log(method: "PROPFIND", path: req.path, status: 404, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }

        let depthRaw = (req.headers["depth"] ?? "1").trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let includeChildren = (depthRaw != "0") && isDirObj.boolValue

        var xml = "<?xml version=\"1.0\" encoding=\"utf-8\"?>\n"
        xml += "<D:multistatus xmlns:D=\"DAV:\">\n"
        xml += Self.propfindResponseXML(for: targetURL, rootURL: cfg.rootURL, isDirectory: isDirObj.boolValue)

        if includeChildren {
            let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .creationDateKey]
            if let children = try? fm.contentsOfDirectory(at: targetURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) {
                let sorted = children.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
                for child in sorted {
                    let vals = try? child.resourceValues(forKeys: Set(keys))
                    xml += Self.propfindResponseXML(for: child, rootURL: cfg.rootURL, isDirectory: vals?.isDirectory == true)
                }
            }
        }
        xml += "</D:multistatus>\n"

        let bodyData = Data(xml.utf8)
        let header = [
            "HTTP/1.1 207 Multi-Status",
            "DAV: 1, 2",
            "Content-Type: application/xml; charset=utf-8",
            "Content-Length: \(bodyData.count)",
            "Connection: close",
            "", ""
        ].joined(separator: "\r\n")
        _ = try? await sendAll(conn, data: Data(header.utf8), isFinal: false)
        _ = try? await sendAll(conn, data: bodyData, isFinal: true)
        log(method: "PROPFIND", path: req.path, status: 207, bytes: Int64(bodyData.count), sent: Int64(bodyData.count), recv: 0, ip: clientIP)
    }

    // MARK: - GET & HEAD (HTTP Range Streaming + Modern Dark Glass Web UI)

    private func handleGetOrHead(
        req: HTTPRequestHead,
        targetURL: URL,
        cfg: WebDAVRuntimeConfig,
        conn: NWConnection,
        clientIP: String
    ) async {
        let fm = FileManager.default
        var isDirObj: ObjCBool = false
        guard fm.fileExists(atPath: targetURL.path, isDirectory: &isDirObj) else {
            await sendSimpleResponse(conn, status: "404 Not Found", body: "Không tìm thấy tệp hoặc thư mục.")
            log(method: req.method, path: req.path, status: 404, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }

        if isDirObj.boolValue || req.queryItems["ui"] == "1" {
            let html = Self.renderWebUIHTML(
                directoryURL: isDirObj.boolValue ? targetURL : targetURL.deletingLastPathComponent(),
                rootURL: cfg.rootURL,
                requestPath: req.path,
                isReadOnly: cfg.isReadOnly
            )
            let data = Data(html.utf8)
            let header = [
                "HTTP/1.1 200 OK",
                "Content-Type: text/html; charset=utf-8",
                "Content-Length: \(data.count)",
                "Cache-Control: no-cache",
                "Connection: close",
                "", ""
            ].joined(separator: "\r\n")
            _ = try? await sendAll(conn, data: Data(header.utf8), isFinal: req.method == "HEAD")
            if req.method != "HEAD" {
                _ = try? await sendAll(conn, data: data, isFinal: true)
            }
            log(method: req.method, path: req.path, status: 200, bytes: Int64(data.count), sent: req.method == "HEAD" ? 0 : Int64(data.count), recv: 0, ip: clientIP)
            return
        }

        // Regular File Serving with RFC 7233 Byte Range Support
        let attrs = try? fm.attributesOfItem(atPath: targetURL.path)
        let totalSize = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        let modDate = (attrs?[.modificationDate] as? Date) ?? Date()
        let mime = Self.mimeType(for: targetURL.lastPathComponent)
        let forceDownload = req.queryItems["dl"] == "1"

        var start: Int64 = 0
        var end: Int64 = max(0, totalSize - 1)
        var isPartial = false

        if let rangeHdr = req.headers["range"], totalSize > 0 {
            if let parsed = Self.parseRangeHeader(rangeHdr, totalSize: totalSize) {
                start = parsed.start
                end = parsed.end
                isPartial = true
            } else {
                let hdr = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(totalSize)\r\nConnection: close\r\n\r\n"
                _ = try? await sendAll(conn, data: Data(hdr.utf8), isFinal: true)
                log(method: req.method, path: req.path, status: 416, bytes: 0, sent: 0, recv: 0, ip: clientIP)
                return
            }
        }

        let contentLength = totalSize > 0 ? max(0, end - start + 1) : 0
        let statusCode = isPartial ? 206 : 200
        let statusText = isPartial ? "206 Partial Content" : "200 OK"

        var lines = [
            "HTTP/1.1 \(statusText)",
            "Content-Type: \(mime)",
            "Accept-Ranges: bytes",
            "Content-Length: \(contentLength)",
            "Last-Modified: \(Self.formatRFC1123Date(modDate))"
        ]
        if isPartial {
            lines.append("Content-Range: bytes \(start)-\(end)/\(totalSize)")
        }
        if forceDownload {
            let safeASCII = targetURL.lastPathComponent.replacingOccurrences(of: "\"", with: "")
            let encoded = targetURL.lastPathComponent.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? safeASCII
            lines.append("Content-Disposition: attachment; filename=\"\(safeASCII)\"; filename*=UTF-8''\(encoded)")
        }
        lines.append("Connection: close")
        lines.append("")
        lines.append("")

        do {
            try await sendAll(conn, data: Data(lines.joined(separator: "\r\n").utf8), isFinal: req.method == "HEAD" || contentLength == 0)
            if req.method == "HEAD" || contentLength == 0 {
                log(method: req.method, path: req.path, status: statusCode, bytes: 0, sent: 0, recv: 0, ip: clientIP)
                return
            }

            let fh = try FileHandle(forReadingFrom: targetURL)
            defer { try? fh.close() }
            if start > 0 {
                try fh.seek(toOffset: UInt64(start))
            }

            var remaining = contentLength
            var sentTotal: Int64 = 0
            let chunkSize = 128 * 1024

            while remaining > 0 {
                let toRead = Int(min(Int64(chunkSize), remaining))
                let chunk: Data = try autoreleasepool {
                    try fh.read(upToCount: toRead) ?? Data()
                }
                if chunk.isEmpty { break }
                remaining -= Int64(chunk.count)
                sentTotal += Int64(chunk.count)
                try await sendAll(conn, data: chunk, isFinal: remaining == 0)
            }
            log(method: req.method, path: req.path, status: statusCode, bytes: sentTotal, sent: sentTotal, recv: 0, ip: clientIP)
        } catch {
            // Client disconnected mid-stream (normal during video seeking)
        }
    }

    // MARK: - Streaming PUT (Zero-RAM Disk Upload + 100-Continue + Chunked Transfer-Encoding)

    private func handlePut(
        req: HTTPRequestHead,
        targetURL: URL,
        conn: NWConnection,
        clientIP: String
    ) async {
        let fm = FileManager.default
        let existed = fm.fileExists(atPath: targetURL.path)
        let parentDir = targetURL.deletingLastPathComponent()

        do {
            try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)
            if let expect = req.headers["expect"], expect.lowercased().contains("100-continue") {
                try await sendAll(conn, data: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), isFinal: false)
            }

            let tempURL = parentDir.appendingPathComponent(".meine-dav-put-\(UUID().uuidString).tmp")
            guard fm.createFile(atPath: tempURL.path, contents: nil) else {
                await sendSimpleResponse(conn, status: "500 Internal Server Error", body: "Không thể tạo tệp tạm.")
                return
            }

            let outHandle = try FileHandle(forWritingTo: tempURL)
            var receivedBytes: Int64 = 0

            do {
                let isChunked = (req.headers["transfer-encoding"] ?? "").lowercased().contains("chunked")
                if isChunked {
                    receivedBytes = try await streamChunkedBodyToFile(
                        initialBuffer: req.initialBody,
                        conn: conn,
                        outHandle: outHandle
                    )
                } else {
                    let expectedLen = req.headers["content-length"].flatMap(Int64.init) ?? 0
                    receivedBytes = try await streamFixedLengthBodyToFile(
                        initialBuffer: req.initialBody,
                        expectedLength: expectedLen,
                        conn: conn,
                        outHandle: outHandle
                    )
                }
                try outHandle.close()
                if existed {
                    try? fm.removeItem(at: targetURL)
                }
                try fm.moveItem(at: tempURL, to: targetURL)
            } catch {
                try? outHandle.close()
                try? fm.removeItem(at: tempURL)
                throw error
            }

            let statusCode = existed ? 204 : 201
            let statusLine = existed ? "204 No Content" : "201 Created"
            let resp = "HTTP/1.1 \(statusLine)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
            log(method: "PUT", path: req.path, status: statusCode, bytes: receivedBytes, sent: 0, recv: receivedBytes, ip: clientIP)
        } catch {
            await sendSimpleResponse(conn, status: "500 Internal Server Error", body: error.localizedDescription)
            log(method: "PUT", path: req.path, status: 500, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    // MARK: - Web UI Upload (`POST /__upload?path=...` — Supports Multipart/Form-Data & Raw Stream)

    private func handleWebUIUpload(
        req: HTTPRequestHead,
        conn: NWConnection,
        cfg: WebDAVRuntimeConfig,
        clientIP: String
    ) async {
        let dirPath = req.queryItems["path"] ?? "/"
        guard let destDir = Self.resolveSandboxedURL(requestPath: dirPath, rootURL: cfg.rootURL) else {
            await sendSimpleResponse(conn, status: "403 Forbidden", body: "Thư mục đích không hợp lệ.")
            return
        }

        do {
            try FileManager.default.createDirectory(at: destDir, withIntermediateDirectories: true)
            if let expect = req.headers["expect"], expect.lowercased().contains("100-continue") {
                try await sendAll(conn, data: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), isFinal: false)
            }

            let contentType = req.headers["content-type"] ?? ""
            let expectedLength = req.headers["content-length"].flatMap(Int64.init) ?? 0
            var totalReceived: Int64 = 0

            if let boundary = Self.extractMultipartBoundary(from: contentType) {
                totalReceived = try await streamMultipartUpload(
                    boundary: boundary,
                    initialBuffer: req.initialBody,
                    expectedLength: expectedLength,
                    conn: conn,
                    destinationDir: destDir
                )
            } else {
                let rawName = req.queryItems["name"]
                    ?? req.headers["x-file-name"]?.removingPercentEncoding
                    ?? "upload_\(Int(Date().timeIntervalSince1970)).bin"
                let safeName = LinkedStoragePathBuilder.sanitizeSegment(rawName, fallback: "upload.bin", maxLength: 140)
                let targetFile = destDir.appendingPathComponent(safeName, isDirectory: false)
                let tempURL = destDir.appendingPathComponent(".meine-up-\(UUID().uuidString).tmp")
                guard FileManager.default.createFile(atPath: tempURL.path, contents: nil) else {
                    throw RemoteProtocolError.localIOFailed("Không tạo được tệp tải lên.")
                }
                let fh = try FileHandle(forWritingTo: tempURL)
                do {
                    totalReceived = try await streamFixedLengthBodyToFile(
                        initialBuffer: req.initialBody,
                        expectedLength: expectedLength,
                        conn: conn,
                        outHandle: fh
                    )
                    try fh.close()
                    if FileManager.default.fileExists(atPath: targetFile.path) {
                        try? FileManager.default.removeItem(at: targetFile)
                    }
                    try FileManager.default.moveItem(at: tempURL, to: targetFile)
                } catch {
                    try? fh.close()
                    try? FileManager.default.removeItem(at: tempURL)
                    throw error
                }
            }

            let json = "{\"ok\":true,\"bytes\":\(totalReceived)}"
            let resp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(json.utf8.count)\r\nConnection: close\r\n\r\n\(json)"
            _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
            log(method: "POST", path: dirPath, status: 200, bytes: totalReceived, sent: 0, recv: totalReceived, ip: clientIP)
        } catch {
            await sendSimpleResponse(conn, status: "500 Internal Server Error", body: error.localizedDescription)
            log(method: "POST", path: dirPath, status: 500, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    // MARK: - MKCOL / DELETE / MOVE / COPY

    private func handleMkcol(targetURL: URL, reqPath: String, conn: NWConnection, clientIP: String) async {
        let fm = FileManager.default
        if fm.fileExists(atPath: targetURL.path) {
            await sendSimpleResponse(conn, status: "405 Method Not Allowed", body: "Thư mục đã tồn tại.")
            log(method: "MKCOL", path: reqPath, status: 405, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }
        guard fm.fileExists(atPath: targetURL.deletingLastPathComponent().path) else {
            await sendSimpleResponse(conn, status: "409 Conflict", body: "Thư mục cha chưa tồn tại.")
            log(method: "MKCOL", path: reqPath, status: 409, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }
        do {
            try fm.createDirectory(at: targetURL, withIntermediateDirectories: false)
            let resp = "HTTP/1.1 201 Created\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
            log(method: "MKCOL", path: reqPath, status: 201, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        } catch {
            await sendSimpleResponse(conn, status: "500 Internal Server Error", body: error.localizedDescription)
            log(method: "MKCOL", path: reqPath, status: 500, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    private func handleDelete(
        targetURL: URL,
        reqPath: String,
        cfg: WebDAVRuntimeConfig,
        conn: NWConnection,
        clientIP: String
    ) async {
        let canonicalRoot = cfg.rootURL.standardizedFileURL.resolvingSymlinksInPath().path
        let canonicalTarget = targetURL.standardizedFileURL.resolvingSymlinksInPath().path
        guard canonicalTarget != canonicalRoot else {
            await sendSimpleResponse(conn, status: "403 Forbidden", body: "Không thể xoá thư mục gốc.")
            log(method: "DELETE", path: reqPath, status: 403, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }
        guard FileManager.default.fileExists(atPath: targetURL.path) else {
            await sendSimpleResponse(conn, status: "404 Not Found", body: "Không tìm thấy mục cần xoá.")
            log(method: "DELETE", path: reqPath, status: 404, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }
        do {
            if cfg.moveDeletedToTrash {
                try await MainActor.run {
                    _ = try LocalTrashManager.shared.moveToTrash(at: targetURL)
                }
            } else {
                try FileManager.default.removeItem(at: targetURL)
            }
            let resp = "HTTP/1.1 204 No Content\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
            log(method: "DELETE", path: reqPath, status: 204, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        } catch {
            await sendSimpleResponse(conn, status: "500 Internal Server Error", body: error.localizedDescription)
            log(method: "DELETE", path: reqPath, status: 500, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    private func handleMoveOrCopy(
        req: HTTPRequestHead,
        sourceURL: URL,
        cfg: WebDAVRuntimeConfig,
        conn: NWConnection,
        clientIP: String
    ) async {
        let fm = FileManager.default
        guard fm.fileExists(atPath: sourceURL.path) else {
            await sendSimpleResponse(conn, status: "404 Not Found", body: "Không tìm thấy mục nguồn.")
            log(method: req.method, path: req.path, status: 404, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }
        guard let rawDest = req.headers["destination"]?.trimmingCharacters(in: .whitespacesAndNewlines),
              !rawDest.isEmpty else {
            await sendSimpleResponse(conn, status: "400 Bad Request", body: "Thiếu header Destination.")
            return
        }

        let destPath: String
        if let parsedURL = URL(string: rawDest), parsedURL.scheme != nil {
            destPath = parsedURL.path
        } else {
            destPath = rawDest.removingPercentEncoding ?? rawDest
        }

        guard let destURL = Self.resolveSandboxedURL(requestPath: destPath, rootURL: cfg.rootURL) else {
            await sendSimpleResponse(conn, status: "403 Forbidden", body: "Đường dẫn đích không hợp lệ.")
            return
        }

        let overwriteAllowed = (req.headers["overwrite"] ?? "T").uppercased() != "F"
        let destExisted = fm.fileExists(atPath: destURL.path)
        if destExisted && !overwriteAllowed {
            await sendSimpleResponse(conn, status: "412 Precondition Failed", body: "Tệp đích đã tồn tại.")
            log(method: req.method, path: req.path, status: 412, bytes: 0, sent: 0, recv: 0, ip: clientIP)
            return
        }

        do {
            try fm.createDirectory(at: destURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if destExisted && destURL.standardizedFileURL != sourceURL.standardizedFileURL {
                try fm.removeItem(at: destURL)
            }
            if req.method == "MOVE" {
                try fm.moveItem(at: sourceURL, to: destURL)
            } else {
                try fm.copyItem(at: sourceURL, to: destURL)
            }
            let statusCode = destExisted ? 204 : 201
            let statusText = destExisted ? "204 No Content" : "201 Created"
            let resp = "HTTP/1.1 \(statusText)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
            _ = try? await sendAll(conn, data: Data(resp.utf8), isFinal: true)
            log(method: req.method, path: req.path, status: statusCode, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        } catch {
            await sendSimpleResponse(conn, status: "500 Internal Server Error", body: error.localizedDescription)
            log(method: req.method, path: req.path, status: 500, bytes: 0, sent: 0, recv: 0, ip: clientIP)
        }
    }

    // MARK: - Streaming Body Readers (Fixed Length, Chunked, Multipart)

    private func streamFixedLengthBodyToFile(
        initialBuffer: Data,
        expectedLength: Int64,
        conn: NWConnection,
        outHandle: FileHandle
    ) async throws -> Int64 {
        var written: Int64 = 0
        if !initialBuffer.isEmpty && expectedLength > 0 {
            let take = Int(min(Int64(initialBuffer.count), expectedLength))
            try outHandle.write(contentsOf: initialBuffer.prefix(take))
            written += Int64(take)
        }
        while written < expectedLength {
            let want = Int(min(131_072, expectedLength - written))
            let chunk = try await receiveOnce(from: conn, maxLength: want)
            if chunk.isEmpty { break }
            try outHandle.write(contentsOf: chunk)
            written += Int64(chunk.count)
        }
        return written
    }

    private func streamChunkedBodyToFile(
        initialBuffer: Data,
        conn: NWConnection,
        outHandle: FileHandle
    ) async throws -> Int64 {
        var buf = initialBuffer
        var written: Int64 = 0
        let crlf = Data([0x0D, 0x0A])

        while true {
            while buf.range(of: crlf) == nil {
                let more = try await receiveOnce(from: conn, maxLength: 65_536)
                if more.isEmpty { return written }
                buf.append(more)
                if buf.count > 1024 * 1024 {
                    throw RemoteProtocolError.protocolViolation("Header chunked quá lớn.")
                }
            }
            guard let lineRange = buf.range(of: crlf) else { break }
            let sizeStr = (String(data: buf[..<lineRange.lowerBound], encoding: .utf8) ?? "")
                .split(separator: ";").first.map(String.init)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? "0"
            buf.removeSubrange(buf.startIndex..<lineRange.upperBound)

            guard let chunkSize = Int(sizeStr, radix: 16), chunkSize >= 0 else {
                throw RemoteProtocolError.protocolViolation("Kích thước chunk không hợp lệ: \(sizeStr)")
            }
            if chunkSize == 0 {
                break
            }

            var remaining = chunkSize
            while remaining > 0 {
                if !buf.isEmpty {
                    let take = min(remaining, buf.count)
                    try outHandle.write(contentsOf: buf.prefix(take))
                    buf.removeFirst(take)
                    remaining -= take
                    written += Int64(take)
                } else {
                    let more = try await receiveOnce(from: conn, maxLength: min(remaining, 131_072))
                    if more.isEmpty { return written }
                    try outHandle.write(contentsOf: more)
                    remaining -= more.count
                    written += Int64(more.count)
                }
            }

            // Consume trailing CRLF after chunk payload
            while buf.count < 2 {
                let more = try await receiveOnce(from: conn, maxLength: 4096)
                if more.isEmpty { break }
                buf.append(more)
            }
            if buf.count >= 2 && buf.starts(with: crlf) {
                buf.removeFirst(2)
            }
        }
        return written
    }

    private func streamMultipartUpload(
        boundary: String,
        initialBuffer: Data,
        expectedLength: Int64,
        conn: NWConnection,
        destinationDir: URL
    ) async throws -> Int64 {
        let delimiter = Data("\r\n--\(boundary)".utf8)
        let firstDelimiter = Data("--\(boundary)".utf8)
        let headerSep = Data([0x0D, 0x0A, 0x0D, 0x0A])

        var buffer = initialBuffer
        var totalConsumedFromWire = Int64(initialBuffer.count)
        var totalFileBytes: Int64 = 0

        func refill() async throws -> Bool {
            if expectedLength > 0 && totalConsumedFromWire >= expectedLength {
                return false
            }
            let maxRead = expectedLength > 0
                ? Int(min(131_072, expectedLength - totalConsumedFromWire))
                : 131_072
            guard maxRead > 0 else { return false }
            let chunk = try await receiveOnce(from: conn, maxLength: maxRead)
            if chunk.isEmpty { return false }
            buffer.append(chunk)
            totalConsumedFromWire += Int64(chunk.count)
            return true
        }

        // Locate initial boundary
        while buffer.range(of: firstDelimiter) == nil {
            if !(try await refill()) { return 0 }
        }
        guard let startRange = buffer.range(of: firstDelimiter) else { return 0 }
        buffer.removeSubrange(buffer.startIndex..<startRange.upperBound)

        while true {
            // Check closing `--`
            while buffer.count < 4 {
                if !(try await refill()) { return totalFileBytes }
            }
            if buffer.starts(with: Data("--".utf8)) {
                break
            }
            if buffer.starts(with: Data([0x0D, 0x0A])) {
                buffer.removeFirst(2)
            }

            // Read part headers
            while buffer.range(of: headerSep) == nil {
                if !(try await refill()) { return totalFileBytes }
                if buffer.count > 65_536 {
                    throw RemoteProtocolError.protocolViolation("Part header multipart quá lớn.")
                }
            }
            guard let hdrEnd = buffer.range(of: headerSep) else { break }
            let partHeaderStr = String(data: buffer[..<hdrEnd.lowerBound], encoding: .utf8) ?? ""
            buffer.removeSubrange(buffer.startIndex..<hdrEnd.upperBound)

            let filename = Self.extractMultipartFilename(from: partHeaderStr)
            let targetFile: URL?
            let tempFile: URL?
            var outHandle: FileHandle?

            if let filename, !filename.isEmpty {
                let safe = LinkedStoragePathBuilder.sanitizeSegment(filename, fallback: "upload.bin", maxLength: 140)
                let dest = destinationDir.appendingPathComponent(safe, isDirectory: false)
                let tmp = destinationDir.appendingPathComponent(".meine-mp-\(UUID().uuidString).tmp")
                if FileManager.default.createFile(atPath: tmp.path, contents: nil) {
                    outHandle = try? FileHandle(forWritingTo: tmp)
                    targetFile = dest
                    tempFile = tmp
                } else {
                    targetFile = nil
                    tempFile = nil
                }
            } else {
                targetFile = nil
                tempFile = nil
            }

            do {
                // Stream part body until next `\r\n--boundary`, keeping tail guard bytes so split boundaries never break
                let tailGuard = delimiter.count + 4
                while true {
                    if let found = buffer.range(of: delimiter) {
                        let bodySlice = buffer[..<found.lowerBound]
                        if !bodySlice.isEmpty, let fh = outHandle {
                            try fh.write(contentsOf: bodySlice)
                            totalFileBytes += Int64(bodySlice.count)
                        }
                        buffer.removeSubrange(buffer.startIndex..<found.upperBound)
                        break
                    }
                    if buffer.count > tailGuard {
                        let safeCount = buffer.count - tailGuard
                        if let fh = outHandle {
                            try fh.write(contentsOf: buffer.prefix(safeCount))
                            totalFileBytes += Int64(safeCount)
                        }
                        buffer.removeFirst(safeCount)
                    }
                    if !(try await refill()) {
                        if !buffer.isEmpty, let fh = outHandle {
                            try fh.write(contentsOf: buffer)
                            totalFileBytes += Int64(buffer.count)
                        }
                        buffer.removeAll()
                        break
                    }
                }
                try outHandle?.close()
                if let tmp = tempFile, let dest = targetFile {
                    if FileManager.default.fileExists(atPath: dest.path) {
                        try? FileManager.default.removeItem(at: dest)
                    }
                    try FileManager.default.moveItem(at: tmp, to: dest)
                }
            } catch {
                try? outHandle?.close()
                if let tmp = tempFile { try? FileManager.default.removeItem(at: tmp) }
                throw error
            }
        }
        return totalFileBytes
    }

    // MARK: - Low-Level Socket Read/Write

    private func readHTTPRequestHead(from conn: NWConnection) async -> HTTPRequestHead? {
        var accumulated = Data()
        let sep = Data([0x0D, 0x0A, 0x0D, 0x0A])

        while accumulated.count < 65_536 {
            guard let chunk = try? await receiveOnce(from: conn, maxLength: 16_384), !chunk.isEmpty else {
                return nil
            }
            accumulated.append(chunk)
            if let range = accumulated.range(of: sep) {
                let headerData = accumulated[..<range.lowerBound]
                let extraBody = Data(accumulated[range.upperBound...])
                guard let headerText = String(data: headerData, encoding: .utf8) ?? String(data: headerData, encoding: .isoLatin1) else {
                    return nil
                }
                let lines = headerText.components(separatedBy: "\r\n")
                guard let firstLine = lines.first else { return nil }
                let parts = firstLine.split(separator: " ")
                guard parts.count >= 2 else { return nil }
                let method = String(parts[0]).uppercased()
                let rawTarget = String(parts[1])

                var headers: [String: String] = [:]
                for line in lines.dropFirst() {
                    if let colon = line.firstIndex(of: ":") {
                        let k = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                        let v = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                        headers[k] = v
                    }
                }

                let comps = URLComponents(string: "http://localhost" + (rawTarget.hasPrefix("/") ? rawTarget : "/\(rawTarget)"))
                let decodedPath = comps?.path ?? rawTarget
                var queryMap: [String: String] = [:]
                for item in comps?.queryItems ?? [] {
                    queryMap[item.name] = item.value ?? ""
                }

                return HTTPRequestHead(
                    method: method,
                    rawTarget: rawTarget,
                    path: decodedPath.isEmpty ? "/" : decodedPath,
                    queryItems: queryMap,
                    headers: headers,
                    initialBody: extraBody
                )
            }
        }
        return nil
    }

    private func readExactLimited(from conn: NWConnection, count: Int) async -> Data {
        var out = Data()
        while out.count < count {
            guard let chunk = try? await receiveOnce(from: conn, maxLength: count - out.count), !chunk.isEmpty else {
                break
            }
            out.append(chunk)
        }
        return out
    }

    private final class WebDAVOnceBox<T>: @unchecked Sendable {
        private let lock = NSLock()
        private var continuation: CheckedContinuation<T, Error>?

        init(_ continuation: CheckedContinuation<T, Error>) {
            self.continuation = continuation
        }

        func resume(returning value: T) {
            let cont: CheckedContinuation<T, Error>? = lock.withLock {
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(returning: value)
        }

        func resume(throwing error: Error) {
            let cont: CheckedContinuation<T, Error>? = lock.withLock {
                let c = continuation
                continuation = nil
                return c
            }
            cont?.resume(throwing: error)
        }
    }

    private func receiveOnce(from conn: NWConnection, maxLength: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { cont in
            let once = WebDAVOnceBox(cont)
            conn.receive(minimumIncompleteLength: 1, maximumLength: max(1, maxLength)) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    once.resume(returning: data)
                } else if isComplete {
                    once.resume(returning: Data())
                } else if let error {
                    once.resume(throwing: error)
                } else {
                    once.resume(returning: Data())
                }
            }
        }
    }

    private func sendAll(_ conn: NWConnection, data: Data, isFinal: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = WebDAVOnceBox(cont)
            conn.send(
                content: data,
                contentContext: isFinal ? .finalMessage : .defaultMessage,
                isComplete: isFinal,
                completion: .contentProcessed { error in
                    if let error {
                        once.resume(throwing: error)
                    } else {
                        once.resume(returning: ())
                    }
                }
            )
        }
    }

    private func sendSimpleResponse(_ conn: NWConnection, status: String, body: String) async {
        let bodyData = Data(body.utf8)
        let header = "HTTP/1.1 \(status)\r\nContent-Type: text/plain; charset=utf-8\r\nContent-Length: \(bodyData.count)\r\nConnection: close\r\n\r\n"
        _ = try? await sendAll(conn, data: Data(header.utf8), isFinal: false)
        _ = try? await sendAll(conn, data: bodyData, isFinal: true)
    }

    private func log(method: String, path: String, status: Int, bytes: Int64, sent: Int64, recv: Int64, ip: String) {
        let entry = WiFiTransferLogEntry(
            method: method,
            path: path,
            statusCode: status,
            byteCount: bytes,
            clientIP: ip
        )
        onTransferComplete(entry, sent, recv)
    }

    // MARK: - Static WebDAV XML, Security, Path Sandbox & Dark Glass Web UI Generator

    private static func resolveSandboxedURL(requestPath: String, rootURL: URL) -> URL? {
        guard !requestPath.contains("\0") else { return nil }
        let segments = requestPath.split(separator: "/").map(String.init)
        var target = rootURL
        for seg in segments {
            if seg == "." || seg.isEmpty { continue }
            if seg == ".." || seg.contains("\\") { return nil }
            target.appendPathComponent(seg)
        }
        let canonicalRoot = rootURL.standardizedFileURL.resolvingSymlinksInPath()
        let canonicalTarget = target.standardizedFileURL.resolvingSymlinksInPath()
        let rootPrefix = canonicalRoot.path.hasSuffix("/") ? canonicalRoot.path : canonicalRoot.path + "/"
        if canonicalTarget.path == canonicalRoot.path || canonicalTarget.path.hasPrefix(rootPrefix) {
            return target
        }
        return nil
    }

    private static func verifyBasicAuth(header: String?, username: String, password: String) -> Bool {
        guard let header, header.lowercased().hasPrefix("basic ") else { return false }
        let b64 = String(header.dropFirst(6)).trimmingCharacters(in: .whitespaces)
        guard let decoded = Data(base64Encoded: b64) else { return false }
        let expected = Data("\(username):\(password)".utf8)
        guard decoded.count == expected.count else { return false }
        var diff: UInt8 = 0
        for i in 0..<decoded.count {
            diff |= decoded[decoded.startIndex + i] ^ expected[expected.startIndex + i]
        }
        return diff == 0
    }

    private static func propfindResponseXML(for itemURL: URL, rootURL: URL, isDirectory: Bool) -> String {
        let rootStd = rootURL.standardizedFileURL.resolvingSymlinksInPath().path
        let itemStd = itemURL.standardizedFileURL.resolvingSymlinksInPath().path
        let rootPrefix = rootStd.hasSuffix("/") ? rootStd : rootStd + "/"

        let relPath: String
        if itemStd == rootStd {
            relPath = ""
        } else if itemStd.hasPrefix(rootPrefix) {
            relPath = String(itemStd.dropFirst(rootPrefix.count))
        } else {
            relPath = itemURL.lastPathComponent
        }

        let encodedSegments = relPath
            .split(separator: "/")
            .map { seg -> String in
                String(seg).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String(seg)
            }
        var href = "/" + encodedSegments.joined(separator: "/")
        if isDirectory && !href.hasSuffix("/") {
            href += "/"
        }

        let vals = try? itemURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .creationDateKey])
        let size = isDirectory ? 0 : Int64(vals?.fileSize ?? 0)
        let modDate = vals?.contentModificationDate ?? Date()
        let createDate = vals?.creationDate ?? modDate
        let displayName = relPath.isEmpty ? "Meine" : itemURL.lastPathComponent
        let etag = "\"\(size)-\(Int(modDate.timeIntervalSince1970))\""

        var block = "  <D:response>\n"
        block += "    <D:href>\(escapeXML(href))</D:href>\n"
        block += "    <D:propstat>\n"
        block += "      <D:prop>\n"
        block += "        <D:displayname>\(escapeXML(displayName))</D:displayname>\n"
        block += "        <D:getlastmodified>\(formatRFC1123Date(modDate))</D:getlastmodified>\n"
        block += "        <D:creationdate>\(formatISO8601Date(createDate))</D:creationdate>\n"
        block += "        <D:getetag>\(escapeXML(etag))</D:getetag>\n"
        if isDirectory {
            block += "        <D:resourcetype><D:collection/></D:resourcetype>\n"
        } else {
            block += "        <D:resourcetype/>\n"
            block += "        <D:getcontentlength>\(size)</D:getcontentlength>\n"
            block += "        <D:getcontenttype>\(escapeXML(mimeType(for: displayName)))</D:getcontenttype>\n"
        }
        block += "      </D:prop>\n"
        block += "      <D:status>HTTP/1.1 200 OK</D:status>\n"
        block += "    </D:propstat>\n"
        block += "  </D:response>\n"
        return block
    }

    private static func escapeXML(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
            .replacingOccurrences(of: "'", with: "&apos;")
    }

    private static func escapeHTML(_ s: String) -> String {
        escapeXML(s)
    }

    private static func formatRFC1123Date(_ date: Date) -> String {
        let weekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
        let months = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let c = cal.dateComponents([.weekday, .day, .month, .year, .hour, .minute, .second], from: date)
        let wd = weekdays[max(0, min(6, (c.weekday ?? 1) - 1))]
        let mo = months[max(0, min(11, (c.month ?? 1) - 1))]
        return String(format: "%@, %02d %@ %04d %02d:%02d:%02d GMT", wd, c.day ?? 1, mo, c.year ?? 2025, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    private static func formatISO8601Date(_ date: Date) -> String {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(secondsFromGMT: 0) ?? .current
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(format: "%04d-%02d-%02dT%02d:%02d:%02dZ", c.year ?? 2025, c.month ?? 1, c.day ?? 1, c.hour ?? 0, c.minute ?? 0, c.second ?? 0)
    }

    private static func parseRangeHeader(_ header: String, totalSize: Int64) -> (start: Int64, end: Int64)? {
        guard header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = String(header.dropFirst(6)).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return nil }
        let sStr = parts[0].trimmingCharacters(in: .whitespaces)
        let eStr = parts[1].trimmingCharacters(in: .whitespaces)
        if sStr.isEmpty, let suffix = Int64(eStr), suffix > 0 {
            return (max(0, totalSize - suffix), totalSize - 1)
        }
        guard let start = Int64(sStr), start >= 0, start < totalSize else { return nil }
        let end = eStr.isEmpty ? (totalSize - 1) : min(totalSize - 1, Int64(eStr) ?? (totalSize - 1))
        guard start <= end else { return nil }
        return (start, end)
    }

    private static func extractMultipartBoundary(from contentType: String) -> String? {
        guard contentType.lowercased().contains("multipart/form-data"),
              let range = contentType.range(of: "boundary=", options: .caseInsensitive) else {
            return nil
        }
        var raw = String(contentType[range.upperBound...])
        if let semi = raw.firstIndex(of: ";") { raw = String(raw[..<semi]) }
        raw = raw.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"")))
        return raw.isEmpty ? nil : raw
    }

    private static func extractMultipartFilename(from headers: String) -> String? {
        guard let range = headers.range(of: "filename=\"", options: .caseInsensitive) else { return nil }
        let rest = headers[range.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        return String(rest[..<end])
    }

    private static func extractClientIP(from endpoint: NWEndpoint) -> String {
        if case .hostPort(let host, _) = endpoint {
            return "\(host)"
        }
        return "LAN"
    }

    private static func mimeType(for filename: String) -> String {
        let ext = (filename as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "m4v": return "video/mp4"
        case "mkv": return "video/x-matroska"
        case "mov": return "video/quicktime"
        case "webm": return "video/webm"
        case "avi": return "video/x-msvideo"
        case "ts": return "video/mp2t"
        case "mp3": return "audio/mpeg"
        case "m4a": return "audio/mp4"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "ogg", "opus": return "audio/ogg"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        case "heic": return "image/heic"
        case "pdf": return "application/pdf"
        case "epub": return "application/epub+zip"
        case "zip", "cbz": return "application/zip"
        case "tar": return "application/x-tar"
        case "txt", "md", "lrc", "srt", "vtt", "ass": return "text/plain; charset=utf-8"
        case "json": return "application/json; charset=utf-8"
        case "html", "htm": return "text/html; charset=utf-8"
        default: return "application/octet-stream"
        }
    }

    // MARK: - Modern Responsive Dark Glass Web UI

    private static func renderWebUIHTML(
        directoryURL: URL,
        rootURL: URL,
        requestPath: String,
        isReadOnly: Bool
    ) -> String {
        let cleanReqPath = requestPath.hasSuffix("/") ? requestPath : (requestPath + "/")
        let pathParts = cleanReqPath.split(separator: "/").map(String.init)

        var crumbsHTML = "<a href=\"/\">🏠 Meine</a>"
        var accum = ""
        for part in pathParts {
            accum += "/" + (part.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? part)
            crumbsHTML += " <span class=\"sep\">/</span> <a href=\"\(escapeHTML(accum))/\">\(escapeHTML(part))</a>"
        }

        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey]
        let rawChildren = (try? FileManager.default.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])) ?? []
        let sorted = rawChildren.sorted { lhs, rhs in
            let lDir = (try? lhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            let rDir = (try? rhs.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
            if lDir != rDir { return lDir }
            return lhs.lastPathComponent.localizedStandardCompare(rhs.lastPathComponent) == .orderedAscending
        }

        var rowsHTML = ""
        if !pathParts.isEmpty {
            let parentSegs = pathParts.dropLast().map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }
            let parentHref = parentSegs.isEmpty ? "/" : ("/" + parentSegs.joined(separator: "/") + "/")
            rowsHTML += """
            <tr class="row-item">
              <td><a class="item-link" href="\(escapeHTML(parentHref))">↩️ <span>.. (Quay lại)</span></a></td>
              <td class="meta">—</td>
              <td class="actions"></td>
            </tr>
            """
        }

        for item in sorted {
            let vals = try? item.resourceValues(forKeys: Set(keys))
            let isDir = vals?.isDirectory == true
            let size = Int64(vals?.fileSize ?? 0)
            let name = item.lastPathComponent
            let encodedName = name.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? name
            let basePrefix = pathParts.isEmpty ? "" : ("/" + pathParts.map { $0.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? $0 }.joined(separator: "/"))
            let href = "\(basePrefix)/\(encodedName)\(isDir ? "/" : "")"
            let icon = isDir ? "📁" : webIcon(for: name)
            let sizeText = isDir ? "Thư mục" : OfflineDownloadManager.formatBytes(size)
            let safeJSPath = href.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
            let safeJSName = name.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")

            var actionButtons = ""
            if !isDir {
                actionButtons += "<a class=\"btn-sm\" href=\"\(escapeHTML(href))?dl=1\" title=\"Tải về\">⬇️</a>"
            }
            if !isReadOnly {
                actionButtons += "<button class=\"btn-sm\" onclick=\"renameItem('\(safeJSPath)','\(safeJSName)')\" title=\"Đổi tên\">✏️</button>"
                actionButtons += "<button class=\"btn-sm danger\" onclick=\"deleteItem('\(safeJSPath)','\(safeJSName)')\" title=\"Xoá\">🗑️</button>"
            }

            rowsHTML += """
            <tr class="row-item" data-name="\(escapeHTML(name.lowercased()))">
              <td><a class="item-link" href="\(escapeHTML(href))">\(icon) <span>\(escapeHTML(name))</span></a></td>
              <td class="meta">\(escapeHTML(sizeText))</td>
              <td class="actions">\(actionButtons)</td>
            </tr>
            """
        }

        if sorted.isEmpty {
            rowsHTML += "<tr><td colspan=\"3\" class=\"empty\">Thư mục trống — Kéo thả tệp vào đây để tải lên.</td></tr>"
        }

        let currentPathEncoded = cleanReqPath.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "'", with: "\\'")
        let uploadBlock = isReadOnly ? "<div class=\"ro-banner\">🔒 Chế độ chỉ đọc (Read-Only) đang bật trên iPhone</div>" : """
        <div id="dropzone" class="dropzone">
          <div class="dz-text">📤 Kéo thả nhiều tệp vào đây hoặc <label class="pick-btn">chọn tệp<input id="fileInput" type="file" multiple hidden></label></div>
          <div id="uploadStatus" class="upload-status"></div>
          <div id="progressWrap" class="progress-wrap" style="display:none"><div id="progressBar" class="progress-bar"></div></div>
        </div>
        """

        let newFolderBtn = isReadOnly ? "" : "<button class=\"btn-primary\" onclick=\"createFolder()\">📁 Thư mục mới</button>"

        return """
        <!doctype html>
        <html lang="vi">
        <head>
        <meta charset="utf-8">
        <meta name="viewport" content="width=device-width,initial-scale=1">
        <title>Meine Wi-Fi Drive</title>
        <style>
          :root { color-scheme: dark; --bg:#0b0f19; --card:rgba(24,31,48,.76); --border:rgba(255,255,255,.10); --accent:#38bdf8; --ink:#f1f5f9; --muted:#94a3b8; --danger:#f43f5e; }
          * { box-sizing: border-box; }
          body { margin:0; font-family:-apple-system,BlinkMacSystemFont,'SF Pro Display',system-ui,sans-serif; background:radial-gradient(circle at top,#172554 0%,var(--bg) 55%); color:var(--ink); min-height:100vh; padding:20px 14px 48px; }
          .wrap { max-width:920px; margin:0 auto; }
          .glass { background:var(--card); backdrop-filter:blur(18px); -webkit-backdrop-filter:blur(18px); border:1px solid var(--border); border-radius:20px; padding:18px; box-shadow:0 20px 50px rgba(0,0,0,.35); }
          .top { display:flex; flex-wrap:wrap; align-items:center; justify-content:space-between; gap:12px; margin-bottom:14px; }
          .brand { font-size:20px; font-weight:800; letter-spacing:-.02em; display:flex; align-items:center; gap:8px; }
          .badge { font-size:11px; font-weight:700; padding:3px 9px; border-radius:999px; background:rgba(56,189,248,.16); color:var(--accent); }
          .crumbs { font-size:13px; color:var(--muted); margin-bottom:14px; overflow-x:auto; white-space:nowrap; }
          .crumbs a { color:var(--ink); text-decoration:none; font-weight:600; }
          .crumbs a:hover { color:var(--accent); }
          .sep { opacity:.45; margin:0 4px; }
          .toolbar { display:flex; gap:8px; margin-bottom:14px; flex-wrap:wrap; }
          .search { flex:1; min-width:180px; background:rgba(15,23,42,.7); border:1px solid var(--border); color:var(--ink); border-radius:12px; padding:9px 12px; font-size:14px; outline:none; }
          .search:focus { border-color:var(--accent); }
          .btn-primary { background:var(--accent); color:#04101d; border:none; border-radius:12px; padding:9px 14px; font-weight:700; font-size:13px; cursor:pointer; }
          .dropzone { border:1.5px dashed rgba(56,189,248,.45); background:rgba(56,189,248,.06); border-radius:16px; padding:18px; text-align:center; margin-bottom:16px; transition:.18s; }
          .dropzone.over { border-color:var(--accent); background:rgba(56,189,248,.18); transform:scale(1.01); }
          .pick-btn { color:var(--accent); font-weight:700; cursor:pointer; text-decoration:underline; }
          .upload-status { font-size:12px; color:var(--muted); margin-top:6px; }
          .progress-wrap { height:6px; background:rgba(255,255,255,.1); border-radius:999px; margin-top:8px; overflow:hidden; }
          .progress-bar { height:100%; width:0; background:var(--accent); transition:width .1s; }
          .ro-banner { background:rgba(245,158,11,.14); border:1px solid rgba(245,158,11,.3); color:#fcd34d; padding:10px 14px; border-radius:12px; font-size:13px; margin-bottom:14px; }
          table { width:100%; border-collapse:collapse; }
          td { padding:10px 8px; border-bottom:1px solid rgba(255,255,255,.06); vertical-align:middle; }
          tr:last-child td { border-bottom:none; }
          .item-link { color:var(--ink); text-decoration:none; font-weight:600; font-size:14px; display:flex; align-items:center; gap:8px; word-break:break-word; }
          .item-link:hover { color:var(--accent); }
          .meta { color:var(--muted); font-size:12px; font-variant-numeric:tabular-nums; white-space:nowrap; text-align:right; width:96px; }
          .actions { text-align:right; white-space:nowrap; width:112px; }
          .btn-sm { background:rgba(255,255,255,.08); border:1px solid var(--border); color:var(--ink); border-radius:8px; padding:5px 8px; margin-left:4px; cursor:pointer; text-decoration:none; font-size:12px; display:inline-block; }
          .btn-sm:hover { background:rgba(255,255,255,.18); }
          .btn-sm.danger:hover { background:rgba(244,63,94,.28); border-color:var(--danger); }
          .empty { text-align:center; color:var(--muted); padding:28px 12px; font-size:13px; }
        </style>
        </head>
        <body>
        <div class="wrap"><div class="glass">
          <div class="top">
            <div class="brand">⚡ Meine Wi-Fi Drive <span class="badge">WebDAV + HTTP</span></div>
            \(newFolderBtn)
          </div>
          <div class="crumbs">\(crumbsHTML)</div>
          <div class="toolbar">
            <input id="searchBox" class="search" type="search" placeholder="Tìm nhanh tệp trong thư mục…" oninput="filterRows()">
          </div>
          \(uploadBlock)
          <table><tbody id="fileTable">\(rowsHTML)</tbody></table>
        </div></div>
        <script>
        const CUR_PATH = '\(currentPathEncoded)';
        function filterRows() {
          const q = (document.getElementById('searchBox').value || '').toLowerCase();
          document.querySelectorAll('#fileTable tr[data-name]').forEach(tr => {
            tr.style.display = tr.dataset.name.includes(q) ? '' : 'none';
          });
        }
        async function createFolder() {
          const name = prompt('Tên thư mục mới:');
          if (!name || !name.trim()) return;
          const clean = name.trim().replace(/[\\/]/g, '');
          const url = CUR_PATH + encodeURIComponent(clean) + '/';
          const res = await fetch(url, { method: 'MKCOL' });
          if (res.ok) location.reload(); else alert('Không tạo được thư mục (HTTP ' + res.status + ')');
        }
        async function renameItem(href, oldName) {
          const next = prompt('Đổi tên "' + oldName + '" thành:', oldName);
          if (!next || !next.trim() || next.trim() === oldName) return;
          const clean = next.trim().replace(/[\\/]/g, '');
          const dest = CUR_PATH + encodeURIComponent(clean);
          const res = await fetch(href, { method: 'MOVE', headers: { 'Destination': dest, 'Overwrite': 'F' } });
          if (res.ok) location.reload(); else alert('Đổi tên thất bại (HTTP ' + res.status + ')');
        }
        async function deleteItem(href, name) {
          if (!confirm('Xoá "' + name + '"?')) return;
          const res = await fetch(href, { method: 'DELETE' });
          if (res.ok) location.reload(); else alert('Xoá thất bại (HTTP ' + res.status + ')');
        }
        function uploadFiles(files) {
          if (!files || !files.length) return;
          const status = document.getElementById('uploadStatus');
          const wrap = document.getElementById('progressWrap');
          const bar = document.getElementById('progressBar');
          wrap.style.display = 'block';
          let idx = 0;
          function next() {
            if (idx >= files.length) {
              status.textContent = '✅ Tải lên hoàn tất ' + files.length + ' tệp!';
              setTimeout(() => location.reload(), 400);
              return;
            }
            const f = files[idx++];
            const targetUrl = CUR_PATH + encodeURIComponent(f.name);
            const xhr = new XMLHttpRequest();
            xhr.open('PUT', targetUrl, true);
            xhr.upload.onprogress = e => {
              if (e.lengthComputable) {
                const pct = Math.round((e.loaded / e.total) * 100);
                bar.style.width = pct + '%';
                status.textContent = 'Đang tải (' + idx + '/' + files.length + '): ' + f.name + ' · ' + pct + '%';
              }
            };
            xhr.onload = () => {
              if (xhr.status >= 200 && xhr.status < 300) next();
              else alert('Lỗi tải ' + f.name + ' (HTTP ' + xhr.status + ')');
            };
            xhr.onerror = () => alert('Mất kết nối khi tải ' + f.name);
            xhr.send(f);
          }
          next();
        }
        const dz = document.getElementById('dropzone');
        const fi = document.getElementById('fileInput');
        if (dz && fi) {
          fi.onchange = () => uploadFiles(fi.files);
          dz.ondragover = e => { e.preventDefault(); dz.classList.add('over'); };
          dz.ondragleave = () => dz.classList.remove('over');
          dz.ondrop = e => { e.preventDefault(); dz.classList.remove('over'); uploadFiles(e.dataTransfer.files); };
        }
        </script>
        </body>
        </html>
        """
    }

    private static func webIcon(for filename: String) -> String {
        switch (filename as NSString).pathExtension.lowercased() {
        case "mp4", "mkv", "mov", "m4v", "webm", "avi", "ts": return "🎬"
        case "mp3", "m4a", "flac", "wav", "ogg", "opus": return "🎵"
        case "jpg", "jpeg", "png", "webp", "heic", "gif": return "🖼️"
        case "zip", "cbz", "tar", "7z", "rar", "001": return "🗜️"
        case "pdf", "epub", "txt", "md": return "📄"
        default: return "📦"
        }
    }
}

// MARK: - WiFiWebDAVServerView (.hidesMeineTabBar())

struct WiFiWebDAVServerView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var server = LocalWiFiWebDAVServer.shared
    @State private var portInput: String = "8080"
    @State private var copiedURL = false
    @State private var isStarting = false
    @State private var qrImage: UIImage?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                powerHeroCard

                if server.isRunning, let urlStr = server.serverURLString {
                    connectionQRCard(urlString: urlStr)
                }

                if let err = server.statusError {
                    errorBannerCard(err)
                }

                serverSettingsCard
                securitySettingsCard
                activityLogCard
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .compatScrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Truyền Wi-Fi & WebDAV")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            portInput = "\(server.port)"
            server.refreshNetworkAddress()
            if let urlStr = server.serverURLString {
                qrImage = LocalWiFiWebDAVServer.generateQRCodeImage(for: urlStr)
            }
        }
        .compatOnChange(of: server.serverURLString) { _, next in
            qrImage = next.flatMap { LocalWiFiWebDAVServer.generateQRCodeImage(for: $0) }
        }
    }

    // MARK: - Power Toggle Hero

    private var powerHeroCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                ZStack {
                    Circle()
                        .fill((server.isRunning ? app.theme.successColor : app.theme.secondaryInkColor).opacity(0.16))
                        .frame(width: 48, height: 48)
                    Image(systemName: server.isRunning ? "wifi" : "wifi.slash")
                        .font(.title3.weight(.bold))
                        .foregroundStyle(server.isRunning ? app.theme.successColor : app.theme.secondaryInkColor)
                }

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle()
                            .fill(server.isRunning ? app.theme.successColor : app.theme.secondaryInkColor.opacity(0.45))
                            .frame(width: 8, height: 8)
                        Text(server.isRunning ? "Đang phát Wi-Fi Drive" : "Máy chủ đang tắt")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                    }
                    Text(server.isRunning
                         ? "Truy cập từ trình duyệt, Finder (⌘K), Windows, Files hoặc Cyberduck."
                         : "Bật để truyền tệp không dây qua trình duyệt hoặc gắn ổ đĩa WebDAV.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer()
            }

            Button {
                HapticTap.medium()
                toggleServer()
            } label: {
                HStack(spacing: 8) {
                    if isStarting {
                        ProgressView().controlSize(.small).tint(.white)
                    } else {
                        Image(systemName: server.isRunning ? "stop.circle.fill" : "power.circle.fill")
                            .font(.title3)
                    }
                    Text(server.isRunning ? "Dừng máy chủ Wi-Fi" : "Khởi chạy máy chủ Wi-Fi / WebDAV")
                        .font(.subheadline.weight(.bold))
                }
                .foregroundStyle(server.isRunning ? .white : app.theme.filledAccentInkColor)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    server.isRunning ? app.theme.destructiveColor : app.theme.filledAccentColor,
                    in: app.theme.pillShape()
                )
            }
            .buttonStyle(.plain)
            .disabled(isStarting)

            if server.isRunning {
                HStack(spacing: 10) {
                    metricPill(title: "Kết nối", value: "\(server.activeConnectionCount)")
                    metricPill(title: "Đã gửi", value: OfflineDownloadManager.formatBytes(server.totalBytesServed))
                    metricPill(title: "Đã nhận", value: OfflineDownloadManager.formatBytes(server.totalBytesReceived))
                }
            }
        }
        .padding(16)
        .meineSurface(
            .scrollCard,
            cornerRadius: 20,
            border: server.isRunning ? app.theme.successColor.opacity(0.45) : app.theme.hairlineBorderColor
        )
    }

    private func metricPill(title: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption2)
                .foregroundStyle(app.theme.secondaryInkColor)
            Text(value)
                .font(.caption.weight(.bold).monospacedDigit())
                .foregroundStyle(app.theme.inkColor)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .background(app.theme.elevatedSurfaceColor, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Live URL & QR Code Card

    private func connectionQRCard(urlString: String) -> some View {
        VStack(spacing: 14) {
            if let qrImage {
                Image(uiImage: qrImage)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 176, height: 176)
                    .padding(12)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
            }

            VStack(spacing: 4) {
                Text("Quét mã QR hoặc mở địa chỉ trên cùng Wi-Fi")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                Text(urlString)
                    .font(.system(.headline, design: .monospaced).weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                    .textSelection(.enabled)
            }

            HStack(spacing: 10) {
                Button {
                    UIPasteboard.general.string = urlString
                    HapticTap.success()
                    copiedURL = true
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        copiedURL = false
                    }
                } label: {
                    Label(copiedURL ? "Đã sao chép" : "Sao chép URL", systemImage: copiedURL ? "checkmark" : "doc.on.doc")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(copiedURL ? app.theme.successColor : app.theme.filledAccentInkColor)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(
                            copiedURL ? app.theme.successColor.opacity(0.16) : app.theme.filledAccentColor,
                            in: app.theme.pillShape()
                        )
                }
                .buttonStyle(.plain)

                if let url = URL(string: urlString) {
                    CompatShareLink(item: url) {
                        Label("Chia sẻ", systemImage: "square.and.arrow.up")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                            .frame(maxWidth: .infinity, minHeight: 40)
                            .background(app.theme.elevatedSurfaceColor, in: app.theme.pillShape())
                            .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .frame(maxWidth: .infinity)
        .padding(16)
        .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.filledAccentColor.opacity(0.32))
    }

    private func errorBannerCard(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(app.theme.destructiveColor)
            Text(message)
                .font(.caption)
                .foregroundStyle(app.theme.inkColor)
            Spacer()
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.destructiveColor.opacity(0.35))
    }

    // MARK: - Settings Cards

    private var serverSettingsCard: some View {
        @CompatBindable var bindableServer = server
        return VStack(alignment: .leading, spacing: 12) {
            Text("Cấu hình thư mục & cổng")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)

            VStack(alignment: .leading, spacing: 6) {
                Text("Thư mục chia sẻ")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Picker("Thư mục gốc", selection: $bindableServer.rootFolder) {
                    ForEach(WiFiServerRootFolder.allCases) { opt in
                        Text(opt.shortTitle).tag(opt)
                    }
                }
                .pickerStyle(.segmented)
                Text(server.rootFolder.title)
                    .font(.caption2)
                    .foregroundStyle(app.theme.secondaryInkColor)
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Cổng TCP (1024–65535)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Tự động chuyển cổng lân cận nếu đang bận")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer()
                TextField("8080", text: $portInput)
                    .keyboardType(.numberPad)
                    .multilineTextAlignment(.trailing)
                    .font(.system(.subheadline, design: .monospaced).weight(.semibold))
                    .frame(width: 84)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                    .compatOnChange(of: portInput) { _, val in
                        if let parsed = Int(val), (1024...65_535).contains(parsed) {
                            server.port = parsed
                        }
                    }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private var securitySettingsCard: some View {
        @CompatBindable var bindableServer = server
        return VStack(alignment: .leading, spacing: 12) {
            Text("Bảo mật & Quyền ghi")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)

            Toggle(isOn: $bindableServer.isReadOnly) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chế độ chỉ đọc (Read-Only)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Chặn tải lên, đổi tên và xoá từ thiết bị khác")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
            }
            .tint(app.theme.filledAccentColor)

            Toggle(isOn: $bindableServer.moveDeletedToTrash) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Chuyển tệp xoá vào Thùng rác 30 ngày")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Bảo vệ dữ liệu khi xoá qua WebDAV hoặc trình duyệt")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
            }
            .tint(app.theme.filledAccentColor)

            Divider()

            Toggle(isOn: $bindableServer.requireAuth) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Yêu cầu đăng nhập (Basic Auth)")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Bảo vệ ổ đĩa bằng tài khoản & mật khẩu trên mạng Wi-Fi chung")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
            }
            .tint(app.theme.filledAccentColor)

            if server.requireAuth {
                VStack(spacing: 8) {
                    TextField("Tên đăng nhập (ví dụ: meine)", text: $bindableServer.authUsername)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))

                    SecureField("Mật khẩu", text: $bindableServer.authPassword)
                        .font(.caption)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    // MARK: - Live Activity Log

    private var activityLogCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Nhật ký truyền tải (\(server.activityLog.count))")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.secondaryInkColor)
                Spacer()
                if !server.activityLog.isEmpty {
                    Button("Xoá nhật ký") {
                        HapticTap.light()
                        server.clearLog()
                    }
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(app.theme.filledAccentColor)
                }
            }

            if server.activityLog.isEmpty {
                Text("Chưa có yêu cầu truy cập nào.")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .padding(.vertical, 8)
            } else {
                ForEach(server.activityLog.prefix(25)) { entry in
                    HStack(spacing: 8) {
                        Text(entry.method)
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .foregroundStyle(app.theme.filledAccentInkColor)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(methodTint(entry.method), in: Capsule())

                        VStack(alignment: .leading, spacing: 1) {
                            Text(entry.path)
                                .font(.caption.weight(.medium))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            HStack(spacing: 5) {
                                Text("HTTP \(entry.statusCode)")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle((200..<300).contains(entry.statusCode) ? app.theme.successColor : app.theme.warningColor)
                                if entry.byteCount > 0 {
                                    Text("· \(OfflineDownloadManager.formatBytes(entry.byteCount))")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                }
                                Text("· \(entry.timestamp.formatted(date: .omitted, time: .standard))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(app.theme.secondaryInkColor)
                            }
                        }
                        Spacer()
                    }
                    .padding(.vertical, 3)
                }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func methodTint(_ method: String) -> Color {
        switch method {
        case "PUT", "POST": return app.theme.successColor
        case "DELETE": return app.theme.destructiveColor
        case "PROPFIND", "OPTIONS": return app.theme.secondaryInkColor
        default: return app.theme.filledAccentColor
        }
    }

    private func toggleServer() {
        if server.isRunning {
            server.stop()
        } else {
            if let parsed = Int(portInput), (1024...65_535).contains(parsed) {
                server.port = parsed
            }
            isStarting = true
            Task {
                await server.start()
                isStarting = false
            }
        }
    }
}
