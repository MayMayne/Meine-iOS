import AVFoundation
import CryptoKit
import Darwin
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

    private static let aacUTI = UTType(filenameExtension: "aac")?.identifier ?? "public.aac-audio"
    private static let cafUTI = UTType(filenameExtension: "caf")?.identifier ?? "com.apple.coreaudio-format"
    private static let mkvUTI = UTType(filenameExtension: "mkv")?.identifier ?? "org.matroska.mkv"
    private static let webmUTI = UTType(filenameExtension: "webm")?.identifier ?? "org.webmproject.webm"

    static func infer(
        dataPrefix: Data? = nil,
        serverContentType: String? = nil,
        contentDisposition: String? = nil,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        upstreamURL: URL? = nil
    ) -> DetectedType? {
        let hintedExtType = inferFromHintsOnly(
            serverContentType: serverContentType,
            contentDisposition: contentDisposition,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: upstreamURL
        )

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
                // Generic `isom`/`mp42`/`iso2` containers can carry M4A/ALAC audio tracks — honor explicit audio hints!
                if let hinted = hintedExtType, hinted.mimeType.hasPrefix("audio/") {
                    return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
                }
                return DetectedType(mimeType: "video/mp4", uti: UTType.mpeg4Movie.identifier, fileExtension: "mp4")
            }
            // EBML (`1A 45 DF A3`) -> WebM vs Matroska MKV
            if b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3 {
                let headerStr = String(bytes: b.prefix(64), encoding: .isoLatin1)?.lowercased() ?? ""
                if headerStr.contains("webm") {
                    return DetectedType(mimeType: "video/webm", uti: webmUTI, fileExtension: "webm")
                }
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
            // AIFF / AIFC (`FORM....AIFF` / `AIFC`)
            if b.count >= 12 && b[0] == 0x46 && b[1] == 0x4F && b[2] == 0x52 && b[3] == 0x4D {
                let formType = String(bytes: b[8..<12], encoding: .ascii) ?? ""
                if formType == "AIFF" || formType == "AIFC" {
                    return DetectedType(mimeType: "audio/aiff", uti: UTType.aiff.identifier, fileExtension: "aiff")
                }
            }
            // CoreAudio CAF (`caff`)
            if b[0] == 0x63 && b[1] == 0x61 && b[2] == 0x66 && b[3] == 0x66 {
                return DetectedType(mimeType: "audio/x-caf", uti: cafUTI, fileExtension: "caf")
            }
            // ID3v2 header (`ID3`) — FLAC/AAC/AIFF files occasionally carry an ID3v2 prefix; honor explicit non-MP3 audio hints!
            if b[0] == 0x49 && b[1] == 0x44 && b[2] == 0x33 {
                if let hinted = hintedExtType,
                   ["flac", "aac", "aiff", "m4a", "wav"].contains(hinted.fileExtension) {
                    return hinted
                }
                return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
            }
            // Raw ADTS AAC frame sync (`FF F1` / `FF F9`, layer bits == 00)
            if b[0] == 0xFF && (b[1] & 0xF6) == 0xF0 {
                return DetectedType(mimeType: "audio/aac", uti: aacUTI, fileExtension: "aac")
            }
            // Raw MP3 frame sync (`FF FB`, `FF F3`, `FF F2`, layer bits != 00)
            if b[0] == 0xFF && (b[1] & 0xE0) == 0xE0 && (b[1] & 0x06) != 0 {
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

        return hintedExtType
    }

    private static func inferFromHintsOnly(
        serverContentType: String?,
        contentDisposition: String?,
        filenameHint: String?,
        badgeHint: String?,
        upstreamURL: URL?
    ) -> DetectedType? {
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
            return DetectedType(mimeType: "video/x-matroska", uti: mkvUTI, fileExtension: "mkv")
        case "webm":
            return DetectedType(mimeType: "video/webm", uti: webmUTI, fileExtension: "webm")
        case "avi":
            return DetectedType(mimeType: "video/x-msvideo", uti: UTType.avi.identifier, fileExtension: "avi")
        case "ts", "mts", "m2ts":
            return DetectedType(mimeType: "video/mp2t", uti: UTType.mpeg2TransportStream.identifier, fileExtension: "ts")
        case "flv":
            return DetectedType(mimeType: "video/x-flv", uti: "com.adobe.flash-video", fileExtension: "flv")
        case "mp3", "mp2":
            return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
        case "aac":
            return DetectedType(mimeType: "audio/aac", uti: aacUTI, fileExtension: "aac")
        case "m4a", "m4b", "m4r", "alac":
            return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
        case "flac":
            return DetectedType(mimeType: "audio/flac", uti: "org.xiph.flac", fileExtension: "flac")
        case "wav":
            return DetectedType(mimeType: "audio/wav", uti: UTType.wav.identifier, fileExtension: "wav")
        case "aiff", "aif", "aifc":
            return DetectedType(mimeType: "audio/aiff", uti: UTType.aiff.identifier, fileExtension: "aiff")
        case "caf":
            return DetectedType(mimeType: "audio/x-caf", uti: cafUTI, fileExtension: "caf")
        case "ogg", "opus":
            return DetectedType(mimeType: "audio/ogg", uti: "org.xiph.ogg", fileExtension: "ogg")
        case "amr":
            return DetectedType(mimeType: "audio/amr", uti: "org.3gpp.adaptive-multi-rate-audio", fileExtension: "amr")
        case "wma":
            return DetectedType(mimeType: "audio/x-ms-wma", uti: "com.microsoft.windows-media-wma", fileExtension: "wma")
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
            return DetectedType(mimeType: "video/x-matroska", uti: mkvUTI, fileExtension: "mkv")
        case "video/webm":
            return DetectedType(mimeType: "video/webm", uti: webmUTI, fileExtension: "webm")
        case "video/x-msvideo":
            return DetectedType(mimeType: "video/x-msvideo", uti: UTType.avi.identifier, fileExtension: "avi")
        case "video/mp2t":
            return DetectedType(mimeType: "video/mp2t", uti: UTType.mpeg2TransportStream.identifier, fileExtension: "ts")
        case "audio/mpeg", "audio/mp3":
            return DetectedType(mimeType: "audio/mpeg", uti: UTType.mp3.identifier, fileExtension: "mp3")
        case "audio/aac", "audio/aacp", "audio/x-aac":
            return DetectedType(mimeType: "audio/aac", uti: aacUTI, fileExtension: "aac")
        case "audio/mp4", "audio/m4a", "audio/x-m4a":
            return DetectedType(mimeType: "audio/mp4", uti: UTType.mpeg4Audio.identifier, fileExtension: "m4a")
        case "audio/flac", "audio/x-flac":
            return DetectedType(mimeType: "audio/flac", uti: "org.xiph.flac", fileExtension: "flac")
        case "audio/wav", "audio/x-wav", "audio/wave":
            return DetectedType(mimeType: "audio/wav", uti: UTType.wav.identifier, fileExtension: "wav")
        case "audio/aiff", "audio/x-aiff":
            return DetectedType(mimeType: "audio/aiff", uti: UTType.aiff.identifier, fileExtension: "aiff")
        case "audio/x-caf", "audio/caf":
            return DetectedType(mimeType: "audio/x-caf", uti: cafUTI, fileExtension: "caf")
        case "audio/ogg", "audio/opus":
            return DetectedType(mimeType: "audio/ogg", uti: "org.xiph.ogg", fileExtension: "ogg")
        case "audio/amr":
            return DetectedType(mimeType: "audio/amr", uti: "org.3gpp.adaptive-multi-rate-audio", fileExtension: "amr")
        case "audio/x-ms-wma":
            return DetectedType(mimeType: "audio/x-ms-wma", uti: "com.microsoft.windows-media-wma", fileExtension: "wma")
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
            "1drv.ms", "1drv.com", "onedrive.live.com", "sharepoint.com",
            "dropbox.com", "dropboxusercontent.com",
            "pcloud.com", "pcloud.link",
            "pixeldrain.com", "pixeldrain.net",
            "gofile.io", "yandex.", "yadi.sk", "mediafire.com", "mega.nz"
        ]
        return cloudHints.contains(where: { host.contains($0) })
    }

    static func isGoogleHTTPSHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host.contains("google.com") || host.contains("googleusercontent.com") || host.contains("googleapis.com")
    }

    /// Identifies ephemeral single-use CDN redirect URLs (Google `doc-*.googleusercontent.com/.../securesc`,
    /// OneDrive `tempauth=`, SharePoint `*.1drv.com`, Dropbox signed links, pCloud/MediaFire/S3/GCS signed URLs)
    /// that must NEVER overwrite `canonicalResolvedURL` for subsequent seeks or mid-stream recovery.
    static func isEphemeralRedirectURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let query = (url.query ?? "").lowercased()
        if host.hasSuffix(".googleusercontent.com") && host != "drive.usercontent.google.com" {
            return true
        }
        if path.contains("/securesc")
            || query.contains("authuser=")
            || query.contains("x-amz-signature=")
            || query.contains("x-goog-signature=")
            || query.contains("tempauth=")
            || query.contains("token_hash=")
            || (query.contains("e=") && host.contains("googleusercontent")) {
            return true
        }
        if host.hasSuffix(".1drv.com")
            || (host.contains("dropboxusercontent.com") && (query.contains("rlkey=") || query.contains("st=")))
            || (host.contains("mediafire.com") && host.hasPrefix("download"))
            || (host.hasSuffix(".pcloud.com") && path.contains("/cb")) {
            return true
        }
        return false
    }
}

// MARK: - MP4 Non-Faststart `moov` Atom Locator (32-bit & 64-bit `largesize`)

enum MP4MoovLocator {
    /// Walks ISO BMFF top-level box headers in `headData` (bytes 0..<N).
    /// Returns the EXACT byte offset of `moov` when `mdat` precedes `moov` (non-faststart MP4),
    /// or `nil` when `moov` is already at the head or the container is not an MP4/MOV.
    static func locateTailMoovOffset(in rawHead: Data, totalLength: Int64) -> Int64? {
        guard totalLength > 65_536, rawHead.count >= 16 else { return nil }
        let data = rawHead.startIndex == 0 ? rawHead : Data(rawHead)
        // Must start with an ISO BMFF `ftyp` box
        guard data[4] == 0x66, data[5] == 0x74, data[6] == 0x79, data[7] == 0x70 else { return nil }

        var offset: Int64 = 0
        var iterations = 0
        while offset + 8 <= Int64(data.count) && iterations < 32 {
            iterations += 1
            let idx = Int(offset)
            let size32 = (UInt32(data[idx]) << 24)
                | (UInt32(data[idx + 1]) << 16)
                | (UInt32(data[idx + 2]) << 8)
                | UInt32(data[idx + 3])
            let fourCC = String(bytes: [data[idx + 4], data[idx + 5], data[idx + 6], data[idx + 7]], encoding: .ascii) ?? ""

            var boxSize: Int64 = Int64(size32)
            if size32 == 1 {
                guard offset + 16 <= Int64(data.count) else { return nil }
                var size64: UInt64 = 0
                for b in 0..<8 {
                    size64 = (size64 << 8) | UInt64(data[idx + 8 + b])
                }
                guard size64 >= 16, size64 <= UInt64(Int64.max) else { return nil }
                boxSize = Int64(size64)
            } else if size32 == 0 {
                // Extends to EOF
                return nil
            } else if boxSize < 8 {
                return nil
            }

            if fourCC == "moov" {
                // Faststart MP4: moov is already near byte 0!
                return nil
            }
            let (nextOffset, overflow) = offset.addingReportingOverflow(boxSize)
            guard !overflow, nextOffset > offset else { return nil }
            if fourCC == "mdat" {
                if nextOffset > 65_536 && nextOffset < totalLength {
                    return nextOffset
                }
                return nil
            }
            offset = nextOffset
        }
        return nil
    }
}

// MARK: - OOM-Proof Bounded Prefix Fetcher (Never Buffers Multi-GB HTTP 200 Responses!)

final class BoundedPrefixFetcher: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = BoundedPrefixFetcher()

    struct Result: Sendable {
        let data: Data
        let response: HTTPURLResponse
    }

    private final class PendingProbe {
        let maxBinaryBytes: Int
        let maxHTMLBytes: Int
        var response: HTTPURLResponse?
        var isHTMLOrError = false
        var buffer = Data()
        var continuation: CheckedContinuation<Result?, Never>?
        var finished = false

        init(maxBinaryBytes: Int, maxHTMLBytes: Int, continuation: CheckedContinuation<Result?, Never>) {
            self.maxBinaryBytes = maxBinaryBytes
            self.maxHTMLBytes = maxHTMLBytes
            self.continuation = continuation
        }
    }

    private let lock = NSLock()
    private var probes: [Int: PendingProbe] = [:]

    private lazy var session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        let opQueue = OperationQueue()
        opQueue.name = "app.meine.cloud.prefix.probe"
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        return URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
    }()

    private override init() {
        super.init()
    }

    func fetchPrefix(
        url: URL,
        maxBinaryBytes: Int = 16_384,
        maxHTMLBytes: Int = 131_072,
        timeout: TimeInterval = 12
    ) async -> Result? {
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = timeout
        req.setValue("bytes=0-\(max(1, maxBinaryBytes) - 1)", forHTTPHeaderField: "Range")
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if CloudMediaTypeSniffer.isGoogleHTTPSHost(url) {
            req.assumesHTTP3Capable = true
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }

        let task = session.dataTask(with: req)
        task.priority = URLSessionTask.highPriority
        let tid = task.taskIdentifier

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Result?, Never>) in
                let probe = PendingProbe(maxBinaryBytes: maxBinaryBytes, maxHTMLBytes: maxHTMLBytes, continuation: cont)
                lock.lock()
                probes[tid] = probe
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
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
        let http = response as? HTTPURLResponse
        let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let status = http?.statusCode ?? 0
        lock.lock()
        if let probe = probes[dataTask.taskIdentifier] {
            probe.response = http
            probe.isHTMLOrError = ct.contains("text/html") || ct.contains("application/xhtml+xml") || status >= 400
            let cap = probe.isHTMLOrError ? probe.maxHTMLBytes : probe.maxBinaryBytes
            probe.buffer.reserveCapacity(min(cap, 32_768))
        }
        lock.unlock()
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        var shouldCancel = false
        var finishResult: Result?
        var finishCont: CheckedContinuation<Result?, Never>?

        lock.lock()
        if let probe = probes[dataTask.taskIdentifier], !probe.finished {
            let cap = probe.isHTMLOrError ? probe.maxHTMLBytes : probe.maxBinaryBytes
            let rem = max(0, cap - probe.buffer.count)
            if rem > 0 {
                probe.buffer.append(data.count <= rem ? data : data.prefix(rem))
            }
            if probe.buffer.count >= cap {
                probe.finished = true
                shouldCancel = true
                if let resp = probe.response {
                    finishResult = Result(data: probe.buffer, response: resp)
                }
                finishCont = probe.continuation
                probe.continuation = nil
                probes.removeValue(forKey: dataTask.taskIdentifier)
            }
        }
        lock.unlock()

        if shouldCancel {
            dataTask.cancel()
        }
        finishCont?.resume(returning: finishResult)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        var finishResult: Result?
        var finishCont: CheckedContinuation<Result?, Never>?

        lock.lock()
        if let probe = probes.removeValue(forKey: task.taskIdentifier), !probe.finished {
            probe.finished = true
            if let resp = probe.response, (!probe.buffer.isEmpty || error == nil) {
                finishResult = Result(data: probe.buffer, response: resp)
            }
            finishCont = probe.continuation
            probe.continuation = nil
        }
        lock.unlock()

        finishCont?.resume(returning: finishResult)
    }
}

// MARK: - Append-Only Extent-Mapped Compact Disk Cache (`<hash>.seg` + `<hash>.idx`, RefCounted POSIX FD)

/// Crash-safe, compact, append-only disk extent store avoiding APFS sparse-file size inflation & `fd`-reuse UAF races.
final class RefCountedFD: @unchecked Sendable {
    let fd: Int32
    init(fd: Int32) { self.fd = fd }
    deinit {
        if fd >= 0 {
            Darwin.close(fd)
        }
    }
}

struct CloudDiskExtent: Codable, Equatable, Sendable {
    var logicalStart: Int64
    var logicalEnd: Int64
    var physicalOffset: Int64

    var length: Int64 { max(0, logicalEnd - logicalStart) }
}

private struct CloudDiskIndexFile: Codable, Sendable {
    var version: Int
    var canonicalKey: String
    var contentLength: Int64?
    var mimeType: String?
    var uti: String?
    var fileExtension: String?
    var extents: [CloudDiskExtent]
    var updatedAt: TimeInterval
}

/// Pure value-type sorted non-overlapping extent map (O(log N) lookup, coalescing, crash-safe validation).
struct CloudExtentMap: Sendable {
    private(set) var extents: [CloudDiskExtent] = []

    mutating func insert(_ newExtent: CloudDiskExtent) {
        guard newExtent.logicalEnd > newExtent.logicalStart else { return }
        // Trim any overlapping portions of `newExtent` against already-stored extents (keep first written physical bytes)
        var pending: [CloudDiskExtent] = [newExtent]
        var i = 0
        while i < extents.count && !pending.isEmpty {
            let ex = extents[i]
            var nextPending: [CloudDiskExtent] = []
            for p in pending {
                if p.logicalEnd <= ex.logicalStart || p.logicalStart >= ex.logicalEnd {
                    nextPending.append(p)
                } else {
                    if p.logicalStart < ex.logicalStart {
                        nextPending.append(CloudDiskExtent(
                            logicalStart: p.logicalStart,
                            logicalEnd: ex.logicalStart,
                            physicalOffset: p.physicalOffset
                        ))
                    }
                    if p.logicalEnd > ex.logicalEnd {
                        let delta = ex.logicalEnd - p.logicalStart
                        nextPending.append(CloudDiskExtent(
                            logicalStart: ex.logicalEnd,
                            logicalEnd: p.logicalEnd,
                            physicalOffset: p.physicalOffset + delta
                        ))
                    }
                }
            }
            pending = nextPending
            i += 1
        }
        guard !pending.isEmpty else { return }
        extents.append(contentsOf: pending)
        extents.sort { $0.logicalStart < $1.logicalStart }
        coalesceAdjacent()
    }

    private mutating func coalesceAdjacent() {
        guard extents.count > 1 else { return }
        var merged: [CloudDiskExtent] = []
        merged.reserveCapacity(extents.count)
        for ex in extents {
            if let last = merged.last,
               last.logicalEnd == ex.logicalStart,
               last.physicalOffset + last.length == ex.physicalOffset {
                merged[merged.count - 1].logicalEnd = ex.logicalEnd
            } else {
                merged.append(ex)
            }
        }
        extents = merged
    }

    mutating func pruneCorrupted(actualPhysicalSize: Int64) {
        extents = extents.filter { ex in
            ex.logicalEnd > ex.logicalStart
                && ex.physicalOffset >= 0
                && ex.physicalOffset + ex.length <= actualPhysicalSize
        }
        extents.sort { $0.logicalStart < $1.logicalStart }
    }

    /// Finds the cached extent slice containing `offset`, capped to `maxBytes`.
    func lookup(at offset: Int64, maxBytes: Int) -> (physicalOffset: Int64, length: Int)? {
        guard maxBytes > 0, !extents.isEmpty else { return nil }
        var lo = 0
        var hi = extents.count - 1
        while lo <= hi {
            let mid = (lo + hi) >> 1
            let ex = extents[mid]
            if offset < ex.logicalStart {
                hi = mid - 1
            } else if offset >= ex.logicalEnd {
                lo = mid + 1
            } else {
                let delta = offset - ex.logicalStart
                let avail = ex.logicalEnd - offset
                let take = Int(min(avail, Int64(maxBytes)))
                guard take > 0 else { return nil }
                return (ex.physicalOffset + delta, take)
            }
        }
        return nil
    }

    /// Returns the furthest contiguous cached byte offset `>= start`.
    func contiguousEnd(from start: Int64) -> Int64 {
        var cursor = start
        for ex in extents {
            if ex.logicalEnd <= cursor { continue }
            if ex.logicalStart > cursor { break }
            cursor = ex.logicalEnd
        }
        return cursor
    }

    func coversCompletely(totalLength: Int64) -> Bool {
        totalLength > 0 && contiguousEnd(from: 0) >= totalLength
    }

    var totalLogicalBytes: Int64 {
        extents.reduce(0) { $0 + $1.length }
    }
}

final class CloudStreamDiskStore: @unchecked Sendable {
    static let shared = CloudStreamDiskStore()
    static let globalMaxBytes: Int64 = 256 * 1_048_576 // 256 MB LRU on NVMe flash
    static let perStreamMaxBytes: Int64 = 128 * 1_048_576 // 128 MB max per stream

    let writeQueue = DispatchQueue(label: "app.meine.cloud.disk.write", qos: .utility)
    let readQueue = DispatchQueue(label: "app.meine.cloud.disk.read", qos: .userInitiated, attributes: .concurrent)
    private let readLimiter = DispatchSemaphore(value: 4)

    let directoryURL: URL

    private init() {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        var dir = base.appendingPathComponent("meine-cloud-stream-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var rv = URLResourceValues()
        rv.isExcludedFromBackup = true
        try? dir.setResourceValues(rv)
        self.directoryURL = dir
    }

    func fileStem(for canonicalKey: String) -> String {
        let digest = SHA256.hash(data: Data(canonicalKey.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    func segmentURL(for canonicalKey: String) -> URL {
        directoryURL.appendingPathComponent("\(fileStem(for: canonicalKey)).seg")
    }

    func indexURL(for canonicalKey: String) -> URL {
        directoryURL.appendingPathComponent("\(fileStem(for: canonicalKey)).idx")
    }

    struct OpenedStreamDisk {
        let fd: RefCountedFD
        var physicalEnd: Int64
        var extentMap: CloudExtentMap
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType?
    }

    /// Opens or creates the compact `.seg` file and validates persisted `.idx` extents against actual physical file size.
    func openOrCreateSync(canonicalKey: String) -> OpenedStreamDisk? {
        let segURL = segmentURL(for: canonicalKey)
        let idxURL = indexURL(for: canonicalKey)
        let rawFD = Darwin.open(segURL.path, O_RDWR | O_CREAT, S_IRUSR | S_IWUSR)
        guard rawFD >= 0 else { return nil }
        let refFD = RefCountedFD(fd: rawFD)

        var st = stat()
        let actualSize: Int64 = (fstat(rawFD, &st) == 0) ? max(0, Int64(st.st_size)) : 0
        var map = CloudExtentMap()
        var savedLen: Int64?
        var savedType: CloudMediaTypeSniffer.DetectedType?

        if let idxData = try? Data(contentsOf: idxURL),
           let decoded = try? JSONDecoder().decode(CloudDiskIndexFile.self, from: idxData),
           decoded.version == 1,
           decoded.canonicalKey == canonicalKey {
            for ex in decoded.extents {
                map.insert(ex)
            }
            map.pruneCorrupted(actualPhysicalSize: actualSize)
            savedLen = decoded.contentLength
            if let m = decoded.mimeType, let u = decoded.uti, let e = decoded.fileExtension {
                savedType = CloudMediaTypeSniffer.DetectedType(mimeType: m, uti: u, fileExtension: e)
            }
        }
        return OpenedStreamDisk(
            fd: refFD,
            physicalEnd: actualSize,
            extentMap: map,
            contentLength: savedLen,
            detectedType: savedType
        )
    }

    /// Appends `data` sequentially to `fd` at `physicalOffset` using POSIX `pwrite`. Returns bytes written.
    func pwriteAll(fd: RefCountedFD, data: Data, at physicalOffset: Int64) -> Int {
        guard !data.isEmpty else { return 0 }
        return data.withUnsafeBytes { rawBuf -> Int in
            guard let base = rawBuf.baseAddress else { return 0 }
            var total = 0
            while total < rawBuf.count {
                let n = Darwin.pwrite(fd.fd, base.advanced(by: total), rawBuf.count - total, off_t(physicalOffset + Int64(total)))
                if n <= 0 {
                    if errno == EINTR { continue }
                    break
                }
                total += n
            }
            return total
        }
    }

    /// Reads `length` bytes from `fd` at `physicalOffset` using POSIX `pread` on `readQueue` (never under `NSLock`).
    func preadAsync(fd: RefCountedFD, physicalOffset: Int64, length: Int, completion: @escaping @Sendable (Data?) -> Void) {
        readQueue.async { [weak self] in
            guard let self else { completion(nil); return }
            self.readLimiter.wait()
            defer { self.readLimiter.signal() }
            var buf = Data(count: length)
            let readBytes: Int = buf.withUnsafeMutableBytes { rawBuf in
                guard let base = rawBuf.baseAddress else { return 0 }
                var total = 0
                while total < length {
                    let n = Darwin.pread(fd.fd, base.advanced(by: total), length - total, off_t(physicalOffset + Int64(total)))
                    if n <= 0 {
                        if n < 0 && errno == EINTR { continue }
                        break
                    }
                    total += n
                }
                return total
            }
            if readBytes == length {
                completion(buf)
            } else if readBytes > 0 {
                completion(Data(buf.prefix(readBytes)))
            } else {
                completion(nil)
            }
        }
    }

    func persistIndex(
        canonicalKey: String,
        contentLength: Int64?,
        detectedType: CloudMediaTypeSniffer.DetectedType?,
        extents: [CloudDiskExtent]
    ) {
        let idxURL = indexURL(for: canonicalKey)
        let record = CloudDiskIndexFile(
            version: 1,
            canonicalKey: canonicalKey,
            contentLength: contentLength,
            mimeType: detectedType?.mimeType,
            uti: detectedType?.uti,
            fileExtension: detectedType?.fileExtension,
            extents: extents,
            updatedAt: Date().timeIntervalSince1970
        )
        if let encoded = try? JSONEncoder().encode(record) {
            try? encoded.write(to: idxURL, options: .atomic)
        }
    }

    func removeFiles(for canonicalKey: String) {
        let seg = segmentURL(for: canonicalKey)
        let idx = indexURL(for: canonicalKey)
        writeQueue.async {
            try? FileManager.default.removeItem(at: seg)
            try? FileManager.default.removeItem(at: idx)
        }
    }

    func purgeAllFiles() {
        let dir = directoryURL
        writeQueue.async {
            if let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for u in urls { try? FileManager.default.removeItem(at: u) }
            }
        }
    }

    func evictInactiveFilesIfNeeded(activeStems: Set<String>) {
        let dir = directoryURL
        writeQueue.async {
            let fm = FileManager.default
            guard let urls = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]
            ) else { return }
            let segFiles = urls.filter { $0.pathExtension == "seg" }
            var entries: [(url: URL, stem: String, size: Int64, mtime: Date)] = []
            var totalSize: Int64 = 0
            for u in segFiles {
                let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let sz = Int64(rv?.fileSize ?? 0)
                let mt = rv?.contentModificationDate ?? .distantPast
                let stem = u.deletingPathExtension().lastPathComponent
                entries.append((u, stem, sz, mt))
                totalSize += sz
            }
            guard totalSize > Self.globalMaxBytes else { return }
            let sorted = entries.sorted { $0.mtime < $1.mtime }
            for entry in sorted {
                if totalSize <= (Self.globalMaxBytes * 3) / 4 { break }
                guard !activeStems.contains(entry.stem) else { continue }
                try? fm.removeItem(at: entry.url)
                try? fm.removeItem(at: dir.appendingPathComponent("\(entry.stem).idx"))
                totalSize -= entry.size
            }
        }
    }

    /// Materializes a complete contiguous file from `.seg` extents to `destinationURL` (0 extra network bytes!).
    func exportCompleteCopySync(fd: RefCountedFD, extentMap: CloudExtentMap, totalLength: Int64, to destinationURL: URL) -> Bool {
        guard extentMap.coversCompletely(totalLength: totalLength) else { return false }
        let tmpURL = destinationURL.appendingPathExtension("tmp-\(UUID().uuidString.prefix(8))")
        let outFD = Darwin.open(tmpURL.path, O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR)
        guard outFD >= 0 else { return false }
        defer { Darwin.close(outFD) }

        var logicalPos: Int64 = 0
        let copyBlockSize = 262_144
        var scratch = [UInt8](repeating: 0, count: copyBlockSize)

        while logicalPos < totalLength {
            let want = Int(min(Int64(copyBlockSize), totalLength - logicalPos))
            guard let hit = extentMap.lookup(at: logicalPos, maxBytes: want) else {
                try? FileManager.default.removeItem(at: tmpURL)
                return false
            }
            let got: Int = scratch.withUnsafeMutableBytes { buf in
                guard let base = buf.baseAddress else { return 0 }
                var t = 0
                while t < hit.length {
                    let n = Darwin.pread(fd.fd, base.advanced(by: t), hit.length - t, off_t(hit.physicalOffset + Int64(t)))
                    if n <= 0 {
                        if n < 0 && errno == EINTR { continue }
                        break
                    }
                    t += n
                }
                return t
            }
            guard got == hit.length else {
                try? FileManager.default.removeItem(at: tmpURL)
                return false
            }
            let wrote: Int = scratch.withUnsafeBytes { buf in
                guard let base = buf.baseAddress else { return 0 }
                var t = 0
                while t < got {
                    let n = Darwin.write(outFD, base.advanced(by: t), got - t)
                    if n <= 0 {
                        if n < 0 && errno == EINTR { continue }
                        break
                    }
                    t += n
                }
                return t
            }
            guard wrote == got else {
                try? FileManager.default.removeItem(at: tmpURL)
                return false
            }
            logicalPos += Int64(got)
        }

        try? FileManager.default.removeItem(at: destinationURL)
        do {
            try FileManager.default.moveItem(at: tmpURL, to: destinationURL)
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            return false
        }
    }
}

// MARK: - Unified Continuous-Stride + Dual-Socket + Disk-Extent Streaming Engine (Shared by AVPlayer & VLCKit)

/// Out-of-the-box high-throughput, crash-proof, bounded-RAM streaming engine for Google Drive & Cloud video/audio:
/// - **Zero-overflow arithmetic** & strict **metadata-before-data** FIFO guarantees across RAM, disk, and live network paths
/// - **Exact-offset adaptive bounded strides** (16 MB video / 4 MB audio, 0 seek alignment waste, HTTP/3 QUIC on Google HTTPS)
/// - **Always-on watermark** (12–24 MB video / 1.5–4 MB audio) preventing fast-Wi-Fi runaway & paused bandwidth waste
/// - **Adaptive True-Dual-Socket Turbo Lane 1** (separate `URLSession` = distinct TCP/QUIC socket & cwnd, non-overlapping 8 MB strides ONLY when Lane 0 is throttled < 3.5 MB/s on video > 16 MB!)
/// - **Dedicated Metadata Lane + Parallel `MP4MoovLocator` / MKV Tail Prefetch** (never cancels or thrashes Lane 0!)
/// - **Append-Only Extent-Mapped NVMe Disk Cache** (256 MB LRU, 128 MB/stream, 8 MB hot RAM ring, zero APFS sparse bloat, 0 ms replay/engine-switch/seek!)
final class CloudMediaChunkBuffer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = CloudMediaChunkBuffer()

    /// Preserved 1 MB compatibility constant (also used as baseline unit in tests & metrics).
    static let chunkSize: Int64 = 1_048_576
    static let maxRAMBytesPerStream: Int = 8 * 1_048_576 // 8 MB hot RAM ring per stream (NVMe holds up to 128 MB!)
    static let maxCachedStreams = 3
    static let hotCDNTTL: TimeInterval = 210 // 3.5 min in-RAM direct CDN fast-path

    // Exact-offset stride & watermark profiles
    static let videoPrimaryStride: Int64 = 16 * 1_048_576
    static let videoTurboStride: Int64 = 8 * 1_048_576
    static let videoLowWater: Int64 = 12 * 1_048_576
    static let videoHighWater: Int64 = 24 * 1_048_576
    static let audioPrimaryStride: Int64 = 4 * 1_048_576
    static let audioLowWater: Int64 = 1_572_864 // 1.5 MB
    static let audioHighWater: Int64 = 4 * 1_048_576
    static let turboActivationThresholdBPS: Double = 3.5 * 1_048_576.0 // Only spin up Lane 1 if throttled < 3.5 MB/s!

    enum StreamProfile: String, Sendable {
        case video
        case audio
    }

    enum LaneKind: Sendable {
        case primary
        case turbo
        case metadata
    }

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

    struct TerminalErrorRecord: Sendable {
        let httpStatus: Int
        let message: String
        let recordedAt: Date
    }

    private struct RAMBlock {
        var logicalStart: Int64
        var data: Data // Always 0-based `Data`
        var logicalEnd: Int64 { logicalStart + Int64(data.count) }
    }

    private final class ActiveReader {
        let id: UInt64
        let streamKey: String
        let startOffset: Int64
        var cursor: Int64
        let endOffset: Int64?
        let isContentInfoOnly: Bool
        let pullPaced: Bool
        let profile: StreamProfile
        var pendingPullBytes: Int
        let dispatchQueue: DispatchQueue
        var deliveredMetadata = false
        var diskReadInFlight = false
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
            profile: StreamProfile,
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
            self.profile = profile
            self.pendingPullBytes = 0
            self.dispatchQueue = dispatchQueue
            self.onMetadata = onMetadata
            self.onData = onData
            self.onComplete = onComplete
        }
    }

    private final class StrideFetch {
        let id: UInt64
        let streamKey: String
        let lane: LaneKind
        let startByte: Int64
        var expectedEndByte: Int64
        var writtenEnd: Int64
        let usedHotCDN: Bool
        let retryCount: Int
        let didRecoverDrive: Bool
        let startedAt: Date
        weak var task: URLSessionDataTask?
        var taskID: Int = 0
        var sessionTag: Int = 0 // 0 = primary/meta session, 1 = turbo session
        var responseStatus: Int = 0
        var responseContentType: String?
        var responseContentDisposition: String?
        var isHTML = false
        var headersConfirmed = false
        var skipLeadingBytes: Int64 = 0
        var serverIgnoredRange = false
        var liveBuffer = Data()
        var liveBufferStart: Int64
        var pendingDiskData = Data()
        var pendingDiskStart: Int64
        var htmlBuffer = Data()
        var sniffedType: CloudMediaTypeSniffer.DetectedType?
        var cancelledExplicitly = false
        var cancelledForHTMLCap = false
        var bytesSinceThroughputMark: Int64 = 0
        var throughputMarkAt: Date

        init(
            id: UInt64,
            streamKey: String,
            lane: LaneKind,
            startByte: Int64,
            expectedEndByte: Int64,
            usedHotCDN: Bool,
            retryCount: Int,
            didRecoverDrive: Bool
        ) {
            self.id = id
            self.streamKey = streamKey
            self.lane = lane
            self.startByte = startByte
            self.expectedEndByte = expectedEndByte
            self.writtenEnd = startByte
            self.liveBufferStart = startByte
            self.pendingDiskStart = startByte
            self.usedHotCDN = usedHotCDN
            self.retryCount = retryCount
            self.didRecoverDrive = didRecoverDrive
            let now = Date()
            self.startedAt = now
            self.throughputMarkAt = now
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
        var profile: StreamProfile = .video
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType?
        var hasConfirmedHeaders: Bool = false
        var headPrefixData: Data?
        var ramBlocks: [RAMBlock] = []
        var totalRAMBytes: Int = 0

        // Append-only NVMe disk cache state
        var diskOpened: Bool = false
        var diskFD: RefCountedFD?
        var diskPhysicalEnd: Int64 = 0
        var diskExtentMap = CloudExtentMap()
        var bytesWrittenSinceIndexFlush: Int = 0

        // Active network fetches
        var primaryFetch: StrideFetch?
        var turboFetch: StrideFetch?
        var metadataFetches: [StrideFetch] = []
        var readers: [UInt64: ActiveReader] = [:]

        var resolvedAt: Date = Date()
        var isResolvingDrive: Bool = false
        var didScheduleIndexPrefetch: Bool = false
        var readerGeneration: UInt64 = 0
        var lane0EMA: Double = 0
        var lane0FlowStartedAt: Date?
        var recentThrottleEvents: Int = 0
        var lastTerminalError: TerminalErrorRecord?

        init(
            canonicalKey: String,
            originalURL: URL,
            canonicalResolvedURL: URL,
            filenameHint: String?,
            badgeHint: String?,
            profile: StreamProfile
        ) {
            self.canonicalKey = canonicalKey
            self.originalURL = originalURL
            self.canonicalResolvedURL = canonicalResolvedURL
            self.filenameHint = filenameHint
            self.badgeHint = badgeHint
            self.profile = profile
        }

        func activeHotCDN(now: Date = Date()) -> URL? {
            guard let url = hotCDNURL, now < hotCDNExpiresAt else { return nil }
            return url
        }

        func allActiveFetches() -> [StrideFetch] {
            var out: [StrideFetch] = []
            if let p = primaryFetch { out.append(p) }
            if let t = turboFetch { out.append(t) }
            out.append(contentsOf: metadataFetches)
            return out
        }

        func storeRAMSlice(logicalStart: Int64, data: Data, maxBytes: Int = CloudMediaChunkBuffer.maxRAMBytesPerStream) {
            guard !data.isEmpty else { return }
            let normalized = data.startIndex == 0 ? data : Data(data)
            // Coalesce with tail block if contiguous and small
            if var last = ramBlocks.last, last.logicalEnd == logicalStart, last.data.count + normalized.count <= 524_288 {
                last.data.append(normalized)
                ramBlocks[ramBlocks.count - 1] = last
                totalRAMBytes += normalized.count
            } else {
                ramBlocks.append(RAMBlock(logicalStart: logicalStart, data: normalized))
                totalRAMBytes += normalized.count
            }
            trimRAM(maxAllowed: maxBytes)
        }

        func trimRAM(maxAllowed: Int) {
            let readerPositions = readers.values.map(\.cursor)
            while totalRAMBytes > maxAllowed && !ramBlocks.isEmpty {
                // Evict oldest block that isn't right under an active reader (or byte 0 head)
                if let idx = ramBlocks.firstIndex(where: { blk in
                    if blk.logicalStart == 0 && blk.data.count <= 65_536 { return false }
                    return !readerPositions.contains(where: { $0 >= blk.logicalStart - 262_144 && $0 <= blk.logicalEnd + 262_144 })
                }) {
                    let removed = ramBlocks.remove(at: idx)
                    totalRAMBytes = max(0, totalRAMBytes - removed.data.count)
                } else {
                    let removed = ramBlocks.removeFirst()
                    totalRAMBytes = max(0, totalRAMBytes - removed.data.count)
                }
            }
        }

        /// O(N) lookup across small hot RAM ring (<= 16–32 blocks). Always returns a 0-based `Data` slice!
        func lookupRAM(at offset: Int64, maxBytes: Int) -> Data? {
            guard maxBytes > 0 else { return nil }
            // Fast check for seeded head prefix
            if let prefix = headPrefixData, offset >= 0, offset < Int64(prefix.count) {
                let startOff = Int(offset)
                let avail = prefix.count - startOff
                let take = min(avail, maxBytes)
                if take > 0 {
                    let lo = prefix.startIndex + startOff
                    return Data(prefix[lo..<(lo + take)])
                }
            }
            for blk in ramBlocks {
                if offset >= blk.logicalStart && offset < blk.logicalEnd {
                    let localOff = Int(offset - blk.logicalStart)
                    let avail = blk.data.count - localOff
                    let take = min(avail, maxBytes)
                    if take > 0 {
                        let lo = blk.data.startIndex + localOff
                        return Data(blk.data[lo..<(lo + take)])
                    }
                }
            }
            return nil
        }

        /// Computes the furthest contiguous byte `>= start` covered by RAM, disk extents, or active stride fetches.
        func contiguousCoveredOrScheduledEnd(from start: Int64) -> Int64 {
            var spans: [(Int64, Int64)] = []
            if let prefix = headPrefixData, !prefix.isEmpty {
                spans.append((0, Int64(prefix.count)))
            }
            for blk in ramBlocks {
                spans.append((blk.logicalStart, blk.logicalEnd))
            }
            for ex in diskExtentMap.extents {
                spans.append((ex.logicalStart, ex.logicalEnd))
            }
            for f in allActiveFetches() where !f.cancelledExplicitly && !f.isHTML && f.responseStatus < 400 {
                spans.append((f.startByte, f.expectedEndByte))
            }
            spans.sort { $0.0 < $1.0 }
            var cursor = start
            for (s, e) in spans {
                if e <= cursor { continue }
                if s > cursor { break }
                cursor = e
            }
            return cursor
        }

        func contiguousCachedEnd(from start: Int64) -> Int64 {
            var spans: [(Int64, Int64)] = []
            if let prefix = headPrefixData, !prefix.isEmpty {
                spans.append((0, Int64(prefix.count)))
            }
            for blk in ramBlocks {
                spans.append((blk.logicalStart, blk.logicalEnd))
            }
            for ex in diskExtentMap.extents {
                spans.append((ex.logicalStart, ex.logicalEnd))
            }
            for f in allActiveFetches() where !f.cancelledExplicitly && !f.isHTML && f.responseStatus < 400 && f.writtenEnd > f.startByte {
                spans.append((f.startByte, f.writtenEnd))
            }
            spans.sort { $0.0 < $1.0 }
            var cursor = start
            for (s, e) in spans {
                if e <= cursor { continue }
                if s > cursor { break }
                cursor = e
            }
            return cursor
        }
    }

    private struct DiskReadJob {
        let streamKey: String
        let readerID: UInt64
        let fd: RefCountedFD
        let expectedCursor: Int64
        let physicalOffset: Int64
        let length: Int
    }

    private struct DiskWriteJob {
        let streamKey: String
        let fd: RefCountedFD
        let logicalStart: Int64
        let data: Data
        let flushIndex: Bool
    }

    private let lock = NSLock()
    private var streams: [String: StreamState] = [:]
    private var streamOrder: [String] = []
    private var fetchesByKey: [UInt64: StrideFetch] = [:] // key = (sessionTag << 32) | taskID
    private var nextReaderID: UInt64 = 1
    private var nextFetchID: UInt64 = 1
    private let callbackQueue = DispatchQueue(label: "app.meine.cloud.chunk.callbacks", qos: .userInitiated)

    private func makeSession(name: String) -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 24
        cfg.timeoutIntervalForResource = 86_400
        cfg.waitsForConnectivity = true
        let opQueue = OperationQueue()
        opQueue.name = name
        // MUST stay 1 so Foundation never dispatches `didReceive data` out-of-order for the same task!
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        return URLSession(configuration: cfg, delegate: self, delegateQueue: opQueue)
    }

    /// Primary + Metadata session (HTTP/3 QUIC capable, shared cookie jar).
    private lazy var primarySession: URLSession = makeSession(name: "app.meine.cloud.primary.net")

    /// Independent second URLSession for True-Dual-Socket Adaptive Turbo Lane 1 (separate TCP/QUIC socket & cwnd!).
    private lazy var turboSession: URLSession = makeSession(name: "app.meine.cloud.turbo.net")

    private func fetchLookupKey(session: URLSession, taskID: Int) -> UInt64 {
        let tag: UInt64 = (session === turboSession) ? 1 : 0
        return (tag << 32) | UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: taskID)))
    }

    private func fetchLookupKey(sessionTag: Int, taskID: Int) -> UInt64 {
        (UInt64(sessionTag) << 32) | UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: taskID)))
    }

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

    // MARK: - Public API

    /// Non-destructive memory-warning cleanup: evicts idle RAM streams & shrinks active hot RAM ring to 2 MB (NVMe disk remains intact!).
    func handleMemoryWarning() {
        var tasksToCancel: [URLSessionDataTask] = []
        lock.lock()
        let idleKeys = streams.compactMap { $0.value.readers.isEmpty ? $0.key : nil }
        for key in idleKeys {
            if let state = streams.removeValue(forKey: key) {
                cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
            }
            streamOrder.removeAll { $0 == key }
        }
        for state in streams.values {
            state.trimRAM(maxAllowed: 2 * 1_048_576)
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

    /// Safe bounded prefix probe reusing HTTP/3 + cookie pool without ever OOMing on HTTP 200 full-file responses.
    func probePrefix(
        url: URL,
        maxBinaryBytes: Int = 16_384,
        maxHTMLBytes: Int = 131_072,
        timeout: TimeInterval = 12
    ) async -> BoundedPrefixFetcher.Result? {
        await BoundedPrefixFetcher.shared.fetchPrefix(
            url: url,
            maxBinaryBytes: maxBinaryBytes,
            maxHTMLBytes: maxHTMLBytes,
            timeout: timeout
        )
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
        var tasksToCancel: [URLSessionDataTask] = []
        var writeJobs: [DiskWriteJob] = []

        lock.lock()
        let state = getOrCreateStreamLocked(
            key: key,
            originalURL: originalURL,
            resolvedURL: resolvedURL,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: .video,
            tasksToCancel: &tasksToCancel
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
            state.hasConfirmedHeaders = true
        }
        if let detectedType {
            state.detectedType = detectedType
        }
        if let headData, !headData.isEmpty {
            let normalized = headData.startIndex == 0 ? headData : Data(headData)
            if normalized.count > (state.headPrefixData?.count ?? 0) {
                state.headPrefixData = normalized
            }
            if state.diskOpened, let fd = state.diskFD, state.diskExtentMap.contiguousEnd(from: 0) < Int64(normalized.count) {
                writeJobs.append(DiskWriteJob(streamKey: key, fd: fd, logicalStart: 0, data: normalized, flushIndex: true))
            }
        }
        state.resolvedAt = Date()
        state.lastTerminalError = nil
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        enqueueDiskWrites(writeJobs)
    }

    func cachedSnapshot(for url: URL) -> StreamMetadataSnapshot? {
        let key = Self.canonicalKey(for: url)
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        guard let state = streams[key], now.timeIntervalSince(state.resolvedAt) < 600 else { return nil }
        let cachedBytes = state.diskExtentMap.totalLogicalBytes + Int64(state.totalRAMBytes)
        let approxChunks = max(
            Int(cachedBytes / Self.chunkSize),
            (state.headPrefixData?.isEmpty == false || !state.ramBlocks.isEmpty || !state.diskExtentMap.extents.isEmpty) ? 1 : 0
        )
        return StreamMetadataSnapshot(
            canonicalKey: key,
            canonicalResolvedURL: state.canonicalResolvedURL,
            hotCDNURL: state.activeHotCDN(now: now),
            contentLength: state.contentLength,
            detectedType: state.detectedType,
            cachedChunkCount: approxChunks,
            headPrefixBytes: state.headPrefixData?.count ?? (state.ramBlocks.first(where: { $0.logicalStart == 0 })?.data.count ?? 0)
        )
    }

    /// Returns cached leading bytes (`0..<N`) from RAM/head prefix (0 network RTTs — ideal for embedded ID3/MP4/FLAC lyrics!).
    func cachedHeadBytes(for url: URL, maxBytes: Int = 196_608) -> Data? {
        let key = Self.canonicalKey(for: url)
        var out = Data()
        lock.lock()
        guard let state = streams[key] else {
            lock.unlock()
            return nil
        }
        var cursor: Int64 = 0
        while out.count < maxBytes {
            if let slice = state.lookupRAM(at: cursor, maxBytes: maxBytes - out.count), !slice.isEmpty {
                out.append(slice)
                cursor += Int64(slice.count)
            } else {
                break
            }
        }
        lock.unlock()
        return out.isEmpty ? nil : out
    }

    /// Returns the most recent structured terminal HTTP error (`401/403/404/429`) recorded for `url` within the last 60s.
    func lastTerminalError(for url: URL) -> TerminalErrorRecord? {
        let key = Self.canonicalKey(for: url)
        let now = Date()
        lock.lock()
        defer { lock.unlock() }
        guard let rec = streams[key]?.lastTerminalError, now.timeIntervalSince(rec.recordedAt) < 60 else { return nil }
        return rec
    }

    /// If `url` is 100% cached in our NVMe `.seg` store, materializes a standalone copy to `destinationURL` (0 extra network!).
    func exportCompleteLocalCopy(for url: URL, to destinationURL: URL) async -> Bool {
        let key = Self.canonicalKey(for: url)
        let snapshot: (fd: RefCountedFD, map: CloudExtentMap, totalLen: Int64)? = lock.withLock {
            guard let st = streams[key],
                  let fd = st.diskFD,
                  let len = st.contentLength,
                  len > 0,
                  st.diskExtentMap.coversCompletely(totalLength: len) else {
                return nil
            }
            return (fd, st.diskExtentMap, len)
        }
        guard let snapshot else { return false }
        return await withCheckedContinuation { cont in
            CloudStreamDiskStore.shared.readQueue.async {
                let ok = CloudStreamDiskStore.shared.exportCompleteCopySync(
                    fd: snapshot.fd,
                    extentMap: snapshot.map,
                    totalLength: snapshot.totalLen,
                    to: destinationURL
                )
                cont.resume(returning: ok)
            }
        }
    }

    /// Pre-warms ONLY lightweight 16 KB Drive confirmation & metadata (never steals multi-MB bandwidth during playback).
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

    /// Opens a streaming reader backed by hot RAM ring + append-only NVMe disk extents + exact-offset bounded strides.
    func openReader(
        for url: URL,
        resolvedTarget: URL? = nil,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        startOffset: Int64,
        endOffset: Int64?,
        isContentInfoOnly: Bool = false,
        pullPaced: Bool = false,
        profile: StreamProfile = .video,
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
        var diskReads: [DiskReadJob] = []
        var needsDiskOpen = false

        lock.lock()
        let state = getOrCreateStreamLocked(
            key: key,
            originalURL: url,
            resolvedURL: resolvedTarget ?? url,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: profile,
            tasksToCancel: &tasksToCancel
        )
        if profile == .audio {
            state.profile = .audio
        }
        if !state.diskOpened {
            state.diskOpened = true
            needsDiskOpen = true
        }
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
            profile: state.profile,
            dispatchQueue: callbackQueueOverride ?? callbackQueue,
            onMetadata: onMetadata,
            onData: onData,
            onComplete: onComplete
        )
        state.readers[rid] = reader
        if !needsDiskOpen {
            pumpReaderLocked(
                state: state,
                reader: reader,
                callbacks: &workItems,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel,
                diskReads: &diskReads
            )
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)

        if needsDiskOpen {
            openDiskStoreAsync(forKey: key)
        }
        return ReaderToken(streamKey: key, readerID: rid)
    }

    private func openDiskStoreAsync(forKey key: String) {
        CloudStreamDiskStore.shared.writeQueue.async { [weak self] in
            guard let self else { return }
            let opened = CloudStreamDiskStore.shared.openOrCreateSync(canonicalKey: key)
            var workItems: [(DispatchQueue, () -> Void)] = []
            var tasksToResume: [URLSessionDataTask] = []
            var tasksToCancel: [URLSessionDataTask] = []
            var diskReads: [DiskReadJob] = []
            var writeJobs: [DiskWriteJob] = []
            var activeStems = Set<String>()

            self.lock.lock()
            if let state = self.streams[key] {
                if let opened {
                    state.diskFD = opened.fd
                    state.diskPhysicalEnd = opened.physicalEnd
                    state.diskExtentMap = opened.extentMap
                    if state.contentLength == nil, let len = opened.contentLength, len > 0 {
                        state.contentLength = len
                        state.hasConfirmedHeaders = true
                    }
                    if state.detectedType == nil, let dt = opened.detectedType {
                        state.detectedType = dt
                    }
                    if let head = state.headPrefixData, !head.isEmpty,
                       state.diskExtentMap.contiguousEnd(from: 0) < Int64(head.count) {
                        writeJobs.append(DiskWriteJob(streamKey: key, fd: opened.fd, logicalStart: 0, data: head, flushIndex: true))
                    }
                }
                self.pumpAllReadersLocked(
                    state: state,
                    callbacks: &workItems,
                    tasksToResume: &tasksToResume,
                    tasksToCancel: &tasksToCancel,
                    diskReads: &diskReads
                )
            }
            for k in self.streams.keys {
                activeStems.insert(CloudStreamDiskStore.shared.fileStem(for: k))
            }
            self.dispatchCallbacksLocked(workItems)
            self.lock.unlock()

            for t in tasksToCancel { t.cancel() }
            for t in tasksToResume { t.resume() }
            self.dispatchDiskReads(diskReads)
            self.enqueueDiskWrites(writeJobs)
            CloudStreamDiskStore.shared.evictInactiveFilesIfNeeded(activeStems: activeStems)
        }
    }

    /// Pull-paced consumer demand signal: releases up to `maxBytes` (default 128 KB) without ever bloating loopback queues.
    func requestNextSlice(_ token: ReaderToken, maxBytes: Int = 131_072) {
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []

        lock.lock()
        if let state = streams[token.streamKey],
           let reader = state.readers[token.readerID],
           !reader.finished && !reader.cancelled {
            reader.pendingPullBytes = max(reader.pendingPullBytes, max(16_384, maxBytes))
            pumpReaderLocked(
                state: state,
                reader: reader,
                callbacks: &workItems,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel,
                diskReads: &diskReads
            )
            dispatchCallbacksLocked(workItems)
        }
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
    }

    func cancelReader(_ token: ReaderToken) {
        var scheduleGraceCleanup: (key: String, generation: UInt64)? = nil
        lock.lock()
        if let state = streams[token.streamKey], let reader = state.readers.removeValue(forKey: token.readerID) {
            reader.cancelled = true
            reader.finished = true
            if state.readers.isEmpty {
                scheduleGraceCleanup = (key: token.streamKey, generation: state.readerGeneration)
            }
        }
        lock.unlock()

        if let grace = scheduleGraceCleanup {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(250)) { [weak self] in
                self?.cleanupOrphanFetchesIfStillIdle(streamKey: grace.key, expectedGeneration: grace.generation)
            }
        }
    }

    /// Immediately cancels active network fetches & readers for a single stream (preserving its NVMe `.seg` cache!).
    func cancelStream(for url: URL) {
        let key = Self.canonicalKey(for: url)
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)

        lock.lock()
        if let state = streams[key] {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
            state.isResolvingDrive = false
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
    }

    private func cleanupOrphanFetchesIfStillIdle(streamKey: String, expectedGeneration: UInt64) {
        var tasksToCancel: [URLSessionDataTask] = []
        lock.lock()
        if let state = streams[streamKey],
           state.readers.isEmpty,
           state.readerGeneration == expectedGeneration {
            // Cancel all orphaned network transfers (for audio AND video) once no reader returns within 250ms!
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
        }
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
    }

    func cancelAllReadersAndPrefetches() {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)

        lock.lock()
        for state in streams.values {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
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
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)

        lock.lock()
        if let state = streams.removeValue(forKey: key) {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
        }
        streamOrder.removeAll { $0 == key }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        CloudStreamDiskStore.shared.removeFiles(for: key)
    }

    func purgeAll() {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)

        lock.lock()
        for state in streams.values {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
        }
        streams.removeAll()
        streamOrder.removeAll()
        fetchesByKey.removeAll()
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        CloudStreamDiskStore.shared.purgeAllFiles()
    }

    // MARK: - Internal Locked Engine

    private func cancelAllFetchesLocked(state: StreamState, tasksToCancel: inout [URLSessionDataTask]) {
        for f in state.allActiveFetches() {
            f.cancelledExplicitly = true
            fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: f.sessionTag, taskID: f.taskID))
            if let t = f.task { tasksToCancel.append(t) }
        }
        state.primaryFetch = nil
        state.turboFetch = nil
        state.metadataFetches.removeAll()
    }

    private func getOrCreateStreamLocked(
        key: String,
        originalURL: URL,
        resolvedURL: URL,
        filenameHint: String?,
        badgeHint: String?,
        profile: StreamProfile,
        tasksToCancel: inout [URLSessionDataTask]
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
            badgeHint: badgeHint,
            profile: profile
        )
        streams[key] = created
        streamOrder.append(key)
        while streamOrder.count > Self.maxCachedStreams {
            let oldest = streamOrder.removeFirst()
            if let oldState = streams[oldest], oldState.readers.isEmpty {
                cancelAllFetchesLocked(state: oldState, tasksToCancel: &tasksToCancel)
                streams.removeValue(forKey: oldest)
            } else {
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
        tasksToCancel: inout [URLSessionDataTask],
        diskReads: inout [DiskReadJob]
    ) {
        let activeReaders = Array(state.readers.values)
        for reader in activeReaders where !reader.finished && !reader.cancelled {
            pumpReaderLocked(
                state: state,
                reader: reader,
                callbacks: &callbacks,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel,
                diskReads: &diskReads
            )
        }
    }

    private func pumpReaderLocked(
        state: StreamState,
        reader: ActiveReader,
        callbacks: inout [(DispatchQueue, () -> Void)],
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask],
        diskReads: inout [DiskReadJob]
    ) {
        guard !reader.finished && !reader.cancelled else { return }
        if reader.diskReadInFlight { return } // Preserve strict FIFO ordering!
        let q = reader.dispatchQueue

        // 1) Deliver metadata strictly BEFORE any data (once headers confirmed or type+length ready)
        if !reader.deliveredMetadata,
           let type = state.detectedType,
           (state.contentLength != nil || state.hasConfirmedHeaders) {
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
            if !state.isResolvingDrive && state.primaryFetch == nil && state.metadataFetches.isEmpty {
                let probeSpan: Int64 = (state.profile == .audio) ? Self.audioPrimaryStride : 262_144
                if let t = startStrideFetchLocked(state: state, lane: .metadata, startByte: 0, spanBytes: probeSpan, retryCount: 0, didRecoverDrive: false) {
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

        // 3) Strict Metadata-Before-Data invariant: if caller wants metadata and we don't have it yet, wait for headers!
        let canEmitData = (reader.onMetadata == nil || reader.deliveredMetadata)

        if canEmitData {
            var progressed = true
            // Emit bounded 512 KB slices per callback for non-pull-paced readers (`AVAssetResourceLoader`)
            let nonPullBatchCap = 524_288

            while progressed && !reader.finished && !reader.cancelled && !reader.diskReadInFlight {
                progressed = false
                if let tEnd = targetEnd, reader.cursor >= tEnd {
                    reader.finished = true
                    state.readers.removeValue(forKey: reader.id)
                    let cb = reader.onComplete
                    callbacks.append((q, { cb(nil) }))
                    scheduleStreamingWorkLocked(state: state, anchorCursor: reader.cursor, reader: reader, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
                    return
                }

                if reader.pullPaced && reader.pendingPullBytes <= 0 {
                    break
                }

                // Overflow-proof step budget (NEVER adds Int64.max to reader.cursor!)
                let remainingToTarget: Int64 = targetEnd.map { max(0, $0 - reader.cursor) } ?? Int64(nonPullBatchCap)
                let stepBudget: Int = reader.pullPaced
                    ? Int(min(remainingToTarget, Int64(max(0, reader.pendingPullBytes))))
                    : Int(min(remainingToTarget, Int64(nonPullBatchCap)))
                guard stepBudget > 0 else { break }

                // Tier 1: Hot RAM ring / seeded head prefix (< 0.01 ms)
                if let slice = state.lookupRAM(at: reader.cursor, maxBytes: stepBudget), !slice.isEmpty {
                    reader.cursor += Int64(slice.count)
                    if reader.pullPaced { reader.pendingPullBytes = 0 }
                    let onData = reader.onData
                    callbacks.append((q, { onData(slice) }))
                    progressed = !reader.pullPaced
                    continue
                }

                // Tier 2: Live in-flight stride buffer (0 ms packet forwarding!)
                if let liveSlice = lookupLiveInFlightLocked(state: state, at: reader.cursor, maxBytes: stepBudget), !liveSlice.isEmpty {
                    reader.cursor += Int64(liveSlice.count)
                    if reader.pullPaced { reader.pendingPullBytes = 0 }
                    let onData = reader.onData
                    callbacks.append((q, { onData(liveSlice) }))
                    progressed = !reader.pullPaced
                    continue
                }

                // Tier 3: Append-only NVMe disk `.seg` extent (< 0.5 ms async pread via RefCountedFD, zero lock I/O!)
                if let fd = state.diskFD,
                   let diskHit = state.diskExtentMap.lookup(at: reader.cursor, maxBytes: min(stepBudget, 262_144)) {
                    reader.diskReadInFlight = true
                    diskReads.append(DiskReadJob(
                        streamKey: state.canonicalKey,
                        readerID: reader.id,
                        fd: fd,
                        expectedCursor: reader.cursor,
                        physicalOffset: diskHit.physicalOffset,
                        length: diskHit.length
                    ))
                    break
                }
            }
        }

        if let tEnd = targetEnd, reader.cursor >= tEnd && !reader.diskReadInFlight {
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
            scheduleStreamingWorkLocked(state: state, anchorCursor: reader.cursor, reader: reader, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel)
            return
        }

        // 4) Schedule bounded exact-offset network stride / metadata fetch / adaptive dual-socket turbo!
        if !reader.diskReadInFlight {
            scheduleStreamingWorkLocked(
                state: state,
                anchorCursor: reader.cursor,
                reader: reader,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel
            )
        }
    }

    private func lookupLiveInFlightLocked(state: StreamState, at offset: Int64, maxBytes: Int) -> Data? {
        for fetch in state.allActiveFetches() {
            guard !fetch.cancelledExplicitly, !fetch.isHTML, fetch.responseStatus < 400 else { continue }
            let bufEnd = fetch.liveBufferStart + Int64(fetch.liveBuffer.count)
            if offset >= fetch.liveBufferStart && offset < bufEnd {
                let localOff = Int(offset - fetch.liveBufferStart)
                let avail = fetch.liveBuffer.count - localOff
                let take = min(avail, maxBytes)
                if take > 0 {
                    let lo = fetch.liveBuffer.startIndex + localOff
                    return Data(fetch.liveBuffer[lo..<(lo + take)])
                }
            }
        }
        return nil
    }

    private func isMetadataOrTailReader(_ reader: ActiveReader, state: StreamState) -> Bool {
        if reader.isContentInfoOnly { return true }
        // Tiny 2-byte initial AVPlayer probe (`bytes=0-1`): don't burst multi-MB video strides before knowing playback start!
        if let end = reader.endOffset, reader.startOffset == 0, (end - reader.startOffset) <= 16 {
            return true
        }
        guard let end = reader.endOffset else { return false }
        let span = end - reader.startOffset
        guard span > 0 && span <= 4 * 1_048_576 else { return false }
        if let totalLen = state.contentLength, totalLen > 8 * 1_048_576, reader.startOffset >= totalLen - 8 * 1_048_576 {
            return true
        }
        if let primary = state.primaryFetch, abs(reader.startOffset - primary.writtenEnd) > 2 * 1_048_576 {
            return true
        }
        return false
    }

    private func scheduleStreamingWorkLocked(
        state: StreamState,
        anchorCursor: Int64,
        reader: ActiveReader,
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask]
    ) {
        guard !state.isResolvingDrive else { return }

        // If 1-RTT Drive probe already seeded >= 64 head bytes + contentLength, fire parallel MP4 `moov` / MKV tail prefetch immediately!
        if !state.didScheduleIndexPrefetch, let head = state.headPrefixData, head.count >= 64 {
            maybeScheduleContainerIndexPrefetchLocked(state: state, headBytes: head, tasksToResume: &tasksToResume)
        }

        // A) Metadata / Tail `moov` / 2-byte probe -> route to dedicated Metadata Lane (never cancels or thrashes Lane 0!)
        if isMetadataOrTailReader(reader, state: state) {
            let needStart = state.contiguousCoveredOrScheduledEnd(from: anchorCursor)
            let reqEnd = reader.endOffset ?? (needStart + 262_144)
            let clampedEnd = state.contentLength.map { min(reqEnd, $0) } ?? reqEnd
            if needStart < clampedEnd && state.metadataFetches.count < 2 {
                // For a 2-byte `0-1` probe on audio/video, fetch a clean 64 KB head so magic bytes + MP4 box headers arrive in 1 RTT!
                let desiredSpan = max(clampedEnd - needStart, (needStart == 0 ? 65_536 : 0))
                if let t = startStrideFetchLocked(
                    state: state,
                    lane: .metadata,
                    startByte: needStart,
                    spanBytes: min(desiredSpan, 4 * 1_048_576),
                    retryCount: 0,
                    didRecoverDrive: false
                ) {
                    tasksToResume.append(t)
                }
            }
            return
        }

        // B) Primary playback cursor -> exact-offset bounded stride + always-on watermark!
        let isAudio = (state.profile == .audio)
        let lowWater = isAudio ? Self.audioLowWater : Self.videoLowWater
        let highWater = isAudio ? Self.audioHighWater : Self.videoHighWater
        let primaryStride = isAudio ? Self.audioPrimaryStride : Self.videoPrimaryStride

        let coveredEnd = state.contiguousCoveredOrScheduledEnd(from: anchorCursor)
        let aheadCovered = max(0, coveredEnd - anchorCursor)

        // Check if Lane 0 is stale (user seeked far away from Lane 0's active window!)
        if let activePrimary = state.primaryFetch {
            let behindOrFar = (anchorCursor < activePrimary.startByte) || (anchorCursor > activePrimary.expectedEndByte + 1_048_576)
            if behindOrFar {
                activePrimary.cancelledExplicitly = true
                fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: activePrimary.sessionTag, taskID: activePrimary.taskID))
                if let t = activePrimary.task { tasksToCancel.append(t) }
                state.primaryFetch = nil
                // Cancel speculative Turbo Lane 1 on seek so the seek target gets 100% of bandwidth!
                if let activeTurbo = state.turboFetch {
                    activeTurbo.cancelledExplicitly = true
                    fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: activeTurbo.sessionTag, taskID: activeTurbo.taskID))
                    if let t = activeTurbo.task { tasksToCancel.append(t) }
                    state.turboFetch = nil
                }
                state.lane0FlowStartedAt = nil
            }
        }

        // Start Lane 0 at exact uncached offset if below lowWater (and strictly capped by highWater whether playing OR paused!)
        let freshCoveredEnd = state.contiguousCoveredOrScheduledEnd(from: anchorCursor)
        let freshAhead = max(0, freshCoveredEnd - anchorCursor)
        if state.primaryFetch == nil && freshAhead < lowWater {
            if let totalLen = state.contentLength, freshCoveredEnd >= totalLen {
                return
            }
            let remainingToHighWater = max(1_048_576, highWater - freshAhead)
            let span = min(primaryStride, remainingToHighWater)
            if let t = startStrideFetchLocked(
                state: state,
                lane: .primary,
                startByte: freshCoveredEnd,
                spanBytes: span,
                retryCount: 0,
                didRecoverDrive: false
            ) {
                tasksToResume.append(t)
            }
        }

        // C) Adaptive True-Dual-Socket Turbo Lane 1 (ONLY for video > 16 MB when Lane 0 is genuinely throttled < 3.5 MB/s!)
        if !isAudio,
           state.turboFetch == nil,
           let activePrimary = state.primaryFetch,
           let totalLen = state.contentLength,
           totalLen > 16 * 1_048_576,
           !ProcessInfo.processInfo.isLowPowerModeEnabled,
           state.recentThrottleEvents == 0,
           let flowStart = state.lane0FlowStartedAt,
           Date().timeIntervalSince(flowStart) >= 1.5,
           state.lane0EMA > 10_000,
           state.lane0EMA < Self.turboActivationThresholdBPS {
            let cachedAhead = max(0, state.contiguousCachedEnd(from: anchorCursor) - anchorCursor)
            let nextBlockStart = state.contiguousCoveredOrScheduledEnd(from: activePrimary.expectedEndByte)
            if cachedAhead < 16 * 1_048_576 && nextBlockStart < totalLen && (nextBlockStart - anchorCursor) < highWater {
                let span = min(Self.videoTurboStride, totalLen - nextBlockStart)
                if span >= 524_288,
                   let t = startStrideFetchLocked(
                        state: state,
                        lane: .turbo,
                        startByte: nextBlockStart,
                        spanBytes: span,
                        retryCount: 0,
                        didRecoverDrive: false
                   ) {
                    tasksToResume.append(t)
                }
            }
        }
    }

    private func maybeScheduleContainerIndexPrefetchLocked(
        state: StreamState,
        headBytes: Data,
        tasksToResume: inout [URLSessionDataTask]
    ) {
        guard !state.didScheduleIndexPrefetch,
              state.profile == .video,
              !state.isResolvingDrive,
              state.metadataFetches.count < 2,
              let totalLen = state.contentLength,
              totalLen > 2 * 1_048_576 else { return }

        state.didScheduleIndexPrefetch = true
        // 1) Non-faststart MP4/MOV (`mdat` precedes `moov`): fetch exact `moov` offset in parallel!
        if let moovOffset = MP4MoovLocator.locateTailMoovOffset(in: headBytes, totalLength: totalLen) {
            let remaining = totalLen - moovOffset
            let prefetchSpan = min(remaining, 4 * 1_048_576)
            if prefetchSpan > 0 && state.diskExtentMap.contiguousEnd(from: moovOffset) < moovOffset + prefetchSpan {
                if let t = startStrideFetchLocked(
                    state: state,
                    lane: .metadata,
                    startByte: moovOffset,
                    spanBytes: prefetchSpan,
                    retryCount: 0,
                    didRecoverDrive: false
                ) {
                    tasksToResume.append(t)
                }
            }
            return
        }

        // 2) Matroska MKV / WebM (`1A 45 DF A3`): prefetch final 2 MB (`Cues` seek index) in parallel!
        let normalized = headBytes.startIndex == 0 ? headBytes : Data(headBytes)
        if normalized.count >= 4,
           normalized[0] == 0x1A, normalized[1] == 0x45, normalized[2] == 0xDF, normalized[3] == 0xA3 {
            let tailLen = min(totalLen, 2 * 1_048_576)
            let tailStart = max(Int64(0), totalLen - tailLen)
            if tailStart > 65_536 && state.diskExtentMap.contiguousEnd(from: tailStart) < totalLen {
                if let t = startStrideFetchLocked(
                    state: state,
                    lane: .metadata,
                    startByte: tailStart,
                    spanBytes: totalLen - tailStart,
                    retryCount: 0,
                    didRecoverDrive: false
                ) {
                    tasksToResume.append(t)
                }
            }
        }
    }

    private func startStrideFetchLocked(
        state: StreamState,
        lane: LaneKind,
        startByte: Int64,
        spanBytes: Int64,
        retryCount: Int,
        didRecoverDrive: Bool
    ) -> URLSessionDataTask? {
        guard spanBytes > 0 else { return nil }
        let rawEnd: Int64
        let (sum, ovf) = startByte.addingReportingOverflow(spanBytes)
        if ovf { rawEnd = Int64.max } else { rawEnd = sum }

        let expectedEnd: Int64
        if let totalLen = state.contentLength, totalLen > 0 {
            if startByte >= totalLen { return nil }
            expectedEnd = min(rawEnd, totalLen)
        } else {
            expectedEnd = rawEnd
        }
        guard expectedEnd > startByte else { return nil }

        let hot = state.activeHotCDN()
        let targetURL = hot ?? state.canonicalResolvedURL
        let usedHot = (hot != nil)

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.timeoutInterval = 24
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        req.setValue("bytes=\(startByte)-\(expectedEnd - 1)", forHTTPHeaderField: "Range")
        if CloudMediaTypeSniffer.isGoogleHTTPSHost(targetURL) {
            req.assumesHTTP3Capable = true
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }

        let fid = nextFetchID
        nextFetchID &+= 1
        let fetch = StrideFetch(
            id: fid,
            streamKey: state.canonicalKey,
            lane: lane,
            startByte: startByte,
            expectedEndByte: expectedEnd,
            usedHotCDN: usedHot,
            retryCount: retryCount,
            didRecoverDrive: didRecoverDrive
        )
        let targetSession: URLSession = (lane == .turbo) ? turboSession : primarySession
        let task = targetSession.dataTask(with: req)
        switch lane {
        case .primary: task.priority = URLSessionTask.highPriority
        case .metadata: task.priority = 0.85
        case .turbo: task.priority = URLSessionTask.defaultPriority
        }
        fetch.task = task
        fetch.taskID = task.taskIdentifier
        fetch.sessionTag = (lane == .turbo) ? 1 : 0

        switch lane {
        case .primary: state.primaryFetch = fetch
        case .turbo: state.turboFetch = fetch
        case .metadata: state.metadataFetches.append(fetch)
        }
        fetchesByKey[fetchLookupKey(sessionTag: fetch.sessionTag, taskID: fetch.taskID)] = fetch
        return task
    }

    // MARK: - Async Disk Read & Write Execution (Zero I/O Under NSLock!)

    private func dispatchDiskReads(_ jobs: [DiskReadJob]) {
        for job in jobs {
            CloudStreamDiskStore.shared.preadAsync(
                fd: job.fd,
                physicalOffset: job.physicalOffset,
                length: job.length
            ) { [weak self] data in
                self?.completeDiskRead(job: job, data: data)
            }
        }
    }

    private func completeDiskRead(job: DiskReadJob, data: Data?) {
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []

        lock.lock()
        if let state = streams[job.streamKey],
           let reader = state.readers[job.readerID],
           !reader.finished && !reader.cancelled {
            reader.diskReadInFlight = false
            if let data, !data.isEmpty, reader.cursor == job.expectedCursor {
                reader.cursor += Int64(data.count)
                if reader.pullPaced { reader.pendingPullBytes = 0 }
                let onData = reader.onData
                workItems.append((reader.dispatchQueue, { onData(data) }))
            }
            pumpReaderLocked(
                state: state,
                reader: reader,
                callbacks: &workItems,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel,
                diskReads: &diskReads
            )
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
    }

    private func enqueueDiskWrites(_ jobs: [DiskWriteJob]) {
        guard !jobs.isEmpty else { return }
        CloudStreamDiskStore.shared.writeQueue.async { [weak self] in
            guard let self else { return }
            for job in jobs {
                let currentPhysicalEnd: Int64? = self.lock.withLock {
                    guard let st = self.streams[job.streamKey],
                          st.diskPhysicalEnd + Int64(job.data.count) <= CloudStreamDiskStore.perStreamMaxBytes else {
                        return nil
                    }
                    return st.diskPhysicalEnd
                }
                guard let writeOffset = currentPhysicalEnd else { continue }
                let written = CloudStreamDiskStore.shared.pwriteAll(fd: job.fd, data: job.data, at: writeOffset)
                guard written == job.data.count else { continue }

                var indexSnapshot: (len: Int64?, type: CloudMediaTypeSniffer.DetectedType?, extents: [CloudDiskExtent])?
                self.lock.lock()
                if let st = self.streams[job.streamKey] {
                    st.diskPhysicalEnd = writeOffset + Int64(written)
                    let ex = CloudDiskExtent(
                        logicalStart: job.logicalStart,
                        logicalEnd: job.logicalStart + Int64(written),
                        physicalOffset: writeOffset
                    )
                    st.diskExtentMap.insert(ex)
                    st.bytesWrittenSinceIndexFlush += written
                    if job.flushIndex || st.bytesWrittenSinceIndexFlush >= 524_288 {
                        st.bytesWrittenSinceIndexFlush = 0
                        indexSnapshot = (st.contentLength, st.detectedType, st.diskExtentMap.extents)
                    }
                }
                self.lock.unlock()

                if let snap = indexSnapshot {
                    CloudStreamDiskStore.shared.persistIndex(
                        canonicalKey: job.streamKey,
                        contentLength: snap.len,
                        detectedType: snap.type,
                        extents: snap.extents
                    )
                }
            }
        }
    }

    private static func fallbackDetectedType(for state: StreamState) -> CloudMediaTypeSniffer.DetectedType {
        if let hit = CloudMediaTypeSniffer.infer(
            filenameHint: state.filenameHint,
            badgeHint: state.badgeHint,
            upstreamURL: state.originalURL
        ) {
            return hit
        }
        if state.profile == .audio {
            return CloudMediaTypeSniffer.DetectedType(
                mimeType: "audio/mp4",
                uti: UTType.mpeg4Audio.identifier,
                fileExtension: "m4a"
            )
        }
        return CloudMediaTypeSniffer.DetectedType(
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
        let key = fetchLookupKey(session: session, taskID: dataTask.taskIdentifier)

        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []
        var shouldCancelTask = false

        lock.lock()
        guard let fetch = fetchesByKey[key],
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
                fetch.headersConfirmed = true
                state.hasConfirmedHeaders = true
                if let totalLen, totalLen > 0 {
                    state.contentLength = totalLen
                    fetch.expectedEndByte = min(fetch.expectedEndByte, totalLen)
                }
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
                } else if status == 200 && fetch.startByte == 0,
                          let totalLen,
                          totalLen > fetch.expectedEndByte {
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
                    if fetch.startByte > 0 {
                        state.detectedType = headerInferred
                    }
                    fetch.sniffedType = headerInferred
                }
                if fetch.lane == .primary && state.lane0FlowStartedAt == nil {
                    state.lane0FlowStartedAt = Date()
                }
                state.resolvedAt = Date()
                if state.detectedType != nil {
                    pumpAllReadersLocked(
                        state: state,
                        callbacks: &workItems,
                        tasksToResume: &tasksToResume,
                        tasksToCancel: &tasksToCancel,
                        diskReads: &diskReads
                    )
                }
            }
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
        completionHandler(shouldCancelTask ? .cancel : .allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        guard !data.isEmpty else { return }
        let key = fetchLookupKey(session: session, taskID: dataTask.taskIdentifier)

        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []
        var diskWrites: [DiskWriteJob] = []
        var shouldCancelThisTask = false

        lock.lock()
        guard let fetch = fetchesByKey[key],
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

        let remainingAllowance = max(Int64(0), fetch.expectedEndByte - fetch.writtenEnd)
        let accepted: Data
        if Int64(usable.count) <= remainingAllowance {
            accepted = usable.startIndex == 0 ? usable : Data(usable)
        } else if remainingAllowance > 0 {
            accepted = Data(usable.prefix(Int(remainingAllowance)))
        } else {
            accepted = Data()
        }

        if !accepted.isEmpty {
            let chunkLogicalStart = fetch.writtenEnd
            fetch.writtenEnd += Int64(accepted.count)
            fetch.liveBuffer.append(accepted)
            fetch.pendingDiskData.append(accepted)

            // Update Lane 0 throughput EMA every 350ms
            if fetch.lane == .primary {
                fetch.bytesSinceThroughputMark += Int64(accepted.count)
                let now = Date()
                let dt = now.timeIntervalSince(fetch.throughputMarkAt)
                if dt >= 0.35 {
                    let instantBPS = Double(fetch.bytesSinceThroughputMark) / dt
                    state.lane0EMA = (state.lane0EMA <= 0) ? instantBPS : (state.lane0EMA * 0.65 + instantBPS * 0.35)
                    fetch.bytesSinceThroughputMark = 0
                    fetch.throughputMarkAt = now
                }
            }

            // Keep hot RAM ring fed in 128 KB batches & cap fetch.liveBuffer to 1 MB
            if fetch.liveBuffer.count >= 262_144 {
                state.storeRAMSlice(logicalStart: fetch.liveBufferStart, data: fetch.liveBuffer)
                fetch.liveBufferStart = fetch.writtenEnd
                fetch.liveBuffer.removeAll(keepingCapacity: true)
            }

            // Batch disk writes at 192 KB granularity onto serial diskWriteQueue
            if fetch.pendingDiskData.count >= 196_608, let fd = state.diskFD {
                diskWrites.append(DiskWriteJob(
                    streamKey: state.canonicalKey,
                    fd: fd,
                    logicalStart: fetch.pendingDiskStart,
                    data: fetch.pendingDiskData,
                    flushIndex: false
                ))
                fetch.pendingDiskStart = fetch.writtenEnd
                fetch.pendingDiskData.removeAll(keepingCapacity: true)
            }

            // Capture leading head bytes for magic-byte sniffing & parallel MP4 `moov` / MKV `Cues` prefetch!
            if chunkLogicalStart == 0 && (state.headPrefixData?.count ?? 0) < 65_536 {
                let mergedHead = Data(accepted.prefix(65_536))
                if mergedHead.count > (state.headPrefixData?.count ?? 0) {
                    state.headPrefixData = mergedHead
                }
            } else if chunkLogicalStart < 65_536, var head = state.headPrefixData, Int64(head.count) == chunkLogicalStart {
                let want = min(accepted.count, 65_536 - head.count)
                if want > 0 {
                    head.append(accepted.prefix(want))
                    state.headPrefixData = head
                }
            }

            // Magic-byte sniffing as soon as >= 12 leading bytes exist
            if fetch.startByte == 0,
               let head = state.headPrefixData,
               head.count >= 12,
               (state.detectedType == nil || fetch.sniffedType == nil) {
                let inferred = CloudMediaTypeSniffer.infer(
                    dataPrefix: Data(head.prefix(384)),
                    serverContentType: fetch.responseContentType,
                    contentDisposition: fetch.responseContentDisposition,
                    filenameHint: state.filenameHint,
                    badgeHint: state.badgeHint,
                    upstreamURL: state.originalURL
                ) ?? Self.fallbackDetectedType(for: state)
                fetch.sniffedType = inferred
                state.detectedType = inferred
            }
            if let head = state.headPrefixData, head.count >= 64 {
                maybeScheduleContainerIndexPrefetchLocked(state: state, headBytes: head, tasksToResume: &tasksToResume)
            }
        }

        // If server ignored Range (HTTP 200 full-file dump) and we filled this bounded stride, cancel cleanly!
        if fetch.serverIgnoredRange && fetch.writtenEnd >= fetch.expectedEndByte {
            fetch.cancelledExplicitly = true
            shouldCancelThisTask = true
            detachFetchLocked(fetch, from: state)
            flushFetchBuffersLocked(fetch: fetch, state: state, flushIndex: true, diskWrites: &diskWrites)
        }

        pumpAllReadersLocked(
            state: state,
            callbacks: &workItems,
            tasksToResume: &tasksToResume,
            tasksToCancel: &tasksToCancel,
            diskReads: &diskReads
        )
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        if shouldCancelThisTask { dataTask.cancel() }
        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
        enqueueDiskWrites(diskWrites)
    }

    private func detachFetchLocked(_ fetch: StrideFetch, from state: StreamState) {
        fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: fetch.sessionTag, taskID: fetch.taskID))
        switch fetch.lane {
        case .primary:
            if state.primaryFetch === fetch { state.primaryFetch = nil }
        case .turbo:
            if state.turboFetch === fetch { state.turboFetch = nil }
        case .metadata:
            state.metadataFetches.removeAll { $0 === fetch }
        }
    }

    private func flushFetchBuffersLocked(
        fetch: StrideFetch,
        state: StreamState,
        flushIndex: Bool,
        diskWrites: inout [DiskWriteJob]
    ) {
        if !fetch.liveBuffer.isEmpty {
            state.storeRAMSlice(logicalStart: fetch.liveBufferStart, data: fetch.liveBuffer)
            fetch.liveBufferStart = fetch.writtenEnd
            fetch.liveBuffer.removeAll(keepingCapacity: false)
        }
        if !fetch.pendingDiskData.isEmpty, let fd = state.diskFD {
            diskWrites.append(DiskWriteJob(
                streamKey: state.canonicalKey,
                fd: fd,
                logicalStart: fetch.pendingDiskStart,
                data: fetch.pendingDiskData,
                flushIndex: flushIndex
            ))
            fetch.pendingDiskStart = fetch.writtenEnd
            fetch.pendingDiskData.removeAll(keepingCapacity: false)
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let key = fetchLookupKey(session: session, taskID: task.taskIdentifier)
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []
        var diskWrites: [DiskWriteJob] = []
        var triggerDriveRecovery: (streamKey: String, origURL: URL, html: String, status: Int, filenameHint: String?, badgeHint: String?)? = nil
        var delayedRetry: (streamKey: String, lane: LaneKind, startByte: Int64, spanBytes: Int64, retryCount: Int, didRecover: Bool)? = nil

        lock.lock()
        guard let fetch = fetchesByKey[key],
              let state = streams[fetch.streamKey] else {
            lock.unlock()
            return
        }
        detachFetchLocked(fetch, from: state)

        if fetch.cancelledExplicitly {
            lock.unlock()
            return
        }

        // Flush any already-received valid bytes to RAM & disk even if upstream truncated/dropped mid-stride!
        if !fetch.isHTML && fetch.responseStatus >= 200 && fetch.responseStatus < 300 {
            flushFetchBuffersLocked(fetch: fetch, state: state, flushIndex: true, diskWrites: &diskWrites)
        }

        let status = fetch.responseStatus
        let isHTML = fetch.isHTML
        let htmlText = String(data: fetch.htmlBuffer, encoding: .utf8) ?? ""
        let isOAuthGoogleAPI = (state.canonicalResolvedURL.host ?? "").lowercased() == "www.googleapis.com"

        // 1) Hot CDN URL expired (401/403/404/410/HTML/drop) -> clear hotCDNURL & immediately resume from exact `writtenEnd`!
        let hotFailed = fetch.usedHotCDN && (
            isHTML || status == 401 || status == 403 || status == 404 || status == 410 || error != nil
        )
        if hotFailed && fetch.retryCount < 2 {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            let remSpan = max(Int64(0), fetch.expectedEndByte - fetch.writtenEnd)
            if remSpan > 0,
               let t = startStrideFetchLocked(
                    state: state,
                    lane: fetch.lane,
                    startByte: fetch.writtenEnd,
                    spanBytes: remSpan,
                    retryCount: fetch.retryCount + 1,
                    didRecoverDrive: fetch.didRecoverDrive
               ) {
                tasksToResume.append(t)
            }
            lock.unlock()
            enqueueDiskWrites(diskWrites)
            for t in tasksToResume { t.resume() }
            return
        }

        // 2) Public Drive returned HTML confirm page or 403/410 -> deduplicated Drive recovery!
        if !isOAuthGoogleAPI && (isHTML || status == 403 || status == 410), !fetch.didRecoverDrive {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            if !state.isResolvingDrive {
                state.isResolvingDrive = true
                triggerDriveRecovery = (
                    streamKey: state.canonicalKey,
                    origURL: state.originalURL,
                    html: htmlText,
                    status: status,
                    filenameHint: state.filenameHint,
                    badgeHint: state.badgeHint
                )
            }
            lock.unlock()
            enqueueDiskWrites(diskWrites)
            if let rec = triggerDriveRecovery {
                runDriveRecovery(rec)
            }
            return
        }

        // 3) Transient network / 5xx / 429 OR mid-stride clean TCP truncation -> resume seamlessly from `writtenEnd`!
        let isCancelledErr = (error as NSError?)?.domain == NSURLErrorDomain && (error as NSError?)?.code == NSURLErrorCancelled
        let isTruncatedEarly: Bool = {
            guard error == nil && !isHTML && (200..<300).contains(status) else { return false }
            guard fetch.writtenEnd < fetch.expectedEndByte else { return false }
            if let totalLen = state.contentLength, fetch.writtenEnd >= totalLen { return false }
            // Only treat as truncation if server told us total length (or 206) and dropped before expectedEndByte!
            return state.contentLength != nil && fetch.writtenEnd > fetch.startByte
        }()
        let isTransientFailure = (status >= 500 || status == 429 || (error != nil && !isCancelledErr && !fetch.cancelledForHTMLCap) || isTruncatedEarly)
        if status == 429 || status >= 500 {
            state.recentThrottleEvents += 1
        }
        if isTransientFailure && fetch.retryCount < 3 && !state.readers.isEmpty {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            let remSpan = max(Int64(0), fetch.expectedEndByte - fetch.writtenEnd)
            if remSpan > 0 {
                delayedRetry = (
                    streamKey: state.canonicalKey,
                    lane: fetch.lane,
                    startByte: fetch.writtenEnd,
                    spanBytes: remSpan,
                    retryCount: fetch.retryCount + 1,
                    didRecover: fetch.didRecoverDrive
                )
            }
            lock.unlock()
            enqueueDiskWrites(diskWrites)
            if let retry = delayedRetry {
                let delayMs = isTruncatedEarly ? 80 : (retry.retryCount == 1 ? 250 : 700)
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
                    self?.executeDelayedStrideRetry(retry)
                }
            }
            return
        }

        // 4) Hard HTTP >= 400 or unrecoverable transport error -> record structured error & fail waiting readers!
        if status >= 400 || (error != nil && !fetch.cancelledForHTMLCap) {
            let err: Error
            if status == 401 && isOAuthGoogleAPI {
                let msg = "OAuth Access Token Google Drive đã hết hạn (60 phút). Hãy cập nhật token để xem tiếp."
                state.lastTerminalError = TerminalErrorRecord(httpStatus: 401, message: msg, recordedAt: Date())
                err = NSError(domain: "app.meine.cloudstream", code: 401, userInfo: [NSLocalizedDescriptionKey: msg, "httpStatus": 401])
            } else if status >= 400 {
                let msg = CloudStreamResourceLoader.diagnosticErrorMessage(status: status, html: htmlText)
                state.lastTerminalError = TerminalErrorRecord(httpStatus: status, message: msg, recordedAt: Date())
                err = NSError(domain: "app.meine.cloudstream", code: status, userInfo: [NSLocalizedDescriptionKey: msg, "httpStatus": status])
            } else {
                err = error ?? NSError(domain: "app.meine.cloudstream", code: -1)
            }
            // Turbo lane failure is non-fatal — only fail readers when Primary or Metadata lane fails!
            if fetch.lane != .turbo {
                failBlockedReadersLocked(state: state, fetch: fetch, error: err, callbacks: &workItems)
            }
            dispatchCallbacksLocked(workItems)
            lock.unlock()
            enqueueDiskWrites(diskWrites)
            return
        }

        // 5) Happy-path stride completion
        if state.detectedType == nil {
            state.detectedType = fetch.sniffedType ?? CloudMediaTypeSniffer.infer(
                dataPrefix: state.headPrefixData.map { Data($0.prefix(384)) },
                serverContentType: fetch.responseContentType,
                contentDisposition: fetch.responseContentDisposition,
                filenameHint: state.filenameHint,
                badgeHint: state.badgeHint,
                upstreamURL: state.originalURL
            ) ?? Self.fallbackDetectedType(for: state)
        }
        // Only infer total file length from a short stride if server never sent Content-Length/Content-Range AND gave valid bytes
        if state.contentLength == nil && fetch.writtenEnd < fetch.expectedEndByte && fetch.writtenEnd > fetch.startByte {
            state.contentLength = fetch.writtenEnd
        }

        pumpAllReadersLocked(
            state: state,
            callbacks: &workItems,
            tasksToResume: &tasksToResume,
            tasksToCancel: &tasksToCancel,
            diskReads: &diskReads
        )
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        enqueueDiskWrites(diskWrites)
        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
    }

    private func executeDelayedStrideRetry(_ retry: (streamKey: String, lane: LaneKind, startByte: Int64, spanBytes: Int64, retryCount: Int, didRecover: Bool)) {
        var taskToResume: URLSessionDataTask?
        lock.lock()
        if let state = streams[retry.streamKey], !state.readers.isEmpty, !state.isResolvingDrive {
            let slotFree: Bool = {
                switch retry.lane {
                case .primary: return state.primaryFetch == nil
                case .turbo: return state.turboFetch == nil
                case .metadata: return state.metadataFetches.count < 2
                }
            }()
            if slotFree {
                taskToResume = startStrideFetchLocked(
                    state: state,
                    lane: retry.lane,
                    startByte: retry.startByte,
                    spanBytes: retry.spanBytes,
                    retryCount: retry.retryCount,
                    didRecoverDrive: retry.didRecover
                )
            }
        }
        lock.unlock()
        taskToResume?.resume()
    }

    private func failBlockedReadersLocked(
        state: StreamState,
        fetch: StrideFetch,
        error: Error,
        callbacks: inout [(DispatchQueue, () -> Void)]
    ) {
        let affected = state.readers.values.filter { r in
            !r.finished && (r.isContentInfoOnly || (r.cursor >= fetch.startByte && r.cursor < fetch.expectedEndByte))
        }
        for r in affected {
            r.finished = true
            state.readers.removeValue(forKey: r.id)
            let cb = r.onComplete
            callbacks.append((r.dispatchQueue, { cb(error) }))
        }
    }

    private func runDriveRecovery(_ rec: (streamKey: String, origURL: URL, html: String, status: Int, filenameHint: String?, badgeHint: String?)) {
        let orig = rec.origURL
        let lowerHTML = rec.html.lowercased()
        let rk = DrivePublicResolver.resourceKey(from: orig.absoluteString)
        let fid = DrivePublicResolver.extractFileID(from: orig)
        // Parse virus-scan confirm form BEFORE checking `servicelogin` (public Google pages include a Sign-In header link!).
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

            var workItems: [(DispatchQueue, () -> Void)] = []
            var tasksToResume: [URLSessionDataTask] = []
            var tasksToCancel: [URLSessionDataTask] = []
            var diskReads: [DiskReadJob] = []

            self.lock.lock()
            if let state = self.streams[rec.streamKey] {
                if !CloudMediaTypeSniffer.isEphemeralRedirectURL(retryURL) {
                    state.canonicalResolvedURL = retryURL
                }
                // IMPORTANT: Do NOT wipe `state.hotCDNURL` if `resolveDirectPlayableURL` just freshly seeded it!
                state.isResolvingDrive = false
                self.pumpAllReadersLocked(
                    state: state,
                    callbacks: &workItems,
                    tasksToResume: &tasksToResume,
                    tasksToCancel: &tasksToCancel,
                    diskReads: &diskReads
                )
            }
            self.dispatchCallbacksLocked(workItems)
            self.lock.unlock()

            for t in tasksToCancel { t.cancel() }
            for t in tasksToResume { t.resume() }
            self.dispatchDiskReads(diskReads)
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
            state.lastTerminalError = TerminalErrorRecord(httpStatus: code, message: message, recordedAt: Date())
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

/// Streams progressive Google Drive & Cloud audio/video to `AVPlayer` via `meine-stream://`
/// backed by `CloudMediaChunkBuffer` (zero-overflow math, extent-mapped NVMe disk cache, exact-offset HTTP/3 strides).
/// Used primarily by `AudioPlaybackEngine` (immune to background `NWListener` port suspension!) and as Cinema AVPlayer fallback.
final class CloudStreamResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    static let customScheme = "meine-stream"
    static let shared = CloudStreamResourceLoader()

    fileprivate struct StreamRequestDescriptor: Sendable {
        let originalURL: URL
        let filenameHint: String?
        let badgeHint: String?
        let profile: CloudMediaChunkBuffer.StreamProfile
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
        activeTokens.removeAll()
        let dropped = inFlightDriveProbes.values.flatMap { $0 }
        inFlightDriveProbes.removeAll()
        stateLock.unlock()

        // Cancel all readers with NSURLErrorCancelled so pending AVAssetResourceLoadingRequests finish cleanly!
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
        badgeHint: String? = nil,
        isAudio: Bool = false
    ) -> URL {
        let b64URL = encodeBase64URL(upstreamURL.absoluteString)
        let defaultExt = isAudio ? "m4a" : "mp4"
        let ext = CloudMediaTypeSniffer.infer(
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: upstreamURL
        )?.fileExtension ?? (upstreamURL.pathExtension.isEmpty ? defaultExt : upstreamURL.pathExtension.lowercased())

        var items = [URLQueryItem(name: "u", value: b64URL)]
        if isAudio {
            items.append(URLQueryItem(name: "mp", value: "a"))
        }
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
        let mp = comps.queryItems?.first(where: { $0.name == "mp" })?.value
        let profile: CloudMediaChunkBuffer.StreamProfile = (mp == "a") ? .audio : .video
        return StreamRequestDescriptor(originalURL: upstream, filenameHint: fn, badgeHint: bg, profile: profile)
    }

    /// Overflow-safe upper-bound computation for `AVAssetResourceLoadingDataRequest` (handles `Int.max` & `0` safely!).
    static func safeEndOffset(startOffset: Int64, requestedLength: Int, wantsAllToEnd: Bool) -> Int64? {
        if wantsAllToEnd { return nil }
        if requestedLength <= 0 { return startOffset }
        let (sum, overflow) = startOffset.addingReportingOverflow(Int64(requestedLength))
        return overflow ? nil : sum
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
            || (dataReq != nil && !wantsAllToEnd && (dataReq?.requestedLength ?? 0) == 0 && loadingRequest.contentInformationRequest != nil)
        let endOffset: Int64? = dataReq.flatMap {
            Self.safeEndOffset(startOffset: startOffset, requestedLength: $0.requestedLength, wantsAllToEnd: wantsAllToEnd)
        }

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
            pullPaced: false,
            profile: descriptor.profile,
            callbackQueueOverride: loaderQueue,
            onMetadata: { totalLen, detected in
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
