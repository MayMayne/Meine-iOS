import AVFoundation
import Foundation
import UIKit
import UniformTypeIdentifiers

// MARK: - Shared Magic-Byte & Cloud Host Type Sniffer

enum CloudMediaTypeSniffer {
    struct DetectedType: Sendable, Equatable {
        var mimeType: String
        var uti: String
        var fileExtension: String
    }

    static func infer(
        dataPrefix: Data? = nil,
        serverContentType: String? = nil,
        contentDisposition: String? = nil,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        upstreamURL: URL? = nil
    ) -> DetectedType? {
        // 1) Magic bytes (highest fidelity; defeats Google Drive's generic `application/octet-stream`)
        if let bytes = dataPrefix, bytes.count >= 4 {
            let b = [UInt8](bytes.prefix(384))
            // HLS M3U8 text header (`#EXTM3U`, optional UTF-8 BOM)
            if b.count >= 7 {
                let startIdx = (b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) ? 3 : 0
                if b.count >= startIdx + 7,
                   let tag = String(bytes: b[startIdx..<(startIdx + 7)], encoding: .ascii),
                   tag == "#EXTM3U" {
                    return DetectedType(mimeType: "application/vnd.apple.mpegurl", uti: "public.m3u-playlist", fileExtension: "m3u8")
                }
            }
            // ISO BMFF (`....ftyp`) -> MP4 / M4V / M4A / MOV
            if b.count >= 12 && b[4] == 0x66 && b[5] == 0x74 && b[6] == 0x79 && b[7] == 0x70 {
                let brand = String(bytes: b[8..<12], encoding: .ascii)?.lowercased() ?? ""
                if brand.hasPrefix("qt") {
                    return DetectedType(mimeType: "video/quicktime", uti: UTType.quickTimeMovie.identifier, fileExtension: "mov")
                }
                if brand == "m4a " || brand == "m4b " {
                    return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
                }
                if brand == "m4v " {
                    return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "m4v")
                }
                return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "mp4")
            }
            // EBML (`1A 45 DF A3`) -> WebM vs Matroska MKV
            if b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3 {
                let headerStr = String(bytes: b.prefix(64), encoding: .isoLatin1)?.lowercased() ?? ""
                if headerStr.contains("webm") {
                    let webmUTI = UTType(filenameExtension: "webm")?.identifier ?? "org.webmproject.webm"
                    return DetectedType(mimeType: "video/webm", uti: webmUTI, fileExtension: "webm")
                }
                let mkvUTI = UTType(filenameExtension: "mkv")?.identifier ?? "org.matroska.mkv"
                return DetectedType(mimeType: "video/x-matroska", uti: mkvUTI, fileExtension: "mkv")
            }
            // FLAC (`fLaC`)
            if b[0] == 0x66 && b[1] == 0x4C && b[2] == 0x61 && b[3] == 0x43 {
                return DetectedType(mimeType: "audio/flac", uti: "org.xiph.flac", fileExtension: "flac")
            }
            // Ogg (`OggS`)
            if b[0] == 0x4F && b[1] == 0x67 && b[2] == 0x67 && b[3] == 0x53 {
                return DetectedType(mimeType: "audio/ogg", uti: "org.xiph.ogg", fileExtension: "ogg")
            }
            // ID3 / MP3 frame sync (`FF FB`, `FF F3`, `FF F2`)
            if (b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33) ||
               (b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 && (b[1] & 0x06) != 0) {
                return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
            }
            // RIFF (`AVI ` vs `WAVE`)
            if b.count >= 12 && b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 {
                let fourCC = String(bytes: b[8..<12], encoding: .ascii) ?? ""
                if fourCC == "AVI " {
                    return DetectedType(mimeType: "video/x-msvideo", uti: UTType.avi.identifier, fileExtension: "avi")
                }
                if fourCC == "WAVE" {
                    return DetectedType(mimeType: "audio/wav", uti: UTType.wav.identifier, fileExtension: "wav")
                }
            }
            // FLV (`FLV\x01`)
            if b[0] == 0x46 && b[1] == 0x4C && b[2] == 0x56 {
                return DetectedType(mimeType: "video/x-flv", uti: "com.adobe.flash-video", fileExtension: "flv")
            }
            // MPEG-TS (`0x47` sync byte spaced every 188 bytes at offset 0 & 188, or 192-byte M2TS at offset 4 & 196)
            if (b.count >= 189 && b[0] == 0x47 && b[188] == 0x47)
                || (b.count >= 197 && b[4] == 0x47 && b[196] == 0x47) {
                return DetectedType(mimeType: "video/mp2t", uti: UTType.mpeg2TransportStream.identifier, fileExtension: "ts")
            }
        }

        // 2) Content-Disposition filename extension
        if let disp = contentDisposition, !disp.isEmpty,
           let extracted = extractFilename(fromContentDisposition: disp) {
            let ext = (extracted as NSString).pathExtension.lowercased()
            if let hit = fromExtension(ext) { return hit }
        }

        // 3) Server MIME (when non-generic & non-HTML)
        if let ct = serverContentType?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           !ct.isEmpty,
           !ct.hasPrefix("application/octet-stream"),
           !ct.hasPrefix("binary/octet-stream"),
           !ct.hasPrefix("application/force-download"),
           !ct.contains("text/html") {
            let pureMime = ct.split(separator: ";").first.map(String.init)?.trimmingCharacters(in: .whitespaces) ?? ct
            if let hit = fromMime(pureMime) { return hit }
        }

        // 4) Filename / URL / Badge hints
        if let filenameHint, !filenameHint.isEmpty {
            let ext = (filenameHint as NSString).pathExtension.lowercased()
            if let hit = fromExtension(ext) { return hit }
        }
        if let upstreamURL {
            let ext = upstreamURL.pathExtension.lowercased()
            if let hit = fromExtension(ext) { return hit }
        }
        if let badgeHint, !badgeHint.isEmpty {
            let clean = badgeHint.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if let hit = fromExtension(clean) { return hit }
            let ext = (clean as NSString).pathExtension.lowercased()
            if let hit = fromExtension(ext) { return hit }
        }
        return nil
    }

    static func fromExtension(_ ext: String) -> DetectedType? {
        switch ext.lowercased() {
        case "mp4":
            return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "mp4")
        case "m4v":
            return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "m4v")
        case "mov":
            return DetectedType(mimeType: "video/quicktime", uti: UTType.quickTimeMovie.identifier, fileExtension: "mov")
        case "mkv":
            return DetectedType(mimeType: "video/x-matroska", uti: UTType(filenameExtension: "mkv")?.identifier ?? "org.matroska.mkv", fileExtension: "mkv")
        case "webm":
            return DetectedType(mimeType: "video/webm", uti: UTType(filenameExtension: "webm")?.identifier ?? "org.webmproject.webm", fileExtension: "webm")
        case "avi":
            return DetectedType(mimeType: "video/x-msvideo", uti: UTType.avi.identifier, fileExtension: "avi")
        case "ts", "mts", "m2ts":
            return DetectedType(mimeType: "video/mp2t", uti: UTType.mpeg2TransportStream.identifier, fileExtension: "ts")
        case "flv":
            return DetectedType(mimeType: "video/x-flv", uti: "com.adobe.flash-video", fileExtension: "flv")
        case "mp3":
            return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
        case "m4a", "aac":
            return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
        case "flac":
            return DetectedType(mimeType: "audio/flac", uti: "org.xiph.flac", fileExtension: "flac")
        case "wav":
            return DetectedType(mimeType: "audio/wav", uti: UTType.wav.identifier, fileExtension: "wav")
        case "ogg", "opus":
            return DetectedType(mimeType: "audio/ogg", uti: "org.xiph.ogg", fileExtension: "ogg")
        default:
            return nil
        }
    }

    static func fromMime(_ mime: String) -> DetectedType? {
        switch mime.lowercased() {
        case "video/mp4":
            return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "mp4")
        case "video/x-m4v":
            return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "m4v")
        case "video/quicktime":
            return DetectedType(mimeType: "video/quicktime", uti: UTType.quickTimeMovie.identifier, fileExtension: "mov")
        case "video/x-matroska", "application/x-matroska":
            return DetectedType(mimeType: "video/x-matroska", uti: UTType(filenameExtension: "mkv")?.identifier ?? "org.matroska.mkv", fileExtension: "mkv")
        case "video/webm":
            return DetectedType(mimeType: "video/webm", uti: UTType(filenameExtension: "webm")?.identifier ?? "org.webmproject.webm", fileExtension: "webm")
        case "video/x-msvideo":
            return DetectedType(mimeType: "video/x-msvideo", uti: UTType.avi.identifier, fileExtension: "avi")
        case "video/mp2t":
            return DetectedType(mimeType: "video/mp2t", uti: UTType.mpeg2TransportStream.identifier, fileExtension: "ts")
        case "audio/mpeg", "audio/mp3":
            return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
        case "audio/mp4", "audio/m4a", "audio/aac", "audio/x-m4a":
            return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
        case "audio/flac", "audio/x-flac":
            return DetectedType(mimeType: "audio/flac", uti: "org.xiph.flac", fileExtension: "flac")
        case "audio/wav", "audio/x-wav":
            return DetectedType(mimeType: "audio/wav", uti: UTType.wav.identifier, fileExtension: "wav")
        case "audio/ogg", "audio/opus":
            return DetectedType(mimeType: "audio/ogg", uti: "org.xiph.ogg", fileExtension: "ogg")
        default:
            return nil
        }
    }

    static func extractFilename(fromContentDisposition header: String) -> String? {
        guard let m = header.range(of: #"filename\*?=(?:UTF-8'')?["']?([^"';\r\n]+)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        var fname = String(header[m])
        if let eq = fname.lastIndex(of: "=") {
            fname = String(fname[fname.index(after: eq)...])
        }
        fname = fname
            .replacingOccurrences(of: "UTF-8''", with: "", options: .caseInsensitive)
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"' \t\r\n"))
        return fname.removingPercentEncoding ?? fname
    }

    static func isCloudHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        let cloudHints = [
            "drive.google.com", "drive.usercontent.google.com", "usercontent.google.com",
            "docs.google.com", "googleusercontent.com", "googleapis.com",
            "1drv.ms", "onedrive.live.com", "sharepoint.com",
            "dropbox.com", "dropboxusercontent.com",
            "pcloud.com", "pcloud.link",
            "pixeldrain.com", "pixeldrain.net",
            "gofile.io", "yandex.", "yadi.sk", "mediafire.com", "mega.nz"
        ]
        return cloudHints.contains(where: { host.contains($0) })
    }

    /// Identifies ephemeral single-use CDN redirect URLs (such as Google Drive's `doc-*.googleusercontent.com/.../securesc`)
    /// that must NEVER be cached as persistent target URLs for subsequent HTTP Range seeks.
    static func isEphemeralRedirectURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let query = (url.query ?? "").lowercased()
        if host.hasSuffix(".googleusercontent.com") && host != "drive.usercontent.google.com" {
            return true
        }
        if path.contains("/securesc") || query.contains("authuser=") || query.contains("x-amz-signature=") || query.contains("e=") && host.contains("googleusercontent") {
            return true
        }
        return false
    }
}

// MARK: - Unified 2MB Parallel Read-Ahead Chunk Buffer (Shared by AVPlayer & VLCKit)

/// High-throughput, bounded-RAM streaming chunk cache & parallel read-ahead engine for Google Drive & Cloud video/audio.
/// Features:
/// - Canonical `gdrive:<fileID>` keying so prewarm, AVPlayer, and VLCKit share metadata, hot CDN URLs, and cached chunks (0 duplicate probes)
/// - Aligned 2 MB chunks with progressive packet streaming (playback starts immediately on first packets, never waits for 2 MB)
/// - 3 parallel speculative read-ahead workers (6–8 MB ahead in RAM) defeating Google Drive single-connection throttling
/// - Short-TTL (210s) in-RAM `hotCDNURL` fast-path skipping per-chunk `drive.usercontent.google.com` 302 redirects, with transparent fallback on 401/403/404/410/HTML
/// - Never cancels bounded Range `URLSessionDataTask` inside `didReceive data`, preserving HTTP/2 & TLS keep-alive pooling
/// - Pinned Head 2 MB + Tail 2 MB (MP4 `moov` / MKV `Cues`), 28 MB RAM cap per stream, auto-purged on memory warning
final class CloudMediaChunkBuffer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = CloudMediaChunkBuffer()

    static let chunkSize: Int64 = 1_048_576 // 1 MB aligned chunks (optimal Drive throughput x low 512 KB avg seek prefix!)
    static let maxChunksPerStream = 32 // 32 MB RAM cap per active stream
    static let maxCachedStreams = 2
    static let readAheadCount = 4 // 4 MB parallel lookahead ahead of cursor (5 concurrent HTTP/2 streams defeat Drive single-socket throttling!)
    static let behindCursorPinChunks = 4 // Keep 4 MB behind cursor pinned for 0ms ±10s/±30s rewind
    static let hotCDNTTL: TimeInterval = 210 // 3.5 min in-RAM direct CDN fast-path

    struct ReaderToken: Hashable, Sendable {
        let streamKey: String
        let readerID: UInt64
    }

    struct StreamMetadataSnapshot: Sendable {
        let canonicalKey: String
        let canonicalResolvedURL: URL
        let hotCDNURL: URL?
        let contentLength: Int64?
        let detectedType: CloudMediaTypeSniffer.DetectedType?
        let cachedChunkCount: Int
        let headPrefixBytes: Int
    }

    private final class ActiveReader {
        let id: UInt64
        let streamKey: String
        let startOffset: Int64
        var cursor: Int64
        let endOffset: Int64?
        let isContentInfoOnly: Bool
        let pullPaced: Bool
        var pendingPullBytes: Int
        let dispatchQueue: DispatchQueue
        var deliveredMetadata = false
        var finished = false
        var cancelled = false
        let onMetadata: (@Sendable (Int64?, CloudMediaTypeSniffer.DetectedType) -> Void)?
        let onData: @Sendable (Data) -> Void
        let onComplete: @Sendable (Error?) -> Void

        init(
            id: UInt64,
            streamKey: String,
            startOffset: Int64,
            endOffset: Int64?,
            isContentInfoOnly: Bool,
            pullPaced: Bool,
            dispatchQueue: DispatchQueue,
            onMetadata: (@Sendable (Int64?, CloudMediaTypeSniffer.DetectedType) -> Void)?,
            onData: @escaping @Sendable (Data) -> Void,
            onComplete: @escaping @Sendable (Error?) -> Void
        ) {
            self.id = id
            self.streamKey = streamKey
            self.startOffset = startOffset
            self.cursor = startOffset
            self.endOffset = endOffset
            self.isContentInfoOnly = isContentInfoOnly
            self.pullPaced = pullPaced
            self.pendingPullBytes = 0
            self.dispatchQueue = dispatchQueue
            self.onMetadata = onMetadata
            self.onData = onData
            self.onComplete = onComplete
        }
    }

    private final class ChunkFetch {
        let streamKey: String
        let chunkIndex: Int
        let startByte: Int64
        var expectedEndByte: Int64
        let usedHotCDN: Bool
        let retryCount: Int
        let didRecoverDrive: Bool
        weak var task: URLSessionDataTask?
        var taskID: Int = 0
        var responseStatus: Int = 0
        var responseContentType: String?
        var responseContentDisposition: String?
        var parsedTotalLength: Int64?
        var isHTML = false
        var skipLeadingBytes: Int64 = 0
        var receivedServerTotal: Bool = false
        var data = Data()
        var htmlBuffer = Data()
        var sniffedType: CloudMediaTypeSniffer.DetectedType?
        var cancelledExplicitly = false
        var cancelledForHTMLCap = false
        var serverIgnoredRange = false

        init(
            streamKey: String,
            chunkIndex: Int,
            startByte: Int64,
            expectedEndByte: Int64,
            usedHotCDN: Bool,
            retryCount: Int,
            didRecoverDrive: Bool
        ) {
            self.streamKey = streamKey
            self.chunkIndex = chunkIndex
            self.startByte = startByte
            self.expectedEndByte = expectedEndByte
            self.usedHotCDN = usedHotCDN
            self.retryCount = retryCount
            self.didRecoverDrive = didRecoverDrive
        }
    }

    private final class StreamState {
        let canonicalKey: String
        var originalURL: URL
        var canonicalResolvedURL: URL
        var hotCDNURL: URL?
        var hotCDNExpiresAt: Date = .distantPast
        var filenameHint: String?
        var badgeHint: String?
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType?
        var headPrefixData: Data?
        var chunks: [Int: Data] = [:]
        var chunkLRU: [Int] = []
        var inFlight: [Int: ChunkFetch] = [:]
        var readers: [UInt64: ActiveReader] = [:]
        var resolvedAt: Date = Date()
        var isResolvingDrive: Bool = false
        var pendingDriveWaiterChunks: Set<Int> = []
        var readerGeneration: UInt64 = 0

        init(
            canonicalKey: String,
            originalURL: URL,
            canonicalResolvedURL: URL,
            filenameHint: String?,
            badgeHint: String?
        ) {
            self.canonicalKey = canonicalKey
            self.originalURL = originalURL
            self.canonicalResolvedURL = canonicalResolvedURL
            self.filenameHint = filenameHint
            self.badgeHint = badgeHint
        }

        func activeHotCDN(now: Date = Date()) -> URL? {
            guard let url = hotCDNURL, now < hotCDNExpiresAt else { return nil }
            return url
        }

        func lastChunkIndex() -> Int? {
            guard let len = contentLength, len > 0 else { return nil }
            return Int((len - 1) / CloudMediaChunkBuffer.chunkSize)
        }

        func storeCompletedChunk(_ index: Int, data: Data) {
            guard !data.isEmpty else { return }
            chunks[index] = data
            if let existing = chunkLRU.firstIndex(of: index) {
                chunkLRU.remove(at: existing)
            }
            chunkLRU.append(index)
            if index == 0 {
                // Full Chunk 0 supersedes initial probe prefix
                headPrefixData = nil
            }
            trimChunks(maxAllowed: CloudMediaChunkBuffer.maxChunksPerStream)
        }

        func trimChunks(maxAllowed: Int) {
            let tailIdx = lastChunkIndex()
            let readerChunks = readers.values.map { Int($0.cursor / CloudMediaChunkBuffer.chunkSize) }
            var protectedChunks = Set<Int>()
            protectedChunks.insert(0)
            if let tailIdx { protectedChunks.insert(tailIdx) }
            for rc in readerChunks {
                let lo = max(0, rc - CloudMediaChunkBuffer.behindCursorPinChunks)
                let hi = rc + 1
                for p in lo...hi { protectedChunks.insert(p) }
            }
            while chunks.count > maxAllowed {
                if let evictPos = chunkLRU.firstIndex(where: { !protectedChunks.contains($0) }) {
                    let evicted = chunkLRU.remove(at: evictPos)
                    chunks.removeValue(forKey: evicted)
                } else if let first = chunkLRU.first {
                    chunkLRU.removeFirst()
                    chunks.removeValue(forKey: first)
                } else {
                    break
                }
            }
        }
    }

    private let lock = NSLock()
    private var streams: [String: StreamState] = [:]
    private var streamOrder: [String] = []
    private var fetchesByTaskID: [Int: ChunkFetch] = [:]
    private var nextReaderID: UInt64 = 1
    private let callbackQueue = DispatchQueue(label: "app.meine.cloud.chunk.callbacks", qos: .userInitiated)

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.timeoutIntervalForRequest = 24
        cfg.timeoutIntervalForResource = 86_400
        cfg.waitsForConnectivity = true
        let opQueue = OperationQueue()
        opQueue.name = "app.meine.cloud.chunk.net"
        // MUST stay 1 so Foundation never dispatches `didReceive data` out-of-order for the same task!
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        return URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
    }()

    private override init() {
        super.init()
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.handleMemoryWarning()
        }
    }

    /// Non-destructive memory-warning cleanup: evicts idle streams first & trims inactive chunks without killing active playback!
    func handleMemoryWarning() {
        var tasksToCancel: [URLSessionDataTask] = []
        lock.lock()
        let idleKeys = streams.compactMap { $0.value.readers.isEmpty ? $0.key : nil }
        for key in idleKeys {
            if let state = streams.removeValue(forKey: key) {
                for fetch in state.inFlight.values {
                    fetch.cancelledExplicitly = true
                    if let t = fetch.task { tasksToCancel.append(t) }
                    fetchesByTaskID.removeValue(forKey: fetch.taskID)
                }
            }
            streamOrder.removeAll { $0 == key }
        }
        for state in streams.values {
            state.trimChunks(maxAllowed: 8)
        }
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    static func canonicalKey(for url: URL) -> String {
        if let fid = DrivePublicResolver.extractFileID(from: url), !fid.isEmpty {
            return "gdrive:\(fid)"
        }
        return url.absoluteString
    }

    /// Seeds metadata, hot CDN redirect target, and initial head bytes captured during 1-RTT Drive resolution.
    func seedPrefetchedData(
        for originalURL: URL,
        resolvedURL: URL,
        hotCDNURL: URL?,
        contentLength: Int64?,
        detectedType: CloudMediaTypeSniffer.DetectedType?,
        headData: Data?,
        filenameHint: String? = nil,
        badgeHint: String? = nil
    ) {
        let key = Self.canonicalKey(for: originalURL)
        lock.lock()
        let state = getOrCreateStreamLocked(
            key: key,
            originalURL: originalURL,
            resolvedURL: resolvedURL,
            filenameHint: filenameHint,
            badgeHint: badgeHint
        )
        if !CloudMediaTypeSniffer.isEphemeralRedirectURL(resolvedURL) {
            state.canonicalResolvedURL = resolvedURL
        }
        if let hotCDNURL {
            state.hotCDNURL = hotCDNURL
            state.hotCDNExpiresAt = Date().addingTimeInterval(Self.hotCDNTTL)
        }
        if let contentLength, contentLength > 0 {
            state.contentLength = contentLength
        }
        if let detectedType {
            state.detectedType = detectedType
        }
        if let headData, !headData.isEmpty {
            if let totalLen = state.contentLength, Int64(headData.count) >= min(totalLen, Self.chunkSize) {
                state.storeCompletedChunk(0, data: Data(headData.prefix(Int(min(totalLen, Self.chunkSize)))))
            } else if state.chunks[0] == nil && headData.count > (state.headPrefixData?.count ?? 0) {
                state.headPrefixData = headData
            }
        }
        state.resolvedAt = Date()
        lock.unlock()
    }

    func cachedSnapshot(for url: URL) -> StreamMetadataSnapshot? {
        let key = Self.canonicalKey(for: url)
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        guard let state = streams[key], now.timeIntervalSince(state.resolvedAt) < 600 else { return nil }
        return StreamMetadataSnapshot(
            canonicalKey: key,
            canonicalResolvedURL: state.canonicalResolvedURL,
            hotCDNURL: state.activeHotCDN(now: now),
            contentLength: state.contentLength,
            detectedType: state.detectedType,
            cachedChunkCount: state.chunks.count,
            headPrefixBytes: state.headPrefixData?.count ?? (state.chunks[0]?.count ?? 0)
        )
    }

    /// Pre-warms ONLY lightweight 4 KB Drive confirmation & metadata (never steals multi-MB bandwidth during playback).
    func prewarm(url: URL, filenameHint: String? = nil, badgeHint: String? = nil) async {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !PlaybackBandwidthGate.isActive else { return }
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            _ = await DrivePublicResolver.resolveDirectPlayableURL(
                for: url,
                filenameHint: filenameHint,
                badgeHint: badgeHint
            )
        }
    }

    private func dispatchCallbacksLocked(_ items: [(DispatchQueue, () -> Void)]) {
        guard !items.isEmpty else { return }
        // Preserve strict per-queue FIFO ordering by enqueuing while holding `lock`!
        var idx = 0
        while idx < items.count {
            let q = items[idx].0
            var batch: [() -> Void] = [items[idx].1]
            idx += 1
            while idx < items.count && items[idx].0 === q {
                batch.append(items[idx].1)
                idx += 1
            }
            let frozen = batch
            q.async {
                for fn in frozen { fn() }
            }
        }
    }

    /// Opens a streaming reader backed by the chunk ring buffer with strictly FIFO callback dispatch.
    /// Set `pullPaced: true` for zero-bloat pull-driven consumers (e.g. `LocalMediaHeaderProxy` calling `requestNextSlice`).
    func openReader(
        for url: URL,
        resolvedTarget: URL? = nil,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        startOffset: Int64,
        endOffset: Int64?,
        isContentInfoOnly: Bool = false,
        pullPaced: Bool = false,
        callbackQueueOverride: DispatchQueue? = nil,
        onMetadata: (@Sendable (Int64?, CloudMediaTypeSniffer.DetectedType) -> Void)? = nil,
        onData: @escaping @Sendable (Data) -> Void,
        onComplete: @escaping @Sendable (Error?) -> Void
    ) -> ReaderToken {
        let key = Self.canonicalKey(for: url)
        let safeStart = max(Int64(0), startOffset)
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []

        lock.lock()
        let state = getOrCreateStreamLocked(
            key: key,
            originalURL: url,
            resolvedURL: resolvedTarget ?? url,
            filenameHint: filenameHint,
            badgeHint: badgeHint
        )
        state.readerGeneration &+= 1
        let rid = nextReaderID
        nextReaderID &+= 1
        let reader = ActiveReader(
            id: rid,
            streamKey: key,
            startOffset: safeStart,
            endOffset: endOffset,
            isContentInfoOnly: isContentInfoOnly,
            pullPaced: pullPaced,
            dispatchQueue: callbackQueueOverride ?? callbackQueue,
            onMetadata: onMetadata,
            onData: onData,
            onComplete: onComplete
        )
        state.readers[rid] = reader
        pumpReaderLocked(state: state, reader: reader, callbacks: &workItems, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        return ReaderToken(streamKey: key, readerID: rid)
    }

    /// Pull-paced consumer demand signal: releases up to `maxBytes` (default 128 KB) to `token` without ever buffering unboundedly!
    func requestNextSlice(_ token: ReaderToken, maxBytes: Int = 131_072) {
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []

        lock.lock()
        if let state = streams[token.streamKey],
           let reader = state.readers[token.readerID],
           !reader.finished && !reader.cancelled {
            reader.pendingPullBytes = max(reader.pendingPullBytes, max(16_384, maxBytes))
            pumpReaderLocked(state: state, reader: reader, callbacks: &workItems, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
            dispatchCallbacksLocked(workItems)
        }
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
    }

    func cancelReader(_ token: ReaderToken) {
        var tasksToCancel: [URLSessionDataTask] = []
        var scheduleGraceCleanup: (key: String, generation: UInt64)? = nil
        lock.lock()
        if let state = streams[token.streamKey], let reader = state.readers.removeValue(forKey: token.readerID) {
            reader.cancelled = true
            reader.finished = true
            if state.readers.isEmpty {
                // Brief 200ms orphan grace window so rapid back-to-back Range transitions (AVPlayer/VLC)
                // NEVER kill in-flight prefetches while a genuine stop/close cleans up promptly!
                let gen = state.readerGeneration
                scheduleGraceCleanup = (key: token.streamKey, generation: gen)
            } else if let anchorReader = state.readers.values.first {
                let center = Int(anchorReader.cursor / Self.chunkSize)
                cancelStalePrefetchesLocked(state: state, aroundChunk: center, tasksToCancel: &tasksToCancel)
            }
        }
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
        if let grace = scheduleGraceCleanup {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(200)) { [weak self] in
                self?.cleanupOrphanPrefetchesIfStillIdle(streamKey: grace.key, expectedGeneration: grace.generation)
            }
        }
    }

    private func cleanupOrphanPrefetchesIfStillIdle(streamKey: String, expectedGeneration: UInt64) {
        var tasksToCancel: [URLSessionDataTask] = []
        lock.lock()
        if let state = streams[streamKey],
           state.readers.isEmpty,
           state.readerGeneration == expectedGeneration {
            let tailIdx = state.lastChunkIndex()
            let orphanIndices = state.inFlight.keys.filter { idx in
                idx != 0 && idx != tailIdx
            }
            for idx in orphanIndices {
                if let fetch = state.inFlight.removeValue(forKey: idx) {
                    fetch.cancelledExplicitly = true
                    fetchesByTaskID.removeValue(forKey: fetch.taskID)
                    if let t = fetch.task { tasksToCancel.append(t) }
                }
            }
        }
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    func cancelAllReadersAndPrefetches() {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        lock.lock()
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        for state in streams.values {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            for fetch in state.inFlight.values {
                fetch.cancelledExplicitly = true
                if let t = fetch.task { tasksToCancel.append(t) }
                fetchesByTaskID.removeValue(forKey: fetch.taskID)
            }
            state.inFlight.removeAll()
            state.pendingDriveWaiterChunks.removeAll()
            state.isResolvingDrive = false
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    func evictHotCDN(for url: URL) {
        let key = Self.canonicalKey(for: url)
        lock.lock()
        if let state = streams[key] {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
        }
        lock.unlock()
    }

    func invalidate(for url: URL) {
        let key = Self.canonicalKey(for: url)
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        lock.lock()
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        if let state = streams.removeValue(forKey: key) {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            for fetch in state.inFlight.values {
                fetch.cancelledExplicitly = true
                if let t = fetch.task { tasksToCancel.append(t) }
                fetchesByTaskID.removeValue(forKey: fetch.taskID)
            }
        }
        streamOrder.removeAll { $0 == key }
        dispatchCallbacksLocked(workItems)
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    func purgeAll() {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        lock.lock()
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
        for state in streams.values {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            for fetch in state.inFlight.values {
                fetch.cancelledExplicitly = true
                if let t = fetch.task { tasksToCancel.append(t) }
            }
        }
        streams.removeAll()
        streamOrder.removeAll()
        fetchesByTaskID.removeAll()
        dispatchCallbacksLocked(workItems)
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    // MARK: - Internal Locked Engine

    private func getOrCreateStreamLocked(
        key: String,
        originalURL: URL,
        resolvedURL: URL,
        filenameHint: String?,
        badgeHint: String?
    ) -> StreamState {
        if let existing = streams[key] {
            if !CloudMediaTypeSniffer.isEphemeralRedirectURL(resolvedURL),
               resolvedURL != existing.originalURL {
                existing.canonicalResolvedURL = resolvedURL
            }
            if existing.filenameHint == nil, let fn = filenameHint { existing.filenameHint = fn }
            if existing.badgeHint == nil, let bg = badgeHint { existing.badgeHint = bg }
            if let idx = streamOrder.firstIndex(of: key) { streamOrder.remove(at: idx) }
            streamOrder.append(key)
            return existing
        }
        let canon = CloudMediaTypeSniffer.isEphemeralRedirectURL(resolvedURL) ? originalURL : resolvedURL
        let created = StreamState(
            canonicalKey: key,
            originalURL: originalURL,
            canonicalResolvedURL: canon,
            filenameHint: filenameHint,
            badgeHint: badgeHint
        )
        streams[key] = created
        streamOrder.append(key)
        while streamOrder.count > Self.maxCachedStreams {
            let oldest = streamOrder.removeFirst()
            if let oldState = streams[oldest], oldState.readers.isEmpty {
                for fetch in oldState.inFlight.values {
                    fetch.cancelledExplicitly = true
                    fetch.task?.cancel()
                    fetchesByTaskID.removeValue(forKey: fetch.taskID)
                }
                streams.removeValue(forKey: oldest)
            } else {
                // Keep active stream at tail if still being read
                streamOrder.append(oldest)
                break
            }
        }
        return created
    }

    private func pumpAllReadersLocked(
        state: StreamState,
        callbacks: inout [(DispatchQueue, () -> Void)],
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask]
    ) {
        let activeReaders = Array(state.readers.values)
        for reader in activeReaders where !reader.finished && !reader.cancelled {
            pumpReaderLocked(
                state: state,
                reader: reader,
                callbacks: &callbacks,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel
            )
        }
    }

    private func pumpReaderLocked(
        state: StreamState,
        reader: ActiveReader,
        callbacks: inout [(DispatchQueue, () -> Void)],
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask]
    ) {
        guard !reader.finished && !reader.cancelled else { return }
        let q = reader.dispatchQueue

        // 1) Deliver metadata as soon as contentLength or detectedType is ready (once >=12 bytes arrive, response headers have already set contentLength if server provided it)
        if !reader.deliveredMetadata,
           let type = state.detectedType,
           (state.contentLength != nil || reader.startOffset > 0 || state.chunks[0] != nil || (state.inFlight[0]?.data.count ?? 0) >= 12) {
            reader.deliveredMetadata = true
            let len = state.contentLength
            if let onMeta = reader.onMetadata {
                callbacks.append((q, { onMeta(len, type) }))
            }
        }

        if reader.isContentInfoOnly {
            if reader.deliveredMetadata {
                reader.finished = true
                state.readers.removeValue(forKey: reader.id)
                let cb = reader.onComplete
                callbacks.append((q, { cb(nil) }))
                return
            }
            if state.chunks[0] == nil && state.inFlight[0] == nil && !state.isResolvingDrive {
                if let t = startChunkFetchLocked(state: state, chunkIndex: 0, retryCount: 0, didRecoverDrive: false) {
                    tasksToResume.append(t)
                }
            }
            return
        }

        // 2) Compute effective upper bound clamped to known file length
        var targetEnd: Int64? = reader.endOffset
        if let totalLen = state.contentLength {
            if let tEnd = targetEnd {
                targetEnd = min(tEnd, totalLen)
            } else {
                targetEnd = totalLen
            }
            if reader.cursor >= totalLen {
                if !reader.deliveredMetadata {
                    let fallbackType = state.detectedType ?? Self.fallbackDetectedType(for: state)
                    reader.deliveredMetadata = true
                    if let onMeta = reader.onMetadata {
                        callbacks.append((q, { onMeta(totalLen, fallbackType) }))
                    }
                }
                reader.finished = true
                state.readers.removeValue(forKey: reader.id)
                let cb = reader.onComplete
                callbacks.append((q, { cb(nil) }))
                return
            }
        }

        // 3) Drain available bytes sequentially from headPrefixData, completed chunks, or in-flight chunks
        // (respecting pull-paced consumer allowance when `reader.pullPaced == true` so loopback writers never bloat RAM!)
        var progressed = true
        while progressed && !reader.finished && !reader.cancelled {
            progressed = false
            if let tEnd = targetEnd, reader.cursor >= tEnd {
                if !reader.deliveredMetadata, let onMeta = reader.onMetadata {
                    reader.deliveredMetadata = true
                    let fallbackType = state.detectedType ?? Self.fallbackDetectedType(for: state)
                    let len = state.contentLength
                    callbacks.append((q, { onMeta(len, fallbackType) }))
                }
                reader.finished = true
                state.readers.removeValue(forKey: reader.id)
                let cb = reader.onComplete
                callbacks.append((q, { cb(nil) }))
                let nextChunk = Int(reader.cursor / Self.chunkSize)
                scheduleReadAheadLocked(state: state, fromChunk: nextChunk, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
                return
            }

            if reader.pullPaced && reader.pendingPullBytes <= 0 {
                break
            }
            let maxEmitThisStep: Int64 = reader.pullPaced ? Int64(reader.pendingPullBytes) : Int64.max

            // Fast-path A: initial seeded prefix from 1-RTT Drive probe (serves leading bytes in 0ms!)
            if state.chunks[0] == nil,
               let prefix = state.headPrefixData,
               (reader.onMetadata == nil || reader.deliveredMetadata || state.contentLength != nil),
               reader.cursor < Int64(prefix.count) {
                if !reader.deliveredMetadata, let onMeta = reader.onMetadata {
                    reader.deliveredMetadata = true
                    let detected = state.detectedType ?? Self.fallbackDetectedType(for: state)
                    let len = state.contentLength
                    callbacks.append((q, { onMeta(len, detected) }))
                }
                let rawAvailEnd = min(Int64(prefix.count), targetEnd ?? Int64(prefix.count))
                let availEnd = min(rawAvailEnd, reader.cursor + maxEmitThisStep)
                if availEnd > reader.cursor {
                    let slice = Data(prefix[Int(reader.cursor)..<Int(availEnd)])
                    reader.cursor = availEnd
                    if reader.pullPaced { reader.pendingPullBytes = 0 }
                    let onData = reader.onData
                    callbacks.append((q, { onData(slice) }))
                    progressed = !reader.pullPaced
                    continue
                }
            }

            let chunkIdx = Int(reader.cursor / Self.chunkSize)
            let chunkStart = Int64(chunkIdx) * Self.chunkSize
            let localOffset = Int(reader.cursor - chunkStart)

            // Fast-path B: completed aligned 1 MB chunk in RAM
            if let chunkData = state.chunks[chunkIdx] {
                if let pos = state.chunkLRU.firstIndex(of: chunkIdx) {
                    state.chunkLRU.remove(at: pos)
                    state.chunkLRU.append(chunkIdx)
                }
                if localOffset < chunkData.count {
                    let chunkAvailEnd = chunkStart + Int64(chunkData.count)
                    let rawTakeEnd = min(chunkAvailEnd, targetEnd ?? chunkAvailEnd)
                    let takeEnd = min(rawTakeEnd, reader.cursor + maxEmitThisStep)
                    let takeCount = Int(takeEnd - reader.cursor)
                    if takeCount > 0 {
                        let slice = Data(chunkData[localOffset..<(localOffset + takeCount)])
                        reader.cursor = takeEnd
                        if reader.pullPaced { reader.pendingPullBytes = 0 }
                        let onData = reader.onData
                        callbacks.append((q, { onData(slice) }))
                        progressed = !reader.pullPaced
                        continue
                    }
                } else {
                    // Hit EOF inside short final chunk
                    reader.finished = true
                    state.readers.removeValue(forKey: reader.id)
                    let cb = reader.onComplete
                    callbacks.append((q, { cb(nil) }))
                    return
                }
            }

            // Fast-path C: progressive streaming directly from in-flight chunk buffer (0ms packet forwarding!)
            if let fetch = state.inFlight[chunkIdx], !fetch.isHTML, fetch.responseStatus < 400 {
                if localOffset < fetch.data.count {
                    let inFlightAvailEnd = chunkStart + Int64(fetch.data.count)
                    let rawTakeEnd = min(inFlightAvailEnd, targetEnd ?? inFlightAvailEnd)
                    let takeEnd = min(rawTakeEnd, reader.cursor + maxEmitThisStep)
                    let takeCount = Int(takeEnd - reader.cursor)
                    if takeCount > 0 {
                        let slice = Data(fetch.data[localOffset..<(localOffset + takeCount)])
                        reader.cursor = takeEnd
                        if reader.pullPaced { reader.pendingPullBytes = 0 }
                        let onData = reader.onData
                        callbacks.append((q, { onData(slice) }))
                        progressed = !reader.pullPaced
                        continue
                    }
                }
            }
        }

        if let tEnd = targetEnd, reader.cursor >= tEnd {
            reader.finished = true
            state.readers.removeValue(forKey: reader.id)
            let cb = reader.onComplete
            callbacks.append((q, { cb(nil) }))
            // Still schedule read-ahead past this bounded AVPlayer request so the next request hits RAM in 0ms!
            let nextChunk = Int(reader.cursor / Self.chunkSize)
            scheduleReadAheadLocked(state: state, fromChunk: nextChunk, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
            return
        }

        // 4) Ensure the required chunk at `reader.cursor` is downloading + schedule parallel read-ahead!
        let neededChunk = Int(reader.cursor / Self.chunkSize)
        if state.isResolvingDrive {
            state.pendingDriveWaiterChunks.insert(neededChunk)
            return
        }

        // Cancel stale far-away speculative prefetch chunks that no reader needs anymore (frees connections on seek!)
        cancelStalePrefetchesLocked(state: state, aroundChunk: neededChunk, tasksToCancel: &tasksToCancel)

        let neededChunkHasData = state.chunks[neededChunk] != nil
            || !(state.inFlight[neededChunk]?.data.isEmpty ?? true)
        if state.chunks[neededChunk] == nil && state.inFlight[neededChunk] == nil {
            if let t = startChunkFetchLocked(state: state, chunkIndex: neededChunk, retryCount: 0, didRecoverDrive: false) {
                tasksToResume.append(t)
            }
        }

        // Schedule speculative parallel read-ahead chunks: cap to 1 while waiting for the first byte of a fresh seek
        // so speculative fetches never starve the primary seek chunk on Google Drive's edge connection!
        let readAheadLimit = neededChunkHasData ? Self.readAheadCount : 1
        scheduleReadAheadLocked(
            state: state,
            fromChunk: neededChunk + 1,
            maxReadAhead: readAheadLimit,
            tasksToResume: &tasksToResume,
            tasksToCancel: &tasksToCancel
        )
    }

    private func cancelStalePrefetchesLocked(
        state: StreamState,
        aroundChunk center: Int,
        tasksToCancel: inout [URLSessionDataTask]
    ) {
        let readerChunks: Set<Int> = Set(state.readers.values.map { Int($0.cursor / Self.chunkSize) })
        let tailIdx = state.lastChunkIndex()
        let staleIndices = state.inFlight.keys.filter { idx in
            guard idx != 0, idx != tailIdx else { return false }
            guard !readerChunks.contains(idx) else { return false }
            return idx < center - 1 || idx > center + Self.readAheadCount + 1
        }
        for idx in staleIndices {
            if let fetch = state.inFlight.removeValue(forKey: idx) {
                fetch.cancelledExplicitly = true
                fetchesByTaskID.removeValue(forKey: fetch.taskID)
                if let t = fetch.task { tasksToCancel.append(t) }
            }
        }
    }

    private func scheduleReadAheadLocked(
        state: StreamState,
        fromChunk startChunk: Int,
        maxReadAhead: Int = CloudMediaChunkBuffer.readAheadCount,
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask]
    ) {
        guard !state.isResolvingDrive else { return }
        let effectiveAhead = max(0, min(maxReadAhead, Self.readAheadCount))
        guard effectiveAhead > 0 else { return }
        let maxChunkIdx: Int? = state.lastChunkIndex()
        // Limit total simultaneous network tasks per stream to active chunk + effectiveAhead workers
        let maxConcurrentFetches = effectiveAhead + 1
        var target = max(0, startChunk)
        let upper = startChunk + effectiveAhead
        while target < upper && state.inFlight.count < maxConcurrentFetches {
            if let maxIdx = maxChunkIdx, target > maxIdx { break }
            if state.chunks[target] == nil && state.inFlight[target] == nil {
                if let t = startChunkFetchLocked(state: state, chunkIndex: target, retryCount: 0, didRecoverDrive: false) {
                    tasksToResume.append(t)
                }
            }
            target += 1
        }
    }

    private func startChunkFetchLocked(
        state: StreamState,
        chunkIndex: Int,
        retryCount: Int,
        didRecoverDrive: Bool
    ) -> URLSessionDataTask? {
        let chunkStart = Int64(chunkIndex) * Self.chunkSize
        let rawEnd = chunkStart + Self.chunkSize
        let chunkEnd: Int64
        if let totalLen = state.contentLength, totalLen > 0 {
            if chunkStart >= totalLen { return nil }
            chunkEnd = min(rawEnd, totalLen)
        } else {
            chunkEnd = rawEnd
        }

        let hot = state.activeHotCDN()
        let targetURL = hot ?? state.canonicalResolvedURL
        let usedHot = (hot != nil)

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 24
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("bytes=\(chunkStart)-\(chunkEnd - 1)", forHTTPHeaderField: "Range")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }

        let fetch = ChunkFetch(
            streamKey: state.canonicalKey,
            chunkIndex: chunkIndex,
            startByte: chunkStart,
            expectedEndByte: chunkEnd,
            usedHotCDN: usedHot,
            retryCount: retryCount,
            didRecoverDrive: didRecoverDrive
        )
        let task = session.dataTask(with: req)
        fetch.task = task
        fetch.taskID = task.taskIdentifier
        state.inFlight[chunkIndex] = fetch
        fetchesByTaskID[task.taskIdentifier] = fetch
        return task
    }

    private static func fallbackDetectedType(for state: StreamState) -> CloudMediaTypeSniffer.DetectedType {
        CloudMediaTypeSniffer.infer(
            filenameHint: state.filenameHint,
            badgeHint: state.badgeHint,
            upstreamURL: state.originalURL
        ) ?? CloudMediaTypeSniffer.DetectedType(
            mimeType: "video/mp4",
            uti: UTType.mpeg4Movie.identifier,
            fileExtension: "mp4"
        )
    }

    // MARK: - URLSessionDataDelegate

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        SafeRedirectDelegate.shared.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: request,
            completionHandler: completionHandler
        )
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.allow)
            return
        }

        let status = http.statusCode
        let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let disp = http.value(forHTTPHeaderField: "Content-Disposition")
        var totalLen = CloudStreamResourceLoader.parseTotalContentLength(from: http)
        if totalLen == nil, status == 200, http.expectedContentLength > 0 {
            totalLen = http.expectedContentLength
        }
        let isHTML = ctype.contains("text/html") || ctype.contains("application/xhtml+xml")

        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var shouldCancelTask = false

        lock.lock()
        guard let fetch = fetchesByTaskID[dataTask.taskIdentifier],
              let state = streams[fetch.streamKey] else {
            lock.unlock()
            completionHandler(.cancel)
            return
        }

        if fetch.cancelledExplicitly {
            shouldCancelTask = true
        } else {
            fetch.responseStatus = status
            fetch.responseContentType = ctype
            fetch.responseContentDisposition = disp
            fetch.isHTML = isHTML

            if !isHTML && (200..<300).contains(status) {
                if let totalLen, totalLen > 0 {
                    fetch.parsedTotalLength = totalLen
                    fetch.receivedServerTotal = true
                    state.contentLength = totalLen
                    fetch.expectedEndByte = min(fetch.expectedEndByte, totalLen)
                }
                let expectedCap = Int(min(max(0, fetch.expectedEndByte - fetch.startByte), Self.chunkSize))
                if expectedCap > 0 {
                    fetch.data.reserveCapacity(expectedCap)
                }
                // Capture direct CDN redirect URL (e.g. `doc-*.googleusercontent.com/.../securesc`) into short-TTL RAM fast-path!
                if let finalURL = http.url, !finalURL.absoluteString.isEmpty {
                    if CloudMediaTypeSniffer.isEphemeralRedirectURL(finalURL) {
                        state.hotCDNURL = finalURL
                        state.hotCDNExpiresAt = Date().addingTimeInterval(Self.hotCDNTTL)
                    } else if finalURL != state.originalURL {
                        state.canonicalResolvedURL = finalURL
                    }
                }
                if status == 200 && fetch.startByte > 0 {
                    fetch.skipLeadingBytes = fetch.startByte
                    fetch.serverIgnoredRange = true
                } else if status == 200 && fetch.startByte == 0, let totalLen, totalLen > Self.chunkSize {
                    fetch.serverIgnoredRange = true
                }
                if state.detectedType == nil,
                   let headerInferred = CloudMediaTypeSniffer.infer(
                        dataPrefix: nil,
                        serverContentType: ctype,
                        contentDisposition: disp,
                        filenameHint: state.filenameHint,
                        badgeHint: state.badgeHint,
                        upstreamURL: state.originalURL
                   ) {
                    if fetch.chunkIndex > 0 {
                        state.detectedType = headerInferred
                    }
                    fetch.sniffedType = headerInferred
                }
                state.resolvedAt = Date()
                if state.detectedType != nil && state.contentLength != nil {
                    pumpAllReadersLocked(state: state, callbacks: &workItems, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
                }
            }
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        completionHandler(shouldCancelTask ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }

        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var shouldCancelThisTask = false

        lock.lock()
        guard let fetch = fetchesByTaskID[dataTask.taskIdentifier],
              let state = streams[fetch.streamKey] else {
            lock.unlock()
            dataTask.cancel()
            return
        }

        if fetch.cancelledExplicitly {
            lock.unlock()
            dataTask.cancel()
            return
        }

        if fetch.isHTML || fetch.responseStatus >= 400 {
            if fetch.htmlBuffer.count < 131_072 {
                fetch.htmlBuffer.append(data.prefix(131_072 - fetch.htmlBuffer.count))
            }
            if fetch.htmlBuffer.count >= 131_072 {
                fetch.cancelledForHTMLCap = true
                shouldCancelThisTask = true
            }
            lock.unlock()
            if shouldCancelThisTask { dataTask.cancel() }
            return
        }

        var usable = data
        if fetch.skipLeadingBytes > 0 {
            let toDrop = min(fetch.skipLeadingBytes, Int64(usable.count))
            fetch.skipLeadingBytes -= toDrop
            if toDrop >= Int64(usable.count) {
                lock.unlock()
                return
            }
            usable = Data(usable.dropFirst(Int(toDrop)))
        }

        let maxBytesForChunk = Int(max(0, fetch.expectedEndByte - fetch.startByte))
        let remainingAllowance = max(0, maxBytesForChunk - fetch.data.count)
        if remainingAllowance > 0 {
            if usable.count <= remainingAllowance {
                fetch.data.append(usable)
            } else {
                fetch.data.append(usable.prefix(remainingAllowance))
            }
        }

        // Only cancel early if the server IGNORED Range (HTTP 200 full-file dump) and we already filled this chunk!
        // For bounded 206 Range requests, NEVER cancel inside didReceive data so HTTP/2 & TLS sockets stay pooled!
        if fetch.serverIgnoredRange && fetch.data.count >= maxBytesForChunk {
            fetch.cancelledExplicitly = true
            shouldCancelThisTask = true
            state.inFlight.removeValue(forKey: fetch.chunkIndex)
            fetchesByTaskID.removeValue(forKey: fetch.taskID)
            state.storeCompletedChunk(fetch.chunkIndex, data: fetch.data)
        }

        // Magic-byte sniffing at Chunk 0 as soon as >= 12 bytes arrive
        if fetch.chunkIndex == 0 && (state.detectedType == nil || fetch.sniffedType == nil) && fetch.data.count >= 12 {
            let inferred = CloudMediaTypeSniffer.infer(
                dataPrefix: Data(fetch.data.prefix(256)),
                serverContentType: fetch.responseContentType,
                contentDisposition: fetch.responseContentDisposition,
                filenameHint: state.filenameHint,
                badgeHint: state.badgeHint,
                upstreamURL: state.originalURL
            ) ?? Self.fallbackDetectedType(for: state)
            fetch.sniffedType = inferred
            state.detectedType = inferred
        }

        // Immediately stream newly received packets to any waiting readers — enqueue BEFORE unlocking for strict FIFO order!
        pumpAllReadersLocked(state: state, callbacks: &workItems, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        if shouldCancelThisTask { dataTask.cancel() }
        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var triggerDriveRecovery: (streamKey: String, origURL: URL, html: String, status: Int, chunkIndex: Int, filenameHint: String?, badgeHint: String?)? = nil
        var delayedRetryChunk: (streamKey: String, chunkIndex: Int, retryCount: Int, didRecover: Bool)? = nil

        lock.lock()
        guard let fetch = fetchesByTaskID.removeValue(forKey: task.taskIdentifier),
              let state = streams[fetch.streamKey] else {
            lock.unlock()
            return
        }
        if state.inFlight[fetch.chunkIndex] === fetch {
            state.inFlight.removeValue(forKey: fetch.chunkIndex)
        }

        if fetch.cancelledExplicitly {
            lock.unlock()
            return
        }

        let status = fetch.responseStatus
        let isHTML = fetch.isHTML
        let htmlText = String(data: fetch.htmlBuffer, encoding: .utf8) ?? ""
        let isOAuthGoogleAPI = (state.canonicalResolvedURL.host ?? "").lowercased() == "www.googleapis.com"

        // 1) Hot CDN URL expired (401/403/404/410/HTML/network drop) -> clear hotCDNURL & immediately retry canonical URL!
        let hotFailed = fetch.usedHotCDN && (
            isHTML || status == 401 || status == 403 || status == 404 || status == 410 || error != nil
        )
        if hotFailed && fetch.retryCount < 2 {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            if let t = startChunkFetchLocked(
                state: state,
                chunkIndex: fetch.chunkIndex,
                retryCount: fetch.retryCount + 1,
                didRecoverDrive: fetch.didRecoverDrive
            ) {
                tasksToResume.append(t)
            }
            lock.unlock()
            for t in tasksToResume { t.resume() }
            return
        }

        // 2) Canonical Public Drive URL returned HTML virus interstitial or 403/410 -> run deduplicated Drive recovery once!
        // NEVER clobber private OAuth `www.googleapis.com` 401 with public Drive HTML recovery!
        if !isOAuthGoogleAPI && (isHTML || status == 403 || status == 410), !fetch.didRecoverDrive {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            state.pendingDriveWaiterChunks.insert(fetch.chunkIndex)
            if !state.isResolvingDrive {
                state.isResolvingDrive = true
                triggerDriveRecovery = (
                    streamKey: state.canonicalKey,
                    origURL: state.originalURL,
                    html: htmlText,
                    status: status,
                    chunkIndex: fetch.chunkIndex,
                    filenameHint: state.filenameHint,
                    badgeHint: state.badgeHint
                )
            }
            lock.unlock()
            if let rec = triggerDriveRecovery {
                runDriveRecovery(rec)
            }
            return
        }

        // 3) Transient network/5xx error -> retry up to 2x with brief backoff before failing waiting readers!
        let isCancelledErr = (error as NSError?)?.domain == NSURLErrorDomain && (error as NSError?)?.code == NSURLErrorCancelled
        let isTransientFailure = (status >= 500 || status == 429 || (error != nil && !isCancelledErr && !fetch.cancelledForHTMLCap))
        if isTransientFailure && fetch.retryCount < 2 && !state.readers.isEmpty {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            delayedRetryChunk = (
                streamKey: state.canonicalKey,
                chunkIndex: fetch.chunkIndex,
                retryCount: fetch.retryCount + 1,
                didRecover: fetch.didRecoverDrive
            )
            lock.unlock()
            if let retry = delayedRetryChunk {
                let delayMs = retry.retryCount == 1 ? 250 : 700
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
                    self?.executeDelayedChunkRetry(retry)
                }
            }
            return
        }

        // 4) Hard HTTP >= 400 or transport error -> fail readers blocked on this chunk
        if status >= 400 || (error != nil && !fetch.cancelledForHTMLCap) {
            let err: Error
            if status == 401 && isOAuthGoogleAPI {
                err = NSError(
                    domain: "app.meine.cloudstream",
                    code: 401,
                    userInfo: [
                        NSLocalizedDescriptionKey: "OAuth Access Token Google Drive đã hết hạn (60 phút). Hãy cập nhật token để xem tiếp.",
                        "httpStatus": 401
                    ]
                )
            } else if status >= 400 {
                let msg = CloudStreamResourceLoader.diagnosticErrorMessage(status: status, html: htmlText)
                err = NSError(
                    domain: "app.meine.cloudstream",
                    code: status,
                    userInfo: [NSLocalizedDescriptionKey: msg, "httpStatus": status]
                )
            } else {
                err = error ?? NSError(domain: "app.meine.cloudstream", code: -1)
            }
            failReadersOnChunkLocked(state: state, chunkIndex: fetch.chunkIndex, error: err, callbacks: &workItems)
            dispatchCallbacksLocked(workItems)
            lock.unlock()
            return
        }

        // 5) Happy path completion: commit chunk into RAM cache & pump all readers + read-ahead!
        if state.detectedType == nil {
            state.detectedType = fetch.sniffedType ?? CloudMediaTypeSniffer.infer(
                dataPrefix: fetch.chunkIndex == 0 ? Data(fetch.data.prefix(256)) : nil,
                serverContentType: fetch.responseContentType,
                contentDisposition: fetch.responseContentDisposition,
                filenameHint: state.filenameHint,
                badgeHint: state.badgeHint,
                upstreamURL: state.originalURL
            ) ?? Self.fallbackDetectedType(for: state)
        }
        if !fetch.data.isEmpty {
            if state.contentLength == nil && Int64(fetch.data.count) < Self.chunkSize {
                // Short chunk reveals exact total file length
                state.contentLength = fetch.startByte + Int64(fetch.data.count)
            }
            state.storeCompletedChunk(fetch.chunkIndex, data: fetch.data)
        } else if state.contentLength == nil {
            state.contentLength = fetch.startByte
        }

        pumpAllReadersLocked(state: state, callbacks: &workItems, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
    }

    private func executeDelayedChunkRetry(_ retry: (streamKey: String, chunkIndex: Int, retryCount: Int, didRecover: Bool)) {
        var taskToResume: URLSessionDataTask?
        lock.lock()
        if let state = streams[retry.streamKey],
           state.chunks[retry.chunkIndex] == nil,
           state.inFlight[retry.chunkIndex] == nil,
           !state.readers.isEmpty {
            taskToResume = startChunkFetchLocked(
                state: state,
                chunkIndex: retry.chunkIndex,
                retryCount: retry.retryCount,
                didRecoverDrive: retry.didRecover
            )
        }
        lock.unlock()
        taskToResume?.resume()
    }

    private func failReadersOnChunkLocked(
        state: StreamState,
        chunkIndex: Int,
        error: Error,
        callbacks: inout [(DispatchQueue, () -> Void)]
    ) {
        let affected = state.readers.values.filter { r in
            !r.finished && (r.isContentInfoOnly || Int(r.cursor / Self.chunkSize) == chunkIndex)
        }
        for r in affected {
            r.finished = true
            state.readers.removeValue(forKey: r.id)
            let cb = r.onComplete
            callbacks.append((r.dispatchQueue, { cb(error) }))
        }
    }

    private func runDriveRecovery(_ rec: (streamKey: String, origURL: URL, html: String, status: Int, chunkIndex: Int, filenameHint: String?, badgeHint: String?)) {
        let orig = rec.origURL
        let lowerHTML = rec.html.lowercased()
        let rk = DrivePublicResolver.resourceKey(from: orig.absoluteString)
        let fid = DrivePublicResolver.extractFileID(from: orig)
        // CRITICAL: Parse virus-scan confirm form BEFORE checking `servicelogin` (public Google pages include a Sign-In header link!).
        let confirmedFromHTML = DrivePublicResolver.parseConfirmDownloadURL(fromHTML: rec.html, fallbackFileID: fid, resourceKey: rk)

        if confirmedFromHTML == nil {
            if lowerHTML.contains("quota exceeded") || lowerHTML.contains("too many users have viewed") || lowerHTML.contains("quá nhiều người dùng") {
                finishDriveRecoveryWithError(
                    streamKey: rec.streamKey,
                    code: 429,
                    message: "Tệp Google Drive đã vượt giới hạn lượt tải 24 giờ của Google. Hãy thử lại sau hoặc dùng bản sao khác."
                )
                return
            }
            if lowerHTML.contains("accounts.google.com") || lowerHTML.contains("servicelogin") {
                finishDriveRecoveryWithError(
                    streamKey: rec.streamKey,
                    code: 403,
                    message: "Tệp Google Drive yêu cầu quyền truy cập. Hãy bật 'Bất kỳ ai có đường liên kết đều có thể xem'."
                )
                return
            }
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            await DrivePublicResolver.invalidateCachedDirectURL(for: orig.absoluteString)
            if let fid {
                await DrivePublicResolver.invalidateCachedDirectURL(for: "gdrive:\(fid)")
            }
            var nextURL: URL? = confirmedFromHTML
            var resolvedError: String? = nil
            if nextURL == nil && (DrivePublicResolver.isGoogleDriveDownloadURL(orig) || (orig.host?.lowercased().contains("googleusercontent.com") ?? false)) {
                let cleanCanonical = fid.flatMap { DrivePublicResolver.directDownload(fileID: $0, resourceKey: rk) } ?? orig
                await DrivePublicResolver.invalidateCachedDirectURL(for: cleanCanonical.absoluteString)
                let refreshed = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: cleanCanonical,
                    filenameHint: rec.filenameHint,
                    badgeHint: rec.badgeHint
                )
                resolvedError = refreshed.errorMessage
                nextURL = refreshed.url
            }

            if let errMsg = resolvedError {
                self.finishDriveRecoveryWithError(
                    streamKey: rec.streamKey,
                    code: rec.status > 0 ? rec.status : 403,
                    message: errMsg
                )
                return
            }
            guard let retryURL = nextURL else {
                self.finishDriveRecoveryWithError(
                    streamKey: rec.streamKey,
                    code: rec.status > 0 ? rec.status : 502,
                    message: CloudStreamResourceLoader.diagnosticErrorMessage(status: rec.status, html: rec.html)
                )
                return
            }

            var tasksToResume: [URLSessionDataTask] = []
            self.lock.lock()
            if let state = self.streams[rec.streamKey] {
                if !CloudMediaTypeSniffer.isEphemeralRedirectURL(retryURL) {
                    state.canonicalResolvedURL = retryURL
                }
                state.hotCDNURL = nil
                state.hotCDNExpiresAt = .distantPast
                state.isResolvingDrive = false
                let pending = state.pendingDriveWaiterChunks.sorted()
                state.pendingDriveWaiterChunks.removeAll()
                for cIdx in pending where state.chunks[cIdx] == nil && state.inFlight[cIdx] == nil {
                    if let t = self.startChunkFetchLocked(state: state, chunkIndex: cIdx, retryCount: 0, didRecoverDrive: true) {
                        tasksToResume.append(t)
                    }
                }
            }
            self.lock.unlock()
            for t in tasksToResume { t.resume() }
        }
    }

    private func finishDriveRecoveryWithError(streamKey: String, code: Int, message: String) {
        let err = NSError(
            domain: "app.meine.cloudstream",
            code: code,
            userInfo: [NSLocalizedDescriptionKey: message, "httpStatus": code]
        )
        var workItems: [(DispatchQueue, () -> Void)] = []
        lock.lock()
        if let state = streams[streamKey] {
            state.isResolvingDrive = false
            state.pendingDriveWaiterChunks.removeAll()
            for r in state.readers.values where !r.finished {
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()
    }
}

// MARK: - In-Process Streaming AVAssetResourceLoaderDelegate for Google Drive & Cloud Streams

/// Streams progressive Google Drive & Cloud video/audio directly to `AVPlayer` via `meine-stream://`
/// backed by `CloudMediaChunkBuffer` (2 MB aligned parallel read-ahead, hot CDN URL fast-path, pinned head/tail).
final class CloudStreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let customScheme = "meine-stream"
    static let shared = CloudStreamResourceLoader()

    fileprivate struct StreamRequestDescriptor: Sendable {
        let originalURL: URL
        let filenameHint: String?
        let badgeHint: String?
    }

    fileprivate final class LoadingRequestBox: @unchecked Sendable {
        let value: AVAssetResourceLoadingRequest
        init(_ value: AVAssetResourceLoadingRequest) { self.value = value }
    }

    fileprivate struct QueuedColdProbe {
        let requestBox: LoadingRequestBox
        let descriptor: StreamRequestDescriptor
        let startOffset: Int64
        let endOffset: Int64?
        let isContentInfoOnly: Bool
    }

    let loaderQueue = DispatchQueue(label: "app.meine.cloud.resource.loader", qos: .userInitiated)
    private let stateLock = NSLock()
    private var activeTokens: [ObjectIdentifier: CloudMediaChunkBuffer.ReaderToken] = [:]
    private var inFlightDriveProbes: [String: [QueuedColdProbe]] = [:]

    private override init() {
        super.init()
    }

    func purgeCaches() {
        CloudMediaChunkBuffer.shared.purgeAll()
    }

    func cancelActiveTransfers() {
        stateLock.lock()
        let tokens = Array(activeTokens.values)
        activeTokens.removeAll()
        let dropped = inFlightDriveProbes.values.flatMap { $0 }
        inFlightDriveProbes.removeAll()
        stateLock.unlock()

        for tok in tokens {
            CloudMediaChunkBuffer.shared.cancelReader(tok)
        }
        CloudMediaChunkBuffer.shared.cancelAllReadersAndPrefetches()

        if !dropped.isEmpty {
            let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            loaderQueue.async {
                for q in dropped where !q.requestBox.value.isFinished {
                    q.requestBox.value.finishLoading(with: err)
                }
            }
        }
    }

    static func isAirPlayOutputActive() -> Bool {
        AVAudioSession.sharedInstance().currentRoute.outputs.contains { $0.portType == .airPlay }
    }

    static func shouldUseResourceLoader(for url: URL, isLive: Bool, isHLS: Bool) -> Bool {
        guard !isLive, !isHLS, !url.isFileURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return false
        }
        if url.host == "127.0.0.1" || url.host == "localhost" { return false }
        let hdrs = CloudHTTPAuthRegistry.shared.headers(for: url)
        // Route Google Drive (Public + OAuth) through the 1 MB x 4-worker parallel CloudMediaChunkBuffer:
        // defeats Drive's single-socket APAC throttling (4-5x throughput), pins head/tail/behind-cursor for 0ms seeks,
        // and reuses hotCDNURL transparently without redirect storms on every Range request!
        // Only bypass when Apple TV AirPlay is active on a headerless public Drive URL so AirPlay handoff still works.
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            if hdrs.isEmpty && isAirPlayOutputActive() {
                return false
            }
            return true
        }
        if CloudMediaTypeSniffer.isCloudHost(url) { return !hdrs.isEmpty }
        return LocalMediaHeaderProxy.needsRelay(for: url, headers: hdrs)
    }

    static func resourceLoaderURL(
        for upstreamURL: URL,
        filenameHint: String? = nil,
        badgeHint: String? = nil
    ) -> URL {
        let b64URL = encodeBase64URL(upstreamURL.absoluteString)
        let ext = CloudMediaTypeSniffer.infer(
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: upstreamURL
        )?.fileExtension ?? (upstreamURL.pathExtension.isEmpty ? "mp4" : upstreamURL.pathExtension.lowercased())

        var items = [URLQueryItem(name: "u", value: b64URL)]
        if let filenameHint, !filenameHint.isEmpty {
            items.append(URLQueryItem(name: "fn", value: encodeBase64URL(filenameHint)))
        }
        if let badgeHint, !badgeHint.isEmpty {
            items.append(URLQueryItem(name: "bg", value: encodeBase64URL(badgeHint)))
        }
        var comps = URLComponents()
        comps.scheme = customScheme
        comps.host = "cloud.meine.local"
        comps.path = "/stream.\(ext)"
        comps.queryItems = items
        return comps.url ?? upstreamURL
    }

    static func decodeOriginalURL(from resourceURL: URL) -> URL? {
        guard resourceURL.scheme?.lowercased() == customScheme,
              let comps = URLComponents(url: resourceURL, resolvingAgainstBaseURL: false),
              let encoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
              let decodedStr = decodeBase64URL(encoded) else {
            return nil
        }
        return URL(string: decodedStr)
    }

    private static func decodeDescriptor(from resourceURL: URL) -> StreamRequestDescriptor? {
        guard let comps = URLComponents(url: resourceURL, resolvingAgainstBaseURL: false),
              let uEncoded = comps.queryItems?.first(where: { $0.name == "u" })?.value,
              let uStr = decodeBase64URL(uEncoded),
              let upstream = URL(string: uStr) else {
            return nil
        }
        let fn = comps.queryItems?.first(where: { $0.name == "fn" })?.value.flatMap(decodeBase64URL)
        let bg = comps.queryItems?.first(where: { $0.name == "bg" })?.value.flatMap(decodeBase64URL)
        return StreamRequestDescriptor(originalURL: upstream, filenameHint: fn, badgeHint: bg)
    }

    // MARK: AVAssetResourceLoaderDelegate

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        guard let url = loadingRequest.request.url,
              url.scheme?.lowercased() == Self.customScheme,
              let descriptor = Self.decodeDescriptor(from: url) else {
            return false
        }

        let dataReq = loadingRequest.dataRequest
        let startOffset = max(Int64(0), dataReq?.requestedOffset ?? 0)
        let wantsAllToEnd = dataReq?.requestsAllDataToEndOfResource ?? false
        let isContentInfoOnly = (dataReq == nil && loadingRequest.contentInformationRequest != nil)
        let endOffset: Int64? = {
            if let dataReq, !wantsAllToEnd, dataReq.requestedLength > 0 {
                return startOffset + Int64(dataReq.requestedLength)
            }
            return nil
        }()

        // Check if CloudMediaChunkBuffer already holds fresh Drive metadata (e.g. from boot() or WorkDetailView prewarm!)
        let snapshot = CloudMediaChunkBuffer.shared.cachedSnapshot(for: descriptor.originalURL)
        let canonicalKey = CloudMediaChunkBuffer.canonicalKey(for: descriptor.originalURL)

        if snapshot == nil && DrivePublicResolver.isGoogleDriveDownloadURL(descriptor.originalURL) {
            let queued = QueuedColdProbe(
                requestBox: LoadingRequestBox(loadingRequest),
                descriptor: descriptor,
                startOffset: startOffset,
                endOffset: endOffset,
                isContentInfoOnly: isContentInfoOnly
            )
            stateLock.lock()
            let alreadyProbing = inFlightDriveProbes[canonicalKey] != nil
            inFlightDriveProbes[canonicalKey, default: []].append(queued)
            stateLock.unlock()

            if alreadyProbing {
                return true
            }

            Task.detached(priority: .userInitiated) { [weak self] in
                guard let self else { return }
                let resolved = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: descriptor.originalURL,
                    filenameHint: descriptor.filenameHint,
                    badgeHint: descriptor.badgeHint
                )
                self.loaderQueue.async { [weak self] in
                    guard let self else { return }
                    self.stateLock.lock()
                    let waiters = self.inFlightDriveProbes.removeValue(forKey: canonicalKey) ?? []
                    self.stateLock.unlock()

                    for waiter in waiters {
                        let req = waiter.requestBox.value
                        guard !req.isCancelled, !req.isFinished else { continue }
                        if let errMsg = resolved.errorMessage {
                            let err = NSError(
                                domain: "app.meine.cloudstream",
                                code: 403,
                                userInfo: [NSLocalizedDescriptionKey: errMsg, "httpStatus": 403]
                            )
                            req.finishLoading(with: err)
                            continue
                        }
                        self.attachChunkBufferReader(
                            loadingRequest: req,
                            descriptor: waiter.descriptor,
                            resolvedTarget: resolved.url,
                            startOffset: waiter.startOffset,
                            endOffset: waiter.endOffset,
                            isContentInfoOnly: waiter.isContentInfoOnly
                        )
                    }
                }
            }
            return true
        }

        attachChunkBufferReader(
            loadingRequest: loadingRequest,
            descriptor: descriptor,
            resolvedTarget: snapshot?.canonicalResolvedURL ?? descriptor.originalURL,
            startOffset: startOffset,
            endOffset: endOffset,
            isContentInfoOnly: isContentInfoOnly
        )
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        let objID = ObjectIdentifier(loadingRequest)
        stateLock.lock()
        let token = activeTokens.removeValue(forKey: objID)
        stateLock.unlock()
        if let token {
            CloudMediaChunkBuffer.shared.cancelReader(token)
        }
    }

    private func attachChunkBufferReader(
        loadingRequest: AVAssetResourceLoadingRequest,
        descriptor: StreamRequestDescriptor,
        resolvedTarget: URL,
        startOffset: Int64,
        endOffset: Int64?,
        isContentInfoOnly: Bool
    ) {
        let reqBox = LoadingRequestBox(loadingRequest)
        let objID = ObjectIdentifier(loadingRequest)

        let token = CloudMediaChunkBuffer.shared.openReader(
            for: descriptor.originalURL,
            resolvedTarget: resolvedTarget,
            filenameHint: descriptor.filenameHint,
            badgeHint: descriptor.badgeHint,
            startOffset: startOffset,
            endOffset: endOffset,
            isContentInfoOnly: isContentInfoOnly,
            callbackQueueOverride: loaderQueue,
            onMetadata: { totalLen, detected in
                // Already executing directly on `loaderQueue` — zero double-hop!
                let req = reqBox.value
                guard !req.isCancelled, !req.isFinished else { return }
                if let infoReq = req.contentInformationRequest {
                    infoReq.contentType = detected.uti
                    if let totalLen, totalLen > 0 {
                        infoReq.contentLength = totalLen
                        infoReq.isByteRangeAccessSupported = true
                    } else {
                        infoReq.isByteRangeAccessSupported = false
                    }
                }
            },
            onData: { chunk in
                let req = reqBox.value
                guard !req.isCancelled, !req.isFinished else { return }
                req.dataRequest?.respond(with: chunk)
            },
            onComplete: { [weak self] err in
                if let self {
                    self.stateLock.lock()
                    self.activeTokens.removeValue(forKey: objID)
                    self.stateLock.unlock()
                }
                let req = reqBox.value
                guard !req.isCancelled, !req.isFinished else { return }
                if let err {
                    req.finishLoading(with: err)
                } else {
                    req.finishLoading()
                }
            }
        )

        stateLock.lock()
        activeTokens[objID] = token
        stateLock.unlock()
    }

    static func parseTotalContentLength(from http: HTTPURLResponse) -> Int64? {
        if let contentRange = http.value(forHTTPHeaderField: "Content-Range") {
            // Format: `bytes 0-524287/123456789`
            if let slash = contentRange.lastIndex(of: "/") {
                let tail = contentRange[contentRange.index(after: slash)...].trimmingCharacters(in: .whitespaces)
                if let total = Int64(tail), total > 0 {
                    return total
                }
            }
        }
        if http.statusCode == 200,
           let lenHeader = http.value(forHTTPHeaderField: "Content-Length"),
           let len = Int64(lenHeader.trimmingCharacters(in: .whitespaces)),
           len > 0 {
            return len
        }
        return nil
    }

    static func diagnosticErrorMessage(status: Int, html: String) -> String {
        let lower = html.lowercased()
        if lower.contains("quota exceeded") || lower.contains("too many users have viewed") || status == 429 {
            return "Nguồn đám mây đã vượt giới hạn lượt tải (HTTP \(status)). Hãy thử lại sau hoặc đổi đường truyền."
        }
        if status == 401 || status == 403 || lower.contains("servicelogin") {
            return "Không có quyền truy cập tệp đám mây (HTTP \(status)). Hãy kiểm tra quyền chia sẻ công khai hoặc token."
        }
        if status == 404 {
            return "Tệp không còn tồn tại trên máy chủ đám mây (HTTP 404)."
        }
        return "Không thể tải luồng phát đám mây (HTTP \(status))."
    }

    private static func encodeBase64URL(_ text: String) -> String {
        Data(text.utf8)
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }

    private static func decodeBase64URL(_ raw: String) -> String? {
        var b64 = raw.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let rem = b64.count % 4
        if rem > 0 { b64 += String(repeating: "=", count: 4 - rem) }
        guard let data = Data(base64Encoded: b64) else { return nil }
        return String(data: data, encoding: .utf8)
    }
}
