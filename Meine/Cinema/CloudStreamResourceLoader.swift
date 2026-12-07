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
            let b = [UInt8](bytes.prefix(64))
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
                let headerStr = String(bytes: b, encoding: .isoLatin1)?.lowercased() ?? ""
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
            // MPEG-TS (`0x47` sync byte spaced every 188 bytes or at offset 0/188)
            if b.count >= 189 && b[0] == 0x47 && b[188] == 0x47 {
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

// MARK: - In-Process Streaming AVAssetResourceLoaderDelegate for Google Drive & Cloud Streams

/// Streams progressive Google Drive & Cloud video/audio directly to `AVPlayer` via `meine-stream://`
/// without loopback socket port loss during PiP/network handoff and without full-file RAM buffering.
/// Features:
/// - Incremental `URLSessionDataDelegate` byte chunk forwarding (O(chunk) RAM on 4GB+ movies)
/// - Head 512KB + Tail 512KB MP4/MOV `moov` atom fast-start cache (bounded <= 6MB total)
/// - Google Drive >100MB HTML virus-scan form auto-confirmation & mid-stream 403/HTML recovery
/// - Magic-byte container sniffing at offset 0 only, overriding generic `application/octet-stream`
final class CloudStreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let customScheme = "meine-stream"
    static let shared = CloudStreamResourceLoader()

    private static let cacheHeadWindowBytes = 524_288 // 512 KB
    private static let cacheTailWindowBytes = 524_288 // 512 KB
    private static let maxCachedStreams = 5

    private struct StreamMeta {
        var originalURL: URL
        var resolvedURL: URL
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType
        var headData: Data?
        var tailOffset: Int64
        var tailData: Data?
        var resolvedAt: Date
    }

    fileprivate struct StreamRequestDescriptor: Sendable {
        let originalURL: URL
        let filenameHint: String?
        let badgeHint: String?
    }

    fileprivate struct QueuedColdProbe {
        let requestBox: LoadingRequestBox
        let descriptor: StreamRequestDescriptor
        let startOffset: Int64
        let endOffset: Int64?
        let wantsAllToEnd: Bool
        let isContentInfoRequest: Bool
    }

    fileprivate final class PendingStreamTransfer: @unchecked Sendable {
        let loadingRequest: AVAssetResourceLoadingRequest
        let descriptor: StreamRequestDescriptor
        let startOffset: Int64
        let requestedEndOffset: Int64?
        let upstreamEndOffset: Int64?
        let wantsAllToEnd: Bool
        let isContentInfoRequest: Bool
        let isHeadPrefetchProbe: Bool
        let didRetryAfterAuthOrHTML: Bool
        weak var task: URLSessionDataTask?
        let lock = NSLock()
        var currentOffset: Int64
        var skipLeadingBytes: Int64 = 0
        var isCancelled = false
        var cancelledByHTMLBufferLimit = false
        var responseStatusCode: Int = 0
        var responseContentType: String?
        var responseContentDisposition: String?
        var parsedContentLength: Int64?
        var detectedHTMLPayload = false
        var sniffBuffer = Data()
        var htmlBuffer = Data()
        var finalizedInfo = false
        var finalizedType: CloudMediaTypeSniffer.DetectedType?
        var resolvedFinalURL: URL
        var capturedHead = Data()
        var capturingHead = false
        var capturedTail = Data()
        var capturingTailStart: Int64 = -1
        var deliveredDataToClient = false
        var finishedClientRequest = false

        init(
            loadingRequest: AVAssetResourceLoadingRequest,
            descriptor: StreamRequestDescriptor,
            startOffset: Int64,
            requestedEndOffset: Int64?,
            upstreamEndOffset: Int64?,
            wantsAllToEnd: Bool,
            isContentInfoRequest: Bool,
            isHeadPrefetchProbe: Bool,
            resolvedURL: URL,
            didRetry: Bool
        ) {
            self.loadingRequest = loadingRequest
            self.descriptor = descriptor
            self.startOffset = startOffset
            self.currentOffset = startOffset
            self.requestedEndOffset = requestedEndOffset
            self.upstreamEndOffset = upstreamEndOffset
            self.wantsAllToEnd = wantsAllToEnd
            self.isContentInfoRequest = isContentInfoRequest
            self.isHeadPrefetchProbe = isHeadPrefetchProbe
            self.resolvedFinalURL = resolvedURL
            self.didRetryAfterAuthOrHTML = didRetry
            self.capturingHead = (startOffset == 0)
        }
    }

    private final class TransferDelegate: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        weak var owner: CloudStreamResourceLoader?
        private let lock = NSLock()
        private var transfers: [Int: PendingStreamTransfer] = [:]

        func register(_ transfer: PendingStreamTransfer, taskID: Int) {
            lock.lock()
            transfers[taskID] = transfer
            lock.unlock()
        }

        func transfer(forTaskID id: Int) -> PendingStreamTransfer? {
            lock.lock()
            let t = transfers[id]
            lock.unlock()
            return t
        }

        @discardableResult
        func remove(taskID id: Int) -> PendingStreamTransfer? {
            lock.lock()
            let t = transfers.removeValue(forKey: id)
            lock.unlock()
            return t
        }

        func cancel(loadingRequest: AVAssetResourceLoadingRequest) {
            lock.lock()
            let matching = transfers.first(where: { $0.value.loadingRequest === loadingRequest })
            if let id = matching?.key {
                transfers.removeValue(forKey: id)
            }
            lock.unlock()
            if let transfer = matching?.value {
                transfer.lock.lock()
                transfer.isCancelled = true
                let t = transfer.task
                transfer.task = nil
                transfer.lock.unlock()
                t?.cancel()
            }
        }

        func cancelAll() {
            lock.lock()
            let all = Array(transfers.values)
            transfers.removeAll()
            lock.unlock()
            for transfer in all {
                transfer.lock.lock()
                transfer.isCancelled = true
                let t = transfer.task
                transfer.task = nil
                transfer.lock.unlock()
                t?.cancel()
            }
        }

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
            guard let transfer = transfer(forTaskID: dataTask.taskIdentifier) else {
                completionHandler(.cancel)
                return
            }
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

            transfer.lock.lock()
            let cancelled = transfer.isCancelled
            transfer.responseStatusCode = status
            transfer.responseContentType = ctype
            transfer.responseContentDisposition = disp
            if let totalLen, totalLen > 0 {
                transfer.parsedContentLength = totalLen
                if transfer.startOffset >= max(0, totalLen - Int64(CloudStreamResourceLoader.cacheTailWindowBytes)) {
                    transfer.capturingTailStart = transfer.startOffset
                }
            }
            // If upstream ignored Range and returned HTTP 200 for a non-zero seek, skip leading bytes instead of corrupting demuxer!
            if status == 200 && transfer.startOffset > 0 {
                transfer.skipLeadingBytes = transfer.startOffset
            } else {
                transfer.skipLeadingBytes = 0
            }
            // Keep canonical non-ephemeral target URL (NEVER overwrite with single-use `securesc` CDN redirects!)
            if let finalRespURL = http.url,
               !finalRespURL.absoluteString.isEmpty,
               !CloudMediaTypeSniffer.isEphemeralRedirectURL(finalRespURL) {
                transfer.resolvedFinalURL = finalRespURL
            }
            let isHTML = ctype.contains("text/html") || ctype.contains("application/xhtml+xml")
            if isHTML {
                transfer.detectedHTMLPayload = true
            }
            // Pre-populate contentInformationRequest from response headers when non-HTML & non-error so 0-byte edge responses still have valid info.
            if !isHTML && status < 400, let infoReq = transfer.loadingRequest.contentInformationRequest {
                if let totalLen, totalLen > 0 {
                    infoReq.contentLength = totalLen
                }
                infoReq.isByteRangeAccessSupported = true
                if let headerInferred = CloudMediaTypeSniffer.infer(
                    dataPrefix: nil,
                    serverContentType: ctype,
                    contentDisposition: disp,
                    filenameHint: transfer.descriptor.filenameHint,
                    badgeHint: transfer.descriptor.badgeHint,
                    upstreamURL: transfer.descriptor.originalURL
                ) {
                    infoReq.contentType = headerInferred.uti
                    if transfer.startOffset > 0 {
                        transfer.finalizedType = headerInferred
                        transfer.finalizedInfo = true
                    }
                }
            }
            transfer.lock.unlock()

            if cancelled {
                completionHandler(.cancel)
                return
            }

            // Allow small error/HTML snippet to inspect or recover cleanly on completion without feeding HTML to AVPlayer
            if status == 401 || status == 403 || status == 404 || status == 429 || status >= 500 {
                completionHandler(.allow)
                return
            }

            completionHandler(.allow)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            guard !data.isEmpty, let transfer = transfer(forTaskID: dataTask.taskIdentifier), let owner else { return }

            transfer.lock.lock()
            if transfer.isCancelled {
                transfer.lock.unlock()
                dataTask.cancel()
                return
            }
            let isHTML = transfer.detectedHTMLPayload
            let status = transfer.responseStatusCode
            if isHTML || status >= 400 {
                if transfer.htmlBuffer.count < 131_072 {
                    transfer.htmlBuffer.append(data.prefix(131_072 - transfer.htmlBuffer.count))
                }
                let hitLimit = transfer.htmlBuffer.count >= 131_072
                if hitLimit {
                    transfer.cancelledByHTMLBufferLimit = true
                }
                transfer.lock.unlock()
                if hitLimit {
                    dataTask.cancel()
                }
                return
            }

            // Skip leading bytes cleanly if upstream answered HTTP 200 to a Range seek with startOffset > 0
            var usableData = data
            if transfer.skipLeadingBytes > 0 {
                let toDrop = min(transfer.skipLeadingBytes, Int64(usableData.count))
                transfer.skipLeadingBytes -= toDrop
                if toDrop >= Int64(usableData.count) {
                    transfer.lock.unlock()
                    return
                }
                usableData = Data(usableData.dropFirst(Int(toDrop)))
            }

            // ONLY collect magic bytes at offset 0 (never sniff arbitrary mid-file seek bytes!)
            if transfer.startOffset == 0 && transfer.sniffBuffer.count < 256 {
                transfer.sniffBuffer.append(usableData.prefix(256 - transfer.sniffBuffer.count))
            }
            if transfer.capturingHead && transfer.capturedHead.count < CloudStreamResourceLoader.cacheHeadWindowBytes {
                let remaining = CloudStreamResourceLoader.cacheHeadWindowBytes - transfer.capturedHead.count
                transfer.capturedHead.append(usableData.prefix(remaining))
            }
            if transfer.capturingTailStart >= 0 && transfer.capturedTail.count < CloudStreamResourceLoader.cacheTailWindowBytes {
                let remaining = CloudStreamResourceLoader.cacheTailWindowBytes - transfer.capturedTail.count
                transfer.capturedTail.append(usableData.prefix(remaining))
            }

            let canFinalizeMagic = (transfer.startOffset > 0) || (transfer.sniffBuffer.count >= 12)
            let shouldFinalizeInfo = !transfer.finalizedInfo && canFinalizeMagic
            if shouldFinalizeInfo {
                let inferred = CloudMediaTypeSniffer.infer(
                    dataPrefix: transfer.startOffset == 0 ? transfer.sniffBuffer : nil,
                    serverContentType: transfer.responseContentType,
                    contentDisposition: transfer.responseContentDisposition,
                    filenameHint: transfer.descriptor.filenameHint,
                    badgeHint: transfer.descriptor.badgeHint,
                    upstreamURL: transfer.descriptor.originalURL
                ) ?? CloudMediaTypeSniffer.DetectedType(
                    mimeType: "video/mp4",
                    uti: UTType.mpeg4Movie.identifier,
                    fileExtension: "mp4"
                )
                transfer.finalizedType = inferred
                transfer.finalizedInfo = true
                if let infoReq = transfer.loadingRequest.contentInformationRequest {
                    infoReq.contentType = inferred.uti
                    if let len = transfer.parsedContentLength, len > 0 {
                        infoReq.contentLength = len
                        infoReq.isByteRangeAccessSupported = true
                    } else {
                        infoReq.isByteRangeAccessSupported = false
                    }
                }
            }

            let dataReq = transfer.loadingRequest.dataRequest
            let currentOffset = transfer.currentOffset
            let targetEnd = transfer.requestedEndOffset
            let isHeadPrefetch = transfer.isHeadPrefetchProbe
            let alreadyFinishedClient = transfer.finishedClientRequest
            let headFilled = transfer.capturedHead.count >= CloudStreamResourceLoader.cacheHeadWindowBytes
            let sniffReady = transfer.finalizedInfo
            transfer.currentOffset += Int64(usableData.count)
            let newOffset = transfer.currentOffset
            transfer.lock.unlock()

            if transfer.loadingRequest.isCancelled {
                transfer.lock.lock()
                transfer.isCancelled = true
                transfer.lock.unlock()
                _ = remove(taskID: dataTask.taskIdentifier)
                dataTask.cancel()
                return
            }

            if let dataReq, !alreadyFinishedClient {
                if let targetEnd {
                    if currentOffset < targetEnd {
                        let maxWanted = Int(min(Int64(usableData.count), targetEnd - currentOffset))
                        if maxWanted > 0 {
                            let chunk = maxWanted == usableData.count ? usableData : Data(usableData.prefix(maxWanted))
                            dataReq.respond(with: chunk)
                            transfer.lock.lock()
                            transfer.deliveredDataToClient = true
                            transfer.lock.unlock()
                        }
                    }
                    if newOffset >= targetEnd {
                        // On AVPlayer's initial 2-byte probe (`isHeadPrefetch`), finish client as soon as BOTH
                        // requested bytes are delivered AND magic bytes (>=12B) are sniffed, even if chunk 1 was < 12B!
                        if !isHeadPrefetch || sniffReady {
                            transfer.lock.lock()
                            let shouldFinishNow = !transfer.finishedClientRequest
                            if shouldFinishNow {
                                transfer.finishedClientRequest = true
                                if !isHeadPrefetch {
                                    transfer.isCancelled = true
                                }
                            }
                            transfer.lock.unlock()
                            if shouldFinishNow {
                                owner.persistCachedSlice(from: transfer)
                                if !transfer.loadingRequest.isFinished {
                                    transfer.loadingRequest.finishLoading()
                                }
                                if !isHeadPrefetch {
                                    _ = remove(taskID: dataTask.taskIdentifier)
                                    dataTask.cancel()
                                }
                            }
                        }
                    }
                } else if transfer.wantsAllToEnd {
                    dataReq.respond(with: usableData)
                    transfer.lock.lock()
                    transfer.deliveredDataToClient = true
                    transfer.lock.unlock()
                }
            } else if isHeadPrefetch && alreadyFinishedClient {
                // Keep warming the 512KB head cache in background after finishing AVPlayer's 2-byte initial probe!
                if headFilled {
                    owner.persistCachedSlice(from: transfer)
                    transfer.lock.lock()
                    transfer.isCancelled = true
                    transfer.lock.unlock()
                    _ = remove(taskID: dataTask.taskIdentifier)
                    dataTask.cancel()
                }
            } else if transfer.isContentInfoRequest && sniffReady {
                if !alreadyFinishedClient {
                    owner.persistCachedSlice(from: transfer)
                    transfer.lock.lock()
                    transfer.finishedClientRequest = true
                    transfer.lock.unlock()
                    if !transfer.loadingRequest.isFinished {
                        transfer.loadingRequest.finishLoading()
                    }
                }
                if headFilled {
                    owner.persistCachedSlice(from: transfer)
                    transfer.lock.lock()
                    transfer.isCancelled = true
                    transfer.lock.unlock()
                    _ = remove(taskID: dataTask.taskIdentifier)
                    dataTask.cancel()
                }
            }
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            guard let transfer = remove(taskID: task.taskIdentifier), let owner else { return }

            transfer.lock.lock()
            let explicitlyCancelled = transfer.isCancelled
            let cancelledForHTMLCap = transfer.cancelledByHTMLBufferLimit
            let status = transfer.responseStatusCode
            let isHTML = transfer.detectedHTMLPayload
            let htmlData = transfer.htmlBuffer
            let retryAlreadyDone = transfer.didRetryAfterAuthOrHTML
            let alreadyFinishedClient = transfer.finishedClientRequest
            if !transfer.finalizedInfo && !isHTML && status < 400 {
                let inferred = CloudMediaTypeSniffer.infer(
                    dataPrefix: transfer.startOffset == 0 ? transfer.sniffBuffer : nil,
                    serverContentType: transfer.responseContentType,
                    contentDisposition: transfer.responseContentDisposition,
                    filenameHint: transfer.descriptor.filenameHint,
                    badgeHint: transfer.descriptor.badgeHint,
                    upstreamURL: transfer.descriptor.originalURL
                ) ?? CloudMediaTypeSniffer.DetectedType(
                    mimeType: "video/mp4",
                    uti: UTType.mpeg4Movie.identifier,
                    fileExtension: "mp4"
                )
                transfer.finalizedType = inferred
                transfer.finalizedInfo = true
                if let infoReq = transfer.loadingRequest.contentInformationRequest {
                    infoReq.contentType = inferred.uti
                    infoReq.isByteRangeAccessSupported = true
                    if let len = transfer.parsedContentLength, len > 0 {
                        infoReq.contentLength = len
                    }
                }
            }
            transfer.lock.unlock()

            if explicitlyCancelled {
                return
            }

            if alreadyFinishedClient {
                owner.persistCachedSlice(from: transfer)
                return
            }

            // CRITICAL: Check HTML virus-scan / 403 / >=400 recovery BEFORE checking NSURLErrorCancelled
            // because cancelling the task once `htmlBuffer >= 131_072` emits NSURLErrorCancelled!
            if (isHTML || status == 403), !retryAlreadyDone {
                let htmlText = String(data: htmlData, encoding: .utf8) ?? ""
                owner.handleHTMLOrAuthRecovery(transfer: transfer, html: htmlText, statusCode: status)
                return
            }

            if status >= 400 {
                let htmlText = String(data: htmlData, encoding: .utf8) ?? ""
                let msg = CloudStreamResourceLoader.diagnosticErrorMessage(status: status, html: htmlText)
                let err = NSError(
                    domain: "app.meine.cloudstream",
                    code: status,
                    userInfo: [
                        NSLocalizedDescriptionKey: msg,
                        "httpStatus": status
                    ]
                )
                transfer.loadingRequest.finishLoading(with: err)
                return
            }

            if let nsErr = error as NSError?, nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled && !cancelledForHTMLCap {
                if !transfer.loadingRequest.isFinished && !transfer.loadingRequest.isCancelled {
                    transfer.loadingRequest.finishLoading(with: nsErr)
                }
                return
            }

            if let error, !cancelledForHTMLCap {
                transfer.loadingRequest.finishLoading(with: error)
                return
            }

            owner.persistCachedSlice(from: transfer)
            if !transfer.loadingRequest.isFinished {
                transfer.loadingRequest.finishLoading()
            }
        }
    }

    fileprivate final class LoadingRequestBox: @unchecked Sendable {
        let value: AVAssetResourceLoadingRequest
        init(_ value: AVAssetResourceLoadingRequest) { self.value = value }
    }

    let loaderQueue = DispatchQueue(label: "app.meine.cloud.resource.loader", qos: .userInitiated)
    private let metaLock = NSLock()
    private var metaCache: [String: StreamMeta] = [:]
    private var metaOrder: [String] = []
    private var inFlightDriveProbes: [String: [QueuedColdProbe]] = [:]
    private let delegate = TransferDelegate()
    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 25
        // CRITICAL: On iOS CFNetwork, timeoutIntervalForResource = 0 is a 0-second deadline (immediate -1001 timeout!).
        cfg.timeoutIntervalForResource = 86_400
        let opQueue = OperationQueue()
        opQueue.name = "app.meine.cloud.resource.loader.net"
        opQueue.maxConcurrentOperationCount = 1
        opQueue.underlyingQueue = loaderQueue
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: opQueue)
    }()

    private override init() {
        super.init()
        delegate.owner = self
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.purgeCaches()
        }
    }

    func purgeCaches() {
        metaLock.lock()
        metaCache.removeAll()
        metaOrder.removeAll()
        metaLock.unlock()
    }

    func cancelActiveTransfers() {
        delegate.cancelAll()
        metaLock.lock()
        let dropped = inFlightDriveProbes.values.flatMap { $0 }
        inFlightDriveProbes.removeAll()
        metaLock.unlock()
        if !dropped.isEmpty {
            let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            loaderQueue.async {
                for q in dropped where !q.requestBox.value.isFinished {
                    q.requestBox.value.finishLoading(with: err)
                }
            }
        }
    }

    static func shouldUseResourceLoader(for url: URL, isLive: Bool, isHLS: Bool) -> Bool {
        guard !isLive, !isHLS, !url.isFileURL,
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            return false
        }
        if url.host == "127.0.0.1" || url.host == "localhost" { return false }
        if CloudMediaTypeSniffer.isCloudHost(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url) { return true }
        let hdrs = CloudHTTPAuthRegistry.shared.headers(for: url)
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

        let cacheKey = descriptor.originalURL.absoluteString
        let now = Date()
        metaLock.lock()
        let cachedMeta = metaCache[cacheKey].flatMap { now.timeIntervalSince($0.resolvedAt) < 600 ? $0 : nil }
        metaLock.unlock()

        // Fast-path: Serve cached content info and Head/Tail 512KB byte windows in 0ms!
        if let meta = cachedMeta {
            if let infoReq = loadingRequest.contentInformationRequest {
                infoReq.contentType = meta.detectedType.uti
                if let len = meta.contentLength, len > 0 {
                    infoReq.contentLength = len
                    infoReq.isByteRangeAccessSupported = true
                } else {
                    infoReq.isByteRangeAccessSupported = false
                }
            }

            if let dataReq = loadingRequest.dataRequest {
                let reqOffset = dataReq.requestedOffset
                let reqLen = Int64(dataReq.requestedLength)
                let reqEnd = reqOffset + reqLen
                if !dataReq.requestsAllDataToEndOfResource {
                    if let head = meta.headData, reqOffset >= 0, reqEnd <= Int64(head.count) {
                        let startIdx = Int(reqOffset)
                        let endIdx = Int(reqEnd)
                        dataReq.respond(with: Data(head[startIdx..<endIdx]))
                        loadingRequest.finishLoading()
                        return true
                    }
                    if let tail = meta.tailData,
                       meta.tailOffset >= 0,
                       reqOffset >= meta.tailOffset,
                       reqEnd <= meta.tailOffset + Int64(tail.count) {
                        let startIdx = Int(reqOffset - meta.tailOffset)
                        let endIdx = Int(reqEnd - meta.tailOffset)
                        dataReq.respond(with: Data(tail[startIdx..<endIdx]))
                        loadingRequest.finishLoading()
                        return true
                    }
                }
            } else if loadingRequest.contentInformationRequest != nil {
                loadingRequest.finishLoading()
                return true
            }
        }

        let resolvedTarget = cachedMeta?.resolvedURL ?? descriptor.originalURL
        let dataReq = loadingRequest.dataRequest
        let startOffset = max(Int64(0), dataReq?.requestedOffset ?? 0)
        let wantsAllToEnd = dataReq?.requestsAllDataToEndOfResource ?? false

        let endOffset: Int64?
        if let dataReq, !wantsAllToEnd, dataReq.requestedLength > 0 {
            endOffset = startOffset + Int64(dataReq.requestedLength)
        } else if dataReq == nil && loadingRequest.contentInformationRequest != nil {
            // ContentInfo probe: pull Head 512KB once to sniff container magic bytes + moov header + total Content-Range
            endOffset = Int64(Self.cacheHeadWindowBytes)
        } else {
            endOffset = nil
        }

        // First-time Google Drive probe: deduplicate concurrent cold probes so >100MB virus-scan form is resolved once
        if cachedMeta == nil && DrivePublicResolver.isGoogleDriveDownloadURL(descriptor.originalURL) {
            let queued = QueuedColdProbe(
                requestBox: LoadingRequestBox(loadingRequest),
                descriptor: descriptor,
                startOffset: startOffset,
                endOffset: endOffset,
                wantsAllToEnd: wantsAllToEnd,
                isContentInfoRequest: (dataReq == nil && loadingRequest.contentInformationRequest != nil)
            )
            metaLock.lock()
            let alreadyProbing = inFlightDriveProbes[cacheKey] != nil
            inFlightDriveProbes[cacheKey, default: []].append(queued)
            metaLock.unlock()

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
                    self.metaLock.lock()
                    let waiters = self.inFlightDriveProbes.removeValue(forKey: cacheKey) ?? []
                    self.metaLock.unlock()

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
                        self.startNetworkTransfer(
                            loadingRequest: req,
                            descriptor: waiter.descriptor,
                            targetURL: resolved.url,
                            startOffset: waiter.startOffset,
                            endOffset: waiter.endOffset,
                            wantsAllToEnd: waiter.wantsAllToEnd,
                            isContentInfoRequest: waiter.isContentInfoRequest,
                            didRetry: false
                        )
                    }
                }
            }
            return true
        }

        startNetworkTransfer(
            loadingRequest: loadingRequest,
            descriptor: descriptor,
            targetURL: resolvedTarget,
            startOffset: startOffset,
            endOffset: endOffset,
            wantsAllToEnd: wantsAllToEnd,
            isContentInfoRequest: dataReq == nil && loadingRequest.contentInformationRequest != nil,
            didRetry: false
        )
        return true
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, didCancel loadingRequest: AVAssetResourceLoadingRequest) {
        delegate.cancel(loadingRequest: loadingRequest)
    }

    // MARK: Internals

    private func startNetworkTransfer(
        loadingRequest: AVAssetResourceLoadingRequest,
        descriptor: StreamRequestDescriptor,
        targetURL: URL,
        startOffset: Int64,
        endOffset: Int64?,
        wantsAllToEnd: Bool,
        isContentInfoRequest: Bool,
        didRetry: Bool
    ) {
        // AVPlayer's initial probe typically asks for BOTH contentInformationRequest AND bytes 0..1 (`requestedLength == 2`).
        // Expand upstream Range to 512KB so we sniff full container magic bytes + warm the head cache in 1 round-trip!
        let isHeadPrefetchProbe = (startOffset == 0)
            && !wantsAllToEnd
            && loadingRequest.contentInformationRequest != nil
            && (endOffset.map { $0 <= 4096 } ?? false)
        let upstreamEndOffset: Int64? = isHeadPrefetchProbe
            ? Int64(Self.cacheHeadWindowBytes)
            : endOffset

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 25
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }
        if let upstreamEndOffset, upstreamEndOffset > startOffset {
            req.setValue("bytes=\(startOffset)-\(upstreamEndOffset - 1)", forHTTPHeaderField: "Range")
        } else if startOffset > 0 {
            req.setValue("bytes=\(startOffset)-", forHTTPHeaderField: "Range")
        } else if wantsAllToEnd {
            req.setValue("bytes=0-", forHTTPHeaderField: "Range")
        } else {
            req.setValue("bytes=0-\(Self.cacheHeadWindowBytes - 1)", forHTTPHeaderField: "Range")
        }

        let transfer = PendingStreamTransfer(
            loadingRequest: loadingRequest,
            descriptor: descriptor,
            startOffset: startOffset,
            requestedEndOffset: endOffset,
            upstreamEndOffset: upstreamEndOffset,
            wantsAllToEnd: wantsAllToEnd,
            isContentInfoRequest: isContentInfoRequest,
            isHeadPrefetchProbe: isHeadPrefetchProbe,
            resolvedURL: targetURL,
            didRetry: didRetry
        )

        let task = session.dataTask(with: req)
        transfer.lock.lock()
        transfer.task = task
        transfer.lock.unlock()
        delegate.register(transfer, taskID: task.taskIdentifier)
        task.resume()
    }

    fileprivate func persistCachedSlice(from transfer: PendingStreamTransfer) {
        transfer.lock.lock()
        let key = transfer.descriptor.originalURL.absoluteString
        let candidateResolved = transfer.resolvedFinalURL
        let resolvedURL = CloudMediaTypeSniffer.isEphemeralRedirectURL(candidateResolved)
            ? transfer.descriptor.originalURL
            : candidateResolved
        let len = transfer.parsedContentLength
        let head = transfer.capturedHead.isEmpty ? nil : transfer.capturedHead
        let tail = transfer.capturedTail.isEmpty ? nil : transfer.capturedTail
        let tailOffset = transfer.capturingTailStart
        let inferred = transfer.finalizedType ?? CloudMediaTypeSniffer.infer(
            dataPrefix: transfer.startOffset == 0 ? transfer.sniffBuffer : nil,
            serverContentType: transfer.responseContentType,
            contentDisposition: transfer.responseContentDisposition,
            filenameHint: transfer.descriptor.filenameHint,
            badgeHint: transfer.descriptor.badgeHint,
            upstreamURL: transfer.descriptor.originalURL
        )
        let startedAtZero = (transfer.startOffset == 0)
        transfer.lock.unlock()

        metaLock.lock()
        var existing = metaCache[key] ?? StreamMeta(
            originalURL: transfer.descriptor.originalURL,
            resolvedURL: resolvedURL,
            contentLength: len,
            detectedType: inferred ?? CloudMediaTypeSniffer.DetectedType(
                mimeType: "video/mp4",
                uti: UTType.mpeg4Movie.identifier,
                fileExtension: "mp4"
            ),
            headData: nil,
            tailOffset: -1,
            tailData: nil,
            resolvedAt: Date()
        )
        if !CloudMediaTypeSniffer.isEphemeralRedirectURL(resolvedURL) {
            existing.resolvedURL = resolvedURL
        }
        existing.resolvedAt = Date()
        if let len, len > 0 { existing.contentLength = len }
        if let inferred, startedAtZero || existing.headData == nil {
            existing.detectedType = inferred
        }
        if let head, (existing.headData == nil || head.count > (existing.headData?.count ?? 0)) {
            existing.headData = head
        }
        if let tail, tailOffset >= 0 {
            existing.tailOffset = tailOffset
            existing.tailData = tail
        }
        metaCache[key] = existing
        if let idx = metaOrder.firstIndex(of: key) { metaOrder.remove(at: idx) }
        metaOrder.append(key)
        while metaOrder.count > Self.maxCachedStreams {
            let evicted = metaOrder.removeFirst()
            metaCache.removeValue(forKey: evicted)
        }
        metaLock.unlock()
    }

    fileprivate func handleHTMLOrAuthRecovery(transfer: PendingStreamTransfer, html: String, statusCode: Int) {
        let orig = transfer.descriptor.originalURL
        let lowerHTML = html.lowercased()
        let rk = DrivePublicResolver.resourceKey(from: orig.absoluteString)
        let fid = DrivePublicResolver.extractFileID(from: orig)
        // CRITICAL: Parse Drive virus-scan confirm form FIRST, because public Google pages often include a ServiceLogin link in header!
        let confirmedFromHTML = DrivePublicResolver.parseConfirmDownloadURL(fromHTML: html, fallbackFileID: fid, resourceKey: rk)

        if confirmedFromHTML == nil {
            if lowerHTML.contains("quota exceeded") || lowerHTML.contains("too many users have viewed") || lowerHTML.contains("quá nhiều người dùng") {
                let err = NSError(
                    domain: "app.meine.cloudstream",
                    code: 429,
                    userInfo: [
                        NSLocalizedDescriptionKey: "Tệp Google Drive đã vượt giới hạn lượt tải 24 giờ của Google. Hãy thử lại sau hoặc dùng bản sao khác.",
                        "httpStatus": 429
                    ]
                )
                transfer.loadingRequest.finishLoading(with: err)
                return
            }
            if lowerHTML.contains("accounts.google.com") || lowerHTML.contains("servicelogin") {
                let err = NSError(
                    domain: "app.meine.cloudstream",
                    code: 403,
                    userInfo: [
                        NSLocalizedDescriptionKey: "Tệp Google Drive yêu cầu quyền truy cập. Hãy bật 'Bất kỳ ai có đường liên kết đều có thể xem'.",
                        "httpStatus": 403
                    ]
                )
                transfer.loadingRequest.finishLoading(with: err)
                return
            }
        }

        // Attempt transparent Drive HTML confirm or cache invalidation + 1 clean retry using canonical Drive URL
        let descriptor = transfer.descriptor
        let reqBox = LoadingRequestBox(transfer.loadingRequest)
        let savedStart = transfer.startOffset
        let savedEnd = transfer.requestedEndOffset
        let savedWantsAll = transfer.wantsAllToEnd
        let savedIsInfo = transfer.isContentInfoRequest
        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let cacheKey = orig.absoluteString
            self.metaLock.lock()
            self.metaCache.removeValue(forKey: cacheKey)
            self.metaLock.unlock()

            await DrivePublicResolver.invalidateCachedDirectURL(for: cacheKey)
            var nextURL: URL? = confirmedFromHTML
            var resolvedError: String? = nil
            if nextURL == nil && (DrivePublicResolver.isGoogleDriveDownloadURL(orig) || (orig.host?.lowercased().contains("googleusercontent.com") ?? false)) {
                let cleanCanonical = fid.flatMap { DrivePublicResolver.directDownload(fileID: $0, resourceKey: rk) } ?? orig
                await DrivePublicResolver.invalidateCachedDirectURL(for: cleanCanonical.absoluteString)
                let refreshed = await DrivePublicResolver.resolveDirectPlayableURL(
                    for: cleanCanonical,
                    filenameHint: descriptor.filenameHint,
                    badgeHint: descriptor.badgeHint
                )
                resolvedError = refreshed.errorMessage
                nextURL = refreshed.url
            }
            self.loaderQueue.async { [weak self] in
                guard let self else { return }
                let req = reqBox.value
                guard !req.isCancelled, !req.isFinished else { return }
                if let errMsg = resolvedError {
                    let err = NSError(
                        domain: "app.meine.cloudstream",
                        code: statusCode > 0 ? statusCode : 403,
                        userInfo: [NSLocalizedDescriptionKey: errMsg, "httpStatus": statusCode > 0 ? statusCode : 403]
                    )
                    req.finishLoading(with: err)
                    return
                }
                guard let retryURL = nextURL else {
                    let err = NSError(
                        domain: "app.meine.cloudstream",
                        code: statusCode > 0 ? statusCode : 502,
                        userInfo: [
                            NSLocalizedDescriptionKey: Self.diagnosticErrorMessage(status: statusCode, html: html),
                            "httpStatus": statusCode > 0 ? statusCode : 502
                        ]
                    )
                    req.finishLoading(with: err)
                    return
                }
                self.startNetworkTransfer(
                    loadingRequest: req,
                    descriptor: descriptor,
                    targetURL: retryURL,
                    startOffset: savedStart,
                    endOffset: savedEnd,
                    wantsAllToEnd: savedWantsAll,
                    isContentInfoRequest: savedIsInfo,
                    didRetry: true
                )
            }
        }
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
