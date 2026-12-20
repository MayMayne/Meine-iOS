import CommonCrypto
import CryptoKit
import Foundation
import Network
import Observation
import Security
import SwiftUI
import UIKit

// MARK: - Shared Extended Remote Protocol Errors

enum RemoteProtocolError: LocalizedError {
    case invalidEndpoint(String)
    case connectionFailed(String)
    case timeout(String)
    case authenticationFailed(String)
    case unsupportedAlgorithm(String)
    case protocolViolation(String)
    case remoteRejected(Int, String)
    case fileNotFound(String)
    case permissionDenied(String)
    case localIOFailed(String)
    case cancelled

    var errorDescription: String? {
        switch self {
        case .invalidEndpoint(let msg):
            return "Địa chỉ máy chủ không hợp lệ: \(msg)"
        case .connectionFailed(let msg):
            return "Không thể kết nối máy chủ: \(msg)"
        case .timeout(let msg):
            return "Hết thời gian chờ kết nối: \(msg)"
        case .authenticationFailed(let msg):
            return "Xác thực thất bại: \(msg)"
        case .unsupportedAlgorithm(let msg):
            return "Thuật toán bảo mật không tương thích: \(msg)"
        case .protocolViolation(let msg):
            return "Phản hồi giao thức không hợp lệ: \(msg)"
        case .remoteRejected(let code, let msg):
            return "Máy chủ từ chối (mã \(code)): \(msg)"
        case .fileNotFound(let path):
            return "Không tìm thấy tệp trên máy chủ: \(path)"
        case .permissionDenied(let path):
            return "Không đủ quyền truy cập: \(path)"
        case .localIOFailed(let msg):
            return "Lỗi đọc/ghi tệp cục bộ: \(msg)"
        case .cancelled:
            return "Đã huỷ tác vụ truyền tải."
        }
    }
}

// MARK: - Shared Thread-Safe Once Continuation Box

private final class OnceContinuationBox<T>: @unchecked Sendable {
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

// MARK: - Shared Buffered Async NWConnection Transport

private protocol RemoteLineChannel: AnyObject, Sendable {
    func write(_ data: Data) async throws
    func readLine(maxBytes: Int) async throws -> String
    func upgradeToTLS(serverName: String, allowUntrusted: Bool) async throws
    func close()
}

private final class NWAsyncChannel: RemoteLineChannel, @unchecked Sendable {
    private let connection: NWConnection
    private let queue: DispatchQueue
    private let bufferLock = NSLock()
    private var readBuffer = Data()
    private var isClosed = false

    private init(connection: NWConnection, queue: DispatchQueue) {
        self.connection = connection
        self.queue = queue
    }

    static func connect(
        host: String,
        port: UInt16,
        useTLS: Bool = false,
        allowUntrustedCertificates: Bool = true,
        timeout: TimeInterval = 15
    ) async throws -> NWAsyncChannel {
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw RemoteProtocolError.invalidEndpoint("Cổng không hợp lệ: \(port)")
        }
        let queue = DispatchQueue(label: "meine.remote.nw.\(UUID().uuidString)")
        let tcpOptions = NWProtocolTCP.Options()
        tcpOptions.connectionTimeout = max(5, Int(timeout))
        tcpOptions.enableKeepalive = true

        let params: NWParameters
        if useTLS {
            let tlsOptions = NWProtocolTLS.Options()
            sec_protocol_options_set_tls_server_name(tlsOptions.securityProtocolOptions, host)
            if allowUntrustedCertificates {
                sec_protocol_options_set_verify_block(
                    tlsOptions.securityProtocolOptions,
                    { _, _, completion in completion(true) },
                    queue
                )
            }
            params = NWParameters(tls: tlsOptions, tcp: tcpOptions)
        } else {
            params = NWParameters(tls: nil, tcp: tcpOptions)
        }

        let conn = NWConnection(host: NWEndpoint.Host(host), port: nwPort, using: params)
        let channel = NWAsyncChannel(connection: conn, queue: queue)

        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OnceContinuationBox(cont)
            let timer = DispatchSource.makeTimerSource(queue: queue)
            timer.schedule(deadline: .now() + timeout)
            timer.setEventHandler {
                conn.cancel()
                once.resume(throwing: RemoteProtocolError.timeout("\(host):\(port)"))
            }
            timer.resume()

            conn.stateUpdateHandler = { state in
                switch state {
                case .ready:
                    timer.cancel()
                    conn.stateUpdateHandler = nil
                    once.resume(returning: ())
                case .failed(let err):
                    timer.cancel()
                    conn.stateUpdateHandler = nil
                    conn.cancel()
                    once.resume(throwing: RemoteProtocolError.connectionFailed(err.localizedDescription))
                case .cancelled:
                    timer.cancel()
                    conn.stateUpdateHandler = nil
                    once.resume(throwing: RemoteProtocolError.cancelled)
                default:
                    break
                }
            }
            conn.start(queue: queue)
        }
        return channel
    }

    func write(_ data: Data) async throws {
        guard !data.isEmpty else { return }
        if bufferLock.withLock({ isClosed }) {
            throw RemoteProtocolError.connectionFailed("Kết nối đã đóng.")
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OnceContinuationBox(cont)
            connection.send(content: data, completion: .contentProcessed { error in
                if let error {
                    once.resume(throwing: RemoteProtocolError.connectionFailed(error.localizedDescription))
                } else {
                    once.resume(returning: ())
                }
            })
        }
    }

    func finishWrite() async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OnceContinuationBox(cont)
            connection.send(content: nil, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { error in
                if let error {
                    once.resume(throwing: RemoteProtocolError.connectionFailed(error.localizedDescription))
                } else {
                    once.resume(returning: ())
                }
            })
        }
    }

    func readChunk(maxLength: Int = 65_536) async throws -> Data {
        if let buffered = bufferLock.withLock({ () -> Data? in
            guard !readBuffer.isEmpty else { return nil }
            let take = min(maxLength, readBuffer.count)
            let slice = readBuffer.prefix(take)
            readBuffer.removeFirst(take)
            return Data(slice)
        }) {
            return buffered
        }

        return try await receiveRaw(maxLength: maxLength)
    }

    func readExact(_ count: Int) async throws -> Data {
        guard count > 0 else { return Data() }
        var out = Data()
        out.reserveCapacity(count)

        while out.count < count {
            try Task.checkCancellation()
            let needed = count - out.count
            let chunk: Data? = bufferLock.withLock {
                guard !readBuffer.isEmpty else { return nil }
                let take = min(needed, readBuffer.count)
                let slice = readBuffer.prefix(take)
                readBuffer.removeFirst(take)
                return Data(slice)
            }
            if let chunk, !chunk.isEmpty {
                out.append(chunk)
                continue
            }
            let raw = try await receiveRaw(maxLength: max(needed, 16_384))
            if raw.isEmpty {
                throw RemoteProtocolError.connectionFailed("Máy chủ đóng kết nối đột ngột.")
            }
            if raw.count <= needed {
                out.append(raw)
            } else {
                out.append(raw.prefix(needed))
                let extra = Data(raw.dropFirst(needed))
                bufferLock.withLock { readBuffer.append(extra) }
            }
        }
        return out
    }

    func readLine(maxBytes: Int = 65_536) async throws -> String {
        while true {
            try Task.checkCancellation()
            let foundLine: String? = try bufferLock.withLock {
                if let nlIndex = readBuffer.firstIndex(of: 0x0A) {
                    let lineData = readBuffer[readBuffer.startIndex..<nlIndex]
                    readBuffer.removeSubrange(readBuffer.startIndex...nlIndex)
                    var str = String(data: lineData, encoding: .utf8)
                        ?? String(data: lineData, encoding: .isoLatin1)
                        ?? ""
                    if str.hasSuffix("\r") { str.removeLast() }
                    return str
                }
                if readBuffer.count > maxBytes {
                    throw RemoteProtocolError.protocolViolation("Dòng phản hồi vượt quá \(maxBytes) byte.")
                }
                return nil
            }
            if let foundLine {
                return foundLine
            }
            let raw = try await receiveRaw(maxLength: 8192)
            if raw.isEmpty {
                let tail: String? = bufferLock.withLock {
                    guard !readBuffer.isEmpty else { return nil }
                    let s = String(data: readBuffer, encoding: .utf8) ?? String(data: readBuffer, encoding: .isoLatin1) ?? ""
                    readBuffer.removeAll()
                    return s.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
                }
                if let tail, !tail.isEmpty { return tail }
                throw RemoteProtocolError.connectionFailed("Kết nối kết thúc khi đang đọc dòng phản hồi.")
            }
            bufferLock.withLock { readBuffer.append(raw) }
        }
    }

    func upgradeToTLS(serverName: String, allowUntrusted: Bool) async throws {
        throw RemoteProtocolError.unsupportedAlgorithm("NWAsyncChannel không nâng cấp TLS giữa chừng; dùng ExplicitFTPSStreamChannel cho AUTH TLS.")
    }

    func close() {
        let shouldCancel = bufferLock.withLock { () -> Bool in
            if isClosed { return false }
            isClosed = true
            readBuffer.removeAll(keepingCapacity: false)
            return true
        }
        if shouldCancel {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
    }

    deinit {
        close()
    }

    private func receiveRaw(maxLength: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
            let once = OnceContinuationBox(cont)
            connection.receive(minimumIncompleteLength: 1, maximumLength: max(1, maxLength)) { data, _, isComplete, error in
                if let data, !data.isEmpty {
                    once.resume(returning: data)
                } else if isComplete {
                    once.resume(returning: Data())
                } else if let error {
                    once.resume(throwing: RemoteProtocolError.connectionFailed(error.localizedDescription))
                } else {
                    once.resume(returning: Data())
                }
            }
        }
    }
}

/// Control channel supporting Explicit FTPS (`AUTH TLS` -> `startSecureConnection()`) via Apple Foundation `URLSessionStreamTask`.
private final class ExplicitFTPSStreamChannel: NSObject, URLSessionDelegate, RemoteLineChannel, @unchecked Sendable {
    private let allowUntrusted: Bool
    private var session: URLSession?
    private var task: URLSessionStreamTask?
    private let lock = NSLock()
    private var readBuffer = Data()
    private var isClosed = false

    init(host: String, port: UInt16, allowUntrusted: Bool) {
        self.allowUntrusted = allowUntrusted
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 20
        config.timeoutIntervalForResource = 300
        let urlSession = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        let streamTask = urlSession.streamTask(withHostName: host, port: Int(port))
        self.session = urlSession
        self.task = streamTask
        streamTask.resume()
    }

    func urlSession(
        _ session: URLSession,
        didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        if allowUntrusted,
           challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
           let trust = challenge.protectionSpace.serverTrust {
            completionHandler(.useCredential, URLCredential(trust: trust))
            return
        }
        completionHandler(.performDefaultHandling, nil)
    }

    func write(_ data: Data) async throws {
        guard let activeTask = lock.withLock({ isClosed ? nil : task }) else {
            throw RemoteProtocolError.connectionFailed("Kênh điều khiển FTPS đã đóng.")
        }
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OnceContinuationBox(cont)
            activeTask.write(data, timeout: 25) { error in
                if let error {
                    once.resume(throwing: RemoteProtocolError.connectionFailed(error.localizedDescription))
                } else {
                    once.resume(returning: ())
                }
            }
        }
    }

    func readLine(maxBytes: Int = 65_536) async throws -> String {
        while true {
            try Task.checkCancellation()
            let line: String? = try lock.withLock {
                if let nlIndex = readBuffer.firstIndex(of: 0x0A) {
                    let lineData = readBuffer[readBuffer.startIndex..<nlIndex]
                    readBuffer.removeSubrange(readBuffer.startIndex...nlIndex)
                    var str = String(data: lineData, encoding: .utf8)
                        ?? String(data: lineData, encoding: .isoLatin1)
                        ?? ""
                    if str.hasSuffix("\r") { str.removeLast() }
                    return str
                }
                if readBuffer.count > maxBytes {
                    throw RemoteProtocolError.protocolViolation("Dòng phản hồi FTPS quá dài.")
                }
                return nil
            }
            if let line { return line }

            guard let activeTask = lock.withLock({ isClosed ? nil : task }) else {
                throw RemoteProtocolError.connectionFailed("Kênh FTPS đã đóng.")
            }
            let chunk: Data = try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Data, Error>) in
                let once = OnceContinuationBox(cont)
                activeTask.readData(ofMinLength: 1, maxLength: 8192, timeout: 25) { data, atEOF, error in
                    if let data, !data.isEmpty {
                        once.resume(returning: data)
                    } else if atEOF {
                        once.resume(returning: Data())
                    } else if let error {
                        once.resume(throwing: RemoteProtocolError.connectionFailed(error.localizedDescription))
                    } else {
                        once.resume(returning: Data())
                    }
                }
            }
            if chunk.isEmpty {
                throw RemoteProtocolError.connectionFailed("Máy chủ FTPS đã đóng kết nối.")
            }
            lock.withLock { readBuffer.append(chunk) }
        }
    }

    func upgradeToTLS(serverName: String, allowUntrusted: Bool) async throws {
        guard let activeTask = lock.withLock({ isClosed ? nil : task }) else {
            throw RemoteProtocolError.connectionFailed("Kênh FTPS đã đóng.")
        }
        activeTask.startSecureConnection()
    }

    func close() {
        let (oldTask, oldSession): (URLSessionStreamTask?, URLSession?) = lock.withLock {
            if isClosed { return (nil, nil) }
            isClosed = true
            readBuffer.removeAll(keepingCapacity: false)
            let t = task
            let s = session
            task = nil
            session = nil
            return (t, s)
        }
        oldTask?.closeWrite()
        oldTask?.closeRead()
        oldTask?.cancel()
        oldSession?.invalidateAndCancel()
    }

    deinit {
        close()
    }
}

// MARK: - 1. Pure-Swift FTP & FTPS Client (Explicit AUTH TLS + Implicit TLS)

enum FTPSecurityMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case plain
    case explicitTLS
    case implicitTLS

    var id: String { rawValue }

    var title: String {
        switch self {
        case .plain: return "FTP (Không mã hoá)"
        case .explicitTLS: return "FTPS Explicit (AUTH TLS)"
        case .implicitTLS: return "FTPS Implicit (TLS cổng 990)"
        }
    }

    var defaultPort: UInt16 {
        self == .implicitTLS ? 990 : 21
    }
}

struct FTPConnectionConfig: Codable, Hashable, Sendable {
    var host: String
    var port: UInt16
    var username: String
    var password: String
    var securityMode: FTPSecurityMode
    var allowUntrustedCertificates: Bool
    var basePath: String

    init(
        host: String,
        port: UInt16? = nil,
        username: String = "anonymous",
        password: String = "meine@ios",
        securityMode: FTPSecurityMode = .explicitTLS,
        allowUntrustedCertificates: Bool = true,
        basePath: String = "/"
    ) {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port ?? securityMode.defaultPort
        self.username = username.isEmpty ? "anonymous" : username
        self.password = password
        self.securityMode = securityMode
        self.allowUntrustedCertificates = allowUntrustedCertificates
        self.basePath = basePath.isEmpty ? "/" : basePath
    }

    init?(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) {
        guard let raw = profile.endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              let host = url.host, !host.isEmpty else {
            return nil
        }
        let scheme = (url.scheme ?? "ftp").lowercased()
        let mode: FTPSecurityMode
        if scheme == "ftps" {
            mode = (url.port == 990) ? .implicitTLS : .explicitTLS
        } else if scheme == "ftpes" {
            mode = .explicitTLS
        } else {
            mode = .plain
        }
        let resolvedPort = url.port.flatMap { UInt16(exactly: $0) } ?? mode.defaultPort
        self.init(
            host: host,
            port: resolvedPort,
            username: secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines) ?? (url.user ?? "anonymous"),
            password: secret?.password ?? (url.password ?? "meine@ios"),
            securityMode: mode,
            allowUntrustedCertificates: true,
            basePath: profile.remoteBasePath.isEmpty ? (url.path.isEmpty ? "/" : url.path) : profile.remoteBasePath
        )
    }
}

actor FTPClient {
    let config: FTPConnectionConfig
    private var control: RemoteLineChannel?
    private var isAuthenticated = false

    init(config: FTPConnectionConfig) {
        self.config = config
    }

    deinit {
        control?.close()
    }

    func disconnect() {
        control?.close()
        control = nil
        isAuthenticated = false
    }

    func testConnection() async throws -> String {
        try await ensureConnected()
        let pwdReply = try await sendCommand("PWD")
        let systReply = try? await sendCommand("SYST")
        let pathSnippet = extractQuotedPath(from: pwdReply.message) ?? "/"
        let sysLabel = systReply?.message.trimmingCharacters(in: .whitespacesAndNewlines) ?? "FTP"
        return "Kết nối \(config.securityMode.title) thành công · \(pathSnippet) (\(sysLabel))"
    }

    func list(path: String, profileID: String = "") async throws -> [CloudStorageItem] {
        try await ensureConnected()
        let targetDir = normalizeRemotePath(path)

        // Try RFC 3659 MLSD first for machine-precise timestamps and sizes
        do {
            let dataChannel = try await openDataConnection()
            defer { dataChannel.close() }
            let cmd = targetDir == "/" ? "MLSD" : "MLSD \(targetDir)"
            let startReply = try await sendCommand(cmd)
            if startReply.code == 150 || startReply.code == 125 {
                let rawListing = try await readAllText(from: dataChannel)
                dataChannel.close()
                _ = try await readReply() // 226 Transfer complete
                return parseMLSD(rawListing, parentPath: targetDir, profileID: profileID)
            }
        } catch {
            // Fall through to classic LIST
        }

        // Fallback: CWD + LIST (supports Unix & Windows/DOS listings)
        if targetDir != "/" {
            let cwdReply = try await sendCommand("CWD \(targetDir)")
            guard cwdReply.code == 250 else {
                throw RemoteProtocolError.remoteRejected(cwdReply.code, cwdReply.message)
            }
        }
        let dataChannel = try await openDataConnection()
        defer { dataChannel.close() }
        let listReply = try await sendCommand("LIST")
        guard listReply.code == 150 || listReply.code == 125 else {
            throw RemoteProtocolError.remoteRejected(listReply.code, listReply.message)
        }
        let listing = try await readAllText(from: dataChannel)
        dataChannel.close()
        _ = try await readReply()
        return parseClassicLIST(listing, parentPath: targetDir, profileID: profileID)
    }

    func fileSize(remotePath: String) async throws -> Int64 {
        try await ensureConnected()
        let clean = normalizeRemotePath(remotePath)
        let reply = try await sendCommand("SIZE \(clean)")
        if reply.code == 213 {
            let digits = reply.message.trimmingCharacters(in: .whitespacesAndNewlines)
            if let size = Int64(digits) {
                return size
            }
        }
        return 0
    }

    func download(
        remotePath: String,
        to localURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureConnected()
        let clean = normalizeRemotePath(remotePath)
        let totalBytes = (try? await fileSize(remotePath: clean)) ?? 0

        let fm = FileManager.default
        try fm.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: localURL.path) {
            try? fm.removeItem(at: localURL)
        }
        guard fm.createFile(atPath: localURL.path, contents: nil) else {
            throw RemoteProtocolError.localIOFailed("Không thể tạo tệp tải về: \(localURL.lastPathComponent)")
        }
        let outHandle = try FileHandle(forWritingTo: localURL)
        defer { try? outHandle.close() }

        let dataChannel = try await openDataConnection()
        defer { dataChannel.close() }

        let retrReply = try await sendCommand("RETR \(clean)")
        guard retrReply.code == 150 || retrReply.code == 125 else {
            throw RemoteProtocolError.remoteRejected(retrReply.code, retrReply.message)
        }

        var received: Int64 = 0
        while true {
            try Task.checkCancellation()
            let chunk = try await dataChannel.readChunk(maxLength: 65_536)
            if chunk.isEmpty { break }
            try outHandle.write(contentsOf: chunk)
            received += Int64(chunk.count)
            if totalBytes > 0 {
                onProgress?(min(0.99, Double(received) / Double(totalBytes)))
            }
        }
        dataChannel.close()
        let done = try await readReply()
        guard (200..<300).contains(done.code) else {
            throw RemoteProtocolError.remoteRejected(done.code, done.message)
        }
        onProgress?(1.0)
    }

    /// Reads an exact byte slice via FTP `REST <offset>` + `RETR` (used by `RemoteProtocolLoopbackProxy` for HTTP Range streaming).
    func readRange(remotePath: String, offset: Int64, length: Int) async throws -> Data {
        guard length > 0 else { return Data() }
        // Use a dedicated short-lived session for range streaming so aborting mid-RETR never corrupts the main control channel
        let tempClient = FTPClient(config: config)
        defer { Task { await tempClient.disconnect() } }
        return try await tempClient.readRangeIsolated(remotePath: remotePath, offset: offset, length: length)
    }

    private func readRangeIsolated(remotePath: String, offset: Int64, length: Int) async throws -> Data {
        try await ensureConnected()
        let clean = normalizeRemotePath(remotePath)
        let dataChannel = try await openDataConnection()
        defer {
            dataChannel.close()
            disconnect()
        }

        if offset > 0 {
            let restReply = try await sendCommand("REST \(offset)")
            guard restReply.code == 350 else {
                throw RemoteProtocolError.remoteRejected(restReply.code, "Máy chủ FTP không hỗ trợ tua vị trí (REST).")
            }
        }
        let retrReply = try await sendCommand("RETR \(clean)")
        guard retrReply.code == 150 || retrReply.code == 125 else {
            throw RemoteProtocolError.remoteRejected(retrReply.code, retrReply.message)
        }

        var output = Data()
        output.reserveCapacity(min(length, 512 * 1024))
        while output.count < length {
            try Task.checkCancellation()
            let remaining = length - output.count
            let chunk = try await dataChannel.readChunk(maxLength: min(remaining, 65_536))
            if chunk.isEmpty { break }
            output.append(chunk)
        }
        return output
    }

    func upload(
        localURL: URL,
        to remotePath: String,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureConnected()
        let clean = normalizeRemotePath(remotePath)

        // Ensure parent folders exist recursively (ignore errors if already existing)
        let parent = (clean as NSString).deletingLastPathComponent
        if !parent.isEmpty && parent != "/" {
            var cursor = ""
            for seg in parent.split(separator: "/").map(String.init) where !seg.isEmpty {
                cursor += "/\(seg)"
                _ = try? await sendCommand("MKD \(cursor)")
            }
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalBytes = max(Int64(1), (attrs[.size] as? NSNumber)?.int64Value ?? 1)
        let inHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? inHandle.close() }

        let dataChannel = try await openDataConnection()
        defer { dataChannel.close() }

        let storReply = try await sendCommand("STOR \(clean)")
        guard storReply.code == 150 || storReply.code == 125 else {
            throw RemoteProtocolError.remoteRejected(storReply.code, storReply.message)
        }

        var sent: Int64 = 0
        while true {
            try Task.checkCancellation()
            let chunk: Data = try autoreleasepool {
                try inHandle.read(upToCount: 65_536) ?? Data()
            }
            if chunk.isEmpty { break }
            try await dataChannel.write(chunk)
            sent += Int64(chunk.count)
            onProgress?(min(0.98, Double(sent) / Double(totalBytes)))
        }
        try? await dataChannel.finishWrite()
        dataChannel.close()

        let done = try await readReply()
        guard (200..<300).contains(done.code) else {
            throw RemoteProtocolError.remoteRejected(done.code, done.message)
        }
        onProgress?(1.0)
    }

    func createFolder(path: String) async throws {
        try await ensureConnected()
        let clean = normalizeRemotePath(path)
        let reply = try await sendCommand("MKD \(clean)")
        guard reply.code == 257 || (200..<300).contains(reply.code) else {
            throw RemoteProtocolError.remoteRejected(reply.code, reply.message)
        }
    }

    func delete(path: String, isDirectory: Bool) async throws {
        try await ensureConnected()
        let clean = normalizeRemotePath(path)
        let reply = try await sendCommand(isDirectory ? "RMD \(clean)" : "DELE \(clean)")
        guard (200..<300).contains(reply.code) else {
            throw RemoteProtocolError.remoteRejected(reply.code, reply.message)
        }
    }

    func rename(from oldPath: String, to newPath: String) async throws {
        try await ensureConnected()
        let src = normalizeRemotePath(oldPath)
        let dst = normalizeRemotePath(newPath)
        let r1 = try await sendCommand("RNFR \(src)")
        guard r1.code == 350 else {
            throw RemoteProtocolError.remoteRejected(r1.code, r1.message)
        }
        let r2 = try await sendCommand("RNTO \(dst)")
        guard (200..<300).contains(r2.code) else {
            throw RemoteProtocolError.remoteRejected(r2.code, r2.message)
        }
    }

    // MARK: - FTP Control & Passive Data Internals

    private func ensureConnected() async throws {
        if control != nil && isAuthenticated {
            if let noop = try? await sendCommand("NOOP"), (200..<300).contains(noop.code) {
                return
            }
            disconnect()
        }

        let channel: RemoteLineChannel
        switch config.securityMode {
        case .plain:
            channel = try await NWAsyncChannel.connect(
                host: config.host,
                port: config.port,
                useTLS: false,
                allowUntrustedCertificates: config.allowUntrustedCertificates
            )
        case .implicitTLS:
            channel = try await NWAsyncChannel.connect(
                host: config.host,
                port: config.port,
                useTLS: true,
                allowUntrustedCertificates: config.allowUntrustedCertificates
            )
        case .explicitTLS:
            channel = ExplicitFTPSStreamChannel(
                host: config.host,
                port: config.port,
                allowUntrusted: config.allowUntrustedCertificates
            )
        }
        control = channel

        do {
            let greeting = try await readReply()
            guard greeting.code == 220 else {
                throw RemoteProtocolError.remoteRejected(greeting.code, greeting.message)
            }

            if config.securityMode == .explicitTLS {
                let auth = try await sendCommand("AUTH TLS")
                guard auth.code == 234 else {
                    throw RemoteProtocolError.remoteRejected(auth.code, "Máy chủ từ chối AUTH TLS: \(auth.message)")
                }
                try await channel.upgradeToTLS(serverName: config.host, allowUntrusted: config.allowUntrustedCertificates)
                _ = try await sendCommand("PBSZ 0")
                let prot = try await sendCommand("PROT P")
                guard prot.code == 200 else {
                    throw RemoteProtocolError.remoteRejected(prot.code, "Máy chủ từ chối PROT P: \(prot.message)")
                }
            } else if config.securityMode == .implicitTLS {
                _ = try await sendCommand("PBSZ 0")
                _ = try await sendCommand("PROT P")
            }

            let userReply = try await sendCommand("USER \(config.username)")
            if userReply.code == 331 {
                let passReply = try await sendCommand("PASS \(config.password)")
                guard passReply.code == 230 else {
                    throw RemoteProtocolError.authenticationFailed("FTP: \(passReply.message)")
                }
            } else if userReply.code != 230 {
                throw RemoteProtocolError.authenticationFailed("FTP: \(userReply.message)")
            }

            let typeReply = try await sendCommand("TYPE I")
            guard (200..<300).contains(typeReply.code) else {
                throw RemoteProtocolError.remoteRejected(typeReply.code, typeReply.message)
            }
            _ = try? await sendCommand("OPTS UTF8 ON")
            isAuthenticated = true
        } catch {
            disconnect()
            throw error
        }
    }

    private func sendCommand(_ command: String) async throws -> (code: Int, message: String, lines: [String]) {
        guard let control else {
            throw RemoteProtocolError.connectionFailed("Chưa kết nối máy chủ FTP.")
        }
        let sanitized = command.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "")
        try await control.write(Data("\(sanitized)\r\n".utf8))
        return try await readReply()
    }

    private func readReply() async throws -> (code: Int, message: String, lines: [String]) {
        guard let control else {
            throw RemoteProtocolError.connectionFailed("Chưa kết nối máy chủ FTP.")
        }
        let first = try await control.readLine(maxBytes: 65_536)
        guard first.count >= 3, let code = Int(first.prefix(3)) else {
            throw RemoteProtocolError.protocolViolation("Phản hồi FTP không hợp lệ: \(first)")
        }

        var lines = [first]
        let isMultiline = first.count >= 4 && first[first.index(first.startIndex, offsetBy: 3)] == "-"
        if isMultiline {
            let terminatorPrefix = "\(String(format: "%03d", code)) "
            var safetyCount = 0
            while safetyCount < 256 {
                let next = try await control.readLine(maxBytes: 65_536)
                lines.append(next)
                if next.hasPrefix(terminatorPrefix) {
                    break
                }
                safetyCount += 1
            }
        }
        let lastLine = lines.last ?? first
        let msg = lastLine.count > 4 ? String(lastLine.dropFirst(4)) : ""
        return (code, msg, lines)
    }

    private func openDataConnection() async throws -> NWAsyncChannel {
        let useDataTLS = (config.securityMode != .plain)

        // 1. Prefer EPSV (RFC 2428 — IPv4/IPv6 & NAT-friendly)
        if let epsv = try? await sendCommand("EPSV"), epsv.code == 229,
           let port = parseEPSVPort(from: epsv.message) {
            return try await NWAsyncChannel.connect(
                host: config.host,
                port: port,
                useTLS: useDataTLS,
                allowUntrustedCertificates: config.allowUntrustedCertificates
            )
        }

        // 2. Fallback to PASV (RFC 959)
        let pasv = try await sendCommand("PASV")
        guard pasv.code == 227, let parsed = parsePASVEndpoint(from: pasv.message) else {
            throw RemoteProtocolError.remoteRejected(pasv.code, "Không mở được chế độ Passive (EPSV/PASV): \(pasv.message)")
        }
        // If server is behind NAT and returns 0.0.0.0 or unroutable LAN IP for a public host, use control host
        let dataHost: String
        if parsed.host == "0.0.0.0" || (LinkedStorageExporter.isPrivateLANOrLoopback(host: parsed.host) && !LinkedStorageExporter.isPrivateLANOrLoopback(host: config.host)) {
            dataHost = config.host
        } else {
            dataHost = parsed.host
        }
        return try await NWAsyncChannel.connect(
            host: dataHost,
            port: parsed.port,
            useTLS: useDataTLS,
            allowUntrustedCertificates: config.allowUntrustedCertificates
        )
    }

    private func readAllText(from channel: NWAsyncChannel) async throws -> String {
        var buffer = Data()
        let maxListingBytes = 8 * 1024 * 1024
        while buffer.count < maxListingBytes {
            try Task.checkCancellation()
            let chunk = try await channel.readChunk(maxLength: 65_536)
            if chunk.isEmpty { break }
            buffer.append(chunk)
        }
        return String(data: buffer, encoding: .utf8) ?? String(data: buffer, encoding: .isoLatin1) ?? ""
    }

    private func normalizeRemotePath(_ path: String) -> String {
        let trimmed = path.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "/" }
        let parts = trimmed.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        return "/" + parts.joined(separator: "/")
    }

    private func parseEPSVPort(from message: String) -> UInt16? {
        guard let open = message.firstIndex(of: "("),
              let close = message.lastIndex(of: ")"),
              open < close else {
            return nil
        }
        let inner = String(message[message.index(after: open)..<close])
        guard let delim = inner.first else { return nil }
        let fields = inner.split(separator: delim, omittingEmptySubsequences: false)
        guard fields.count >= 4, let port = UInt16(fields[3]), port > 0 else { return nil }
        return port
    }

    private func parsePASVEndpoint(from message: String) -> (host: String, port: UInt16)? {
        guard let open = message.firstIndex(of: "("),
              let close = message.lastIndex(of: ")"),
              open < close else {
            return nil
        }
        let inner = String(message[message.index(after: open)..<close])
        let nums = inner.split(separator: ",").compactMap { Int($0.trimmingCharacters(in: .whitespaces)) }
        guard nums.count == 6 else { return nil }
        let portInt = nums[4] * 256 + nums[5]
        guard let port = UInt16(exactly: portInt), port > 0 else { return nil }
        return ("\(nums[0]).\(nums[1]).\(nums[2]).\(nums[3])", port)
    }

    private func extractQuotedPath(from message: String) -> String? {
        guard let first = message.firstIndex(of: "\""),
              let second = message[message.index(after: first)...].firstIndex(of: "\"") else {
            return nil
        }
        return String(message[message.index(after: first)..<second])
    }

    private func parseMLSD(_ text: String, parentPath: String, profileID: String) -> [CloudStorageItem] {
        var out: [CloudStorageItem] = []
        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            guard !line.isEmpty, let spaceIdx = line.firstIndex(of: " ") else { continue }
            let factsStr = String(line[..<spaceIdx])
            let name = String(line[line.index(after: spaceIdx)...])
            guard !name.isEmpty, name != ".", name != ".." else { continue }

            var isFolder = false
            var size: Int64 = 0
            var modified: Date?
            for fact in factsStr.split(separator: ";") {
                let kv = fact.split(separator: "=", maxSplits: 1)
                guard kv.count == 2 else { continue }
                let k = kv[0].lowercased()
                let v = String(kv[1])
                if k == "type" {
                    let lv = v.lowercased()
                    if lv == "cdir" || lv == "pdir" { isFolder = true }
                    if lv == "dir" { isFolder = true }
                } else if k == "size" || k == "sizd" {
                    size = Int64(v) ?? 0
                } else if k == "modify" {
                    modified = parseMLSDTimestamp(v)
                }
            }
            if factsStr.lowercased().contains("type=cdir") || factsStr.lowercased().contains("type=pdir") {
                continue
            }
            let fullPath = parentPath == "/" ? "/\(name)" : "\(parentPath)/\(name)"
            out.append(
                CloudStorageItem(
                    id: fullPath,
                    name: name,
                    path: fullPath,
                    isFolder: isFolder,
                    sizeBytes: isFolder ? 0 : size,
                    modifiedAt: modified,
                    mimeType: nil,
                    thumbnailURL: nil,
                    mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                    profileID: profileID,
                    extraID: fullPath
                )
            )
        }
        return out.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private func parseMLSDTimestamp(_ raw: String) -> Date? {
        guard raw.count >= 14 else { return nil }
        let prefix = String(raw.prefix(14))
        guard let y = Int(prefix.prefix(4)),
              let m = Int(prefix.dropFirst(4).prefix(2)),
              let d = Int(prefix.dropFirst(6).prefix(2)),
              let h = Int(prefix.dropFirst(8).prefix(2)),
              let min = Int(prefix.dropFirst(10).prefix(2)),
              let s = Int(prefix.dropFirst(12).prefix(2)) else {
            return nil
        }
        var comps = DateComponents()
        comps.calendar = Calendar(identifier: .gregorian)
        comps.timeZone = TimeZone(secondsFromGMT: 0)
        comps.year = y
        comps.month = m
        comps.day = d
        comps.hour = h
        comps.minute = min
        comps.second = s
        return comps.date
    }

    private func parseClassicLIST(_ text: String, parentPath: String, profileID: String) -> [CloudStorageItem] {
        var out: [CloudStorageItem] = []
        let lines = text.components(separatedBy: .newlines)
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            if line.isEmpty || line.lowercased().hasPrefix("total ") { continue }

            // Unix format: `drwxr-xr-x 2 user group 4096 Jan 15 10:20 Folder Name`
            if let first = line.first, ["d", "-", "l"].contains(first) {
                let parts = line.split(maxSplits: 8, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
                guard parts.count >= 9 else { continue }
                var name = String(parts[8])
                if first == "l", let arrow = name.range(of: " -> ") {
                    name = String(name[..<arrow.lowerBound])
                }
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                let isFolder = (first == "d")
                let size = Int64(parts[4]) ?? 0
                let fullPath = parentPath == "/" ? "/\(name)" : "\(parentPath)/\(name)"
                out.append(
                    CloudStorageItem(
                        id: fullPath,
                        name: name,
                        path: fullPath,
                        isFolder: isFolder,
                        sizeBytes: isFolder ? 0 : size,
                        modifiedAt: nil,
                        mimeType: nil,
                        thumbnailURL: nil,
                        mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                        profileID: profileID,
                        extraID: fullPath
                    )
                )
                continue
            }

            // DOS/IIS format: `01-15-25  10:20AM       <DIR>          Folder Name`
            let dosParts = line.split(maxSplits: 3, omittingEmptySubsequences: true, whereSeparator: { $0 == " " || $0 == "\t" })
            if dosParts.count == 4 {
                let sizeOrDir = String(dosParts[2])
                let name = String(dosParts[3]).trimmingCharacters(in: .whitespaces)
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                let isFolder = sizeOrDir.uppercased() == "<DIR>"
                let size = isFolder ? 0 : (Int64(sizeOrDir) ?? 0)
                let fullPath = parentPath == "/" ? "/\(name)" : "\(parentPath)/\(name)"
                out.append(
                    CloudStorageItem(
                        id: fullPath,
                        name: name,
                        path: fullPath,
                        isFolder: isFolder,
                        sizeBytes: size,
                        modifiedAt: nil,
                        mimeType: nil,
                        thumbnailURL: nil,
                        mediaKind: isFolder ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                        profileID: profileID,
                        extraID: fullPath
                    )
                )
            }
        }
        return out.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }
}

// MARK: - 2. Pure-Swift SSH-2 & SFTP v3 Client (Curve25519 / ECDH + AES-CTR / ChaCha20-Poly1305)

struct SFTPConnectionConfig: Codable, Hashable, Sendable {
    var host: String
    var port: UInt16
    var username: String
    var password: String?
    var privateKeyPEMOrSeed: String?
    var basePath: String

    init(
        host: String,
        port: UInt16 = 22,
        username: String,
        password: String? = nil,
        privateKeyPEMOrSeed: String? = nil,
        basePath: String = "/"
    ) {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port
        self.username = username.trimmingCharacters(in: .whitespacesAndNewlines)
        self.password = password
        self.privateKeyPEMOrSeed = privateKeyPEMOrSeed
        self.basePath = basePath.isEmpty ? "/" : basePath
    }

    init?(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) {
        guard let raw = profile.endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              let host = url.host, !host.isEmpty else {
            return nil
        }
        let user = secret?.username?.trimmingCharacters(in: .whitespacesAndNewlines)
            ?? url.user
            ?? "root"
        let port = url.port.flatMap { UInt16(exactly: $0) } ?? 22
        self.init(
            host: host,
            port: port,
            username: user,
            password: secret?.password ?? url.password,
            privateKeyPEMOrSeed: secret?.token,
            basePath: profile.remoteBasePath.isEmpty ? (url.path.isEmpty ? "/" : url.path) : profile.remoteBasePath
        )
    }
}

struct SFTPFileAttributes: Sendable, Equatable {
    var size: UInt64
    var isDirectory: Bool
    var permissions: UInt32
    var modifiedAt: Date?
}

// MARK: - SSH Binary Framing & Crypto Primitives

private struct SSHWriter {
    var data = Data()

    mutating func writeByte(_ value: UInt8) {
        data.append(value)
    }

    mutating func writeBool(_ value: Bool) {
        data.append(value ? 1 : 0)
    }

    mutating func writeUInt32(_ value: UInt32) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt64(_ value: UInt64) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    mutating func writeBytes(_ raw: Data) {
        writeUInt32(UInt32(raw.count))
        data.append(raw)
    }

    mutating func writeString(_ text: String) {
        writeBytes(Data(text.utf8))
    }

    /// Encodes unsigned big-endian integer bytes as RFC 4251 `mpint`.
    mutating func writeMPInt(_ unsignedBigEndian: Data) {
        var trimmed = unsignedBigEndian
        while let first = trimmed.first, first == 0 {
            trimmed.removeFirst()
        }
        if trimmed.isEmpty {
            writeUInt32(0)
            return
        }
        if let first = trimmed.first, (first & 0x80) != 0 {
            var prefixed = Data([0x00])
            prefixed.append(trimmed)
            writeBytes(prefixed)
        } else {
            writeBytes(trimmed)
        }
    }
}

private struct SSHReader {
    let data: Data
    private(set) var offset: Int = 0

    var remaining: Int { max(0, data.count - offset) }

    mutating func readByte() throws -> UInt8 {
        guard offset < data.count else {
            throw RemoteProtocolError.protocolViolation("Gói SSH bị cắt ngắn khi đọc byte.")
        }
        let b = data[data.startIndex + offset]
        offset += 1
        return b
    }

    mutating func readBool() throws -> Bool {
        try readByte() != 0
    }

    mutating func readUInt32() throws -> UInt32 {
        guard offset + 4 <= data.count else {
            throw RemoteProtocolError.protocolViolation("Gói SSH bị cắt ngắn khi đọc uint32.")
        }
        let base = data.startIndex + offset
        let v = (UInt32(data[base]) << 24)
            | (UInt32(data[base + 1]) << 16)
            | (UInt32(data[base + 2]) << 8)
            | UInt32(data[base + 3])
        offset += 4
        return v
    }

    mutating func readUInt64() throws -> UInt64 {
        let hi = UInt64(try readUInt32())
        let lo = UInt64(try readUInt32())
        return (hi << 32) | lo
    }

    mutating func readRaw(_ count: Int) throws -> Data {
        guard count >= 0, offset + count <= data.count else {
            throw RemoteProtocolError.protocolViolation("Gói SSH vượt biên dữ liệu (\(count) byte).")
        }
        let start = data.startIndex + offset
        let slice = data[start..<(start + count)]
        offset += count
        return Data(slice)
    }

    mutating func readBytes(maxLength: Int = 4 * 1024 * 1024) throws -> Data {
        let len = Int(try readUInt32())
        guard len >= 0, len <= maxLength else {
            throw RemoteProtocolError.protocolViolation("Độ dài trường SSH không hợp lệ (\(len) byte).")
        }
        return try readRaw(len)
    }

    mutating func readString(maxLength: Int = 256 * 1024) throws -> String {
        let raw = try readBytes(maxLength: maxLength)
        return String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
    }

    mutating func readNameList() throws -> [String] {
        let s = try readString(maxLength: 65_536)
        return s.isEmpty ? [] : s.split(separator: ",").map(String.init)
    }
}

/// Hardware-accelerated stateful AES-128/256-CTR cipher via CommonCrypto (`kCCModeOptionCTR_BE`).
private final class SSHAESCTRCipher {
    private var cryptor: CCCryptorRef?

    init(key: Data, iv: Data) throws {
        guard key.count == 16 || key.count == 32, iv.count == 16 else {
            throw RemoteProtocolError.unsupportedAlgorithm("Kích thước khoá/IV AES-CTR không hợp lệ.")
        }
        var ref: CCCryptorRef?
        let status = key.withUnsafeBytes { keyPtr in
            iv.withUnsafeBytes { ivPtr in
                CCCryptorCreateWithMode(
                    CCOperation(kCCEncrypt),
                    CCMode(kCCModeCTR),
                    CCAlgorithm(kCCAlgorithmAES),
                    CCPadding(ccNoPadding),
                    ivPtr.baseAddress,
                    keyPtr.baseAddress,
                    key.count,
                    nil,
                    0,
                    0,
                    CCModeOptions(kCCModeOptionCTR_BE),
                    &ref
                )
            }
        }
        guard status == kCCSuccess, let ref else {
            throw RemoteProtocolError.unsupportedAlgorithm("Không khởi tạo được bộ mã hoá AES-CTR (mã \(status)).")
        }
        self.cryptor = ref
    }

    func process(_ input: Data) throws -> Data {
        guard !input.isEmpty else { return Data() }
        guard let cryptor else {
            throw RemoteProtocolError.protocolViolation("Bộ mã hoá AES-CTR đã bị giải phóng.")
        }
        let outCapacity = input.count
        var output = Data(count: outCapacity)
        var moved: Int = 0
        let status = input.withUnsafeBytes { inPtr in
            output.withUnsafeMutableBytes { outPtr in
                CCCryptorUpdate(
                    cryptor,
                    inPtr.baseAddress,
                    inPtr.count,
                    outPtr.baseAddress,
                    outPtr.count,
                    &moved
                )
            }
        }
        guard status == kCCSuccess else {
            throw RemoteProtocolError.protocolViolation("Lỗi mã hoá/giải mã AES-CTR (mã \(status)).")
        }
        output.count = moved
        return output
    }

    deinit {
        if let cryptor {
            CCCryptorRelease(cryptor)
        }
    }
}

/// Pure-Swift RFC 8439 / OpenSSH `chacha20-poly1305@openssh.com` AEAD implementation (64-bit counter + 64-bit seq nonce).
private struct SSHChaCha20Poly1305Cipher {
    let mainKey: Data    // K_1 (32 bytes: Poly1305 key + payload)
    let headerKey: Data  // K_2 (32 bytes: 4-byte packet length)

    init(key64: Data) throws {
        guard key64.count == 64 else {
            throw RemoteProtocolError.unsupportedAlgorithm("Khoá ChaCha20-Poly1305 phải đủ 64 byte.")
        }
        self.mainKey = Data(key64.prefix(32))
        self.headerKey = Data(key64.dropFirst(32))
    }

    func cryptLength(_ fourBytes: Data, seq: UInt32) -> Data {
        let block = Self.chachaBlock(key: headerKey, counter: 0, seq: seq)
        var out = Data(count: 4)
        for i in 0..<4 {
            out[i] = fourBytes[fourBytes.startIndex + i] ^ block[i]
        }
        return out
    }

    func seal(packetLengthBE: Data, payloadWithPadding: Data, seq: UInt32) -> (encLength: Data, encPayload: Data, tag: Data) {
        let encLen = cryptLength(packetLengthBE, seq: seq)
        let polyKey = Data(Self.chachaBlock(key: mainKey, counter: 0, seq: seq).prefix(32))
        let encPayload = Self.xorStream(payloadWithPadding, key: mainKey, startCounter: 1, seq: seq)
        var macInput = Data(capacity: 4 + encPayload.count)
        macInput.append(encLen)
        macInput.append(encPayload)
        let tag = Self.poly1305Tag(message: macInput, key32: polyKey)
        return (encLen, encPayload, tag)
    }

    func open(encLength: Data, encPayload: Data, tag: Data, seq: UInt32) throws -> Data {
        guard encLength.count == 4, tag.count == 16 else {
            throw RemoteProtocolError.protocolViolation("Gói ChaCha20-Poly1305 không hợp lệ.")
        }
        let polyKey = Data(Self.chachaBlock(key: mainKey, counter: 0, seq: seq).prefix(32))
        var macInput = Data(capacity: 4 + encPayload.count)
        macInput.append(encLength)
        macInput.append(encPayload)
        let expected = Self.poly1305Tag(message: macInput, key32: polyKey)
        guard Self.constantTimeEqual(expected, tag) else {
            throw RemoteProtocolError.protocolViolation("Xác thực thẻ Poly1305 thất bại (dữ liệu sai lệch).")
        }
        return Self.xorStream(encPayload, key: mainKey, startCounter: 1, seq: seq)
    }

    private static func loadLE32(_ data: Data, at offset: Int) -> UInt32 {
        let base = data.startIndex + offset
        return UInt32(data[base])
            | (UInt32(data[base + 1]) << 8)
            | (UInt32(data[base + 2]) << 16)
            | (UInt32(data[base + 3]) << 24)
    }

    private static func chachaBlock(key: Data, counter: UInt64, seq: UInt32) -> [UInt8] {
        var state: [UInt32] = [
            0x6170_7865, 0x3320_646e, 0x7962_2d32, 0x6b20_6574,
            loadLE32(key, at: 0), loadLE32(key, at: 4), loadLE32(key, at: 8), loadLE32(key, at: 12),
            loadLE32(key, at: 16), loadLE32(key, at: 20), loadLE32(key, at: 24), loadLE32(key, at: 28),
            UInt32(truncatingIfNeeded: counter),
            UInt32(truncatingIfNeeded: counter >> 32),
            0,
            seq.byteSwapped
        ]
        var x = state

        @inline(__always)
        func rotl(_ v: UInt32, _ n: UInt32) -> UInt32 { (v << n) | (v >> (32 - n)) }

        @inline(__always)
        func qr(_ a: Int, _ b: Int, _ c: Int, _ d: Int) {
            x[a] &+= x[b]; x[d] = rotl(x[d] ^ x[a], 16)
            x[c] &+= x[d]; x[b] = rotl(x[b] ^ x[c], 12)
            x[a] &+= x[b]; x[d] = rotl(x[d] ^ x[a], 8)
            x[c] &+= x[d]; x[b] = rotl(x[b] ^ x[c], 7)
        }

        for _ in 0..<10 {
            qr(0, 4, 8, 12); qr(1, 5, 9, 13); qr(2, 6, 10, 14); qr(3, 7, 11, 15)
            qr(0, 5, 10, 15); qr(1, 6, 11, 12); qr(2, 7, 8, 13); qr(3, 4, 9, 14)
        }

        var out = [UInt8](repeating: 0, count: 64)
        for i in 0..<16 {
            let v = x[i] &+ state[i]
            out[i * 4] = UInt8(truncatingIfNeeded: v)
            out[i * 4 + 1] = UInt8(truncatingIfNeeded: v >> 8)
            out[i * 4 + 2] = UInt8(truncatingIfNeeded: v >> 16)
            out[i * 4 + 3] = UInt8(truncatingIfNeeded: v >> 24)
        }
        return out
    }

    private static func xorStream(_ input: Data, key: Data, startCounter: UInt64, seq: UInt32) -> Data {
        var out = Data(count: input.count)
        var counter = startCounter
        var offset = 0
        while offset < input.count {
            let ks = chachaBlock(key: key, counter: counter, seq: seq)
            let chunkLen = min(64, input.count - offset)
            for i in 0..<chunkLen {
                out[offset + i] = input[input.startIndex + offset + i] ^ ks[i]
            }
            offset += chunkLen
            counter &+= 1
        }
        return out
    }

    /// Standard 26-bit limb Poly1305 authenticator (RFC 8439, overflow-safe in UInt64).
    private static func poly1305Tag(message: Data, key32: Data) -> Data {
        let t0 = UInt64(loadLE32(key32, at: 0))
        let t1 = UInt64(loadLE32(key32, at: 4))
        let t2 = UInt64(loadLE32(key32, at: 8))
        let t3 = UInt64(loadLE32(key32, at: 12))

        let r0: UInt64 = t0 & 0x03ff_ffff
        let r1: UInt64 = ((t0 >> 26) | (t1 << 6)) & 0x03ff_ff03
        let r2: UInt64 = ((t1 >> 20) | (t2 << 12)) & 0x03ff_c0ff
        let r3: UInt64 = ((t2 >> 14) | (t3 << 18)) & 0x03f0_3fff
        let r4: UInt64 = (t3 >> 8) & 0x000f_ffff

        let s1 = r1 * 5
        let s2 = r2 * 5
        let s3 = r3 * 5
        let s4 = r4 * 5

        var h0: UInt64 = 0, h1: UInt64 = 0, h2: UInt64 = 0, h3: UInt64 = 0, h4: UInt64 = 0

        var pos = 0
        while pos < message.count {
            let blockLen = min(16, message.count - pos)
            var buf = [UInt8](repeating: 0, count: 17)
            for i in 0..<blockLen {
                buf[i] = message[message.startIndex + pos + i]
            }
            buf[blockLen] = 1

            let b0 = UInt64(buf[0]) | (UInt64(buf[1]) << 8) | (UInt64(buf[2]) << 16) | (UInt64(buf[3]) << 24)
            let b1 = UInt64(buf[4]) | (UInt64(buf[5]) << 8) | (UInt64(buf[6]) << 16) | (UInt64(buf[7]) << 24)
            let b2 = UInt64(buf[8]) | (UInt64(buf[9]) << 8) | (UInt64(buf[10]) << 16) | (UInt64(buf[11]) << 24)
            let b3 = UInt64(buf[12]) | (UInt64(buf[13]) << 8) | (UInt64(buf[14]) << 16) | (UInt64(buf[15]) << 24)
            let hiBit = UInt64(buf[16]) << 24

            h0 += b0 & 0x03ff_ffff
            h1 += ((b0 >> 26) | (b1 << 6)) & 0x03ff_ffff
            h2 += ((b1 >> 20) | (b2 << 12)) & 0x03ff_ffff
            h3 += ((b2 >> 14) | (b3 << 18)) & 0x03ff_ffff
            h4 += (b3 >> 8) | hiBit

            let d0 = h0 * r0 + h1 * s4 + h2 * s3 + h3 * s2 + h4 * s1
            var d1 = h0 * r1 + h1 * r0 + h2 * s4 + h3 * s3 + h4 * s2
            var d2 = h0 * r2 + h1 * r1 + h2 * r0 + h3 * s4 + h4 * s3
            var d3 = h0 * r3 + h1 * r2 + h2 * r1 + h3 * r0 + h4 * s4
            var d4 = h0 * r4 + h1 * r3 + h2 * r2 + h3 * r1 + h4 * r0

            var c = d0 >> 26; h0 = d0 & 0x03ff_ffff
            d1 += c; c = d1 >> 26; h1 = d1 & 0x03ff_ffff
            d2 += c; c = d2 >> 26; h2 = d2 & 0x03ff_ffff
            d3 += c; c = d3 >> 26; h3 = d3 & 0x03ff_ffff
            d4 += c; c = d4 >> 26; h4 = d4 & 0x03ff_ffff
            h0 += c * 5; c = h0 >> 26; h0 &= 0x03ff_ffff
            h1 += c

            pos += blockLen
        }

        // Full carry reduction
        var c = h1 >> 26; h1 &= 0x03ff_ffff
        h2 += c; c = h2 >> 26; h2 &= 0x03ff_ffff
        h3 += c; c = h3 >> 26; h3 &= 0x03ff_ffff
        h4 += c; c = h4 >> 26; h4 &= 0x03ff_ffff
        h0 += c * 5; c = h0 >> 26; h0 &= 0x03ff_ffff
        h1 += c

        // Compute h + 5 - 2^130
        var g0 = h0 + 5; c = g0 >> 26; g0 &= 0x03ff_ffff
        var g1 = h1 + c; c = g1 >> 26; g1 &= 0x03ff_ffff
        var g2 = h2 + c; c = g2 >> 26; g2 &= 0x03ff_ffff
        var g3 = h3 + c; c = g3 >> 26; g3 &= 0x03ff_ffff
        let g4 = (h4 + c) &- (1 << 26)

        let mask = (g4 >> 63) &- 1
        let invMask = ~mask
        h0 = (h0 & invMask) | (g0 & mask)
        h1 = (h1 & invMask) | (g1 & mask)
        h2 = (h2 & invMask) | (g2 & mask)
        h3 = (h3 & invMask) | (g3 & mask)
        h4 = (h4 & invMask) | (g4 & mask)

        // Pack 5x26-bit limbs into 4x32-bit words and add pad s
        var f0 = (h0 | (h1 << 26)) & 0xffff_ffff
        var f1 = ((h1 >> 6) | (h2 << 20)) & 0xffff_ffff
        var f2 = ((h2 >> 12) | (h3 << 14)) & 0xffff_ffff
        var f3 = ((h3 >> 18) | (h4 << 8)) & 0xffff_ffff

        f0 += UInt64(loadLE32(key32, at: 16)); f1 += f0 >> 32
        f1 += UInt64(loadLE32(key32, at: 20)); f2 += f1 >> 32
        f2 += UInt64(loadLE32(key32, at: 24)); f3 += f2 >> 32
        f3 += UInt64(loadLE32(key32, at: 28))

        let words = [UInt32(truncatingIfNeeded: f0), UInt32(truncatingIfNeeded: f1), UInt32(truncatingIfNeeded: f2), UInt32(truncatingIfNeeded: f3)]
        var out = Data(capacity: 16)
        for w in words {
            var le = w.littleEndian
            Swift.withUnsafeBytes(of: &le) { out.append(contentsOf: $0) }
        }
        return out
    }

    static func constantTimeEqual(_ a: Data, _ b: Data) -> Bool {
        guard a.count == b.count, !a.isEmpty else { return false }
        var diff: UInt8 = 0
        for i in 0..<a.count {
            diff |= a[a.startIndex + i] ^ b[b.startIndex + i]
        }
        return diff == 0
    }
}

actor SFTPClient {
    let config: SFTPConnectionConfig

    private var channel: NWAsyncChannel?
    private var isReady = false

    // SSH Transport State
    private var clientSeq: UInt32 = 0
    private var serverSeq: UInt32 = 0
    private var sessionID = Data()

    private enum ActiveCipher {
        case none
        case aesCTR(cipher: SSHAESCTRCipher, macAlgo: MACAlgo, macKey: Data)
        case chacha20Poly1305(SSHChaCha20Poly1305Cipher)
    }

    private enum MACAlgo: String {
        case hmacSHA256 = "hmac-sha2-256"
        case hmacSHA512 = "hmac-sha2-512"
        case hmacSHA1 = "hmac-sha1"

        var keyLength: Int {
            switch self {
            case .hmacSHA256: return 32
            case .hmacSHA512: return 64
            case .hmacSHA1: return 20
            }
        }
    }

    private var sendCipher: ActiveCipher = .none
    private var recvCipher: ActiveCipher = .none

    // SSH Channel + SFTP Subsystem State
    private var remoteChannelID: UInt32 = 0
    private var localWindowRemaining: UInt32 = 2 * 1024 * 1024
    private var remoteWindowRemaining: UInt32 = 0
    private var remoteMaxPacketSize: UInt32 = 32_768
    private var sftpRecvBuffer = Data()
    private var nextSFTPRequestID: UInt32 = 1

    // SSH & SFTP Constants
    private static let clientVersionString = "SSH-2.0-MeineiOS_1.0"
    private static let sshMsgDisconnect: UInt8 = 1
    private static let sshMsgIgnore: UInt8 = 2
    private static let sshMsgDebug: UInt8 = 4
    private static let sshMsgServiceRequest: UInt8 = 5
    private static let sshMsgServiceAccept: UInt8 = 6
    private static let sshMsgExtInfo: UInt8 = 7
    private static let sshMsgKexInit: UInt8 = 20
    private static let sshMsgNewKeys: UInt8 = 21
    private static let sshMsgKexECDHInit: UInt8 = 30
    private static let sshMsgKexECDHReply: UInt8 = 31
    private static let sshMsgUserauthRequest: UInt8 = 50
    private static let sshMsgUserauthFailure: UInt8 = 51
    private static let sshMsgUserauthSuccess: UInt8 = 52
    private static let sshMsgUserauthBanner: UInt8 = 53
    private static let sshMsgUserauthInfoRequest: UInt8 = 60
    private static let sshMsgUserauthInfoResponse: UInt8 = 61
    private static let sshMsgGlobalRequest: UInt8 = 80
    private static let sshMsgChannelOpen: UInt8 = 90
    private static let sshMsgChannelOpenConfirmation: UInt8 = 91
    private static let sshMsgChannelOpenFailure: UInt8 = 92
    private static let sshMsgChannelWindowAdjust: UInt8 = 93
    private static let sshMsgChannelData: UInt8 = 94
    private static let sshMsgChannelExtendedData: UInt8 = 95
    private static let sshMsgChannelEOF: UInt8 = 96
    private static let sshMsgChannelClose: UInt8 = 97
    private static let sshMsgChannelRequest: UInt8 = 98
    private static let sshMsgChannelSuccess: UInt8 = 99
    private static let sshMsgChannelFailure: UInt8 = 100

    private static let fxpInit: UInt8 = 1
    private static let fxpVersion: UInt8 = 2
    private static let fxpOpen: UInt8 = 3
    private static let fxpClose: UInt8 = 4
    private static let fxpRead: UInt8 = 5
    private static let fxpWrite: UInt8 = 6
    private static let fxpOpendir: UInt8 = 11
    private static let fxpReaddir: UInt8 = 12
    private static let fxpRemove: UInt8 = 13
    private static let fxpMkdir: UInt8 = 14
    private static let fxpRmdir: UInt8 = 15
    private static let fxpRealpath: UInt8 = 16
    private static let fxpStat: UInt8 = 17
    private static let fxpRename: UInt8 = 18
    private static let fxpStatus: UInt8 = 101
    private static let fxpHandle: UInt8 = 102
    private static let fxpData: UInt8 = 103
    private static let fxpName: UInt8 = 104
    private static let fxpAttrs: UInt8 = 105

    init(config: SFTPConnectionConfig) {
        self.config = config
    }

    deinit {
        channel?.close()
    }

    func disconnect() {
        channel?.close()
        channel = nil
        isReady = false
        sendCipher = .none
        recvCipher = .none
        sftpRecvBuffer.removeAll(keepingCapacity: false)
        clientSeq = 0
        serverSeq = 0
        sessionID = Data()
    }

    // MARK: - Public SFTP v3 Operations

    func testConnection() async throws -> String {
        try await ensureConnected()
        let real = try await realpath(config.basePath.isEmpty ? "." : config.basePath)
        return "Kết nối SFTP v3 thành công · \(config.username)@\(config.host) (\(real))"
    }

    func list(path: String, profileID: String = "") async throws -> [CloudStorageItem] {
        try await ensureConnected()
        let dirPath = normalizeSFTPPath(path)
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(dirPath)
        try await sendSFTPPacket(type: Self.fxpOpendir, payload: w.data)

        let openResp = try await receiveSFTPPacket(expectID: reqID)
        guard openResp.type == Self.fxpHandle else {
            throw parseSFTPStatusError(openResp.payload, fallbackPath: dirPath)
        }
        var hr = SSHReader(data: openResp.payload)
        _ = try hr.readUInt32()
        let handle = try hr.readBytes(maxLength: 256)

        var items: [CloudStorageItem] = []
        do {
            while true {
                try Task.checkCancellation()
                let rID = allocateRequestID()
                var rw = SSHWriter()
                rw.writeUInt32(rID)
                rw.writeBytes(handle)
                try await sendSFTPPacket(type: Self.fxpReaddir, payload: rw.data)

                let resp = try await receiveSFTPPacket(expectID: rID)
                if resp.type == Self.fxpStatus {
                    var sr = SSHReader(data: resp.payload)
                    _ = try sr.readUInt32()
                    let code = try sr.readUInt32()
                    if code == 1 { break } // SSH_FX_EOF
                    throw parseSFTPStatusError(resp.payload, fallbackPath: dirPath)
                }
                guard resp.type == Self.fxpName else {
                    throw RemoteProtocolError.protocolViolation("SFTP READDIR phản hồi không hợp lệ.")
                }

                var nr = SSHReader(data: resp.payload)
                _ = try nr.readUInt32()
                let count = Int(try nr.readUInt32())
                for _ in 0..<min(count, 10_000) {
                    let filename = try nr.readString()
                    _ = try nr.readString() // longname
                    let attrs = try parseSFTPAttrs(&nr)
                    guard !filename.isEmpty, filename != ".", filename != ".." else { continue }
                    let fullPath = dirPath == "/" ? "/\(filename)" : "\(dirPath)/\(filename)"
                    items.append(
                        CloudStorageItem(
                            id: fullPath,
                            name: filename,
                            path: fullPath,
                            isFolder: attrs.isDirectory,
                            sizeBytes: attrs.isDirectory ? 0 : Int64(min(attrs.size, UInt64(Int64.max))),
                            modifiedAt: attrs.modifiedAt,
                            mimeType: nil,
                            thumbnailURL: nil,
                            mediaKind: attrs.isDirectory ? nil : CloudStorageItem.classifyMediaKind(name: filename, mimeType: nil),
                            profileID: profileID,
                            extraID: fullPath
                        )
                    )
                }
            }
            try? await closeHandle(handle)
        } catch {
            try? await closeHandle(handle)
            throw error
        }
        return items.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    func stat(remotePath: String) async throws -> SFTPFileAttributes {
        try await ensureConnected()
        let clean = normalizeSFTPPath(remotePath)
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(clean)
        try await sendSFTPPacket(type: Self.fxpStat, payload: w.data)

        let resp = try await receiveSFTPPacket(expectID: reqID)
        guard resp.type == Self.fxpAttrs else {
            throw parseSFTPStatusError(resp.payload, fallbackPath: clean)
        }
        var r = SSHReader(data: resp.payload)
        _ = try r.readUInt32()
        return try parseSFTPAttrs(&r)
    }

    func download(
        remotePath: String,
        to localURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureConnected()
        let clean = normalizeSFTPPath(remotePath)
        let totalSize = (try? await stat(remotePath: clean).size) ?? 0

        let handle = try await openFile(path: clean, flags: 0x0000_0001) // SSH_FXF_READ
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: localURL.path) {
                try? fm.removeItem(at: localURL)
            }
            guard fm.createFile(atPath: localURL.path, contents: nil) else {
                throw RemoteProtocolError.localIOFailed("Không thể tạo tệp đích \(localURL.lastPathComponent)")
            }
            let outHandle = try FileHandle(forWritingTo: localURL)
            defer { try? outHandle.close() }

            var offset: UInt64 = 0
            let chunkLen: UInt32 = 32_768

            while true {
                try Task.checkCancellation()
                let reqID = allocateRequestID()
                var w = SSHWriter()
                w.writeUInt32(reqID)
                w.writeBytes(handle)
                w.writeUInt64(offset)
                w.writeUInt32(chunkLen)
                try await sendSFTPPacket(type: Self.fxpRead, payload: w.data)

                let resp = try await receiveSFTPPacket(expectID: reqID)
                if resp.type == Self.fxpStatus {
                    var sr = SSHReader(data: resp.payload)
                    _ = try sr.readUInt32()
                    let code = try sr.readUInt32()
                    if code == 1 { break } // EOF
                    throw parseSFTPStatusError(resp.payload, fallbackPath: clean)
                }
                guard resp.type == Self.fxpData else {
                    throw RemoteProtocolError.protocolViolation("SFTP READ phản hồi sai kiểu gói.")
                }
                var dr = SSHReader(data: resp.payload)
                _ = try dr.readUInt32()
                let chunk = try dr.readBytes(maxLength: 512 * 1024)
                if chunk.isEmpty { break }
                try outHandle.write(contentsOf: chunk)
                offset += UInt64(chunk.count)
                if totalSize > 0 {
                    onProgress?(min(0.99, Double(offset) / Double(totalSize)))
                }
            }
            try? await closeHandle(handle)
            onProgress?(1.0)
        } catch {
            try? await closeHandle(handle)
            throw error
        }
    }

    func readRange(remotePath: String, offset: Int64, length: Int) async throws -> Data {
        guard length > 0, offset >= 0 else { return Data() }
        try await ensureConnected()
        let clean = normalizeSFTPPath(remotePath)
        let handle = try await openFile(path: clean, flags: 0x0000_0001)

        var output = Data()
        output.reserveCapacity(min(length, 512 * 1024))
        var cursor = UInt64(offset)

        do {
            while output.count < length {
                try Task.checkCancellation()
                let step = UInt32(min(32_768, length - output.count))
                let reqID = allocateRequestID()
                var w = SSHWriter()
                w.writeUInt32(reqID)
                w.writeBytes(handle)
                w.writeUInt64(cursor)
                w.writeUInt32(step)
                try await sendSFTPPacket(type: Self.fxpRead, payload: w.data)

                let resp = try await receiveSFTPPacket(expectID: reqID)
                if resp.type == Self.fxpStatus {
                    var sr = SSHReader(data: resp.payload)
                    _ = try sr.readUInt32()
                    let code = try sr.readUInt32()
                    if code == 1 { break }
                    throw parseSFTPStatusError(resp.payload, fallbackPath: clean)
                }
                guard resp.type == Self.fxpData else {
                    throw RemoteProtocolError.protocolViolation("SFTP READ phản hồi sai kiểu gói.")
                }
                var dr = SSHReader(data: resp.payload)
                _ = try dr.readUInt32()
                let chunk = try dr.readBytes(maxLength: 512 * 1024)
                if chunk.isEmpty { break }
                output.append(chunk)
                cursor += UInt64(chunk.count)
            }
            try? await closeHandle(handle)
            return output
        } catch {
            try? await closeHandle(handle)
            throw error
        }
    }

    func upload(
        localURL: URL,
        to remotePath: String,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureConnected()
        let clean = normalizeSFTPPath(remotePath)

        // Ensure parent folders exist
        let parent = (clean as NSString).deletingLastPathComponent
        if !parent.isEmpty && parent != "/" {
            var cur = ""
            for seg in parent.split(separator: "/").map(String.init) where !seg.isEmpty {
                cur += "/\(seg)"
                try? await createFolder(path: cur)
            }
        }

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalSize = max(Int64(1), (attrs[.size] as? NSNumber)?.int64Value ?? 1)
        let inHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? inHandle.close() }

        // SSH_FXF_WRITE (0x02) | SSH_FXF_CREAT (0x08) | SSH_FXF_TRUNC (0x10)
        let handle = try await openFile(path: clean, flags: 0x0000_001A)
        do {
            var offset: UInt64 = 0
            let chunkLen = 28_672 // Safely inside 32 KB SSH channel max packet
            while true {
                try Task.checkCancellation()
                let chunk: Data = try autoreleasepool {
                    try inHandle.read(upToCount: chunkLen) ?? Data()
                }
                if chunk.isEmpty { break }

                let reqID = allocateRequestID()
                var w = SSHWriter()
                w.writeUInt32(reqID)
                w.writeBytes(handle)
                w.writeUInt64(offset)
                w.writeBytes(chunk)
                try await sendSFTPPacket(type: Self.fxpWrite, payload: w.data)

                let resp = try await receiveSFTPPacket(expectID: reqID)
                try assertSFTPOK(resp, fallbackPath: clean)
                offset += UInt64(chunk.count)
                onProgress?(min(0.99, Double(offset) / Double(totalSize)))
            }
            try? await closeHandle(handle)
            onProgress?(1.0)
        } catch {
            try? await closeHandle(handle)
            throw error
        }
    }

    func createFolder(path: String) async throws {
        try await ensureConnected()
        let clean = normalizeSFTPPath(path)
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(clean)
        w.writeUInt32(0) // empty ATTRS
        try await sendSFTPPacket(type: Self.fxpMkdir, payload: w.data)
        let resp = try await receiveSFTPPacket(expectID: reqID)
        try assertSFTPOK(resp, fallbackPath: clean)
    }

    func delete(path: String, isDirectory: Bool) async throws {
        try await ensureConnected()
        let clean = normalizeSFTPPath(path)
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(clean)
        try await sendSFTPPacket(type: isDirectory ? Self.fxpRmdir : Self.fxpRemove, payload: w.data)
        let resp = try await receiveSFTPPacket(expectID: reqID)
        try assertSFTPOK(resp, fallbackPath: clean)
    }

    func rename(from oldPath: String, to newPath: String) async throws {
        try await ensureConnected()
        let src = normalizeSFTPPath(oldPath)
        let dst = normalizeSFTPPath(newPath)
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(src)
        w.writeString(dst)
        try await sendSFTPPacket(type: Self.fxpRename, payload: w.data)
        let resp = try await receiveSFTPPacket(expectID: reqID)
        try assertSFTPOK(resp, fallbackPath: src)
    }

    // MARK: - SSH-2 Handshake, KEX, Auth & Subsystem Setup

    private func ensureConnected() async throws {
        if isReady, channel != nil { return }
        disconnect()

        let conn = try await NWAsyncChannel.connect(host: config.host, port: config.port, useTLS: false)
        self.channel = conn

        do {
            // 1. Version string exchange
            try await conn.write(Data("\(Self.clientVersionString)\r\n".utf8))
            var serverVersion: String?
            for _ in 0..<32 {
                let line = try await conn.readLine(maxBytes: 1024)
                if line.hasPrefix("SSH-") {
                    serverVersion = line
                    break
                }
            }
            guard let serverVersion, serverVersion.hasPrefix("SSH-2.0-") || serverVersion.hasPrefix("SSH-1.99-") else {
                throw RemoteProtocolError.protocolViolation("Máy chủ không hỗ trợ giao thức SSH-2.0.")
            }

            // 2. KEXINIT exchange
            let clientKexInitPayload = buildClientKexInit()
            try await sendSSHPacket(clientKexInitPayload)
            let serverKexInitPayload = try await receiveSSHPacket()
            guard serverKexInitPayload.first == Self.sshMsgKexInit else {
                throw RemoteProtocolError.protocolViolation("Không nhận được SSH_MSG_KEXINIT từ máy chủ.")
            }

            let negotiated = try negotiateAlgorithms(serverKexInit: serverKexInitPayload)

            // 3. Key Exchange (Curve25519 or ECDH P-256)
            let (sharedSecretK, exchangeHashH) = try await performECDHKeyExchange(
                kexAlgo: negotiated.kex,
                hostKeyAlgo: negotiated.hostKey,
                clientVersion: Self.clientVersionString,
                serverVersion: serverVersion,
                clientKexInit: clientKexInitPayload,
                serverKexInit: serverKexInitPayload
            )
            self.sessionID = exchangeHashH

            // 4. NEWKEYS
            try await sendSSHPacket(Data([Self.sshMsgNewKeys]))
            let newKeysResp = try await receiveSSHPacket()
            guard newKeysResp.first == Self.sshMsgNewKeys else {
                throw RemoteProtocolError.protocolViolation("Trao đổi SSH_MSG_NEWKEYS thất bại.")
            }

            // 5. Activate derived transport ciphers
            try activateTransportKeys(
                sharedSecretK: sharedSecretK,
                exchangeHashH: exchangeHashH,
                c2sCipher: negotiated.encC2S,
                s2cCipher: negotiated.encS2C,
                c2sMAC: negotiated.macC2S,
                s2cMAC: negotiated.macS2C
            )

            // 6. Request ssh-userauth service & authenticate
            try await authenticateUser()

            // 7. Open session channel & launch SFTP v3 subsystem
            try await openSFTPSubsystem()
            isReady = true
        } catch {
            disconnect()
            throw error
        }
    }

    private struct NegotiatedAlgorithms {
        var kex: String
        var hostKey: String
        var encC2S: String
        var encS2C: String
        var macC2S: String
        var macS2C: String
    }

    private static let supportedKex = ["curve25519-sha256", "curve25519-sha256@libssh.org", "ecdh-sha2-nistp256"]
    private static let supportedHostKeys = ["ssh-ed25519", "ecdsa-sha2-nistp256", "rsa-sha2-256", "rsa-sha2-512", "ssh-rsa"]
    private static let supportedCiphers = ["aes256-ctr", "aes128-ctr", "chacha20-poly1305@openssh.com"]
    private static let supportedMACs = ["hmac-sha2-256", "hmac-sha2-512", "hmac-sha1"]

    private func buildClientKexInit() -> Data {
        var w = SSHWriter()
        w.writeByte(Self.sshMsgKexInit)
        var cookie = [UInt8](repeating: 0, count: 16)
        _ = SecRandomCopyBytes(kSecRandomDefault, 16, &cookie)
        w.data.append(contentsOf: cookie)
        w.writeString(Self.supportedKex.joined(separator: ","))
        w.writeString(Self.supportedHostKeys.joined(separator: ","))
        w.writeString(Self.supportedCiphers.joined(separator: ","))
        w.writeString(Self.supportedCiphers.joined(separator: ","))
        w.writeString(Self.supportedMACs.joined(separator: ","))
        w.writeString(Self.supportedMACs.joined(separator: ","))
        w.writeString("none")
        w.writeString("none")
        w.writeString("")
        w.writeString("")
        w.writeBool(false)
        w.writeUInt32(0)
        return w.data
    }

    private func negotiateAlgorithms(serverKexInit: Data) throws -> NegotiatedAlgorithms {
        var r = SSHReader(data: serverKexInit)
        _ = try r.readByte() // msg 20
        _ = try r.readRaw(16) // cookie
        let sKex = try r.readNameList()
        let sHostKey = try r.readNameList()
        let sEncC2S = try r.readNameList()
        let sEncS2C = try r.readNameList()
        let sMacC2S = try r.readNameList()
        let sMacS2C = try r.readNameList()
        let sCompC2S = try r.readNameList()
        let sCompS2C = try r.readNameList()

        func pick(_ client: [String], _ server: [String]) -> String? {
            let serverSet = Set(server)
            return client.first { serverSet.contains($0) }
        }

        guard let kex = pick(Self.supportedKex, sKex) else {
            throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP không hỗ trợ trao đổi khoá Curve25519 hoặc ECDH P-256 (chỉ có: \(sKex.prefix(4).joined(separator: ", "))).")
        }
        guard let hostKey = pick(Self.supportedHostKeys, sHostKey) else {
            throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP dùng loại khoá host không hỗ trợ (\(sHostKey.prefix(4).joined(separator: ", "))).")
        }
        guard let encC2S = pick(Self.supportedCiphers, sEncC2S),
              let encS2C = pick(Self.supportedCiphers, sEncS2C) else {
            throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP yêu cầu bộ mã hoá cũ không được hỗ trợ (hãy bật aes256-ctr hoặc chacha20-poly1305@openssh.com).")
        }
        let macC2S = encC2S == "chacha20-poly1305@openssh.com" ? "none" : (pick(Self.supportedMACs, sMacC2S) ?? "")
        let macS2C = encS2C == "chacha20-poly1305@openssh.com" ? "none" : (pick(Self.supportedMACs, sMacS2C) ?? "")
        if (encC2S != "chacha20-poly1305@openssh.com" && macC2S.isEmpty) || (encS2C != "chacha20-poly1305@openssh.com" && macS2C.isEmpty) {
            throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP không hỗ trợ HMAC-SHA2 hoặc HMAC-SHA1.")
        }
        guard sCompC2S.contains("none") && sCompS2C.contains("none") else {
            throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP bắt buộc nén luồng SSH chưa được hỗ trợ.")
        }

        return NegotiatedAlgorithms(kex: kex, hostKey: hostKey, encC2S: encC2S, encS2C: encS2C, macC2S: macC2S, macS2C: macS2C)
    }

    private func performECDHKeyExchange(
        kexAlgo: String,
        hostKeyAlgo: String,
        clientVersion: String,
        serverVersion: String,
        clientKexInit: Data,
        serverKexInit: Data
    ) async throws -> (sharedSecretK: Data, exchangeHashH: Data) {
        let clientPublicBytes: Data
        let sharedSecret: Data
        let serverHostKeyBlob: Data
        let serverPublicBytes: Data
        let signatureBlob: Data

        if kexAlgo == "ecdh-sha2-nistp256" {
            let priv = P256.KeyAgreement.PrivateKey()
            clientPublicBytes = priv.publicKey.x963Representation
            var w = SSHWriter()
            w.writeByte(Self.sshMsgKexECDHInit)
            w.writeBytes(clientPublicBytes)
            try await sendSSHPacket(w.data)

            let reply = try await receiveSSHPacket()
            guard reply.first == Self.sshMsgKexECDHReply else {
                throw RemoteProtocolError.protocolViolation("Không nhận được SSH_MSG_KEX_ECDH_REPLY.")
            }
            var r = SSHReader(data: reply)
            _ = try r.readByte()
            serverHostKeyBlob = try r.readBytes()
            serverPublicBytes = try r.readBytes(maxLength: 256)
            signatureBlob = try r.readBytes()

            let peerPub = try P256.KeyAgreement.PublicKey(x963Representation: serverPublicBytes)
            let ss = try priv.sharedSecretFromKeyAgreement(with: peerPub)
            sharedSecret = ss.withUnsafeBytes { Data($0) }
        } else {
            let priv = Curve25519.KeyAgreement.PrivateKey()
            clientPublicBytes = priv.publicKey.rawRepresentation
            var w = SSHWriter()
            w.writeByte(Self.sshMsgKexECDHInit)
            w.writeBytes(clientPublicBytes)
            try await sendSSHPacket(w.data)

            let reply = try await receiveSSHPacket()
            guard reply.first == Self.sshMsgKexECDHReply else {
                throw RemoteProtocolError.protocolViolation("Không nhận được SSH_MSG_KEX_ECDH_REPLY.")
            }
            var r = SSHReader(data: reply)
            _ = try r.readByte()
            serverHostKeyBlob = try r.readBytes()
            serverPublicBytes = try r.readBytes(maxLength: 256)
            signatureBlob = try r.readBytes()

            let peerPub = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: serverPublicBytes)
            let ss = try priv.sharedSecretFromKeyAgreement(with: peerPub)
            sharedSecret = ss.withUnsafeBytes { Data($0) }
        }

        // Compute exchange hash H = SHA256(V_C || V_S || I_C || I_S || K_S || Q_C || Q_S || K)
        var hw = SSHWriter()
        hw.writeString(clientVersion)
        hw.writeString(serverVersion)
        hw.writeBytes(clientKexInit)
        hw.writeBytes(serverKexInit)
        hw.writeBytes(serverHostKeyBlob)
        hw.writeBytes(clientPublicBytes)
        hw.writeBytes(serverPublicBytes)
        hw.writeMPInt(sharedSecret)
        let exchangeHash = Data(SHA256.hash(data: hw.data))

        try verifyHostKeySignature(
            hostKeyAlgo: hostKeyAlgo,
            hostKeyBlob: serverHostKeyBlob,
            signatureBlob: signatureBlob,
            exchangeHash: exchangeHash
        )
        return (sharedSecret, exchangeHash)
    }

    private func verifyHostKeySignature(
        hostKeyAlgo: String,
        hostKeyBlob: Data,
        signatureBlob: Data,
        exchangeHash: Data
    ) throws {
        var kr = SSHReader(data: hostKeyBlob)
        let keyType = try kr.readString()
        var sr = SSHReader(data: signatureBlob)
        let sigAlgo = try sr.readString()
        let sigBytes = try sr.readBytes()

        switch keyType {
        case "ssh-ed25519":
            let pubRaw = try kr.readBytes(maxLength: 64)
            let pub = try Curve25519.Signing.PublicKey(rawRepresentation: pubRaw)
            guard pub.isValidSignature(sigBytes, for: exchangeHash) else {
                throw RemoteProtocolError.authenticationFailed("Chữ ký khoá host Ed25519 của máy chủ không hợp lệ.")
            }

        case "ecdsa-sha2-nistp256":
            _ = try kr.readString() // curve name "nistp256"
            let q = try kr.readBytes(maxLength: 128)
            let pub = try P256.Signing.PublicKey(x963Representation: q)
            var ecdsaReader = SSHReader(data: sigBytes)
            let rRaw = Self.fixedWidthBigEndian(try ecdsaReader.readBytes(maxLength: 64), width: 32)
            let sRaw = Self.fixedWidthBigEndian(try ecdsaReader.readBytes(maxLength: 64), width: 32)
            var combined = Data(capacity: 64)
            combined.append(rRaw)
            combined.append(sRaw)
            let sig = try P256.Signing.ECDSASignature(rawRepresentation: combined)
            guard pub.isValidSignature(sig, for: exchangeHash) else {
                throw RemoteProtocolError.authenticationFailed("Chữ ký khoá host ECDSA P-256 của máy chủ không hợp lệ.")
            }

        case "ssh-rsa":
            let eBytes = try kr.readBytes(maxLength: 64)
            let nBytes = try kr.readBytes(maxLength: 2048)
            let pkcs1DER = Self.encodeRSAPublicKeyPKCS1(modulus: nBytes, exponent: eBytes)
            let keyAttrs: [String: Any] = [
                kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                kSecAttrKeyClass as String: kSecAttrKeyClassPublic
            ]
            var cfErr: Unmanaged<CFError>?
            guard let secKey = SecKeyCreateWithData(pkcs1DER as CFData, keyAttrs as CFDictionary, &cfErr) else {
                throw RemoteProtocolError.unsupportedAlgorithm("Không đọc được khoá host RSA từ máy chủ.")
            }
            let secAlg: SecKeyAlgorithm
            switch sigAlgo {
            case "rsa-sha2-512": secAlg = .rsaSignatureMessagePKCS1v15SHA512
            case "rsa-sha2-256": secAlg = .rsaSignatureMessagePKCS1v15SHA256
            case "ssh-rsa": secAlg = .rsaSignatureMessagePKCS1v15SHA1
            default:
                throw RemoteProtocolError.unsupportedAlgorithm("Thuật toán chữ ký RSA \(sigAlgo) không được hỗ trợ.")
            }
            guard SecKeyVerifySignature(secKey, secAlg, exchangeHash as CFData, sigBytes as CFData, &cfErr) else {
                throw RemoteProtocolError.authenticationFailed("Chữ ký khoá host RSA (\(hostKeyAlgo)) không hợp lệ.")
            }

        default:
            throw RemoteProtocolError.unsupportedAlgorithm("Loại khoá máy chủ \(keyType) không được hỗ trợ; hãy dùng Ed25519/ECDSA/RSA-SHA2.")
        }
    }

    private func deriveSSHKey(sharedSecretK: Data, hashH: Data, letter: UInt8, length: Int) -> Data {
        var mpintK = SSHWriter()
        mpintK.writeMPInt(sharedSecretK)

        var seed = Data()
        seed.append(mpintK.data)
        seed.append(hashH)
        seed.append(letter)
        seed.append(sessionID)

        var output = Data(SHA256.hash(data: seed))
        while output.count < length {
            var next = Data()
            next.append(mpintK.data)
            next.append(hashH)
            next.append(output)
            output.append(contentsOf: SHA256.hash(data: next))
        }
        return Data(output.prefix(length))
    }

    private func activateTransportKeys(
        sharedSecretK: Data,
        exchangeHashH: Data,
        c2sCipher: String,
        s2cCipher: String,
        c2sMAC: String,
        s2cMAC: String
    ) throws {
        // Client -> Server
        if c2sCipher == "chacha20-poly1305@openssh.com" {
            let key64 = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "C"), length: 64)
            sendCipher = .chacha20Poly1305(try SSHChaCha20Poly1305Cipher(key64: key64))
        } else {
            let keyLen = c2sCipher == "aes256-ctr" ? 32 : 16
            let iv = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "A"), length: 16)
            let key = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "C"), length: keyLen)
            let macAlgo = MACAlgo(rawValue: c2sMAC) ?? .hmacSHA256
            let macKey = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "E"), length: macAlgo.keyLength)
            sendCipher = .aesCTR(cipher: try SSHAESCTRCipher(key: key, iv: iv), macAlgo: macAlgo, macKey: macKey)
        }

        // Server -> Client
        if s2cCipher == "chacha20-poly1305@openssh.com" {
            let key64 = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "D"), length: 64)
            recvCipher = .chacha20Poly1305(try SSHChaCha20Poly1305Cipher(key64: key64))
        } else {
            let keyLen = s2cCipher == "aes256-ctr" ? 32 : 16
            let iv = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "B"), length: 16)
            let key = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "D"), length: keyLen)
            let macAlgo = MACAlgo(rawValue: s2cMAC) ?? .hmacSHA256
            let macKey = deriveSSHKey(sharedSecretK: sharedSecretK, hashH: exchangeHashH, letter: UInt8(ascii: "F"), length: macAlgo.keyLength)
            recvCipher = .aesCTR(cipher: try SSHAESCTRCipher(key: key, iv: iv), macAlgo: macAlgo, macKey: macKey)
        }
    }

    private func authenticateUser() async throws {
        var req = SSHWriter()
        req.writeByte(Self.sshMsgServiceRequest)
        req.writeString("ssh-userauth")
        try await sendSSHPacket(req.data)
        let accept = try await receiveSSHPacket()
        guard accept.first == Self.sshMsgServiceAccept else {
            throw RemoteProtocolError.authenticationFailed("Máy chủ không chấp nhận dịch vụ ssh-userauth.")
        }

        // 1. Try Ed25519 private key authentication if configured
        if let rawKey = config.privateKeyPEMOrSeed?.trimmingCharacters(in: .whitespacesAndNewlines), !rawKey.isEmpty {
            let privKey = try Self.parseEd25519PrivateKey(from: rawKey)
            var pubBlob = SSHWriter()
            pubBlob.writeString("ssh-ed25519")
            pubBlob.writeBytes(privKey.publicKey.rawRepresentation)

            var toSign = SSHWriter()
            toSign.writeBytes(sessionID)
            toSign.writeByte(Self.sshMsgUserauthRequest)
            toSign.writeString(config.username)
            toSign.writeString("ssh-connection")
            toSign.writeString("publickey")
            toSign.writeBool(true)
            toSign.writeString("ssh-ed25519")
            toSign.writeBytes(pubBlob.data)

            let rawSig = try privKey.signature(for: toSign.data)
            var sigBlob = SSHWriter()
            sigBlob.writeString("ssh-ed25519")
            sigBlob.writeBytes(rawSig)

            var auth = SSHWriter()
            auth.writeByte(Self.sshMsgUserauthRequest)
            auth.writeString(config.username)
            auth.writeString("ssh-connection")
            auth.writeString("publickey")
            auth.writeBool(true)
            auth.writeString("ssh-ed25519")
            auth.writeBytes(pubBlob.data)
            auth.writeBytes(sigBlob.data)
            try await sendSSHPacket(auth.data)

            let resp = try await receiveSSHPacket()
            if resp.first == Self.sshMsgUserauthSuccess {
                return
            }
            if (config.password ?? "").isEmpty {
                throw RemoteProtocolError.authenticationFailed("Khoá Ed25519 bị máy chủ từ chối.")
            }
        }

        // 2. Password authentication (with automatic PAM keyboard-interactive fallback)
        guard let password = config.password, !password.isEmpty else {
            throw RemoteProtocolError.authenticationFailed("Thiếu mật khẩu hoặc khoá riêng Ed25519.")
        }

        var pw = SSHWriter()
        pw.writeByte(Self.sshMsgUserauthRequest)
        pw.writeString(config.username)
        pw.writeString("ssh-connection")
        pw.writeString("password")
        pw.writeBool(false)
        pw.writeString(password)
        try await sendSSHPacket(pw.data)

        let pwResp = try await receiveSSHPacket()
        if pwResp.first == Self.sshMsgUserauthSuccess {
            return
        }

        if pwResp.first == Self.sshMsgUserauthFailure {
            var fr = SSHReader(data: pwResp)
            _ = try fr.readByte()
            let methods = try fr.readNameList()
            if methods.contains("keyboard-interactive") {
                try await authenticateKeyboardInteractive(password: password)
                return
            }
        }
        throw RemoteProtocolError.authenticationFailed("Sai tài khoản hoặc mật khẩu SFTP.")
    }

    private func authenticateKeyboardInteractive(password: String) async throws {
        var req = SSHWriter()
        req.writeByte(Self.sshMsgUserauthRequest)
        req.writeString(config.username)
        req.writeString("ssh-connection")
        req.writeString("keyboard-interactive")
        req.writeString("")
        req.writeString("")
        try await sendSSHPacket(req.data)

        for _ in 0..<6 {
            let packet = try await receiveSSHPacket()
            guard let msgType = packet.first else { break }
            if msgType == Self.sshMsgUserauthSuccess {
                return
            }
            if msgType == Self.sshMsgUserauthInfoRequest {
                var r = SSHReader(data: packet)
                _ = try r.readByte()
                _ = try r.readString() // name
                _ = try r.readString() // instruction
                _ = try r.readString() // language
                let numPrompts = Int(try r.readUInt32())
                var resp = SSHWriter()
                resp.writeByte(Self.sshMsgUserauthInfoResponse)
                resp.writeUInt32(UInt32(numPrompts))
                for _ in 0..<numPrompts {
                    resp.writeString(password)
                }
                try await sendSSHPacket(resp.data)
            } else {
                break
            }
        }
        throw RemoteProtocolError.authenticationFailed("Xác thực keyboard-interactive SFTP thất bại.")
    }

    private func openSFTPSubsystem() async throws {
        localWindowRemaining = 2 * 1024 * 1024
        var openW = SSHWriter()
        openW.writeByte(Self.sshMsgChannelOpen)
        openW.writeString("session")
        openW.writeUInt32(0) // sender channel
        openW.writeUInt32(localWindowRemaining)
        openW.writeUInt32(32_768)
        try await sendSSHPacket(openW.data)

        let conf = try await receiveSSHPacket()
        guard conf.first == Self.sshMsgChannelOpenConfirmation else {
            throw RemoteProtocolError.protocolViolation("Không mở được kênh phiên SSH (channel open).")
        }
        var cr = SSHReader(data: conf)
        _ = try cr.readByte()
        _ = try cr.readUInt32() // recipient
        remoteChannelID = try cr.readUInt32()
        remoteWindowRemaining = try cr.readUInt32()
        remoteMaxPacketSize = max(1024, min(try cr.readUInt32(), 32_768))

        var subW = SSHWriter()
        subW.writeByte(Self.sshMsgChannelRequest)
        subW.writeUInt32(remoteChannelID)
        subW.writeString("subsystem")
        subW.writeBool(true)
        subW.writeString("sftp")
        try await sendSSHPacket(subW.data)

        while true {
            let reply = try await receiveSSHPacket()
            guard let t = reply.first else {
                throw RemoteProtocolError.protocolViolation("Kênh SSH đóng khi khởi động SFTP.")
            }
            if t == Self.sshMsgChannelSuccess {
                break
            }
            if t == Self.sshMsgChannelFailure {
                throw RemoteProtocolError.unsupportedAlgorithm("Máy chủ SSH chưa bật hệ thống con SFTP (subsystem sftp).")
            }
            if t == Self.sshMsgChannelWindowAdjust {
                var wr = SSHReader(data: reply)
                _ = try wr.readByte()
                _ = try wr.readUInt32()
                remoteWindowRemaining &+= try wr.readUInt32()
            }
        }

        // Send SSH_FXP_INIT version 3
        var initW = SSHWriter()
        initW.writeUInt32(3)
        try await sendSFTPPacket(type: Self.fxpInit, payload: initW.data)
        let ver = try await receiveRawSFTPPacket()
        guard ver.type == Self.fxpVersion else {
            throw RemoteProtocolError.protocolViolation("Không nhận được phản hồi phiên bản SFTP v3.")
        }
    }

    // MARK: - SSH Packet Framing (Encrypt + MAC / AEAD)

    private func sendSSHPacket(_ payload: Data) async throws {
        guard let channel else {
            throw RemoteProtocolError.connectionFailed("Kênh SSH chưa sẵn sàng.")
        }
        let seq = clientSeq
        clientSeq &+= 1

        switch sendCipher {
        case .none:
            let blockSize = 8
            var padLen = blockSize - ((5 + payload.count) % blockSize)
            if padLen < 4 { padLen += blockSize }
            let packetLen = UInt32(1 + payload.count + padLen)
            var frame = SSHWriter()
            frame.writeUInt32(packetLen)
            frame.writeByte(UInt8(padLen))
            frame.data.append(payload)
            frame.data.append(contentsOf: Self.randomPadding(count: padLen))
            try await channel.write(frame.data)

        case .aesCTR(let cipher, let macAlgo, let macKey):
            let blockSize = 16
            var padLen = blockSize - ((5 + payload.count) % blockSize)
            if padLen < 4 { padLen += blockSize }
            let packetLen = UInt32(1 + payload.count + padLen)
            var plain = SSHWriter()
            plain.writeUInt32(packetLen)
            plain.writeByte(UInt8(padLen))
            plain.data.append(payload)
            plain.data.append(contentsOf: Self.randomPadding(count: padLen))

            let mac = Self.computeHMAC(algo: macAlgo, key: macKey, seq: seq, plainPacket: plain.data)
            let encrypted = try cipher.process(plain.data)
            var wire = Data(capacity: encrypted.count + mac.count)
            wire.append(encrypted)
            wire.append(mac)
            try await channel.write(wire)

        case .chacha20Poly1305(let aead):
            let blockSize = 8
            // In OpenSSH chacha20-poly1305, 4-byte length is NOT part of padding alignment
            var padLen = blockSize - ((1 + payload.count) % blockSize)
            if padLen < 4 { padLen += blockSize }
            let packetLen = UInt32(1 + payload.count + padLen)
            var lenBE = Data(capacity: 4)
            var be = packetLen.bigEndian
            Swift.withUnsafeBytes(of: &be) { lenBE.append(contentsOf: $0) }

            var body = Data(capacity: Int(packetLen))
            body.append(UInt8(padLen))
            body.append(payload)
            body.append(contentsOf: Self.randomPadding(count: padLen))

            let sealed = aead.seal(packetLengthBE: lenBE, payloadWithPadding: body, seq: seq)
            var wire = Data(capacity: 4 + sealed.encPayload.count + 16)
            wire.append(sealed.encLength)
            wire.append(sealed.encPayload)
            wire.append(sealed.tag)
            try await channel.write(wire)
        }
    }

    private func receiveSSHPacket() async throws -> Data {
        while true {
            let payload = try await receiveSingleSSHPacket()
            guard let msg = payload.first else {
                throw RemoteProtocolError.protocolViolation("Gói SSH rỗng.")
            }
            // Transparently skip advisory SSH messages
            if msg == Self.sshMsgIgnore || msg == Self.sshMsgDebug || msg == Self.sshMsgExtInfo || msg == Self.sshMsgUserauthBanner {
                continue
            }
            if msg == Self.sshMsgGlobalRequest {
                // If want_reply is true, send SSH_MSG_REQUEST_FAILURE (82)
                var gr = SSHReader(data: payload)
                _ = try? gr.readByte()
                _ = try? gr.readString()
                if (try? gr.readBool()) == true {
                    try? await sendSSHPacket(Data([82]))
                }
                continue
            }
            if msg == Self.sshMsgDisconnect {
                var dr = SSHReader(data: payload)
                _ = try? dr.readByte()
                let code = (try? dr.readUInt32()) ?? 0
                let desc = (try? dr.readString()) ?? "Máy chủ ngắt kết nối SSH."
                throw RemoteProtocolError.remoteRejected(Int(code), desc)
            }
            return payload
        }
    }

    private func receiveSingleSSHPacket() async throws -> Data {
        guard let channel else {
            throw RemoteProtocolError.connectionFailed("Kênh SSH chưa mở.")
        }
        let seq = serverSeq
        serverSeq &+= 1
        let maxPacketBytes = 512 * 1024

        switch recvCipher {
        case .none:
            let lenData = try await channel.readExact(4)
            var lr = SSHReader(data: lenData)
            let packetLen = Int(try lr.readUInt32())
            guard packetLen >= 2, packetLen <= maxPacketBytes else {
                throw RemoteProtocolError.protocolViolation("Độ dài gói SSH không hợp lệ (\(packetLen)).")
            }
            let body = try await channel.readExact(packetLen)
            let padLen = Int(body[body.startIndex])
            let payloadLen = packetLen - 1 - padLen
            guard payloadLen >= 1 else {
                throw RemoteProtocolError.protocolViolation("Padding gói SSH không hợp lệ.")
            }
            return Data(body[(body.startIndex + 1)..<(body.startIndex + 1 + payloadLen)])

        case .aesCTR(let cipher, let macAlgo, let macKey):
            let firstBlockEnc = try await channel.readExact(16)
            let firstBlock = try cipher.process(firstBlockEnc)
            var lr = SSHReader(data: firstBlock)
            let packetLen = Int(try lr.readUInt32())
            guard packetLen >= 12, packetLen <= maxPacketBytes else {
                throw RemoteProtocolError.protocolViolation("Độ dài gói SSH mã hoá không hợp lệ (\(packetLen)).")
            }
            let remainingBodyBytes = (4 + packetLen) - 16
            let restEnc = remainingBodyBytes > 0 ? try await channel.readExact(remainingBodyBytes) : Data()
            let restPlain = remainingBodyBytes > 0 ? try cipher.process(restEnc) : Data()
            let recvMAC = try await channel.readExact(macAlgo.keyLength)

            var fullPlain = Data(capacity: 4 + packetLen)
            fullPlain.append(firstBlock)
            fullPlain.append(restPlain)

            let expectedMAC = Self.computeHMAC(algo: macAlgo, key: macKey, seq: seq, plainPacket: fullPlain)
            guard SSHChaCha20Poly1305Cipher.constantTimeEqual(expectedMAC, recvMAC) else {
                throw RemoteProtocolError.protocolViolation("Kiểm tra HMAC gói SSH thất bại.")
            }

            let padLen = Int(fullPlain[fullPlain.startIndex + 4])
            let payloadLen = packetLen - 1 - padLen
            guard payloadLen >= 1 else {
                throw RemoteProtocolError.protocolViolation("Padding gói SSH mã hoá không hợp lệ.")
            }
            return Data(fullPlain[(fullPlain.startIndex + 5)..<(fullPlain.startIndex + 5 + payloadLen)])

        case .chacha20Poly1305(let aead):
            let encLen = try await channel.readExact(4)
            let decLen = aead.cryptLength(encLen, seq: seq)
            var lr = SSHReader(data: decLen)
            let packetLen = Int(try lr.readUInt32())
            guard packetLen >= 2, packetLen <= maxPacketBytes else {
                throw RemoteProtocolError.protocolViolation("Độ dài gói ChaCha20 SSH không hợp lệ (\(packetLen)).")
            }
            let encBody = try await channel.readExact(packetLen)
            let tag = try await channel.readExact(16)
            let plainBody = try aead.open(encLength: encLen, encPayload: encBody, tag: tag, seq: seq)
            let padLen = Int(plainBody[plainBody.startIndex])
            let payloadLen = packetLen - 1 - padLen
            guard payloadLen >= 1 else {
                throw RemoteProtocolError.protocolViolation("Padding gói ChaCha20 SSH không hợp lệ.")
            }
            return Data(plainBody[(plainBody.startIndex + 1)..<(plainBody.startIndex + 1 + payloadLen)])
        }
    }

    // MARK: - SFTP Packet Layer Over SSH Channel Data

    private func sendSFTPPacket(type: UInt8, payload: Data) async throws {
        var frame = SSHWriter()
        frame.writeUInt32(UInt32(1 + payload.count))
        frame.writeByte(type)
        frame.data.append(payload)

        var offset = 0
        while offset < frame.data.count {
            while remoteWindowRemaining == 0 {
                try await pumpChannelPacket()
            }
            let maxSend = Int(min(UInt32(frame.data.count - offset), min(remoteWindowRemaining, remoteMaxPacketSize)))
            let slice = Data(frame.data[(frame.data.startIndex + offset)..<(frame.data.startIndex + offset + maxSend)])
            var cw = SSHWriter()
            cw.writeByte(Self.sshMsgChannelData)
            cw.writeUInt32(remoteChannelID)
            cw.writeBytes(slice)
            try await sendSSHPacket(cw.data)
            remoteWindowRemaining -= UInt32(maxSend)
            offset += maxSend
        }
    }

    private func receiveRawSFTPPacket() async throws -> (type: UInt8, payload: Data) {
        while sftpRecvBuffer.count < 4 {
            try await pumpChannelPacket()
        }
        var lr = SSHReader(data: Data(sftpRecvBuffer.prefix(4)))
        let packetLen = Int(try lr.readUInt32())
        guard packetLen >= 1, packetLen <= 2 * 1024 * 1024 else {
            throw RemoteProtocolError.protocolViolation("Độ dài gói SFTP không hợp lệ (\(packetLen)).")
        }
        while sftpRecvBuffer.count < 4 + packetLen {
            try await pumpChannelPacket()
        }
        let body = Data(sftpRecvBuffer[(sftpRecvBuffer.startIndex + 4)..<(sftpRecvBuffer.startIndex + 4 + packetLen)])
        sftpRecvBuffer.removeFirst(4 + packetLen)
        let fxpType = body[body.startIndex]
        let payload = Data(body.dropFirst())
        return (fxpType, payload)
    }

    private func receiveSFTPPacket(expectID: UInt32) async throws -> (type: UInt8, payload: Data) {
        for _ in 0..<64 {
            let pkt = try await receiveRawSFTPPacket()
            guard pkt.payload.count >= 4 else { continue }
            var r = SSHReader(data: pkt.payload)
            let reqID = try r.readUInt32()
            if reqID == expectID {
                return pkt
            }
        }
        throw RemoteProtocolError.protocolViolation("Không nhận được phản hồi SFTP khớp mã yêu cầu.")
    }

    private func pumpChannelPacket() async throws {
        let pkt = try await receiveSSHPacket()
        guard let msg = pkt.first else { return }
        switch msg {
        case Self.sshMsgChannelData:
            var r = SSHReader(data: pkt)
            _ = try r.readByte()
            _ = try r.readUInt32() // recipient
            let chunk = try r.readBytes(maxLength: 512 * 1024)
            sftpRecvBuffer.append(chunk)
            if localWindowRemaining > UInt32(chunk.count) {
                localWindowRemaining -= UInt32(chunk.count)
            } else {
                localWindowRemaining = 0
            }
            if localWindowRemaining < 1 * 1024 * 1024 {
                let add: UInt32 = 1 * 1024 * 1024
                localWindowRemaining &+= add
                var aw = SSHWriter()
                aw.writeByte(Self.sshMsgChannelWindowAdjust)
                aw.writeUInt32(remoteChannelID)
                aw.writeUInt32(add)
                try await sendSSHPacket(aw.data)
            }

        case Self.sshMsgChannelWindowAdjust:
            var r = SSHReader(data: pkt)
            _ = try r.readByte()
            _ = try r.readUInt32()
            remoteWindowRemaining &+= try r.readUInt32()

        case Self.sshMsgChannelExtendedData:
            break

        case Self.sshMsgChannelEOF, Self.sshMsgChannelClose:
            throw RemoteProtocolError.connectionFailed("Kênh SFTP đã bị máy chủ đóng.")

        default:
            break
        }
    }

    // MARK: - SFTP Helper Commands

    private func allocateRequestID() -> UInt32 {
        let id = nextSFTPRequestID
        nextSFTPRequestID &+= 1
        if nextSFTPRequestID == 0 { nextSFTPRequestID = 1 }
        return id
    }

    private func realpath(_ path: String) async throws -> String {
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(path)
        try await sendSFTPPacket(type: Self.fxpRealpath, payload: w.data)
        let resp = try await receiveSFTPPacket(expectID: reqID)
        guard resp.type == Self.fxpName else {
            throw parseSFTPStatusError(resp.payload, fallbackPath: path)
        }
        var r = SSHReader(data: resp.payload)
        _ = try r.readUInt32()
        let count = try r.readUInt32()
        guard count >= 1 else { return "/" }
        return try r.readString()
    }

    private func openFile(path: String, flags: UInt32) async throws -> Data {
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeString(path)
        w.writeUInt32(flags)
        w.writeUInt32(0) // empty ATTRS
        try await sendSFTPPacket(type: Self.fxpOpen, payload: w.data)
        let resp = try await receiveSFTPPacket(expectID: reqID)
        guard resp.type == Self.fxpHandle else {
            throw parseSFTPStatusError(resp.payload, fallbackPath: path)
        }
        var r = SSHReader(data: resp.payload)
        _ = try r.readUInt32()
        return try r.readBytes(maxLength: 256)
    }

    private func closeHandle(_ handle: Data) async throws {
        guard isReady, channel != nil else { return }
        let reqID = allocateRequestID()
        var w = SSHWriter()
        w.writeUInt32(reqID)
        w.writeBytes(handle)
        try await sendSFTPPacket(type: Self.fxpClose, payload: w.data)
        _ = try? await receiveSFTPPacket(expectID: reqID)
    }

    private func parseSFTPAttrs(_ r: inout SSHReader) throws -> SFTPFileAttributes {
        let flags = try r.readUInt32()
        var size: UInt64 = 0
        var perms: UInt32 = 0
        var modified: Date?

        if (flags & 0x0000_0001) != 0 { // SIZE
            size = try r.readUInt64()
        }
        if (flags & 0x0000_0002) != 0 { // UIDGID
            _ = try r.readUInt32()
            _ = try r.readUInt32()
        }
        if (flags & 0x0000_0004) != 0 { // PERMISSIONS
            perms = try r.readUInt32()
        }
        if (flags & 0x0000_0008) != 0 { // ACMODTIME
            _ = try r.readUInt32() // atime
            let mtime = try r.readUInt32()
            modified = Date(timeIntervalSince1970: TimeInterval(mtime))
        }
        if (flags & 0x8000_0000) != 0 { // EXTENDED
            let extCount = Int(try r.readUInt32())
            for _ in 0..<min(extCount, 64) {
                _ = try r.readString()
                _ = try r.readBytes(maxLength: 65_536)
            }
        }
        let isDir = (perms & 0o170000) == 0o040000
        return SFTPFileAttributes(size: size, isDirectory: isDir, permissions: perms, modifiedAt: modified)
    }

    private func assertSFTPOK(_ resp: (type: UInt8, payload: Data), fallbackPath: String) throws {
        guard resp.type == Self.fxpStatus else { return }
        var r = SSHReader(data: resp.payload)
        _ = try r.readUInt32()
        let code = try r.readUInt32()
        if code == 0 { return }
        throw parseSFTPStatusError(resp.payload, fallbackPath: fallbackPath)
    }

    private func parseSFTPStatusError(_ payload: Data, fallbackPath: String) -> Error {
        var r = SSHReader(data: payload)
        _ = try? r.readUInt32()
        let code = (try? r.readUInt32()) ?? 4
        let msg = (try? r.readString()) ?? ""
        switch code {
        case 2: return RemoteProtocolError.fileNotFound(fallbackPath)
        case 3: return RemoteProtocolError.permissionDenied(fallbackPath)
        case 8: return RemoteProtocolError.unsupportedAlgorithm("Máy chủ SFTP không hỗ trợ thao tác này (\(msg)).")
        default: return RemoteProtocolError.remoteRejected(Int(code), msg.isEmpty ? "SFTP lỗi mã \(code)" : msg)
        }
    }

    private func normalizeSFTPPath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "/" }
        let parts = trimmed.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        return "/" + parts.joined(separator: "/")
    }

    // MARK: - Static Crypto Utilities (HMAC, Padding, OpenSSH Ed25519 Key Parser, RSA ASN.1)

    private static func randomPadding(count: Int) -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: count)
        _ = SecRandomCopyBytes(kSecRandomDefault, count, &bytes)
        return bytes
    }

    private static func computeHMAC(algo: MACAlgo, key: Data, seq: UInt32, plainPacket: Data) -> Data {
        var input = Data(capacity: 4 + plainPacket.count)
        var be = seq.bigEndian
        Swift.withUnsafeBytes(of: &be) { input.append(contentsOf: $0) }
        input.append(plainPacket)

        let symKey = SymmetricKey(data: key)
        switch algo {
        case .hmacSHA256:
            return Data(HMAC<SHA256>.authenticationCode(for: input, using: symKey))
        case .hmacSHA512:
            return Data(HMAC<SHA512>.authenticationCode(for: input, using: symKey))
        case .hmacSHA1:
            return Data(HMAC<Insecure.SHA1>.authenticationCode(for: input, using: symKey))
        }
    }

    private static func fixedWidthBigEndian(_ raw: Data, width: Int) -> Data {
        var trimmed = raw
        while trimmed.count > width && trimmed.first == 0 {
            trimmed.removeFirst()
        }
        if trimmed.count == width { return trimmed }
        if trimmed.count > width { return Data(trimmed.suffix(width)) }
        var padded = Data(count: width - trimmed.count)
        padded.append(trimmed)
        return padded
    }

    private static func encodeRSAPublicKeyPKCS1(modulus: Data, exponent: Data) -> Data {
        func derInteger(_ raw: Data) -> Data {
            var v = raw
            while v.count > 1 && v.first == 0 { v.removeFirst() }
            if let first = v.first, (first & 0x80) != 0 {
                v.insert(0x00, at: 0)
            }
            var out = Data([0x02])
            out.append(derLength(v.count))
            out.append(v)
            return out
        }

        func derLength(_ count: Int) -> Data {
            if count < 0x80 {
                return Data([UInt8(count)])
            }
            var lenBytes: [UInt8] = []
            var rem = count
            while rem > 0 {
                lenBytes.insert(UInt8(rem & 0xFF), at: 0)
                rem >>= 8
            }
            var out = Data([0x80 | UInt8(lenBytes.count)])
            out.append(contentsOf: lenBytes)
            return out
        }

        var seqBody = Data()
        seqBody.append(derInteger(modulus))
        seqBody.append(derInteger(exponent))
        var seq = Data([0x30])
        seq.append(derLength(seqBody.count))
        seq.append(seqBody)
        return seq
    }

    /// Parses either an OpenSSH Ed25519 PEM (`-----BEGIN OPENSSH PRIVATE KEY-----`) or raw 32-byte base64 Ed25519 seed.
    private static func parseEd25519PrivateKey(from rawText: String) throws -> Curve25519.Signing.PrivateKey {
        let stripped = rawText
            .components(separatedBy: .newlines)
            .filter { !$0.hasPrefix("-----") }
            .joined()
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard let decoded = Data(base64Encoded: stripped) else {
            throw RemoteProtocolError.authenticationFailed("Khoá riêng SSH không đúng định dạng Base64 / OpenSSH PEM.")
        }
        if decoded.count == 32 {
            return try Curve25519.Signing.PrivateKey(rawRepresentation: decoded)
        }

        let magic = Data("openssh-key-v1\0".utf8)
        guard decoded.starts(with: magic) else {
            throw RemoteProtocolError.unsupportedAlgorithm("Chỉ hỗ trợ khoá riêng OpenSSH Ed25519 (không hỗ trợ khoá RSA PEM cũ); hãy tạo khoá bằng `ssh-keygen -t ed25519` hoặc đăng nhập mật khẩu.")
        }

        var r = SSHReader(data: Data(decoded.dropFirst(magic.count)))
        let cipherName = try r.readString()
        _ = try r.readString() // kdfname
        _ = try r.readBytes()  // kdfoptions
        let numKeys = try r.readUInt32()
        guard numKeys >= 1 else {
            throw RemoteProtocolError.authenticationFailed("Tệp khoá OpenSSH không chứa khoá nào.")
        }
        guard cipherName == "none" else {
            throw RemoteProtocolError.unsupportedAlgorithm("Khoá OpenSSH có mã hoá passphrase (\(cipherName)) chưa hỗ trợ trực tiếp; hãy bỏ passphrase hoặc dùng mật khẩu.")
        }
        _ = try r.readBytes() // public key section
        let privBlock = try r.readBytes()

        var pr = SSHReader(data: privBlock)
        let check1 = try pr.readUInt32()
        let check2 = try pr.readUInt32()
        guard check1 == check2 else {
            throw RemoteProtocolError.authenticationFailed("Dữ liệu khoá riêng OpenSSH không hợp lệ.")
        }
        let keyType = try pr.readString()
        guard keyType == "ssh-ed25519" else {
            throw RemoteProtocolError.unsupportedAlgorithm("Khoá riêng loại \(keyType) chưa hỗ trợ; chỉ hỗ trợ ssh-ed25519.")
        }
        _ = try pr.readBytes(maxLength: 64) // pubkey 32B
        let priv64 = try pr.readBytes(maxLength: 128) // 32B seed + 32B pub
        guard priv64.count >= 32 else {
            throw RemoteProtocolError.authenticationFailed("Độ dài hạt giống Ed25519 không hợp lệ.")
        }
        return try Curve25519.Signing.PrivateKey(rawRepresentation: Data(priv64.prefix(32)))
    }
}

// MARK: - 3. Pure-Swift NFSv3 + MOUNTv3 Client Over SunRPC TCP (RFC 1813 & RFC 5531)

struct NFSConnectionConfig: Codable, Hashable, Sendable {
    var host: String
    var port: UInt16
    var mountPort: UInt16?
    var exportPath: String
    var uid: UInt32
    var gid: UInt32

    init(
        host: String,
        port: UInt16 = 2049,
        mountPort: UInt16? = nil,
        exportPath: String = "/",
        uid: UInt32 = 0,
        gid: UInt32 = 0
    ) {
        self.host = host.trimmingCharacters(in: .whitespacesAndNewlines)
        self.port = port
        self.mountPort = mountPort
        let clean = exportPath.trimmingCharacters(in: .whitespacesAndNewlines)
        self.exportPath = clean.isEmpty ? "/" : (clean.hasPrefix("/") ? clean : "/\(clean)")
        self.uid = uid
        self.gid = gid
    }

    init?(profile: LinkedStorageProfile, secret: LinkedStorageSecret?) {
        guard let raw = profile.endpointURL?.trimmingCharacters(in: .whitespacesAndNewlines),
              let url = URL(string: raw),
              let host = url.host, !host.isEmpty else {
            return nil
        }
        let port = url.port.flatMap { UInt16(exactly: $0) } ?? 2049
        let exportPath = !url.path.isEmpty && url.path != "/" ? url.path : profile.remoteBasePath
        let uid = UInt32(secret?.username ?? "") ?? 0
        let gid = UInt32(secret?.password ?? "") ?? 0
        self.init(host: host, port: port, mountPort: nil, exportPath: exportPath, uid: uid, gid: gid)
    }
}

struct NFSFileAttributes: Sendable, Equatable {
    var fileType: UInt32 // 1=REG, 2=DIR, 5=LNK
    var mode: UInt32
    var size: UInt64
    var modifiedAt: Date?

    var isDirectory: Bool { fileType == 2 }
}

private struct XDREncoder {
    var data = Data()

    mutating func writeUInt32(_ value: UInt32) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    mutating func writeUInt64(_ value: UInt64) {
        var be = value.bigEndian
        Swift.withUnsafeBytes(of: &be) { data.append(contentsOf: $0) }
    }

    mutating func writeBool(_ value: Bool) {
        writeUInt32(value ? 1 : 0)
    }

    mutating func writeOpaque(_ bytes: Data) {
        writeUInt32(UInt32(bytes.count))
        data.append(bytes)
        let pad = (4 - (bytes.count % 4)) % 4
        if pad > 0 { data.append(Data(count: pad)) }
    }

    mutating func writeFixedOpaque(_ bytes: Data) {
        data.append(bytes)
        let pad = (4 - (bytes.count % 4)) % 4
        if pad > 0 { data.append(Data(count: pad)) }
    }

    mutating func writeString(_ text: String) {
        writeOpaque(Data(text.utf8))
    }
}

private struct XDRDecoder {
    let data: Data
    private(set) var offset: Int = 0

    mutating func readUInt32() throws -> UInt32 {
        guard offset + 4 <= data.count else {
            throw RemoteProtocolError.protocolViolation("Dữ liệu XDR bị cắt ngắn khi đọc uint32.")
        }
        let b = data.startIndex + offset
        let val = (UInt32(data[b]) << 24)
            | (UInt32(data[b + 1]) << 16)
            | (UInt32(data[b + 2]) << 8)
            | UInt32(data[b + 3])
        offset += 4
        return val
    }

    mutating func readUInt64() throws -> UInt64 {
        let hi = UInt64(try readUInt32())
        let lo = UInt64(try readUInt32())
        return (hi << 32) | lo
    }

    mutating func readBool() throws -> Bool {
        try readUInt32() != 0
    }

    mutating func readFixedOpaque(_ length: Int) throws -> Data {
        let padded = length + ((4 - (length % 4)) % 4)
        guard length >= 0, offset + padded <= data.count else {
            throw RemoteProtocolError.protocolViolation("Dữ liệu XDR cố định vượt biên (\(length) byte).")
        }
        let start = data.startIndex + offset
        let slice = Data(data[start..<(start + length)])
        offset += padded
        return slice
    }

    mutating func readOpaque(maxLength: Int = 1024 * 1024) throws -> Data {
        let len = Int(try readUInt32())
        guard len >= 0, len <= maxLength else {
            throw RemoteProtocolError.protocolViolation("Độ dài dữ liệu XDR không hợp lệ (\(len) byte).")
        }
        return try readFixedOpaque(len)
    }

    mutating func readString(maxLength: Int = 65_536) throws -> String {
        let raw = try readOpaque(maxLength: maxLength)
        return String(data: raw, encoding: .utf8) ?? String(data: raw, encoding: .isoLatin1) ?? ""
    }
}

actor NFSClient {
    let config: NFSConnectionConfig

    private var nfsChannel: NWAsyncChannel?
    private var rootHandle: Data?
    private var resolvedNFSPort: UInt16?
    private var resolvedMountPort: UInt16?
    private var nextXID: UInt32 = UInt32.random(in: 1...0x7FFF_FFFF)

    // SunRPC Program Numbers
    private static let pmapProg: UInt32 = 100_000
    private static let nfsProg: UInt32 = 100_003
    private static let mountProg: UInt32 = 100_005

    init(config: NFSConnectionConfig) {
        self.config = config
    }

    deinit {
        nfsChannel?.close()
    }

    func disconnect() {
        nfsChannel?.close()
        nfsChannel = nil
        rootHandle = nil
    }

    func testConnection() async throws -> String {
        try await ensureMounted()
        let q = try await quota()
        let used = OfflineDownloadManager.formatBytes(q.usedBytes)
        let total = q.totalBytes.map { OfflineDownloadManager.formatBytes($0) } ?? "?"
        return "Kết nối NFSv3 thành công · \(config.host):\(config.exportPath) (\(used) / \(total))"
    }

    func quota() async throws -> CloudStorageQuota {
        try await ensureMounted()
        guard let rootHandle else { throw RemoteProtocolError.connectionFailed("Chưa gắn điểm mount NFS.") }
        var args = XDREncoder()
        args.writeOpaque(rootHandle)
        var dec = try await nfsCall(procedure: 18, args: args.data) // NFSPROC3_FSSTAT
        let status = try dec.readUInt32()
        try skipPostOpAttr(&dec)
        guard status == 0 else {
            throw nfsStatusError(status, path: config.exportPath)
        }
        let tbytes = try dec.readUInt64()
        let fbytes = try dec.readUInt64()
        let used = tbytes >= fbytes ? (tbytes - fbytes) : 0
        return CloudStorageQuota(
            usedBytes: Int64(min(used, UInt64(Int64.max))),
            totalBytes: tbytes > 0 ? Int64(min(tbytes, UInt64(Int64.max))) : nil,
            accountLabel: "\(config.host):\(config.exportPath)"
        )
    }

    func list(path: String, profileID: String = "") async throws -> [CloudStorageItem] {
        try await ensureMounted()
        let cleanDir = normalizeRelativePath(path)
        let dirHandle = try await resolveHandle(for: cleanDir)

        var cookie: UInt64 = 0
        var cookieVerf = Data(count: 8)
        var items: [CloudStorageItem] = []

        for _ in 0..<256 {
            try Task.checkCancellation()
            var args = XDREncoder()
            args.writeOpaque(dirHandle)
            args.writeUInt64(cookie)
            args.writeFixedOpaque(cookieVerf)
            args.writeUInt32(8192)  // dircount
            args.writeUInt32(65536) // maxcount

            var dec = try await nfsCall(procedure: 17, args: args.data) // READDIRPLUS
            let status = try dec.readUInt32()
            try skipPostOpAttr(&dec)
            if status == 10004 { // NFS3ERR_NOTSUPP -> fallback to READDIR + LOOKUP
                return try await listViaReaddirFallback(dirHandle: dirHandle, cleanDir: cleanDir, profileID: profileID)
            }
            guard status == 0 else {
                throw nfsStatusError(status, path: cleanDir)
            }

            cookieVerf = try dec.readFixedOpaque(8)
            while try dec.readBool() {
                _ = try dec.readUInt64() // fileid
                let name = try dec.readString()
                cookie = try dec.readUInt64()
                let attrs = try readPostOpAttr(&dec)
                if try dec.readBool() { // name_handle present
                    _ = try dec.readOpaque(maxLength: 64)
                }
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                let fullPath = cleanDir == "/" ? "/\(name)" : "\(cleanDir)/\(name)"
                let isDir = attrs?.isDirectory ?? false
                let size = isDir ? 0 : Int64(min(attrs?.size ?? 0, UInt64(Int64.max)))
                items.append(
                    CloudStorageItem(
                        id: fullPath,
                        name: name,
                        path: fullPath,
                        isFolder: isDir,
                        sizeBytes: size,
                        modifiedAt: attrs?.modifiedAt,
                        mimeType: nil,
                        thumbnailURL: nil,
                        mediaKind: isDir ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                        profileID: profileID,
                        extraID: fullPath
                    )
                )
            }
            let eof = try dec.readBool()
            if eof { break }
        }
        return items.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    func stat(remotePath: String) async throws -> NFSFileAttributes {
        try await ensureMounted()
        let clean = normalizeRelativePath(remotePath)
        let handle = try await resolveHandle(for: clean)
        return try await getAttr(handle: handle, path: clean)
    }

    func download(
        remotePath: String,
        to localURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureMounted()
        let clean = normalizeRelativePath(remotePath)
        let handle = try await resolveHandle(for: clean)
        let attrs = try await getAttr(handle: handle, path: clean)
        let totalSize = attrs.size

        let fm = FileManager.default
        try fm.createDirectory(at: localURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if fm.fileExists(atPath: localURL.path) {
            try? fm.removeItem(at: localURL)
        }
        guard fm.createFile(atPath: localURL.path, contents: nil) else {
            throw RemoteProtocolError.localIOFailed("Không thể tạo tệp \(localURL.lastPathComponent)")
        }
        let outHandle = try FileHandle(forWritingTo: localURL)
        defer { try? outHandle.close() }

        var offset: UInt64 = 0
        let chunkSize: UInt32 = 65_536

        while true {
            try Task.checkCancellation()
            let (chunk, eof) = try await readBlock(handle: handle, offset: offset, count: chunkSize, path: clean)
            if !chunk.isEmpty {
                try outHandle.write(contentsOf: chunk)
                offset += UInt64(chunk.count)
                if totalSize > 0 {
                    onProgress?(min(0.99, Double(offset) / Double(totalSize)))
                }
            }
            if eof || chunk.isEmpty { break }
        }
        onProgress?(1.0)
    }

    func readRange(remotePath: String, offset: Int64, length: Int) async throws -> Data {
        guard offset >= 0, length > 0 else { return Data() }
        try await ensureMounted()
        let clean = normalizeRelativePath(remotePath)
        let handle = try await resolveHandle(for: clean)

        var output = Data()
        output.reserveCapacity(min(length, 512 * 1024))
        var cursor = UInt64(offset)

        while output.count < length {
            try Task.checkCancellation()
            let step = UInt32(min(65_536, length - output.count))
            let (chunk, eof) = try await readBlock(handle: handle, offset: cursor, count: step, path: clean)
            if chunk.isEmpty { break }
            output.append(chunk)
            cursor += UInt64(chunk.count)
            if eof { break }
        }
        return output
    }

    func upload(
        localURL: URL,
        to remotePath: String,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws {
        try await ensureMounted()
        let clean = normalizeRelativePath(remotePath)
        let (parentHandle, filename) = try await resolveParentAndName(for: clean, createMissingParents: true)

        // NFSPROC3_CREATE (proc 8) with UNCHECKED mode (0)
        var createArgs = XDREncoder()
        createArgs.writeOpaque(parentHandle)
        createArgs.writeString(filename)
        createArgs.writeUInt32(0) // UNCHECKED
        writeSattr3(&createArgs, mode: 0o644, size: 0)
        var cDec = try await nfsCall(procedure: 8, args: createArgs.data)
        let cStatus = try cDec.readUInt32()
        guard cStatus == 0 else {
            throw nfsStatusError(cStatus, path: clean)
        }
        guard try cDec.readBool() else {
            throw RemoteProtocolError.protocolViolation("NFS CREATE không trả về file handle.")
        }
        let fileHandle = try cDec.readOpaque(maxLength: 64)

        let attrs = try FileManager.default.attributesOfItem(atPath: localURL.path)
        let totalSize = max(Int64(1), (attrs[.size] as? NSNumber)?.int64Value ?? 1)
        let inHandle = try FileHandle(forReadingFrom: localURL)
        defer { try? inHandle.close() }

        var offset: UInt64 = 0
        while true {
            try Task.checkCancellation()
            let chunk: Data = try autoreleasepool {
                try inHandle.read(upToCount: 65_536) ?? Data()
            }
            if chunk.isEmpty { break }

            var wArgs = XDREncoder()
            wArgs.writeOpaque(fileHandle)
            wArgs.writeUInt64(offset)
            wArgs.writeUInt32(UInt32(chunk.count))
            wArgs.writeUInt32(2) // FILE_SYNC
            wArgs.writeOpaque(chunk)
            var wDec = try await nfsCall(procedure: 7, args: wArgs.data) // NFSPROC3_WRITE
            let wStatus = try wDec.readUInt32()
            guard wStatus == 0 else {
                throw nfsStatusError(wStatus, path: clean)
            }
            try skipWccData(&wDec)
            let written = try wDec.readUInt32()
            offset += UInt64(written)
            onProgress?(min(0.99, Double(offset) / Double(totalSize)))
        }
        onProgress?(1.0)
    }

    func createFolder(path: String) async throws {
        try await ensureMounted()
        let clean = normalizeRelativePath(path)
        let (parentHandle, name) = try await resolveParentAndName(for: clean, createMissingParents: false)
        var args = XDREncoder()
        args.writeOpaque(parentHandle)
        args.writeString(name)
        writeSattr3(&args, mode: 0o755, size: nil)
        var dec = try await nfsCall(procedure: 9, args: args.data) // MKDIR
        let status = try dec.readUInt32()
        guard status == 0 || status == 17 else { // 17 = EXIST
            throw nfsStatusError(status, path: clean)
        }
    }

    func delete(path: String, isDirectory: Bool) async throws {
        try await ensureMounted()
        let clean = normalizeRelativePath(path)
        let (parentHandle, name) = try await resolveParentAndName(for: clean, createMissingParents: false)
        var args = XDREncoder()
        args.writeOpaque(parentHandle)
        args.writeString(name)
        var dec = try await nfsCall(procedure: isDirectory ? 13 : 12, args: args.data) // RMDIR / REMOVE
        let status = try dec.readUInt32()
        guard status == 0 else {
            throw nfsStatusError(status, path: clean)
        }
    }

    func rename(from oldPath: String, to newPath: String) async throws {
        try await ensureMounted()
        let (srcDir, srcName) = try await resolveParentAndName(for: normalizeRelativePath(oldPath), createMissingParents: false)
        let (dstDir, dstName) = try await resolveParentAndName(for: normalizeRelativePath(newPath), createMissingParents: false)
        var args = XDREncoder()
        args.writeOpaque(srcDir)
        args.writeString(srcName)
        args.writeOpaque(dstDir)
        args.writeString(dstName)
        var dec = try await nfsCall(procedure: 14, args: args.data) // RENAME
        let status = try dec.readUInt32()
        guard status == 0 else {
            throw nfsStatusError(status, path: oldPath)
        }
    }

    // MARK: - SunRPC / Portmapper / MOUNTv3 / NFSv3 Internals

    private func ensureMounted() async throws {
        if nfsChannel != nil, rootHandle != nil { return }
        disconnect()

        let mountPort: UInt16
        if let explicit = config.mountPort {
            mountPort = explicit
        } else if let discovered = try? await queryPortmapper(program: Self.mountProg, version: 3), discovered > 0 {
            mountPort = discovered
        } else {
            mountPort = 20048
        }

        let nfsPort: UInt16
        if config.port != 2049 {
            nfsPort = config.port
        } else if let discovered = try? await queryPortmapper(program: Self.nfsProg, version: 3), discovered > 0 {
            nfsPort = discovered
        } else {
            nfsPort = 2049
        }
        resolvedMountPort = mountPort
        resolvedNFSPort = nfsPort

        // Acquire root file handle via MOUNTv3 (MNT procedure 1)
        let mntConn = try await NWAsyncChannel.connect(host: config.host, port: mountPort, useTLS: false, timeout: 12)
        defer { mntConn.close() }
        var mntArgs = XDREncoder()
        mntArgs.writeString(config.exportPath)
        var mntDec = try await sunRPCCall(
            on: mntConn,
            program: Self.mountProg,
            version: 3,
            procedure: 1,
            args: mntArgs.data,
            useAuthUnix: true
        )
        let fhsStatus = try mntDec.readUInt32()
        guard fhsStatus == 0 else {
            throw nfsStatusError(fhsStatus, path: config.exportPath)
        }
        rootHandle = try mntDec.readOpaque(maxLength: 64)
        nfsChannel = try await NWAsyncChannel.connect(host: config.host, port: nfsPort, useTLS: false, timeout: 12)
    }

    private func queryPortmapper(program: UInt32, version: UInt32) async throws -> UInt16 {
        let conn = try await NWAsyncChannel.connect(host: config.host, port: 111, useTLS: false, timeout: 5)
        defer { conn.close() }
        var args = XDREncoder()
        args.writeUInt32(program)
        args.writeUInt32(version)
        args.writeUInt32(6) // IPPROTO_TCP
        args.writeUInt32(0)
        var dec = try await sunRPCCall(
            on: conn,
            program: Self.pmapProg,
            version: 2,
            procedure: 3, // PMAPPROC_GETPORT
            args: args.data,
            useAuthUnix: false
        )
        let port32 = try dec.readUInt32()
        return UInt16(exactly: port32) ?? 0
    }

    private func nfsCall(procedure: UInt32, args: Data) async throws -> XDRDecoder {
        guard let nfsChannel else {
            throw RemoteProtocolError.connectionFailed("Kết nối NFSv3 chưa mở.")
        }
        return try await sunRPCCall(
            on: nfsChannel,
            program: Self.nfsProg,
            version: 3,
            procedure: procedure,
            args: args,
            useAuthUnix: true
        )
    }

    private func sunRPCCall(
        on conn: NWAsyncChannel,
        program: UInt32,
        version: UInt32,
        procedure: UInt32,
        args: Data,
        useAuthUnix: Bool
    ) async throws -> XDRDecoder {
        let xid = nextXID
        nextXID &+= 1

        var call = XDREncoder()
        call.writeUInt32(xid)
        call.writeUInt32(0) // CALL
        call.writeUInt32(2) // RPC version 2
        call.writeUInt32(program)
        call.writeUInt32(version)
        call.writeUInt32(procedure)

        if useAuthUnix {
            var cred = XDREncoder()
            cred.writeUInt32(UInt32(truncatingIfNeeded: Int(Date().timeIntervalSince1970)))
            cred.writeString("meine-ios")
            cred.writeUInt32(config.uid)
            cred.writeUInt32(config.gid)
            cred.writeUInt32(0) // aux gids count = 0
            call.writeUInt32(1) // AUTH_UNIX
            call.writeOpaque(cred.data)
        } else {
            call.writeUInt32(0) // AUTH_NONE
            call.writeOpaque(Data())
        }
        call.writeUInt32(0) // verifier AUTH_NONE
        call.writeOpaque(Data())
        call.data.append(args)

        // Wrap with SunRPC TCP Record Marking (bit 31 = last fragment)
        var frame = XDREncoder()
        frame.writeUInt32(0x8000_0000 | UInt32(call.data.count))
        frame.data.append(call.data)
        try await conn.write(frame.data)

        // Read reassembled response fragments
        var responseData = Data()
        let maxRPCResponse = 4 * 1024 * 1024
        while true {
            let hdrBytes = try await conn.readExact(4)
            var hd = XDRDecoder(data: hdrBytes)
            let rmHeader = try hd.readUInt32()
            let isLast = (rmHeader & 0x8000_0000) != 0
            let fragLen = Int(rmHeader & 0x7FFF_FFFF)
            guard fragLen >= 0, responseData.count + fragLen <= maxRPCResponse else {
                throw RemoteProtocolError.protocolViolation("Gói phản hồi SunRPC vượt quá giới hạn.")
            }
            if fragLen > 0 {
                let frag = try await conn.readExact(fragLen)
                responseData.append(frag)
            }
            if isLast { break }
        }

        var dec = XDRDecoder(data: responseData)
        let respXID = try dec.readUInt32()
        guard respXID == xid else {
            throw RemoteProtocolError.protocolViolation("Sai mã giao dịch SunRPC XID.")
        }
        let msgType = try dec.readUInt32()
        guard msgType == 1 else {
            throw RemoteProtocolError.protocolViolation("Phản hồi SunRPC không phải REPLY.")
        }
        let replyStat = try dec.readUInt32()
        guard replyStat == 0 else { // MSG_ACCEPTED
            let rejectStat = try dec.readUInt32()
            throw RemoteProtocolError.authenticationFailed("SunRPC từ chối truy cập (mã \(rejectStat)). Hãy kiểm tra cấu hình /etc/exports (insecure, uid/gid).")
        }
        _ = try dec.readUInt32() // verf flavor
        _ = try dec.readOpaque(maxLength: 4096) // verf body
        let acceptStat = try dec.readUInt32()
        guard acceptStat == 0 else {
            throw RemoteProtocolError.remoteRejected(Int(acceptStat), "SunRPC procedure \(procedure) thất bại (accept_stat=\(acceptStat)).")
        }
        return dec
    }

    private func resolveHandle(for cleanPath: String) async throws -> Data {
        guard let rootHandle else { throw RemoteProtocolError.connectionFailed("Chưa mount NFS.") }
        if cleanPath == "/" { return rootHandle }
        var current = rootHandle
        for part in cleanPath.split(separator: "/").map(String.init) where !part.isEmpty {
            current = try await lookup(in: current, name: part)
        }
        return current
    }

    private func resolveParentAndName(for cleanPath: String, createMissingParents: Bool) async throws -> (Data, String) {
        guard let rootHandle else { throw RemoteProtocolError.connectionFailed("Chưa mount NFS.") }
        let parts = cleanPath.split(separator: "/").map(String.init).filter { !$0.isEmpty }
        guard let name = parts.last else {
            throw RemoteProtocolError.invalidEndpoint("Đường dẫn NFS không hợp lệ.")
        }
        var current = rootHandle
        for seg in parts.dropLast() {
            do {
                current = try await lookup(in: current, name: seg)
            } catch {
                if createMissingParents {
                    var mk = XDREncoder()
                    mk.writeOpaque(current)
                    mk.writeString(seg)
                    writeSattr3(&mk, mode: 0o755, size: nil)
                    _ = try? await nfsCall(procedure: 9, args: mk.data)
                    current = try await lookup(in: current, name: seg)
                } else {
                    throw error
                }
            }
        }
        return (current, name)
    }

    private func lookup(in dirHandle: Data, name: String) async throws -> Data {
        var args = XDREncoder()
        args.writeOpaque(dirHandle)
        args.writeString(name)
        var dec = try await nfsCall(procedure: 3, args: args.data) // LOOKUP
        let status = try dec.readUInt32()
        guard status == 0 else {
            throw nfsStatusError(status, path: name)
        }
        return try dec.readOpaque(maxLength: 64)
    }

    private func getAttr(handle: Data, path: String) async throws -> NFSFileAttributes {
        var args = XDREncoder()
        args.writeOpaque(handle)
        var dec = try await nfsCall(procedure: 1, args: args.data) // GETATTR
        let status = try dec.readUInt32()
        guard status == 0 else {
            throw nfsStatusError(status, path: path)
        }
        return try readFattr3(&dec)
    }

    private func readBlock(handle: Data, offset: UInt64, count: UInt32, path: String) async throws -> (Data, Bool) {
        var args = XDREncoder()
        args.writeOpaque(handle)
        args.writeUInt64(offset)
        args.writeUInt32(count)
        var dec = try await nfsCall(procedure: 6, args: args.data) // READ
        let status = try dec.readUInt32()
        try skipPostOpAttr(&dec)
        guard status == 0 else {
            throw nfsStatusError(status, path: path)
        }
        _ = try dec.readUInt32() // count
        let eof = try dec.readBool()
        let bytes = try dec.readOpaque(maxLength: 1024 * 1024)
        return (bytes, eof)
    }

    private func listViaReaddirFallback(dirHandle: Data, cleanDir: String, profileID: String) async throws -> [CloudStorageItem] {
        var cookie: UInt64 = 0
        var cookieVerf = Data(count: 8)
        var items: [CloudStorageItem] = []

        for _ in 0..<256 {
            var args = XDREncoder()
            args.writeOpaque(dirHandle)
            args.writeUInt64(cookie)
            args.writeFixedOpaque(cookieVerf)
            args.writeUInt32(32_768)
            var dec = try await nfsCall(procedure: 16, args: args.data) // READDIR
            let status = try dec.readUInt32()
            try skipPostOpAttr(&dec)
            guard status == 0 else { throw nfsStatusError(status, path: cleanDir) }
            cookieVerf = try dec.readFixedOpaque(8)
            while try dec.readBool() {
                _ = try dec.readUInt64()
                let name = try dec.readString()
                cookie = try dec.readUInt64()
                guard !name.isEmpty, name != ".", name != ".." else { continue }
                let childHandle = try? await lookup(in: dirHandle, name: name)
                var resolvedAttrs: NFSFileAttributes?
                if let childHandle {
                    resolvedAttrs = try? await getAttr(handle: childHandle, path: name)
                }
                let fullPath = cleanDir == "/" ? "/\(name)" : "\(cleanDir)/\(name)"
                let isDir = resolvedAttrs?.isDirectory ?? false
                items.append(
                    CloudStorageItem(
                        id: fullPath,
                        name: name,
                        path: fullPath,
                        isFolder: isDir,
                        sizeBytes: isDir ? 0 : Int64(min(resolvedAttrs?.size ?? 0, UInt64(Int64.max))),
                        modifiedAt: resolvedAttrs?.modifiedAt,
                        mimeType: nil,
                        thumbnailURL: nil,
                        mediaKind: isDir ? nil : CloudStorageItem.classifyMediaKind(name: name, mimeType: nil),
                        profileID: profileID,
                        extraID: fullPath
                    )
                )
            }
            if try dec.readBool() { break }
        }
        return items.sorted { ($0.isFolder ? 0 : 1, $0.name.lowercased()) < ($1.isFolder ? 0 : 1, $1.name.lowercased()) }
    }

    private func readFattr3(_ dec: inout XDRDecoder) throws -> NFSFileAttributes {
        let ftype = try dec.readUInt32()
        let mode = try dec.readUInt32()
        _ = try dec.readUInt32() // nlink
        _ = try dec.readUInt32() // uid
        _ = try dec.readUInt32() // gid
        let size = try dec.readUInt64()
        _ = try dec.readUInt64() // used
        _ = try dec.readUInt32() // rdev spec1
        _ = try dec.readUInt32() // rdev spec2
        _ = try dec.readUInt64() // fsid
        _ = try dec.readUInt64() // fileid
        _ = try dec.readUInt32(); _ = try dec.readUInt32() // atime
        let mtimeSec = try dec.readUInt32(); _ = try dec.readUInt32() // mtime
        _ = try dec.readUInt32(); _ = try dec.readUInt32() // ctime
        return NFSFileAttributes(
            fileType: ftype,
            mode: mode,
            size: size,
            modifiedAt: mtimeSec > 0 ? Date(timeIntervalSince1970: TimeInterval(mtimeSec)) : nil
        )
    }

    private func readPostOpAttr(_ dec: inout XDRDecoder) throws -> NFSFileAttributes? {
        guard try dec.readBool() else { return nil }
        return try readFattr3(&dec)
    }

    private func skipPostOpAttr(_ dec: inout XDRDecoder) throws {
        _ = try readPostOpAttr(&dec)
    }

    private func skipWccData(_ dec: inout XDRDecoder) throws {
        if try dec.readBool() { // pre_op_attr
            _ = try dec.readUInt64() // size
            _ = try dec.readUInt32(); _ = try dec.readUInt32() // mtime
            _ = try dec.readUInt32(); _ = try dec.readUInt32() // ctime
        }
        try skipPostOpAttr(&dec)
    }

    private func writeSattr3(_ enc: inout XDREncoder, mode: UInt32?, size: UInt64?) {
        if let mode {
            enc.writeBool(true); enc.writeUInt32(mode)
        } else {
            enc.writeBool(false)
        }
        enc.writeBool(false) // uid
        enc.writeBool(false) // gid
        if let size {
            enc.writeBool(true); enc.writeUInt64(size)
        } else {
            enc.writeBool(false)
        }
        enc.writeUInt32(0) // atime DONT_CHANGE
        enc.writeUInt32(0) // mtime DONT_CHANGE
    }

    private func normalizeRelativePath(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || trimmed == "/" { return "/" }
        let parts = trimmed.split(separator: "/").map(String.init).filter { !$0.isEmpty && $0 != "." && $0 != ".." }
        return "/" + parts.joined(separator: "/")
    }

    private func nfsStatusError(_ code: UInt32, path: String) -> Error {
        switch code {
        case 1, 13: return RemoteProtocolError.permissionDenied(path)
        case 2: return RemoteProtocolError.fileNotFound(path)
        case 17: return RemoteProtocolError.remoteRejected(Int(code), "Tệp hoặc thư mục đã tồn tại: \(path)")
        case 30: return RemoteProtocolError.permissionDenied("Hệ thống tệp NFS ở chế độ chỉ đọc.")
        default: return RemoteProtocolError.remoteRejected(Int(code), "Lỗi NFSv3 mã \(code) tại \(path)")
        }
    }
}

// MARK: - 4. Loopback HTTP Range Proxy (127.0.0.1) for AVPlayer & VLCKit Streaming of FTP/SFTP/NFS

final class RemoteProtocolLoopbackProxy: @unchecked Sendable {
    static let shared = RemoteProtocolLoopbackProxy()

    enum StreamBackend: Sendable {
        case ftp(FTPConnectionConfig)
        case sftp(SFTPConnectionConfig)
        case nfs(NFSConnectionConfig)
    }

    private struct StreamRegistration: Sendable {
        var backend: StreamBackend
        var remotePath: String
        var fileName: String
        var totalSize: Int64
        var mimeType: String
        var cachedTempFile: URL?
    }

    private let lock = NSLock()
    private let queue = DispatchQueue(label: "meine.remote.loopback.proxy", attributes: .concurrent)
    private var listener: NWListener?
    private var boundPort: UInt16 = 0
    private var registrations: [String: StreamRegistration] = [:]

    private init() {}

    func registerStream(
        backend: StreamBackend,
        remotePath: String,
        fileName: String,
        knownSize: Int64? = nil
    ) async throws -> CloudStorageStreamTicket {
        let port = try await ensureListening()
        let resolvedSize: Int64
        if let knownSize, knownSize > 0 {
            resolvedSize = knownSize
        } else {
            resolvedSize = try await fetchFileSize(backend: backend, remotePath: remotePath)
        }

        let token = UUID().uuidString.replacingOccurrences(of: "-", with: "")
        let reg = StreamRegistration(
            backend: backend,
            remotePath: remotePath,
            fileName: fileName,
            totalSize: resolvedSize,
            mimeType: Self.mimeType(for: fileName),
            cachedTempFile: nil
        )
        lock.withLock {
            registrations[token] = reg
            if registrations.count > 40 {
                // Keep registry bounded
                let keysToDrop = Array(registrations.keys.prefix(registrations.count - 30))
                for k in keysToDrop { registrations.removeValue(forKey: k) }
            }
        }

        let encodedName = fileName.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? "media.bin"
        guard let url = URL(string: "http://127.0.0.1:\(port)/stream/\(token)/\(encodedName)") else {
            throw RemoteProtocolError.invalidEndpoint("Không tạo được URL phát nội bộ.")
        }
        return CloudStorageStreamTicket(
            url: url,
            headers: [:],
            suggestedFilename: fileName,
            expiresAt: Date().addingTimeInterval(4 * 3600)
        )
    }

    func unregister(token: String) {
        let old = lock.withLock { registrations.removeValue(forKey: token) }
        if let cached = old?.cachedTempFile {
            try? FileManager.default.removeItem(at: cached)
        }
    }

    func stop() {
        let (oldListener, cachedFiles): (NWListener?, [URL]) = lock.withLock {
            let l = listener
            let files = registrations.values.compactMap(\.cachedTempFile)
            listener = nil
            boundPort = 0
            registrations.removeAll()
            return (l, files)
        }
        oldListener?.stateUpdateHandler = nil
        oldListener?.newConnectionHandler = nil
        oldListener?.cancel()
        for f in cachedFiles { try? FileManager.default.removeItem(at: f) }
    }

    private func ensureListening() async throws -> UInt16 {
        let existing: (NWListener?, UInt16) = lock.withLock { (listener, boundPort) }
        if existing.0 != nil && existing.1 > 0 {
            return existing.1
        }

        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let nwListener = try NWListener(using: params, on: .any)

        let assignedPort: UInt16 = try await withCheckedThrowingContinuation { cont in
            let once = OnceContinuationBox(cont)
            nwListener.stateUpdateHandler = { [weak self, weak nwListener] state in
                switch state {
                case .ready:
                    if let port = nwListener?.port?.rawValue, port > 0 {
                        self?.lock.withLock {
                            self?.listener = nwListener
                            self?.boundPort = port
                        }
                        once.resume(returning: port)
                    } else {
                        nwListener?.cancel()
                        once.resume(throwing: RemoteProtocolError.connectionFailed("Không gán được cổng loopback."))
                    }
                case .failed(let err):
                    self?.clearListener(matching: nwListener)
                    nwListener?.cancel()
                    once.resume(throwing: RemoteProtocolError.connectionFailed(err.localizedDescription))
                case .cancelled:
                    self?.clearListener(matching: nwListener)
                    once.resume(throwing: RemoteProtocolError.cancelled)
                default:
                    break
                }
            }
            nwListener.newConnectionHandler = { [weak self] conn in
                self?.handleIncomingConnection(conn)
            }
            nwListener.start(queue: queue)
        }
        return assignedPort
    }

    private func clearListener(matching candidate: NWListener?) {
        guard let candidate else { return }
        lock.withLock {
            if listener === candidate {
                listener = nil
                boundPort = 0
            }
        }
    }

    private func handleIncomingConnection(_ conn: NWConnection) {
        guard Self.isLoopbackEndpoint(conn.endpoint) else {
            conn.cancel()
            return
        }
        conn.start(queue: queue)
        receiveHTTPRequest(on: conn, accumulated: Data())
    }

    private func receiveHTTPRequest(on conn: NWConnection, accumulated: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16_384) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            if error != nil {
                conn.cancel()
                return
            }
            var next = accumulated
            if let data { next.append(data) }
            if next.count > 65_536 {
                self.sendSimpleError(conn, status: "431 Request Header Fields Too Large")
                return
            }
            let delimiter = Data([0x0D, 0x0A, 0x0D, 0x0A])
            if let range = next.range(of: delimiter) {
                let headerText = String(data: next[..<range.lowerBound], encoding: .utf8) ?? ""
                Task { await self.serveRequest(headerText: headerText, on: conn) }
                return
            }
            if isComplete {
                conn.cancel()
                return
            }
            self.receiveHTTPRequest(on: conn, accumulated: next)
        }
    }

    private func serveRequest(headerText: String, on conn: NWConnection) async {
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else {
            sendSimpleError(conn, status: "400 Bad Request")
            return
        }
        let parts = requestLine.split(separator: " ")
        guard parts.count >= 2 else {
            sendSimpleError(conn, status: "400 Bad Request")
            return
        }
        let method = String(parts[0]).uppercased()
        let rawPath = String(parts[1])
        guard method == "GET" || method == "HEAD" else {
            sendSimpleError(conn, status: "405 Method Not Allowed")
            return
        }

        // Expect `/stream/<token>/...`
        let pathParts = rawPath.split(separator: "/").map(String.init)
        guard pathParts.count >= 2, pathParts[0] == "stream" else {
            sendSimpleError(conn, status: "404 Not Found")
            return
        }
        let token = pathParts[1]
        guard let reg = lock.withLock({ registrations[token] }) else {
            sendSimpleError(conn, status: "404 Not Found")
            return
        }

        var rangeHeader: String?
        for line in lines.dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let name = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                if name == "range" {
                    rangeHeader = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                }
            }
        }

        let total = reg.totalSize
        var start: Int64 = 0
        var end: Int64 = max(0, total - 1)
        var isPartial = false

        if let rangeHeader, total > 0, let parsed = Self.parseByteRange(rangeHeader, totalSize: total) {
            start = parsed.start
            end = parsed.end
            isPartial = true
        } else if rangeHeader != nil && total > 0 {
            let hdr = "HTTP/1.1 416 Range Not Satisfiable\r\nContent-Range: bytes */\(total)\r\nConnection: close\r\n\r\n"
            sendAndClose(conn, data: Data(hdr.utf8))
            return
        }

        let contentLength = total > 0 ? max(0, end - start + 1) : 0
        let statusLine = isPartial ? "HTTP/1.1 206 Partial Content" : "HTTP/1.1 200 OK"
        var responseHeaders = "\(statusLine)\r\n"
        responseHeaders += "Content-Type: \(reg.mimeType)\r\n"
        responseHeaders += "Accept-Ranges: bytes\r\n"
        if total > 0 {
            responseHeaders += "Content-Length: \(contentLength)\r\n"
        }
        if isPartial {
            responseHeaders += "Content-Range: bytes \(start)-\(end)/\(total)\r\n"
        }
        responseHeaders += "Connection: close\r\n\r\n"

        do {
            try await sendAsync(conn, data: Data(responseHeaders.utf8), isFinal: method == "HEAD" || contentLength == 0)
            if method == "HEAD" || contentLength == 0 {
                conn.cancel()
                return
            }

            // Reuse a single SFTP or NFS connection across all 64 KB chunks in this HTTP Range response
            let sharedSFTP: SFTPClient?
            let sharedNFS: NFSClient?
            switch reg.backend {
            case .sftp(let cfg):
                sharedSFTP = SFTPClient(config: cfg)
                sharedNFS = nil
            case .nfs(let cfg):
                sharedSFTP = nil
                sharedNFS = NFSClient(config: cfg)
            case .ftp:
                sharedSFTP = nil
                sharedNFS = nil
            }
            defer {
                if let sharedSFTP { Task { await sharedSFTP.disconnect() } }
                if let sharedNFS { Task { await sharedNFS.disconnect() } }
            }

            // Stream requested byte range in 64 KB chunks from remote backend (or cached temp fallback)
            var cursor = start
            let endExclusive = start + contentLength
            let chunkSize = 65_536

            while cursor < endExclusive {
                try Task.checkCancellation()
                let want = Int(min(Int64(chunkSize), endExclusive - cursor))
                let chunk = try await readRangeWithFallback(
                    token: token,
                    registration: reg,
                    offset: cursor,
                    length: want,
                    reusableSFTP: sharedSFTP,
                    reusableNFS: sharedNFS
                )
                if chunk.isEmpty { break }
                cursor += Int64(chunk.count)
                let isLast = cursor >= endExclusive
                try await sendAsync(conn, data: chunk, isFinal: isLast)
            }
            conn.cancel()
        } catch {
            conn.cancel()
        }
    }

    private func readRangeWithFallback(
        token: String,
        registration: StreamRegistration,
        offset: Int64,
        length: Int,
        reusableSFTP: SFTPClient?,
        reusableNFS: NFSClient?
    ) async throws -> Data {
        if let cachedURL = lock.withLock({ registrations[token]?.cachedTempFile }),
           FileManager.default.fileExists(atPath: cachedURL.path) {
            return try readLocalSlice(url: cachedURL, offset: offset, length: length)
        }

        switch registration.backend {
        case .ftp(let cfg):
            do {
                let client = FTPClient(config: cfg)
                return try await client.readRange(remotePath: registration.remotePath, offset: offset, length: length)
            } catch {
                // Fallback for FTP servers that disallow REST: cache to temporary file once and serve locally
                let tmp = FileManager.default.temporaryDirectory
                    .appendingPathComponent("meine-ftp-cache-\(token).bin")
                let client = FTPClient(config: cfg)
                try await client.download(remotePath: registration.remotePath, to: tmp)
                await client.disconnect()
                lock.withLock { registrations[token]?.cachedTempFile = tmp }
                return try readLocalSlice(url: tmp, offset: offset, length: length)
            }

        case .sftp(let cfg):
            if let reusableSFTP {
                return try await reusableSFTP.readRange(remotePath: registration.remotePath, offset: offset, length: length)
            }
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.readRange(remotePath: registration.remotePath, offset: offset, length: length)

        case .nfs(let cfg):
            if let reusableNFS {
                return try await reusableNFS.readRange(remotePath: registration.remotePath, offset: offset, length: length)
            }
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.readRange(remotePath: registration.remotePath, offset: offset, length: length)
        }
    }

    private func readLocalSlice(url: URL, offset: Int64, length: Int) throws -> Data {
        let fh = try FileHandle(forReadingFrom: url)
        defer { try? fh.close() }
        try fh.seek(toOffset: UInt64(max(0, offset)))
        return try fh.read(upToCount: length) ?? Data()
    }

    private func fetchFileSize(backend: StreamBackend, remotePath: String) async throws -> Int64 {
        switch backend {
        case .ftp(let cfg):
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return try await client.fileSize(remotePath: remotePath)
        case .sftp(let cfg):
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return Int64(min(try await client.stat(remotePath: remotePath).size, UInt64(Int64.max)))
        case .nfs(let cfg):
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            return Int64(min(try await client.stat(remotePath: remotePath).size, UInt64(Int64.max)))
        }
    }

    private func sendAsync(_ conn: NWConnection, data: Data, isFinal: Bool) async throws {
        try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
            let once = OnceContinuationBox(cont)
            conn.send(
                content: data,
                contentContext: isFinal ? .finalMessage : .defaultMessage,
                isComplete: isFinal,
                completion: .contentProcessed { err in
                    if let err {
                        once.resume(throwing: err)
                    } else {
                        once.resume(returning: ())
                    }
                }
            )
        }
    }

    private func sendSimpleError(_ conn: NWConnection, status: String) {
        let body = "HTTP/1.1 \(status)\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        sendAndClose(conn, data: Data(body.utf8))
    }

    private func sendAndClose(_ conn: NWConnection, data: Data) {
        conn.send(content: data, contentContext: .finalMessage, isComplete: true, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private static func parseByteRange(_ header: String, totalSize: Int64) -> (start: Int64, end: Int64)? {
        guard header.lowercased().hasPrefix("bytes=") else { return nil }
        let spec = String(header.dropFirst(6)).split(separator: ",").first.map(String.init) ?? ""
        let parts = spec.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        guard parts.count == 2 else { return nil }
        let sStr = parts[0].trimmingCharacters(in: .whitespaces)
        let eStr = parts[1].trimmingCharacters(in: .whitespaces)

        if sStr.isEmpty, let suffix = Int64(eStr), suffix > 0 {
            let start = max(0, totalSize - suffix)
            return (start, totalSize - 1)
        }
        guard let start = Int64(sStr), start >= 0, start < totalSize else { return nil }
        let end: Int64
        if eStr.isEmpty {
            end = totalSize - 1
        } else if let parsedEnd = Int64(eStr) {
            end = min(totalSize - 1, parsedEnd)
        } else {
            return nil
        }
        guard start <= end else { return nil }
        return (start, end)
    }

    private static func isLoopbackEndpoint(_ endpoint: NWEndpoint) -> Bool {
        switch endpoint {
        case .hostPort(let host, _):
            switch host {
            case .ipv4(let addr):
                let bytes = addr.rawValue
                return bytes.count >= 1 && bytes[bytes.startIndex] == 127
            case .ipv6(let addr):
                let raw = addr.rawValue
                if raw.count == 16 {
                    let isLoopback6 = raw.prefix(15).allSatisfy { $0 == 0 } && raw[raw.startIndex + 15] == 1
                    let isMappedV4 = raw.prefix(10).allSatisfy { $0 == 0 }
                        && raw[raw.startIndex + 10] == 0xFF && raw[raw.startIndex + 11] == 0xFF
                        && raw[raw.startIndex + 12] == 127
                    return isLoopback6 || isMappedV4
                }
                return false
            case .name(let name, _):
                let low = name.lowercased()
                return low == "localhost" || low == "127.0.0.1" || low == "::1"
            @unknown default:
                return false
            }
        default:
            return false
        }
    }

    private static func mimeType(for filename: String) -> String {
        switch (filename as NSString).pathExtension.lowercased() {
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
        case "pdf": return "application/pdf"
        case "jpg", "jpeg": return "image/jpeg"
        case "png": return "image/png"
        case "webp": return "image/webp"
        default: return "application/octet-stream"
        }
    }
}

// MARK: - 5. Cross-Server Transfer Coordinator + CrossServerCopySheet

enum CrossServerTransferMode: String, CaseIterable, Identifiable, Sendable {
    case copy
    case move

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: return "Sao chép (Giữ bản gốc)"
        case .move: return "Di chuyển (Xoá nguồn sau khi xong)"
        }
    }

    var actionLabel: String {
        self == .copy ? "Bắt đầu sao chép" : "Bắt đầu di chuyển"
    }
}

enum SavedExtendedProtocolKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case ftp
    case ftps
    case sftp
    case nfs

    var id: String { rawValue }

    var title: String {
        switch self {
        case .ftp: return "FTP"
        case .ftps: return "FTPS (TLS)"
        case .sftp: return "SFTP (SSH)"
        case .nfs: return "NFSv3 (NAS)"
        }
    }

    var symbol: String {
        switch self {
        case .ftp, .ftps: return "network"
        case .sftp: return "lock.shield.fill"
        case .nfs: return "externaldrive.connected.to.line.below.fill"
        }
    }
}

struct SavedExtendedRemoteServer: Codable, Identifiable, Hashable, Sendable {
    var id: String
    var name: String
    var kind: SavedExtendedProtocolKind
    var host: String
    var port: UInt16
    var username: String
    var basePath: String
    var ftpSecurityMode: FTPSecurityMode?
    var nfsMountPort: UInt16?
    var nfsUID: UInt32?
    var nfsGID: UInt32?

    init(
        id: String = UUID().uuidString,
        name: String,
        kind: SavedExtendedProtocolKind,
        host: String,
        port: UInt16,
        username: String = "",
        basePath: String = "/",
        ftpSecurityMode: FTPSecurityMode? = nil,
        nfsMountPort: UInt16? = nil,
        nfsUID: UInt32? = nil,
        nfsGID: UInt32? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.host = host
        self.port = port
        self.username = username
        self.basePath = basePath.isEmpty ? "/" : basePath
        self.ftpSecurityMode = ftpSecurityMode
        self.nfsMountPort = nfsMountPort
        self.nfsUID = nfsUID
        self.nfsGID = nfsGID
    }
}

enum CrossServerEndpoint: Identifiable, Hashable, Sendable {
    case cloudProfile(LinkedStorageProfile)
    case ftp(id: String, name: String, config: FTPConnectionConfig)
    case sftp(id: String, name: String, config: SFTPConnectionConfig)
    case nfs(id: String, name: String, config: NFSConnectionConfig)
    case localFolder(id: String, name: String, url: URL)

    var id: String {
        switch self {
        case .cloudProfile(let p): return "cloud::\(p.id)"
        case .ftp(let id, _, _): return "ftp::\(id)"
        case .sftp(let id, _, _): return "sftp::\(id)"
        case .nfs(let id, _, _): return "nfs::\(id)"
        case .localFolder(let id, _, _): return "local::\(id)"
        }
    }

    var displayName: String {
        switch self {
        case .cloudProfile(let p): return p.name
        case .ftp(_, let name, _): return name
        case .sftp(_, let name, _): return name
        case .nfs(_, let name, _): return name
        case .localFolder(_, let name, _): return name
        }
    }

    var subtitle: String {
        switch self {
        case .cloudProfile(let p): return p.summarySubtitle
        case .ftp(_, _, let cfg): return "\(cfg.securityMode.title) · \(cfg.host):\(cfg.port)"
        case .sftp(_, _, let cfg): return "SFTP · \(cfg.username)@\(cfg.host):\(cfg.port)"
        case .nfs(_, _, let cfg): return "NFSv3 · \(cfg.host):\(cfg.exportPath)"
        case .localFolder(_, _, let url): return url.lastPathComponent
        }
    }

    var symbol: String {
        switch self {
        case .cloudProfile(let p): return p.kind.symbol
        case .ftp: return "network"
        case .sftp: return "lock.shield.fill"
        case .nfs: return "externaldrive.connected.to.line.below.fill"
        case .localFolder: return "folder.fill"
        }
    }

    var defaultDirectory: String {
        switch self {
        case .cloudProfile(let p): return p.remoteBasePath.isEmpty ? "/" : p.remoteBasePath
        case .ftp(_, _, let cfg): return cfg.basePath
        case .sftp(_, _, let cfg): return cfg.basePath
        case .nfs: return "/"
        case .localFolder: return "/"
        }
    }
}

struct CrossServerTransferJob: Identifiable, Equatable, Sendable {
    enum Phase: Equatable, Sendable {
        case preparing
        case downloading
        case uploading
        case cleaningSource
        case completed
        case failed(String)
        case cancelled

        var label: String {
            switch self {
            case .preparing: return "Đang chuẩn bị…"
            case .downloading: return "Đang tải từ nguồn…"
            case .uploading: return "Đang tải lên đích…"
            case .cleaningSource: return "Đang xoá bản gốc…"
            case .completed: return "Hoàn tất"
            case .failed(let msg): return "Thất bại: \(msg)"
            case .cancelled: return "Đã huỷ"
            }
        }

        var isFinished: Bool {
            switch self {
            case .completed, .failed, .cancelled: return true
            default: return false
            }
        }
    }

    var id: UUID
    var fileName: String
    var sourceLabel: String
    var destinationLabel: String
    var mode: CrossServerTransferMode
    var phase: Phase
    var progress: Double
    var transferredBytes: Int64
    var totalBytes: Int64
    var bytesPerSecond: Double
    var startedAt: Date
}

private final class CrossServerDownloadDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var onProgress: (@Sendable (Int64, Int64) -> Void)?
    private let destinationURL: URL

    init(destinationURL: URL, onProgress: (@Sendable (Int64, Int64) -> Void)?) {
        self.destinationURL = destinationURL
        self.onProgress = onProgress
    }

    func attach(_ continuation: CheckedContinuation<(URL, URLResponse), Error>) {
        lock.withLock { self.continuation = continuation }
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let cb = lock.withLock { onProgress }
        cb?(totalBytesWritten, totalBytesExpectedToWrite)
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        do {
            let fm = FileManager.default
            try fm.createDirectory(at: destinationURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: destinationURL.path) {
                try? fm.removeItem(at: destinationURL)
            }
            try fm.moveItem(at: location, to: destinationURL)
            resumeOnce(.success((destinationURL, downloadTask.response ?? URLResponse())))
        } catch {
            resumeOnce(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resumeOnce(.failure(error))
        } else {
            resumeOnce(.failure(RemoteProtocolError.connectionFailed("Tải tệp kết thúc nhưng không có dữ liệu.")))
        }
    }

    private func resumeOnce(_ result: Result<(URL, URLResponse), Error>) {
        let cont: CheckedContinuation<(URL, URLResponse), Error>? = lock.withLock {
            let c = continuation
            continuation = nil
            onProgress = nil
            return c
        }
        cont?.resume(with: result)
    }
}

@MainActor
@Observable
final class CrossServerTransferCoordinator {
    static let shared = CrossServerTransferCoordinator()

    private(set) var jobs: [CrossServerTransferJob] = []
    private(set) var savedExtendedServers: [SavedExtendedRemoteServer] = []

    @ObservationIgnored private var activeTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private let stagingRootURL: URL
    @ObservationIgnored private let serversConfigURL: URL

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.stagingRootURL = caches.appendingPathComponent("MeineCrossServer", isDirectory: true)

        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
        self.serversConfigURL = appSupport.appendingPathComponent("Meine/extended_remote_servers.json", isDirectory: false)

        // Clean stale staging leftovers from prior sessions
        try? FileManager.default.removeItem(at: stagingRootURL)
        try? FileManager.default.createDirectory(at: stagingRootURL, withIntermediateDirectories: true)
        loadSavedExtendedServers()
    }

    // MARK: - Saved FTP / SFTP / NFS Server Registry

    func saveExtendedServer(_ server: SavedExtendedRemoteServer, password: String?, privateKey: String?) {
        if let idx = savedExtendedServers.firstIndex(where: { $0.id == server.id }) {
            savedExtendedServers[idx] = server
        } else {
            savedExtendedServers.append(server)
        }
        persistSavedExtendedServers()
        let secret = LinkedStorageSecret(username: server.username, password: password, token: privateKey)
        LinkedStorageVault.save(secret, for: "ext.\(server.id)")
    }

    func removeExtendedServer(id: String) {
        savedExtendedServers.removeAll { $0.id == id }
        persistSavedExtendedServers()
        LinkedStorageVault.remove(for: "ext.\(id)")
    }

    func endpoint(for server: SavedExtendedRemoteServer) -> CrossServerEndpoint {
        let secret = LinkedStorageVault.load(for: "ext.\(server.id)")
        switch server.kind {
        case .ftp, .ftps:
            let mode = server.ftpSecurityMode ?? (server.kind == .ftps ? .explicitTLS : .plain)
            return .ftp(
                id: server.id,
                name: server.name,
                config: FTPConnectionConfig(
                    host: server.host,
                    port: server.port,
                    username: server.username,
                    password: secret?.password ?? "",
                    securityMode: mode,
                    allowUntrustedCertificates: true,
                    basePath: server.basePath
                )
            )
        case .sftp:
            return .sftp(
                id: server.id,
                name: server.name,
                config: SFTPConnectionConfig(
                    host: server.host,
                    port: server.port,
                    username: server.username,
                    password: secret?.password,
                    privateKeyPEMOrSeed: secret?.token,
                    basePath: server.basePath
                )
            )
        case .nfs:
            return .nfs(
                id: server.id,
                name: server.name,
                config: NFSConnectionConfig(
                    host: server.host,
                    port: server.port,
                    mountPort: server.nfsMountPort,
                    exportPath: server.basePath,
                    uid: server.nfsUID ?? 0,
                    gid: server.nfsGID ?? 0
                )
            )
        }
    }

    func availableEndpoints(cloudProfiles: [LinkedStorageProfile]) -> [CrossServerEndpoint] {
        var list: [CrossServerEndpoint] = []
        let docs = LocalFileManagerView.documentsRootURL()
        list.append(.localFolder(id: "local-documents", name: "Tệp iPhone · Documents", url: docs))
        list.append(.localFolder(id: "local-downloads", name: "Tệp iPhone · MeineDownloads", url: LocalFileManagerView.downloadsRootURL()))

        for profile in cloudProfiles {
            list.append(.cloudProfile(profile))
        }
        for ext in savedExtendedServers {
            list.append(endpoint(for: ext))
        }
        return list
    }

    // MARK: - Start / Cancel Cross-Server Transfer

    @discardableResult
    func startTransfer(
        source: CrossServerEndpoint,
        remotePath: String,
        extraID: String? = nil,
        fileName: String,
        fileSize: Int64,
        destination: CrossServerEndpoint,
        destinationDirectory: String,
        mode: CrossServerTransferMode
    ) -> UUID {
        let jobID = UUID()
        let started = Date()
        let job = CrossServerTransferJob(
            id: jobID,
            fileName: fileName,
            sourceLabel: source.displayName,
            destinationLabel: destination.displayName,
            mode: mode,
            phase: .preparing,
            progress: 0,
            transferredBytes: 0,
            totalBytes: max(0, fileSize),
            bytesPerSecond: 0,
            startedAt: started
        )
        jobs.insert(job, at: 0)

        let jobStagingDir = stagingRootURL.appendingPathComponent(jobID.uuidString, isDirectory: true)
        let safeFileName = LinkedStoragePathBuilder.sanitizeSegment(fileName, fallback: "file.bin", maxLength: 140)
        let stagedFileURL = jobStagingDir.appendingPathComponent(safeFileName, isDirectory: false)

        let task = Task<Void, Never> { [weak self] in
            defer {
                try? FileManager.default.removeItem(at: jobStagingDir)
                Task { @MainActor [weak self] in
                    self?.activeTasks.removeValue(forKey: jobID)
                }
            }

            do {
                try FileManager.default.createDirectory(at: jobStagingDir, withIntermediateDirectories: true)

                // Phase 1: Stage from Source to Caches/MeineCrossServer/<uuid>/<fileName>
                await MainActor.run {
                    self?.updateJob(jobID) { $0.phase = .downloading; $0.progress = 0.02 }
                }

                let stageStart = Date()
                let localSourceURL = try await Self.fetchFromSource(
                    source: source,
                    remotePath: remotePath,
                    extraID: extraID,
                    fileName: fileName,
                    destinationURL: stagedFileURL
                ) { frac, bytesDone, knownTotal in
                    let elapsed = max(0.2, Date().timeIntervalSince(stageStart))
                    let speed = Double(bytesDone) / elapsed
                    Task { @MainActor [weak self] in
                        self?.updateJob(jobID) { j in
                            j.phase = .downloading
                            j.progress = min(0.50, frac * 0.50)
                            j.transferredBytes = bytesDone
                            if knownTotal > 0 { j.totalBytes = knownTotal }
                            j.bytesPerSecond = speed
                        }
                    }
                }

                try Task.checkCancellation()
                let actualSize = LocalTrashManager.computeItemSize(at: localSourceURL)

                // Phase 2: Upload Staged File to Destination
                await MainActor.run {
                    self?.updateJob(jobID) { j in
                        j.phase = .uploading
                        j.progress = 0.50
                        if actualSize > 0 { j.totalBytes = actualSize }
                    }
                }

                let uploadStart = Date()
                try await Self.pushToDestination(
                    localFileURL: localSourceURL,
                    fileName: fileName,
                    destination: destination,
                    destinationDirectory: destinationDirectory
                ) { frac in
                    let elapsed = max(0.2, Date().timeIntervalSince(uploadStart))
                    let bytesUploaded = Int64(Double(max(1, actualSize)) * frac)
                    let speed = Double(bytesUploaded) / elapsed
                    Task { @MainActor [weak self] in
                        self?.updateJob(jobID) { j in
                            j.phase = .uploading
                            j.progress = 0.50 + min(0.47, frac * 0.47)
                            j.transferredBytes = bytesUploaded
                            j.bytesPerSecond = speed
                        }
                    }
                }

                // Phase 3: If Move mode, remove source ONLY after destination upload succeeded
                if mode == .move {
                    await MainActor.run {
                        self?.updateJob(jobID) { $0.phase = .cleaningSource; $0.progress = 0.98 }
                    }
                    try await Self.deleteFromSource(source: source, remotePath: remotePath, extraID: extraID)
                }

                await MainActor.run {
                    HapticTap.success()
                    self?.updateJob(jobID) { j in
                        j.phase = .completed
                        j.progress = 1.0
                        j.bytesPerSecond = 0
                    }
                }
            } catch is CancellationError {
                await MainActor.run {
                    self?.updateJob(jobID) { j in
                        j.phase = .cancelled
                        j.bytesPerSecond = 0
                    }
                }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    self?.updateJob(jobID) { j in
                        j.phase = .failed(error.localizedDescription)
                        j.bytesPerSecond = 0
                    }
                }
            }
        }
        activeTasks[jobID] = task
        return jobID
    }

    func cancel(jobID: UUID) {
        activeTasks[jobID]?.cancel()
        activeTasks.removeValue(forKey: jobID)
        updateJob(jobID) { j in
            if !j.phase.isFinished {
                j.phase = .cancelled
                j.bytesPerSecond = 0
            }
        }
        let dir = stagingRootURL.appendingPathComponent(jobID.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: dir)
    }

    func clearFinishedJobs() {
        jobs.removeAll { $0.phase.isFinished }
    }

    func job(id: UUID) -> CrossServerTransferJob? {
        jobs.first { $0.id == id }
    }

    private func updateJob(_ id: UUID, mutate: (inout CrossServerTransferJob) -> Void) {
        guard let idx = jobs.firstIndex(where: { $0.id == id }) else { return }
        mutate(&jobs[idx])
    }

    // MARK: - Source / Destination Transfer Bridges

    private nonisolated static func fetchFromSource(
        source: CrossServerEndpoint,
        remotePath: String,
        extraID: String?,
        fileName: String,
        destinationURL: URL,
        onProgress: @escaping @Sendable (Double, Int64, Int64) -> Void
    ) async throws -> URL {
        switch source {
        case .localFolder(_, _, let rootURL):
            let candidate = remotePath.hasPrefix("/")
                ? URL(fileURLWithPath: remotePath)
                : rootURL.appendingPathComponent(remotePath)
            guard FileManager.default.fileExists(atPath: candidate.path) else {
                throw RemoteProtocolError.fileNotFound(candidate.lastPathComponent)
            }
            let size = LocalTrashManager.computeItemSize(at: candidate)
            onProgress(1.0, size, size)
            return candidate

        case .ftp(_, _, let cfg):
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            let size = (try? await client.fileSize(remotePath: remotePath)) ?? 0
            try await client.download(remotePath: remotePath, to: destinationURL) { frac in
                onProgress(frac, Int64(Double(size) * frac), size)
            }
            return destinationURL

        case .sftp(_, _, let cfg):
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            let size = Int64((try? await client.stat(remotePath: remotePath).size) ?? 0)
            try await client.download(remotePath: remotePath, to: destinationURL) { frac in
                onProgress(frac, Int64(Double(size) * frac), size)
            }
            return destinationURL

        case .nfs(_, _, let cfg):
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            let size = Int64((try? await client.stat(remotePath: remotePath).size) ?? 0)
            try await client.download(remotePath: remotePath, to: destinationURL) { frac in
                onProgress(frac, Int64(Double(size) * frac), size)
            }
            return destinationURL

        case .cloudProfile(let profile):
            let secret = LinkedStorageVault.load(for: profile.id)
            let ticket = try await CloudStorageRouter.shared.resolveStream(
                remotePath: remotePath,
                extraID: extraID,
                suggestedName: fileName,
                profile: profile,
                secret: secret
            )
            if ticket.url.isFileURL {
                let accessed = ticket.url.startAccessingSecurityScopedResource()
                defer { if accessed { ticket.url.stopAccessingSecurityScopedResource() } }
                try FileManager.default.copyItem(at: ticket.url, to: destinationURL)
                let size = LocalTrashManager.computeItemSize(at: destinationURL)
                onProgress(1.0, size, size)
                return destinationURL
            }

            var req = URLRequest(url: ticket.url)
            req.timeoutInterval = 600
            for (k, v) in ticket.headers {
                req.setValue(v, forHTTPHeaderField: k)
            }

            let delegate = CrossServerDownloadDelegate(destinationURL: destinationURL) { done, expected in
                let frac = expected > 0 ? min(0.99, Double(done) / Double(expected)) : 0.35
                onProgress(frac, done, expected)
            }
            let cfg = URLSessionConfiguration.ephemeral
            cfg.timeoutIntervalForResource = 3600
            let session = URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
            defer { session.invalidateAndCancel() }

            let task = session.downloadTask(with: req)
            let (_, resp): (URL, URLResponse) = try await withTaskCancellationHandler {
                try await withCheckedThrowingContinuation { cont in
                    delegate.attach(cont)
                    task.resume()
                }
            } onCancel: {
                task.cancel()
            }
            if let http = resp as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw RemoteProtocolError.remoteRejected(http.statusCode, "Tải từ \(profile.name) thất bại.")
            }
            let size = LocalTrashManager.computeItemSize(at: destinationURL)
            onProgress(1.0, size, size)
            return destinationURL
        }
    }

    private nonisolated static func pushToDestination(
        localFileURL: URL,
        fileName: String,
        destination: CrossServerEndpoint,
        destinationDirectory: String,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let cleanDir = destinationDirectory.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        let cleanName = LinkedStoragePathBuilder.sanitizeSegment(fileName, fallback: localFileURL.lastPathComponent, maxLength: 140)
        let joinedRel = cleanDir.isEmpty ? cleanName : "\(cleanDir)/\(cleanName)"

        switch destination {
        case .localFolder(_, _, let rootURL):
            let targetDir = cleanDir.isEmpty ? rootURL : rootURL.appendingPathComponent(cleanDir, isDirectory: true)
            try FileManager.default.createDirectory(at: targetDir, withIntermediateDirectories: true)
            var targetURL = targetDir.appendingPathComponent(cleanName, isDirectory: false)
            if FileManager.default.fileExists(atPath: targetURL.path) {
                let ext = targetURL.pathExtension
                let stem = targetURL.deletingPathExtension().lastPathComponent
                let stamp = Int(Date().timeIntervalSince1970)
                targetURL = targetDir.appendingPathComponent(ext.isEmpty ? "\(stem)_\(stamp)" : "\(stem)_\(stamp).\(ext)")
            }
            try FileManager.default.copyItem(at: localFileURL, to: targetURL)
            onProgress(1.0)

        case .ftp(_, _, let cfg):
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: "/\(joinedRel)", onProgress: onProgress)

        case .sftp(_, _, let cfg):
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: "/\(joinedRel)", onProgress: onProgress)

        case .nfs(_, _, let cfg):
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.upload(localURL: localFileURL, to: "/\(joinedRel)", onProgress: onProgress)

        case .cloudProfile(let profile):
            let secret = LinkedStorageVault.load(for: profile.id)
            _ = try await CloudStorageRouter.shared.upload(
                localFileURL: localFileURL,
                relativePath: joinedRel,
                profile: profile,
                secret: secret,
                onProgress: onProgress
            )
        }
    }

    private nonisolated static func deleteFromSource(
        source: CrossServerEndpoint,
        remotePath: String,
        extraID: String?
    ) async throws {
        switch source {
        case .localFolder(_, _, let rootURL):
            let candidate = remotePath.hasPrefix("/")
                ? URL(fileURLWithPath: remotePath)
                : rootURL.appendingPathComponent(remotePath)
            await MainActor.run {
                _ = try? LocalTrashManager.shared.moveToTrash(at: candidate)
            }

        case .ftp(_, _, let cfg):
            let client = FTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: false)

        case .sftp(_, _, let cfg):
            let client = SFTPClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: false)

        case .nfs(_, _, let cfg):
            let client = NFSClient(config: cfg)
            defer { Task { await client.disconnect() } }
            try await client.delete(path: remotePath, isDirectory: false)

        case .cloudProfile(let profile):
            let secret = LinkedStorageVault.load(for: profile.id)
            try await CloudStorageRouter.shared.deleteRemotePath(extraID ?? remotePath, profile: profile, secret: secret)
        }
    }

    private func loadSavedExtendedServers() {
        guard let data = try? Data(contentsOf: serversConfigURL),
              let decoded = try? JSONDecoder().decode([SavedExtendedRemoteServer].self, from: data) else {
            savedExtendedServers = []
            return
        }
        savedExtendedServers = decoded
    }

    private func persistSavedExtendedServers() {
        try? FileManager.default.createDirectory(at: serversConfigURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(savedExtendedServers) {
            try? data.write(to: serversConfigURL, options: .atomic)
        }
    }
}

// MARK: - CrossServerCopySheet UI

struct CrossServerCopySheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let sourceEndpoint: CrossServerEndpoint
    let sourcePath: String
    let sourceExtraID: String?
    let fileName: String
    let fileSize: Int64

    @State private var coordinator = CrossServerTransferCoordinator.shared
    @State private var mode: CrossServerTransferMode = .copy
    @State private var selectedDestinationID: String = ""
    @State private var destinationDirectory: String = ""
    @State private var activeJobID: UUID?

    private var allDestinations: [CrossServerEndpoint] {
        coordinator.availableEndpoints(cloudProfiles: app.linkedStorageProfiles)
    }

    private var selectedDestination: CrossServerEndpoint? {
        allDestinations.first { $0.id == selectedDestinationID } ?? allDestinations.first
    }

    private var activeJob: CrossServerTransferJob? {
        guard let activeJobID else { return nil }
        return coordinator.job(id: activeJobID)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    sourceSummaryCard
                    modePickerCard
                    destinationPickerCard
                    destinationPathCard

                    if let job = activeJob {
                        liveProgressCard(job)
                    }

                    startButton
                }
                .padding(16)
            }
            .scrollContentBackground(.hidden)
            .navigationTitle("Chuyển giữa Máy chủ")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .onAppear {
                if selectedDestinationID.isEmpty {
                    let firstOther = allDestinations.first { $0.id != sourceEndpoint.id } ?? allDestinations.first
                    if let firstOther {
                        selectedDestinationID = firstOther.id
                        destinationDirectory = firstOther.defaultDirectory
                    }
                }
            }
        }
    }

    private var sourceSummaryCard: some View {
        HStack(spacing: 12) {
            MeineIconBadge(
                systemName: sourceEndpoint.symbol,
                tint: app.theme.filledAccentColor,
                size: 42,
                cornerRadius: 12
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(fileName)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text("Từ: \(sourceEndpoint.displayName)")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                    if fileSize > 0 {
                        Text("· \(OfflineDownloadManager.formatBytes(fileSize))")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                }
            }
            Spacer()
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private var modePickerCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Chế độ truyền tải")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)
            Picker("Chế độ", selection: $mode) {
                Text("Sao chép").tag(CrossServerTransferMode.copy)
                Text("Di chuyển").tag(CrossServerTransferMode.move)
            }
            .pickerStyle(.segmented)
            Text(mode.title)
                .font(.caption2)
                .foregroundStyle(app.theme.secondaryInkColor)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private var destinationPickerCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Chọn máy chủ / kho đích (\(allDestinations.count))")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)

            ForEach(allDestinations) { dest in
                let isSelected = selectedDestination?.id == dest.id
                Button {
                    HapticTap.light()
                    selectedDestinationID = dest.id
                    destinationDirectory = dest.defaultDirectory
                } label: {
                    HStack(spacing: 10) {
                        MeineIconBadge(
                            systemName: dest.symbol,
                            tint: isSelected ? app.theme.filledAccentColor : app.theme.secondaryInkColor,
                            size: 34,
                            cornerRadius: 9
                        )
                        VStack(alignment: .leading, spacing: 2) {
                            Text(dest.displayName)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Text(dest.subtitle)
                                .font(.caption2)
                                .foregroundStyle(app.theme.secondaryInkColor)
                                .lineLimit(1)
                        }
                        Spacer()
                        Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                            .foregroundStyle(isSelected ? app.theme.filledAccentColor : app.theme.secondaryInkColor)
                    }
                    .padding(10)
                    .background(
                        isSelected ? app.theme.filledAccentColor.opacity(0.12) : app.theme.elevatedSurfaceColor,
                        in: RoundedRectangle(cornerRadius: 14, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(isSelected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: isSelected ? 1.2 : 0.75)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private var destinationPathCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Thư mục đích")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)
            TextField("/MeineDownloads hoặc để trống cho thư mục gốc", text: $destinationDirectory)
                .font(.caption)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .padding(.horizontal, 12)
                .frame(minHeight: 40)
                .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func liveProgressCard(_ job: CrossServerTransferJob) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                if !job.phase.isFinished {
                    ProgressView().controlSize(.small)
                } else {
                    Image(systemName: job.phase == .completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundStyle(job.phase == .completed ? app.theme.successColor : app.theme.destructiveColor)
                }
                Text(job.phase.label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                Text("\(Int((job.progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }

            ProgressView(value: job.progress)
                .tint(job.phase == .completed ? app.theme.successColor : app.theme.filledAccentColor)

            HStack {
                if job.totalBytes > 0 {
                    Text("\(OfflineDownloadManager.formatBytes(job.transferredBytes)) / \(OfflineDownloadManager.formatBytes(job.totalBytes))")
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer()
                if job.bytesPerSecond > 1024 {
                    Text("\(OfflineDownloadManager.formatBytes(Int64(job.bytesPerSecond)))/s")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                }
            }

            if !job.phase.isFinished {
                Button(role: .destructive) {
                    HapticTap.warning()
                    coordinator.cancel(jobID: job.id)
                } label: {
                    Label("Huỷ truyền tải", systemImage: "xmark.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 36)
                        .background(app.theme.destructiveColor, in: app.theme.pillShape())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.filledAccentColor.opacity(0.35))
    }

    private var startButton: some View {
        let isBusy = activeJob.map { !$0.phase.isFinished } ?? false
        return Button {
            guard let dest = selectedDestination else { return }
            HapticTap.medium()
            activeJobID = coordinator.startTransfer(
                source: sourceEndpoint,
                remotePath: sourcePath,
                extraID: sourceExtraID,
                fileName: fileName,
                fileSize: fileSize,
                destination: dest,
                destinationDirectory: destinationDirectory,
                mode: mode
            )
        } label: {
            Label(mode.actionLabel, systemImage: mode == .copy ? "doc.on.doc.fill" : "arrow.right.doc.on.clipboard")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(app.theme.filledAccentInkColor)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(app.theme.filledAccentColor, in: app.theme.pillShape())
        }
        .buttonStyle(.plain)
        .disabled(isBusy || selectedDestination == nil)
        .opacity((isBusy || selectedDestination == nil) ? 0.55 : 1.0)
    }
}
