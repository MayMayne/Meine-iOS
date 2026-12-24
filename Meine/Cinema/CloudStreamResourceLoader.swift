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
        case "m3u8", "m3u":
            return DetectedType(mimeType: "application/vnd.apple.mpegurl", uti: "public.m3u-playlist", fileExtension: "m3u8")
        case "key":
            return DetectedType(mimeType: "application/octet-stream", uti: UTType.data.identifier, fileExtension: "key")
        default:
            return nil
        }
    }

    static func fromMime(_ mime: String) -> DetectedType? {
        let low = mime.lowercased()
        if low.contains("mpegurl") {
            return DetectedType(mimeType: "application/vnd.apple.mpegurl", uti: "public.m3u-playlist", fileExtension: "m3u8")
        }
        switch low {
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

    /// Identifies Google Drive's own pre-transcoded fast-start edge CDN MP4/HLS streams (`*.c.drive.google.com/videoplayback`, `*.googlevideo.com/videoplayback`).
    /// These play natively in iOS `AVPlayer` over HTTP/2 directly from ISP GGC edge nodes and must NEVER be intercepted by `LocalMediaHeaderProxy` or `CloudMediaChunkBuffer`.
    static func isDriveTranscodedVideoPlaybackURL(_ url: URL) -> Bool {
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        if host.hasSuffix(".c.drive.google.com")
            || host.hasSuffix(".googlevideo.com")
            || host.contains("workspacevideo") {
            return true
        }
        let isRawDrivePath = path.hasPrefix("/file/d/")
            || path == "/uc"
            || path == "/download"
            || path.hasPrefix("/drive/v3/files/")
        if !isRawDrivePath
            && (host.contains("google.com") || host.contains("googleusercontent.com"))
            && (path.contains("/videoplayback") || path.contains("/hls") || path.hasSuffix(".m3u8")) {
            return true
        }
        return false
    }

    static func isCloudHost(_ url: URL) -> Bool {
        if isDriveTranscodedVideoPlaybackURL(url) { return false }
        guard let host = url.host?.lowercased() else { return false }
        let cloudHints = [
            "drive.google.com", "drive.usercontent.google.com", "usercontent.google.com",
            "docs.google.com", "googleusercontent.com", "googleapis.com",
            "1drv.ms", "1drv.com", "onedrive.live.com", "onedrive.com",
            "sharepoint.com", "microsoftpersonalcontent.com", "storage.live.com",
            "dropbox.com", "dropboxusercontent.com",
            "pcloud.com", "pcloud.link",
            "pixeldrain.com", "pixeldrain.net",
            "gofile.io", "yandex.", "yadi.sk", "mediafire.com", "mega.nz",
            "mypikpak.com", "pikpak.me", "mypikpak.net",
            "r2.dev", "r2.cloudflarestorage.com", "backblazeb2.com",
            "storage.googleapis.com", "infini-cloud.net", "koofr.net",
            "teracloud.jp", "dav.box.com"
        ]
        return cloudHints.contains(where: { host.contains($0) })
    }

    static func isGoogleHTTPSHost(_ url: URL) -> Bool {
        guard url.scheme?.lowercased() == "https", let host = url.host?.lowercased() else { return false }
        return host.contains("google.com") || host.contains("googleusercontent.com") || host.contains("googleapis.com")
    }

    /// True only for unauthenticated public Google Drive / `googleusercontent.com` raw file download URLs
    /// (excluding OAuth `googleapis.com`, `videoplayback` transcoded streams, and URLs with explicit `CloudHTTPAuthRegistry` headers).
    static func isPublicGoogleDriveStream(_ url: URL) -> Bool {
        if isDriveTranscodedVideoPlaybackURL(url) { return false }
        guard let host = url.host?.lowercased() else { return false }
        if host.contains("googleapis.com") { return false }
        let isGoogle = isGoogleHTTPSHost(url) || DrivePublicResolver.isGoogleDriveDownloadURL(url)
        guard isGoogle else { return false }
        return CloudHTTPAuthRegistry.shared.headers(for: url).isEmpty
    }

    static func isLocalNetworkHost(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        if host == "localhost" || host == "127.0.0.1" || host == "::1" || host.hasSuffix(".local") {
            return true
        }
        if host.hasPrefix("192.168.") || host.hasPrefix("10.") { return true }
        if host.hasPrefix("172.") {
            let parts = host.split(separator: ".")
            if parts.count >= 2, let second = Int(parts[1]), (16...31).contains(second) {
                return true
            }
        }
        return false
    }

    /// Parses real numeric `e=`/`expire=`/`expires=` Unix timestamps from ephemeral CDN redirect URLs
    /// (explicitly ignoring non-numeric query values like Google Drive's `?e=download`!).
    static func parseHotCDNExpiry(for url: URL, defaultTTL: TimeInterval, now: Date = Date()) -> Date {
        guard let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else {
            return now.addingTimeInterval(defaultTTL)
        }
        for key in ["expire", "expires", "e"] {
            if let raw = items.first(where: { $0.name.lowercased() == key })?.value,
               let epoch = TimeInterval(raw),
               epoch > 1_600_000_000 {
                let ttl = epoch - now.timeIntervalSince1970 - 30.0
                if ttl >= 15.0 {
                    return now.addingTimeInterval(min(ttl, 1800.0))
                }
                return now.addingTimeInterval(15.0)
            }
        }
        return now.addingTimeInterval(defaultTTL)
    }

    /// Identifies ephemeral single-use CDN redirect URLs (Google `doc-*.googleusercontent.com/.../securesc`,
    /// `videoplayback`, PikPak signed CDN, OneDrive `tempauth=`, SharePoint `*.1drv.com`, Dropbox signed/temp links, Yandex Disk, pCloud/MediaFire/Alist/Azure/S3/GCS signed URLs)
    /// that must NEVER overwrite `canonicalResolvedURL` for subsequent seeks or mid-stream recovery.
    static func isEphemeralRedirectURL(_ url: URL) -> Bool {
        if isDriveTranscodedVideoPlaybackURL(url) { return true }
        let host = (url.host ?? "").lowercased()
        let path = url.path.lowercased()
        let query = (url.query ?? "").lowercased()
        if host.hasSuffix(".googleusercontent.com") && host != "drive.usercontent.google.com" {
            return true
        }
        if host.contains("mypikpak.com") || host.contains("pikpak.me") || host.contains("mypikpak.net") {
            return true
        }
        if path.contains("/securesc")
            || query.contains("authuser=")
            || query.contains("x-amz-signature=")
            || query.contains("x-goog-signature=")
            || query.contains("tempauth=")
            || query.contains("token_hash=")
            || (query.contains("sig=") && query.contains("sv="))
            || query.contains("sign=")
            || (query.contains("e=") && host.contains("googleusercontent")) {
            return true
        }
        if host.hasSuffix(".1drv.com")
            || host.contains("microsoftpersonalcontent.com")
            || host.contains("downloader.disk.yandex.")
            || host.contains("storage.yandex.net")
            || (host.contains("dropboxusercontent.com") && (query.contains("rlkey=") || query.contains("st=") || path.contains("/cd/0/get/")))
            || (host.contains("mediafire.com") && host.hasPrefix("download"))
            || (host.hasSuffix(".pcloud.com") && path.contains("/cb")) {
            return true
        }
        return false
    }
}

// MARK: - MP4 Non-Faststart `moov` Atom Locator (3-State, 32-bit & 64-bit `largesize`)

enum MP4MoovLocator {
    enum LocateResult: Equatable, Sendable {
        case faststartFound
        case tailAt(Int64)
        case needMoreBytes
        case notMP4
    }

    /// 3-state ISO BMFF top-level box walker distinguishing faststart, tail `moov`, truncated head needing more bytes, and non-MP4.
    static func locate(in rawHead: Data, totalLength: Int64) -> LocateResult {
        guard totalLength > 65_536 else { return .notMP4 }
        guard rawHead.count >= 16 else { return .needMoreBytes }
        let data = rawHead.startIndex == 0 ? rawHead : Data(rawHead)
        // Must start with an ISO BMFF `ftyp` box
        guard data[4] == 0x66, data[5] == 0x74, data[6] == 0x79, data[7] == 0x70 else { return .notMP4 }

        var offset: Int64 = 0
        var iterations = 0
        while offset + 8 <= Int64(data.count) && iterations < 48 {
            iterations += 1
            let idx = Int(offset)
            let size32 = (UInt32(data[idx]) << 24)
                | (UInt32(data[idx + 1]) << 16)
                | (UInt32(data[idx + 2]) << 8)
                | UInt32(data[idx + 3])
            let fourCC = String(bytes: [data[idx + 4], data[idx + 5], data[idx + 6], data[idx + 7]], encoding: .ascii) ?? ""

            var boxSize: Int64 = Int64(size32)
            if size32 == 1 {
                guard offset + 16 <= Int64(data.count) else { return .needMoreBytes }
                var size64: UInt64 = 0
                for b in 0..<8 {
                    size64 = (size64 << 8) | UInt64(data[idx + 8 + b])
                }
                guard size64 >= 16, size64 <= UInt64(Int64.max) else { return .notMP4 }
                boxSize = Int64(size64)
            } else if size32 == 0 {
                // Extends to EOF
                return .notMP4
            } else if boxSize < 8 {
                return .notMP4
            }

            if fourCC == "moov" {
                return .faststartFound
            }
            let (nextOffset, overflow) = offset.addingReportingOverflow(boxSize)
            guard !overflow, nextOffset > offset else { return .notMP4 }
            if fourCC == "mdat" {
                if nextOffset > 65_536 && nextOffset < totalLength {
                    return .tailAt(nextOffset)
                }
                return .notMP4
            }
            offset = nextOffset
        }
        return offset >= Int64(data.count) ? .needMoreBytes : .notMP4
    }

    /// Compatibility wrapper returning exact `moov` byte offset when non-faststart MP4, or `nil` otherwise.
    static func locateTailMoovOffset(in rawHead: Data, totalLength: Int64) -> Int64? {
        if case .tailAt(let offset) = locate(in: rawHead, totalLength: totalLength) {
            return offset
        }
        return nil
    }
}

// MARK: - Matroska / WebM EBML `SeekHead` -> Exact `Cues` Offset Locator

enum MKVSeekHeadLocator {
    private static func readVINT(in data: Data, at pos: Int, keepMarkerBit: Bool) -> (value: UInt64, length: Int)? {
        guard pos < data.count else { return nil }
        let first = data[pos]
        guard first != 0 else { return nil }
        let leadingZeros = first.leadingZeroBitCount
        let len = leadingZeros + 1
        guard len >= 1, len <= 8, pos + len <= data.count else { return nil }
        var val: UInt64 = keepMarkerBit ? UInt64(first) : UInt64(first & (UInt8(0xFF) >> len))
        for i in 1..<len {
            val = (val << 8) | UInt64(data[pos + i])
        }
        return (val, len)
    }

    /// Parses the leading EBML `SeekHead` inside `rawHead` (first 16–64 KB of an MKV/WebM) to locate the exact
    /// absolute byte offset of the `Cues` (`0x1C53BB6B`) seek index (even when trailing font `Attachments` push `Cues` earlier than `EOF - 2 MB`).
    static func locateCuesOffset(in rawHead: Data, totalLength: Int64) -> Int64? {
        guard totalLength > 65_536, rawHead.count >= 32 else { return nil }
        let data = rawHead.startIndex == 0 ? rawHead : Data(rawHead)
        // EBML magic `1A 45 DF A3`
        guard data[0] == 0x1A, data[1] == 0x45, data[2] == 0xDF, data[3] == 0xA3 else { return nil }

        // Skip EBML header element
        guard let hdrSize = readVINT(in: data, at: 4, keepMarkerBit: false) else { return nil }
        guard hdrSize.value <= UInt64(data.count) else { return nil }
        let segStartPos = 4 + hdrSize.length + Int(hdrSize.value)
        guard segStartPos + 5 <= data.count else { return nil }

        // Expect Segment element ID `18 53 80 67`
        guard let segID = readVINT(in: data, at: segStartPos, keepMarkerBit: true),
              segID.value == 0x18538067 else { return nil }
        let segSizePos = segStartPos + segID.length
        guard let segSize = readVINT(in: data, at: segSizePos, keepMarkerBit: false) else { return nil }
        let segmentPayloadStart = Int64(segSizePos + segSize.length)

        // Walk top-level children inside Segment (bounded to what's in `data`) looking for `SeekHead` (`0x114D9B74`)
        var pos = Int(segmentPayloadStart)
        var steps = 0
        while pos + 2 < data.count && steps < 24 {
            steps += 1
            guard let elID = readVINT(in: data, at: pos, keepMarkerBit: true) else { break }
            let szPos = pos + elID.length
            guard let elSize = readVINT(in: data, at: szPos, keepMarkerBit: false) else { break }
            let payloadStart = szPos + elSize.length
            let unknownSize = (elSize.length == 8 && elSize.value == 0x00FF_FFFF_FFFF_FFFF)
                || (elSize.length == 1 && elSize.value == 0x7F)
            if elID.value == 0x114D9B74 { // SeekHead
                let seekHeadEnd = unknownSize ? data.count : min(data.count, payloadStart + Int(min(elSize.value, UInt64(data.count))))
                var sp = payloadStart
                var seekSteps = 0
                while sp + 2 < seekHeadEnd && seekSteps < 32 {
                    seekSteps += 1
                    guard let sID = readVINT(in: data, at: sp, keepMarkerBit: true) else { break }
                    let sSzPos = sp + sID.length
                    guard let sSize = readVINT(in: data, at: sSzPos, keepMarkerBit: false) else { break }
                    let entryStart = sSzPos + sSize.length
                    let entryEnd = min(seekHeadEnd, entryStart + Int(min(sSize.value, UInt64(seekHeadEnd))))
                    if sID.value == 0x4DBB { // Seek entry
                        var ep = entryStart
                        var targetElementID: UInt64?
                        var targetRelativePos: UInt64?
                        while ep + 2 < entryEnd {
                            guard let cID = readVINT(in: data, at: ep, keepMarkerBit: true) else { break }
                            let cSzPos = ep + cID.length
                            guard let cSize = readVINT(in: data, at: cSzPos, keepMarkerBit: false) else { break }
                            let cPayload = cSzPos + cSize.length
                            let cLen = Int(min(cSize.value, UInt64(entryEnd - cPayload)))
                            guard cPayload + cLen <= entryEnd else { break }
                            if cID.value == 0x53AB, cLen >= 1 && cLen <= 8 { // SeekID
                                var v: UInt64 = 0
                                for b in 0..<cLen { v = (v << 8) | UInt64(data[cPayload + b]) }
                                targetElementID = v
                            } else if cID.value == 0x53AC, cLen >= 1 && cLen <= 8 { // SeekPosition
                                var v: UInt64 = 0
                                for b in 0..<cLen { v = (v << 8) | UInt64(data[cPayload + b]) }
                                targetRelativePos = v
                            }
                            ep = cPayload + cLen
                        }
                        if targetElementID == 0x1C53BB6B, let rel = targetRelativePos, rel <= UInt64(Int64.max) {
                            let (absPos, ovf) = segmentPayloadStart.addingReportingOverflow(Int64(rel))
                            if !ovf && absPos > 65_536 && absPos < totalLength {
                                return absPos
                            }
                        }
                    }
                    guard entryEnd > sp else { break }
                    sp = entryEnd
                }
                return nil
            }
            if unknownSize || elSize.value > UInt64(data.count - payloadStart) {
                break
            }
            pos = payloadStart + Int(elSize.value)
        }
        return nil
    }
}

// MARK: - OOM-Proof Bounded Prefix Fetcher (Zero Lazy-Var Race + Single-Shot Cancellation Safe)

final class BoundedPrefixFetcher: @unchecked Sendable {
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

    private final class DelegateAdapter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let tag: Int
        weak var owner: BoundedPrefixFetcher?

        init(tag: Int) {
            self.tag = tag
            super.init()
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
            owner?.handleDidReceiveResponse(sessionTag: tag, dataTask: dataTask, response: response, completionHandler: completionHandler)
                ?? completionHandler(.cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            owner?.handleDidReceiveData(sessionTag: tag, dataTask: dataTask, data: data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            owner?.handleDidComplete(sessionTag: tag, task: task, error: error)
        }
    }

    private let lock = NSLock()
    private var probes: [UInt64: PendingProbe] = [:]
    private let delegateAdapter: DelegateAdapter
    private let publicDriveDelegateAdapter: DelegateAdapter
    private let signedInDriveDelegateAdapter: DelegateAdapter
    private let session: URLSession
    /// Isolated `.ephemeral` session (`tag: 1`) for anonymous public Google Drive links (zero shared WebView Google cookie pollution!).
    private let publicDriveSession: URLSession
    /// Process-isolated signed-in Google Drive session (`tag: 2`) backed exclusively by `GoogleDriveAuthSession.shared.cookieStorage`.
    private let signedInDriveSession: URLSession

    private static func probeKey(sessionTag: Int, taskID: Int) -> UInt64 {
        (UInt64(sessionTag) << 32) | UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: taskID)))
    }

    private init() {
        let adapter = DelegateAdapter(tag: 0)
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpCookieStorage = HTTPCookieStorage.shared
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 6
        cfg.timeoutIntervalForRequest = 12
        cfg.timeoutIntervalForResource = 18
        MeineNetworkRoutingManager.shared.applyProxy(to: cfg)
        let opQueue = OperationQueue()
        opQueue.name = "app.meine.cloud.prefix.probe"
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        self.delegateAdapter = adapter
        self.session = URLSession(configuration: cfg, delegate: adapter, delegateQueue: opQueue)

        let pubAdapter = DelegateAdapter(tag: 1)
        let pubCfg = URLSessionConfiguration.ephemeral
        pubCfg.urlCache = nil
        pubCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        pubCfg.httpShouldSetCookies = true
        pubCfg.networkServiceType = .avStreaming
        pubCfg.httpMaximumConnectionsPerHost = 2
        pubCfg.timeoutIntervalForRequest = 12
        pubCfg.timeoutIntervalForResource = 18
        MeineNetworkRoutingManager.shared.applyProxy(to: pubCfg)
        let pubQueue = OperationQueue()
        pubQueue.name = "app.meine.cloud.prefix.publicdrive"
        pubQueue.maxConcurrentOperationCount = 1
        pubQueue.qualityOfService = .userInitiated
        self.publicDriveDelegateAdapter = pubAdapter
        self.publicDriveSession = URLSession(configuration: pubCfg, delegate: pubAdapter, delegateQueue: pubQueue)

        let signedAdapter = DelegateAdapter(tag: 2)
        let signedCfg = URLSessionConfiguration.ephemeral
        signedCfg.urlCache = nil
        signedCfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        signedCfg.httpCookieStorage = GoogleDriveAuthSession.shared.cookieStorage
        signedCfg.httpShouldSetCookies = true
        signedCfg.networkServiceType = .avStreaming
        signedCfg.httpMaximumConnectionsPerHost = 2
        signedCfg.timeoutIntervalForRequest = 15
        signedCfg.timeoutIntervalForResource = 22
        MeineNetworkRoutingManager.shared.applyProxy(to: signedCfg)
        let signedQueue = OperationQueue()
        signedQueue.name = "app.meine.cloud.prefix.signeddrive"
        signedQueue.maxConcurrentOperationCount = 1
        signedQueue.qualityOfService = .userInitiated
        self.signedInDriveDelegateAdapter = signedAdapter
        self.signedInDriveSession = URLSession(configuration: signedCfg, delegate: signedAdapter, delegateQueue: signedQueue)

        adapter.owner = self
        pubAdapter.owner = self
        signedAdapter.owner = self
    }

    func resetPublicDriveCookies() {
        if let storage = publicDriveSession.configuration.httpCookieStorage {
            for cookie in storage.cookies ?? [] {
                storage.deleteCookie(cookie)
            }
        }
        publicDriveSession.reset {}
    }

    func fetchPrefix(
        url: URL,
        maxBinaryBytes: Int = 16_384,
        maxHTMLBytes: Int = 131_072,
        timeout: TimeInterval = 12,
        sendRange: Bool = true,
        useSignedInSession: Bool = false
    ) async -> Result? {
        if Task.isCancelled { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "GET"
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.timeoutInterval = timeout
        if sendRange {
            req.setValue("bytes=0-\(max(1, maxBinaryBytes) - 1)", forHTTPHeaderField: "Range")
        }
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            req.setValue(
                "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1",
                forHTTPHeaderField: "User-Agent"
            )
        }

        let isPublicDrive = CloudMediaTypeSniffer.isPublicGoogleDriveStream(url)
        let sessionTag: Int
        let targetSession: URLSession
        if isPublicDrive && useSignedInSession && GoogleDriveAuthSession.shared.hasSignedInSession {
            sessionTag = 2
            targetSession = signedInDriveSession
        } else if isPublicDrive {
            sessionTag = 1
            targetSession = publicDriveSession
        } else {
            sessionTag = 0
            targetSession = session
        }
        let task = targetSession.dataTask(with: req)
        task.priority = URLSessionTask.highPriority
        let key = Self.probeKey(sessionTag: sessionTag, taskID: task.taskIdentifier)

        return await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Result?, Never>) in
                let probe = PendingProbe(maxBinaryBytes: maxBinaryBytes, maxHTMLBytes: maxHTMLBytes, continuation: cont)
                var cancelImmediately = false
                lock.lock()
                if Task.isCancelled {
                    probe.finished = true
                    probe.continuation = nil
                    cancelImmediately = true
                } else {
                    probes[key] = probe
                }
                lock.unlock()
                if cancelImmediately {
                    task.cancel()
                    cont.resume(returning: nil)
                } else {
                    task.resume()
                }
            }
        } onCancel: {
            var contToResume: CheckedContinuation<Result?, Never>?
            self.lock.lock()
            if let probe = self.probes.removeValue(forKey: key), !probe.finished {
                probe.finished = true
                contToResume = probe.continuation
                probe.continuation = nil
            }
            self.lock.unlock()
            task.cancel()
            contToResume?.resume(returning: nil)
        }
    }

    private func handleDidReceiveResponse(
        sessionTag: Int,
        dataTask: URLSessionDataTask,
        response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        if sessionTag == 2 {
            GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
        }
        let http = response as? HTTPURLResponse
        let ct = (http?.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let status = http?.statusCode ?? 0
        let key = Self.probeKey(sessionTag: sessionTag, taskID: dataTask.taskIdentifier)
        var shouldCancel = false
        lock.lock()
        if let probe = probes[key], !probe.finished {
            probe.response = http
            probe.isHTMLOrError = ct.contains("text/html") || ct.contains("application/xhtml+xml") || status >= 400
            let cap = probe.isHTMLOrError ? probe.maxHTMLBytes : probe.maxBinaryBytes
            probe.buffer.reserveCapacity(min(cap, 32_768))
        } else {
            shouldCancel = true
        }
        lock.unlock()
        completionHandler(shouldCancel ? .cancel : .allow)
    }

    private func handleDidReceiveData(sessionTag: Int, dataTask: URLSessionDataTask, data: Data) {
        var shouldCancel = false
        var finishResult: Result?
        var finishCont: CheckedContinuation<Result?, Never>?
        let key = Self.probeKey(sessionTag: sessionTag, taskID: dataTask.taskIdentifier)

        lock.lock()
        if let probe = probes[key], !probe.finished {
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
                probes.removeValue(forKey: key)
            }
        }
        lock.unlock()

        if shouldCancel {
            dataTask.cancel()
        }
        finishCont?.resume(returning: finishResult)
    }

    private func handleDidComplete(sessionTag: Int, task: URLSessionTask, error: Error?) {
        var finishResult: Result?
        var finishCont: CheckedContinuation<Result?, Never>?
        let key = Self.probeKey(sessionTag: sessionTag, taskID: task.taskIdentifier)

        lock.lock()
        if let probe = probes.removeValue(forKey: key), !probe.finished {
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

// MARK: - Append-Only Epoch-Rotated Extent-Mapped Compact Disk Cache (`<hash>.hdr.seg` + `<hash>.e<gen>.seg` + `<hash>.idx`)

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
    var slot: Int

    init(logicalStart: Int64, logicalEnd: Int64, physicalOffset: Int64, slot: Int = 0) {
        self.logicalStart = logicalStart
        self.logicalEnd = logicalEnd
        self.physicalOffset = physicalOffset
        self.slot = slot
    }

    enum CodingKeys: String, CodingKey {
        case logicalStart, logicalEnd, physicalOffset, slot
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.logicalStart = try c.decode(Int64.self, forKey: .logicalStart)
        self.logicalEnd = try c.decode(Int64.self, forKey: .logicalEnd)
        self.physicalOffset = try c.decode(Int64.self, forKey: .physicalOffset)
        self.slot = try c.decodeIfPresent(Int.self, forKey: .slot) ?? 0
    }

    var length: Int64 { max(0, logicalEnd - logicalStart) }
}

private struct CloudDiskIndexFile: Codable, Sendable {
    var version: Int
    var canonicalKey: String
    var contentLength: Int64?
    var mimeType: String?
    var uti: String?
    var fileExtension: String?
    var activeEpoch: Int?
    var extents: [CloudDiskExtent]
    var updatedAt: TimeInterval
}

/// Pure value-type sorted non-overlapping extent map (O(log N) lookup, slot-aware coalescing, crash-safe validation).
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
                            physicalOffset: p.physicalOffset,
                            slot: p.slot
                        ))
                    }
                    if p.logicalEnd > ex.logicalEnd {
                        let delta = ex.logicalEnd - p.logicalStart
                        nextPending.append(CloudDiskExtent(
                            logicalStart: ex.logicalEnd,
                            logicalEnd: p.logicalEnd,
                            physicalOffset: p.physicalOffset + delta,
                            slot: p.slot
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
               last.slot == ex.slot,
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
        pruneCorrupted(slotSizes: [0: actualPhysicalSize])
    }

    mutating func pruneCorrupted(slotSizes: [Int: Int64]) {
        extents = extents.filter { ex in
            guard let maxPhysical = slotSizes[ex.slot] else { return false }
            return ex.logicalEnd > ex.logicalStart
                && ex.physicalOffset >= 0
                && ex.physicalOffset + ex.length <= maxPhysical
        }
        extents.sort { $0.logicalStart < $1.logicalStart }
    }

    mutating func removeExtents(inSlot slot: Int) {
        extents.removeAll { $0.slot == slot }
    }

    mutating func removeExtent(covering offset: Int64) {
        extents.removeAll { offset >= $0.logicalStart && offset < $0.logicalEnd }
    }

    /// Finds the cached extent slice containing `offset` with its file slot, capped to `maxBytes`.
    func lookupWithSlot(at offset: Int64, maxBytes: Int) -> (slot: Int, physicalOffset: Int64, length: Int)? {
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
                return (ex.slot, ex.physicalOffset + delta, take)
            }
        }
        return nil
    }

    /// Compatibility wrapper returning `(physicalOffset, length)` for `offset`.
    func lookup(at offset: Int64, maxBytes: Int) -> (physicalOffset: Int64, length: Int)? {
        guard let hit = lookupWithSlot(at: offset, maxBytes: maxBytes) else { return nil }
        return (hit.physicalOffset, hit.length)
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
    static let perStreamMaxBytes: Int64 = 128 * 1_048_576 // 128 MB rolling window (2 x 64 MB epochs + <=16 MB pinned hdr)
    static let headerSlotMaxBytes: Int64 = 16 * 1_048_576 // Slot 0: pinned head (`0..<2 MB`) + `moov`/`Cues`
    static let epochSlotMaxBytes: Int64 = 64 * 1_048_576  // Slot >= 1: 64 MB append-only sliding epochs (never O_TRUNC'd!)

    let openQueue = DispatchQueue(label: "app.meine.cloud.disk.open", qos: .userInitiated)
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

    func segmentURL(for canonicalKey: String, slot: Int = 0) -> URL {
        let stem = fileStem(for: canonicalKey)
        if slot == 0 {
            return directoryURL.appendingPathComponent("\(stem).hdr.seg")
        }
        return directoryURL.appendingPathComponent("\(stem).e\(slot).seg")
    }

    func indexURL(for canonicalKey: String) -> URL {
        directoryURL.appendingPathComponent("\(fileStem(for: canonicalKey)).idx")
    }

    struct OpenedStreamDisk {
        var slotFDs: [Int: RefCountedFD]
        var slotPhysicalEnds: [Int: Int64]
        var activeEpoch: Int
        var extentMap: CloudExtentMap
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType?
    }

    /// Opens a single slot file (creating if needed) and returns `(RefCountedFD, physicalSize)`.
    func openSlotSync(canonicalKey: String, slot: Int) -> (fd: RefCountedFD, physicalEnd: Int64)? {
        let url = segmentURL(for: canonicalKey, slot: slot)
        let rawFD = Darwin.open(url.path, O_RDWR | O_CREAT, S_IRUSR | S_IWUSR)
        guard rawFD >= 0 else { return nil }
        var st = stat()
        let actualSize: Int64 = (fstat(rawFD, &st) == 0) ? max(0, Int64(st.st_size)) : 0
        return (RefCountedFD(fd: rawFD), actualSize)
    }

    /// Unlinks a retired epoch file safely (APFS keeps the inode alive until all in-flight `pread`s drop their `RefCountedFD`!).
    func unlinkSlotSync(canonicalKey: String, slot: Int) {
        guard slot > 0 else { return }
        let url = segmentURL(for: canonicalKey, slot: slot)
        _ = Darwin.unlink(url.path)
    }

    /// Opens or creates the pinned `.hdr.seg` + active `.e<gen>.seg` files and validates `.idx` extents against actual file sizes.
    func openOrCreateSync(canonicalKey: String) -> OpenedStreamDisk? {
        guard let hdr = openSlotSync(canonicalKey: canonicalKey, slot: 0) else { return nil }
        var slotFDs: [Int: RefCountedFD] = [0: hdr.fd]
        var slotEnds: [Int: Int64] = [0: hdr.physicalEnd]
        var activeEpoch = 1
        var map = CloudExtentMap()
        var savedLen: Int64?
        var savedType: CloudMediaTypeSniffer.DetectedType?

        let idxURL = indexURL(for: canonicalKey)
        if let idxData = try? Data(contentsOf: idxURL),
           let decoded = try? JSONDecoder().decode(CloudDiskIndexFile.self, from: idxData),
           decoded.version == 2,
           decoded.canonicalKey == canonicalKey {
            activeEpoch = max(1, decoded.activeEpoch ?? 1)
            let neededSlots = Set(decoded.extents.map(\.slot)).union([0, activeEpoch])
            for slot in neededSlots where slot > 0 {
                // Only keep active epoch & immediately preceding epoch
                if slot >= activeEpoch - 1, let opened = openSlotSync(canonicalKey: canonicalKey, slot: slot) {
                    slotFDs[slot] = opened.fd
                    slotEnds[slot] = opened.physicalEnd
                }
            }
            for ex in decoded.extents {
                map.insert(ex)
            }
            map.pruneCorrupted(slotSizes: slotEnds)
            savedLen = decoded.contentLength
            if let m = decoded.mimeType, let u = decoded.uti, let e = decoded.fileExtension {
                savedType = CloudMediaTypeSniffer.DetectedType(mimeType: m, uti: u, fileExtension: e)
            }
        } else {
            // Remove legacy v1 `<stem>.seg` if present
            let legacySeg = directoryURL.appendingPathComponent("\(fileStem(for: canonicalKey)).seg")
            _ = Darwin.unlink(legacySeg.path)
            if let ep = openSlotSync(canonicalKey: canonicalKey, slot: activeEpoch) {
                slotFDs[activeEpoch] = ep.fd
                slotEnds[activeEpoch] = ep.physicalEnd
            }
        }
        if slotFDs[activeEpoch] == nil, let ep = openSlotSync(canonicalKey: canonicalKey, slot: activeEpoch) {
            slotFDs[activeEpoch] = ep.fd
            slotEnds[activeEpoch] = ep.physicalEnd
        }

        return OpenedStreamDisk(
            slotFDs: slotFDs,
            slotPhysicalEnds: slotEnds,
            activeEpoch: activeEpoch,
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
        activeEpoch: Int,
        extents: [CloudDiskExtent]
    ) {
        let idxURL = indexURL(for: canonicalKey)
        let record = CloudDiskIndexFile(
            version: 2,
            canonicalKey: canonicalKey,
            contentLength: contentLength,
            mimeType: detectedType?.mimeType,
            uti: detectedType?.uti,
            fileExtension: detectedType?.fileExtension,
            activeEpoch: activeEpoch,
            extents: extents,
            updatedAt: Date().timeIntervalSince1970
        )
        if let encoded = try? JSONEncoder().encode(record) {
            try? encoded.write(to: idxURL, options: .atomic)
        }
    }

    func removeFiles(for canonicalKey: String) {
        let stem = fileStem(for: canonicalKey)
        let dir = directoryURL
        writeQueue.async {
            let fm = FileManager.default
            if let urls = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for u in urls where u.lastPathComponent.hasPrefix(stem + ".") {
                    try? fm.removeItem(at: u)
                }
            }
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
            // Group all `<stem>.*.seg` and legacy `<stem>.seg` files by their hex stem prefix
            var grouped: [String: (files: [URL], size: Int64, latestMtime: Date)] = [:]
            var totalSize: Int64 = 0
            for u in urls where u.pathExtension == "seg" {
                let name = u.lastPathComponent
                let stem = String(name.prefix(while: { $0 != "." }))
                guard !stem.isEmpty else { continue }
                let rv = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let sz = Int64(rv?.fileSize ?? 0)
                let mt = rv?.contentModificationDate ?? .distantPast
                var g = grouped[stem] ?? ([], 0, .distantPast)
                g.files.append(u)
                g.size += sz
                if mt > g.latestMtime { g.latestMtime = mt }
                grouped[stem] = g
                totalSize += sz
            }
            guard totalSize > Self.globalMaxBytes else { return }
            let sorted = grouped.sorted { $0.value.latestMtime < $1.value.latestMtime }
            for (stem, entry) in sorted {
                if totalSize <= (Self.globalMaxBytes * 3) / 4 { break }
                guard !activeStems.contains(stem) else { continue }
                for f in entry.files {
                    try? fm.removeItem(at: f)
                }
                try? fm.removeItem(at: dir.appendingPathComponent("\(stem).idx"))
                totalSize -= entry.size
            }
        }
    }

    /// Materializes a complete contiguous file across multi-slot `.seg` extents to `destinationURL` (0 extra network bytes!).
    func exportCompleteCopySync(slotFDs: [Int: RefCountedFD], extentMap: CloudExtentMap, totalLength: Int64, to destinationURL: URL) -> Bool {
        guard extentMap.coversCompletely(totalLength: totalLength) else { return false }
        let tmpURL = destinationURL.appendingPathExtension("tmp-\(UUID().uuidString.prefix(8))")
        let outFD = Darwin.open(tmpURL.path, O_WRONLY | O_CREAT | O_TRUNC, S_IRUSR | S_IWUSR)
        guard outFD >= 0 else { return false }
        var closedOut = false
        defer {
            if !closedOut { Darwin.close(outFD) }
        }

        var logicalPos: Int64 = 0
        let copyBlockSize = 262_144
        var scratch = [UInt8](repeating: 0, count: copyBlockSize)

        while logicalPos < totalLength {
            let want = Int(min(Int64(copyBlockSize), totalLength - logicalPos))
            guard let hit = extentMap.lookupWithSlot(at: logicalPos, maxBytes: want),
                  let fd = slotFDs[hit.slot] else {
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

        Darwin.close(outFD)
        closedOut = true
        try? FileManager.default.removeItem(at: destinationURL)
        do {
            try FileManager.default.moveItem(at: tmpURL, to: destinationURL)
            return true
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            return false
        }
    }

    func exportCompleteCopySync(fd: RefCountedFD, extentMap: CloudExtentMap, totalLength: Int64, to destinationURL: URL) -> Bool {
        exportCompleteCopySync(slotFDs: [0: fd], extentMap: extentMap, totalLength: totalLength, to: destinationURL)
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
final class CloudMediaChunkBuffer: @unchecked Sendable {
    static let shared = CloudMediaChunkBuffer()

    /// Preserved 1 MB compatibility constant (also used as baseline unit in tests & metrics).
    static let chunkSize: Int64 = 1_048_576
    static let maxRAMBytesPerStream: Int = 16 * 1_048_576 // 16 MB hot RAM ring for active video (trimmed to 0 when inactive!)
    static let maxAudioRAMBytesPerStream: Int = 4 * 1_048_576
    static let maxCachedStreams = 3
    static let hotCDNTTL: TimeInterval = 210 // 3.5 min default in-RAM direct CDN fast-path

    // Adaptive exact-offset stride & watermark profiles
    static let videoInitialStride: Int64 = 4 * 1_048_576
    static let videoMediumStride: Int64 = 8 * 1_048_576
    static let videoPrimaryStride: Int64 = 16 * 1_048_576
    static let videoTurboStride: Int64 = 6 * 1_048_576
    static let videoLowWater: Int64 = 12 * 1_048_576
    static let videoHighWater: Int64 = 24 * 1_048_576
    static let videoLowPowerLowWater: Int64 = 8 * 1_048_576
    static let videoLowPowerHighWater: Int64 = 16 * 1_048_576
    static let audioPrimaryStride: Int64 = 4 * 1_048_576
    static let audioInitialStride: Int64 = 2 * 1_048_576
    static let audioLowWater: Int64 = 1_572_864 // 1.5 MB
    static let audioHighWater: Int64 = 4 * 1_048_576
    /// Shared forward window across behindOrFar, primaryAnchorCursorLocked, maybeResumeSuspendedContinuousPrimaryLocked, and fastWindowEnd (prevents desync deadlocks!).
    static let continuousForwardWindow: Int64 = 6 * 1_048_576
    /// Normal audio songs (`<= 25 MB`) finish directly into NVMe on 1 GET without suspending the Drive socket (immune to Lock Screen dead-socket hangs + 0ms replay/EQ!).
    static let smallAudioFullBufferThreshold: Int64 = 25 * 1_048_576
    static let turboActivationThresholdBPS: Double = 4.0 * 1_048_576.0 // Spin up Lane 1 if throttled < 4.0 MB/s after 1.0s!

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
        var responseURL: URL?
        var httpResponse: HTTPURLResponse?
        var isHTML = false
        var headersConfirmed = false
        var skipLeadingBytes: Int64 = 0
        var serverIgnoredRange = false
        var isUnknownLengthStream = false
        var isContinuousStream = false
        var isTaskSuspended = false
        var isContainerIndexPrefetch = false
        var suspendedAt: Date? = nil
        var headersWatchdogWork: DispatchWorkItem?
        var livenessWatchdogWork: DispatchWorkItem?
        var liveBuffer = Data()
        var liveBufferStart: Int64
        var pendingDiskData = Data()
        var pendingDiskStart: Int64
        var htmlBuffer = Data()
        var sniffedType: CloudMediaTypeSniffer.DetectedType?
        var cancelledExplicitly = false
        var cancelledForHTMLCap = false
        var isPromotedPlayFetch = false
        var primeMinBytes: Int = 16_384
        var primeContinuation: CheckedContinuation<BoundedPrefixFetcher.Result?, Never>?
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
        var useSignedInSession: Bool = false
        var contentLength: Int64?
        var detectedType: CloudMediaTypeSniffer.DetectedType?
        var hasConfirmedHeaders: Bool = false
        var headPrefixData: Data?
        var ramBlocks: [RAMBlock] = []
        var totalRAMBytes: Int = 0

        // Epoch-rotated NVMe disk cache state (slot 0 = pinned .hdr.seg, slot >= 1 = 64 MB sliding .e<gen>.seg)
        var diskOpened: Bool = false
        var diskOpening: Bool = false
        var diskSlotFDs: [Int: RefCountedFD] = [:]
        var diskSlotPhysicalEnds: [Int: Int64] = [:]
        var diskActiveEpoch: Int = 1
        var diskExtentMap = CloudExtentMap()
        var bytesWrittenSinceIndexFlush: Int = 0
        var lastIndexPersistAt: Date = .distantPast
        var pinnedTailIndexRange: Range<Int64>? = nil

        // Active network fetches
        var primaryFetch: StrideFetch?
        var turboFetch: StrideFetch?
        var metadataFetches: [StrideFetch] = []
        var readers: [UInt64: ActiveReader] = [:]
        var lastActiveReaderCursor: Int64 = 0

        // Demand gate & transport telemetry
        var demandPaused: Bool = false
        var lastSeekInitiatedAt: Date? = nil
        var resolvedAt: Date = Date()
        var isResolvingDrive: Bool = false
        var driveRecoveryAttempts: Int = 0
        var consecutiveStallReopens: Int = 0
        var didScheduleIndexPrefetch: Bool = false
        var readerGeneration: UInt64 = 0
        var lane0EMA: Double = 0
        var lane1EMA: Double = 0
        var soloLane0EMA: Double = 0
        var lane0FlowStartedAt: Date?
        var turboStartedAt: Date?
        var turboDisabledForStream: Bool = false
        var recentThrottleEvents: Int = 0
        var had429Error: Bool = false
        var last5xxAt: Date? = nil
        var lastScheduleSortAt: Date = .distantPast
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

        var ramLimitBytes: Int {
            if profile == .audio { return CloudMediaChunkBuffer.maxAudioRAMBytesPerStream }
            return ProcessInfo.processInfo.isLowPowerModeEnabled
                ? (8 * 1_048_576)
                : CloudMediaChunkBuffer.maxRAMBytesPerStream
        }

        func clearRAMKeepHead() {
            ramBlocks.removeAll(keepingCapacity: false)
            totalRAMBytes = 0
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

        func storeRAMSlice(logicalStart: Int64, data: Data, maxBytes: Int? = nil) {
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
            trimRAM(maxAllowed: maxBytes ?? ramLimitBytes)
        }

        /// Cursor-aware 3-tier RAM eviction:
        /// Tier 1: blocks strictly behind `minReaderCursor - 256 KB` (preserving `0..<64 KB` head)
        /// Tier 2: furthest-ahead blocks outside `[minReaderCursor ..< minReaderCursor + 12 MB]`
        /// Tier 3: furthest block from any reader (guarantees loop termination under 2 MB `handleMemoryWarning`!)
        func trimRAM(maxAllowed: Int) {
            let readerPositions = readers.values.map(\.cursor)
            let minCursor = readerPositions.min() ?? 0
            let protectAhead: Int64 = (profile == .audio) ? (3 * 1_048_576) : (12 * 1_048_576)
            let protectEnd = CloudMediaChunkBuffer.saturatingAdd(minCursor, protectAhead)

            while totalRAMBytes > maxAllowed && !ramBlocks.isEmpty {
                // Tier 1: Strictly behind active playback cursor (skipping byte-0 tiny head)
                if let behindIdx = ramBlocks.firstIndex(where: { blk in
                    if blk.logicalStart == 0 && blk.data.count <= 65_536 { return false }
                    return blk.logicalEnd < minCursor - 262_144
                }) {
                    let removed = ramBlocks.remove(at: behindIdx)
                    totalRAMBytes = max(0, totalRAMBytes - removed.data.count)
                    continue
                }
                // Tier 2: Furthest-ahead block outside immediate `[minCursor ..< minCursor + 6 MB]` lookahead window
                var farIdx: Int? = nil
                var farStart: Int64 = -1
                for (i, blk) in ramBlocks.enumerated() {
                    if blk.logicalStart == 0 && blk.data.count <= 65_536 { continue }
                    if blk.logicalStart >= protectEnd && blk.logicalStart > farStart {
                        farStart = blk.logicalStart
                        farIdx = i
                    }
                }
                if let idx = farIdx {
                    let removed = ramBlocks.remove(at: idx)
                    totalRAMBytes = max(0, totalRAMBytes - removed.data.count)
                    continue
                }
                // Tier 3 (guaranteed termination under 2 MB memory warning): furthest block from any reader
                var worstIdx = 0
                var worstDist: Int64 = -1
                for (i, blk) in ramBlocks.enumerated() {
                    let dist: Int64
                    if readerPositions.isEmpty {
                        dist = Int64(ramBlocks.count - i)
                    } else {
                        var minD = Int64.max
                        for pos in readerPositions {
                            let d: Int64
                            if pos < blk.logicalStart { d = blk.logicalStart - pos }
                            else if pos > blk.logicalEnd { d = pos - blk.logicalEnd }
                            else { d = 0 }
                            if d < minD { minD = d }
                        }
                        dist = minD
                    }
                    if dist >= worstDist {
                        worstDist = dist
                        worstIdx = i
                    }
                }
                let removed = ramBlocks.remove(at: worstIdx)
                totalRAMBytes = max(0, totalRAMBytes - removed.data.count)
            }
        }

        /// O(N) lookup across small hot RAM ring (<= 24–32 blocks). Always returns a 0-based `Data` slice!
        func lookupRAM(at offset: Int64, maxBytes: Int) -> Data? {
            guard maxBytes > 0 else { return nil }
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
        /// For open-ended continuous streams, caps reported coverage at `writtenEnd` (suspended) or `writtenEnd + 2 MB` (flowing)
        /// so forward seeks never deadlock believing the entire file up to `Int64.max` is already scheduled!
        func contiguousCoveredOrScheduledEnd(from start: Int64) -> Int64 {
            var spans: [(Int64, Int64)] = []
            spans.reserveCapacity(ramBlocks.count + diskExtentMap.extents.count + 6)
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
                if f.isContinuousStream {
                    let effectiveEnd = f.isTaskSuspended
                        ? f.writtenEnd
                        : min(f.expectedEndByte, CloudMediaChunkBuffer.saturatingAdd(max(f.writtenEnd, f.startByte), 2 * 1_048_576))
                    spans.append((f.startByte, effectiveEnd))
                } else {
                    spans.append((f.startByte, f.expectedEndByte))
                }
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
            spans.reserveCapacity(ramBlocks.count + diskExtentMap.extents.count + 6)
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
        let logicalStart: Int64
        let data: Data
        let preferHeaderSlot: Bool
        let flushIndex: Bool
    }

    /// Lightweight `URLSessionDataDelegate` adapter carrying an immutable `tag` (`0` = primary/meta, `1` = turbo)
    /// and a weak `owner` reference — completely eliminates `private lazy var` races AND `URLSession` retain cycles!
    private final class SessionDelegateAdapter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
        let tag: Int
        weak var owner: CloudMediaChunkBuffer?

        init(tag: Int) {
            self.tag = tag
            super.init()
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
            owner?.handleDidReceiveResponse(sessionTag: tag, dataTask: dataTask, response: response, completionHandler: completionHandler)
                ?? completionHandler(.cancel)
        }

        func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
            owner?.handleDidReceiveData(sessionTag: tag, dataTask: dataTask, data: data)
        }

        func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
            owner?.handleDidComplete(sessionTag: tag, task: task, error: error)
        }
    }

    private let lock = NSLock()
    private var streams: [String: StreamState] = [:]
    private var streamOrder: [String] = []
    private var fetchesByKey: [UInt64: StrideFetch] = [:] // key = (sessionTag << 32) | taskID
    private var nextReaderID: UInt64 = 1
    private var nextFetchID: UInt64 = 1
    private let callbackQueue = DispatchQueue(label: "app.meine.cloud.chunk.callbacks", qos: .userInitiated)

    static func saturatingAdd(_ a: Int64, _ b: Int64) -> Int64 {
        let (sum, ovf) = a.addingReportingOverflow(b)
        if ovf { return b >= 0 ? Int64.max : Int64.min }
        return sum
    }

    private let primaryDelegateAdapter: SessionDelegateAdapter
    private let turboDelegateAdapter: SessionDelegateAdapter
    private let publicDriveDelegateAdapter: SessionDelegateAdapter
    private let signedInDriveDelegateAdapter: SessionDelegateAdapter
    /// Immutable primary + metadata session (HTTP/3 QUIC capable, shared cookie jar; initialized in `init()`, zero race!).
    private let primarySession: URLSession
    /// Isolated `.ephemeral` session (`tag: 2`) for anonymous public Google Drive links (zero shared WebView cookie pollution!).
    private let publicDriveSession: URLSession
    /// Process-isolated signed-in Google Drive session (`tag: 3`) backed exclusively by `GoogleDriveAuthSession.shared.cookieStorage`.
    private let signedInDriveSession: URLSession
    /// Independent second URLSession for True-Dual-Socket Adaptive Turbo Lane 1 (created strictly under `self.lock` on demand!).
    private var turboSessionStorage: URLSession?

    private static func makeSession(
        name: String,
        delegate: URLSessionDataDelegate,
        ephemeral: Bool = false,
        cookieStorage: HTTPCookieStorage? = nil,
        maxConnections: Int = 6,
        requestTimeout: TimeInterval = 24
    ) -> URLSession {
        let cfg = ephemeral ? URLSessionConfiguration.ephemeral : URLSessionConfiguration.default
        cfg.urlCache = nil
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        if let cookieStorage {
            cfg.httpCookieStorage = cookieStorage
        } else if !ephemeral {
            cfg.httpCookieStorage = HTTPCookieStorage.shared
        }
        cfg.httpShouldSetCookies = true
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = maxConnections
        cfg.timeoutIntervalForRequest = requestTimeout
        cfg.timeoutIntervalForResource = 86_400
        cfg.waitsForConnectivity = true
        let opQueue = OperationQueue()
        opQueue.name = name
        // MUST stay 1 so Foundation never dispatches `didReceive data` out-of-order for the same task!
        opQueue.maxConcurrentOperationCount = 1
        opQueue.qualityOfService = .userInitiated
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: opQueue)
    }

    private func turboSessionLocked() -> URLSession {
        if let existing = turboSessionStorage { return existing }
        let created = Self.makeSession(name: "app.meine.cloud.turbo.net", delegate: turboDelegateAdapter)
        turboSessionStorage = created
        return created
    }

    private func fetchLookupKey(sessionTag: Int, taskID: Int) -> UInt64 {
        (UInt64(sessionTag) << 32) | UInt64(UInt32(bitPattern: Int32(truncatingIfNeeded: taskID)))
    }

    private init() {
        let pAdapter = SessionDelegateAdapter(tag: 0)
        let tAdapter = SessionDelegateAdapter(tag: 1)
        let dAdapter = SessionDelegateAdapter(tag: 2)
        let sAdapter = SessionDelegateAdapter(tag: 3)
        self.primaryDelegateAdapter = pAdapter
        self.turboDelegateAdapter = tAdapter
        self.publicDriveDelegateAdapter = dAdapter
        self.signedInDriveDelegateAdapter = sAdapter
        self.primarySession = Self.makeSession(name: "app.meine.cloud.primary.net", delegate: pAdapter)
        self.publicDriveSession = Self.makeSession(
            name: "app.meine.cloud.publicdrive.net",
            delegate: dAdapter,
            ephemeral: true,
            maxConnections: 4,
            requestTimeout: 60
        )
        self.signedInDriveSession = Self.makeSession(
            name: "app.meine.cloud.signeddrive.net",
            delegate: sAdapter,
            ephemeral: true,
            cookieStorage: GoogleDriveAuthSession.shared.cookieStorage,
            maxConnections: 4,
            requestTimeout: 60
        )
        pAdapter.owner = self
        tAdapter.owner = self
        dAdapter.owner = self
        sAdapter.owner = self
        NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification,
            object: nil,
            queue: nil
        ) { [weak self] _ in
            self?.handleMemoryWarning()
        }
    }

    func resetPublicDriveCookies() {
        BoundedPrefixFetcher.shared.resetPublicDriveCookies()
        if let storage = publicDriveSession.configuration.httpCookieStorage {
            for cookie in storage.cookies ?? [] {
                storage.deleteCookie(cookie)
            }
        }
        publicDriveSession.reset {}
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

    /// Safe bounded prefix probe reusing HTTP/3 + isolated Drive cookie pool without ever OOMing on HTTP 200 full-file responses.
    func probePrefix(
        url: URL,
        maxBinaryBytes: Int = 16_384,
        maxHTMLBytes: Int = 131_072,
        timeout: TimeInterval = 12,
        sendRange: Bool = true,
        useSignedInSession: Bool = false
    ) async -> BoundedPrefixFetcher.Result? {
        await BoundedPrefixFetcher.shared.fetchPrefix(
            url: url,
            maxBinaryBytes: maxBinaryBytes,
            maxHTMLBytes: maxHTMLBytes,
            timeout: timeout,
            sendRange: sendRange,
            useSignedInSession: useSignedInSession
        )
    }

    private func schedulePreHeadersWatchdog(streamKey: String, fetchID: UInt64, fetch: StrideFetch) {
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            var taskToCancel: URLSessionDataTask?
            self.lock.lock()
            if let state = self.streams[streamKey],
               let pf = state.primaryFetch,
               pf.id == fetchID,
               !pf.headersConfirmed,
               !pf.cancelledExplicitly {
                pf.headersWatchdogWork = nil
                taskToCancel = pf.task
            }
            self.lock.unlock()
            taskToCancel?.cancel()
        }
        fetch.headersWatchdogWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(15), execute: work)
    }

    /// Arms a fast post-resume wakeup watchdog (2.5s) or gated active-stall watchdog (5.0s) capturing ONLY `Sendable` primitives.
    /// If zero bytes arrive while a reader is waiting (e.g. NAT/GFE silently dropped a zero-window suspended socket), tears down and seamlessly reopens from `Range: bytes=<writtenEnd>-`!
    private func scheduleLivenessWatchdogLocked(
        streamKey: String,
        fetch: StrideFetch,
        delaySeconds: Double,
        requireWaitingReader: Bool
    ) {
        guard fetch.isContinuousStream || fetch.isUnknownLengthStream else { return }
        fetch.livenessWatchdogWork?.cancel()
        let fetchID = fetch.id
        let snapshotWrittenEnd = fetch.writtenEnd
        let delayMs = Int(delaySeconds * 1000)
        let work = DispatchWorkItem { [weak self] in
            self?.checkPrimaryLiveness(
                streamKey: streamKey,
                fetchID: fetchID,
                snapshotWrittenEnd: snapshotWrittenEnd,
                requireWaitingReader: requireWaitingReader
            )
        }
        fetch.livenessWatchdogWork = work
        DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(delayMs), execute: work)
    }

    private func checkPrimaryLiveness(
        streamKey: String,
        fetchID: UInt64,
        snapshotWrittenEnd: Int64,
        requireWaitingReader: Bool
    ) {
        var taskToCancel: URLSessionDataTask?
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancelExtra: [URLSessionDataTask] = []
        var diskWrites: [DiskWriteJob] = []
        var diskReads: [DiskReadJob] = []
        var workItems: [(DispatchQueue, () -> Void)] = []

        lock.lock()
        if let state = streams[streamKey],
           let pf = state.primaryFetch,
           pf.id == fetchID,
           pf.headersConfirmed,
           !pf.isTaskSuspended,
           !pf.cancelledExplicitly,
           !state.demandPaused,
           !state.isResolvingDrive,
           pf.writtenEnd == snapshotWrittenEnd {
            let hasWaitingReader = state.readers.values.contains { r in
                !r.finished
                    && !r.cancelled
                    && !r.isContentInfoOnly
                    && !r.diskReadInFlight
                    && (!r.pullPaced || r.pendingPullBytes > 0)
                    && r.cursor >= pf.writtenEnd - 262_144
            }
            let atEOF = state.contentLength.map { pf.writtenEnd >= $0 } ?? false
            if !atEOF && (!requireWaitingReader || hasWaitingReader) && state.consecutiveStallReopens < 3 {
                state.consecutiveStallReopens += 1
                pf.livenessWatchdogWork = nil
                pf.headersWatchdogWork?.cancel()
                pf.headersWatchdogWork = nil
                if !pf.isHTML && (200..<300).contains(pf.responseStatus) {
                    flushFetchBuffersLocked(fetch: pf, state: state, flushIndex: true, diskWrites: &diskWrites)
                }
                if pf.usedHotCDN {
                    state.hotCDNURL = nil
                    state.hotCDNExpiresAt = .distantPast
                }
                pf.cancelledExplicitly = true
                detachFetchLocked(pf, from: state)
                taskToCancel = pf.task
                let resumeByte = pf.writtenEnd
                if let reopened = startStrideFetchLocked(
                    state: state,
                    lane: .primary,
                    startByte: resumeByte,
                    spanBytes: Self.videoPrimaryStride,
                    retryCount: 0,
                    didRecoverDrive: pf.didRecoverDrive
                ) {
                    tasksToResume.append(reopened)
                }
                pumpAllReadersLocked(
                    state: state,
                    callbacks: &workItems,
                    tasksToResume: &tasksToResume,
                    tasksToCancel: &tasksToCancelExtra,
                    diskReads: &diskReads
                )
            }
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        taskToCancel?.cancel()
        for t in tasksToCancelExtra { t.cancel() }
        for t in tasksToResume { t.resume() }
        enqueueDiskWrites(diskWrites)
        dispatchDiskReads(diskReads)
    }

    /// Direct Stride Promotion for active Play: probes `targetURL` with an open-ended `Range: bytes=0-` stream on Google Drive
    /// (true 1-GET/movie streaming with TCP flow-control backpressure!) or a bounded stride (`4 MB` video / `2 MB` audio) on other hosts.
    /// - If the server returns HTML (virus-scan confirm) or HTTP >= 400: buffers up to `131 KB` and returns it cleanly without promoting.
    /// - If the server returns binary media (`200/206`): returns immediately once `>= 16 KB` arrive **while keeping the exact stream open & flowing** into RAM + NVMe!
    func primePlayStream(
        originalURL: URL,
        targetURL: URL,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        profile: StreamProfile = .video,
        useSignedInSession: Bool = false
    ) async -> BoundedPrefixFetcher.Result? {
        if Task.isCancelled { return nil }
        let key = Self.canonicalKey(for: originalURL)
        let strideSpan: Int64 = (profile == .audio) ? Self.audioInitialStride : Self.videoInitialStride
        let isPublicDrive = CloudMediaTypeSniffer.isPublicGoogleDriveStream(targetURL)
        let useContinuous = isPublicDrive
        var tasksToCancel: [URLSessionDataTask] = []
        var diskWrites: [DiskWriteJob] = []
        var needsDiskOpen = false
        var promotedFetchID: UInt64 = 0
        var taskRef: URLSessionDataTask?
        var expectedGen: UInt64 = 0

        let result: BoundedPrefixFetcher.Result? = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<BoundedPrefixFetcher.Result?, Never>) in
                lock.lock()
                if Task.isCancelled {
                    lock.unlock()
                    cont.resume(returning: nil)
                    return
                }
                let state = getOrCreateStreamLocked(
                    key: key,
                    originalURL: originalURL,
                    resolvedURL: targetURL,
                    filenameHint: filenameHint,
                    badgeHint: badgeHint,
                    profile: profile,
                    tasksToCancel: &tasksToCancel
                )
                state.profile = profile
                state.useSignedInSession = useSignedInSession
                state.consecutiveStallReopens = 0
                if !state.diskOpened && !state.diskOpening {
                    state.diskOpening = true
                    needsDiskOpen = true
                }
                // Flush & cancel any stale primary fetch before starting fresh promoted play stride
                if let old = state.primaryFetch {
                    if !old.isHTML && (200..<300).contains(old.responseStatus) {
                        flushFetchBuffersLocked(fetch: old, state: state, flushIndex: true, diskWrites: &diskWrites)
                    }
                    old.cancelledExplicitly = true
                    old.headersWatchdogWork?.cancel()
                    old.headersWatchdogWork = nil
                    old.livenessWatchdogWork?.cancel()
                    old.livenessWatchdogWork = nil
                    fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: old.sessionTag, taskID: old.taskID))
                    if let t = old.task {
                        if old.isTaskSuspended { t.resume(); old.isTaskSuspended = false; old.suspendedAt = nil }
                        tasksToCancel.append(t)
                    }
                    state.primaryFetch = nil
                }

                var req = URLRequest(url: targetURL)
                req.httpMethod = "GET"
                req.timeoutInterval = useContinuous ? 60 : 18
                req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
                if useContinuous {
                    req.setValue("bytes=0-", forHTTPHeaderField: "Range")
                } else {
                    req.setValue("bytes=0-\(strideSpan - 1)", forHTTPHeaderField: "Range")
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
                promotedFetchID = fid
                let expectedEnd: Int64 = useContinuous ? (state.contentLength ?? Int64.max) : strideSpan
                let fetch = StrideFetch(
                    id: fid,
                    streamKey: key,
                    lane: .primary,
                    startByte: 0,
                    expectedEndByte: expectedEnd,
                    usedHotCDN: CloudMediaTypeSniffer.isEphemeralRedirectURL(targetURL),
                    retryCount: 0,
                    didRecoverDrive: false
                )
                fetch.isContinuousStream = useContinuous
                fetch.isPromotedPlayFetch = true
                fetch.primeMinBytes = 16_384
                fetch.primeContinuation = cont

                let sessionTag: Int
                let targetSession: URLSession
                if isPublicDrive && useSignedInSession && GoogleDriveAuthSession.shared.hasSignedInSession {
                    sessionTag = 3
                    targetSession = signedInDriveSession
                } else if isPublicDrive {
                    sessionTag = 2
                    targetSession = publicDriveSession
                } else {
                    sessionTag = 0
                    targetSession = primarySession
                }
                let task = targetSession.dataTask(with: req)
                task.priority = URLSessionTask.highPriority
                fetch.task = task
                fetch.taskID = task.taskIdentifier
                fetch.sessionTag = sessionTag
                state.primaryFetch = fetch
                fetchesByKey[fetchLookupKey(sessionTag: sessionTag, taskID: task.taskIdentifier)] = fetch
                expectedGen = state.readerGeneration
                taskRef = task
                if useContinuous {
                    schedulePreHeadersWatchdog(streamKey: key, fetchID: fid, fetch: fetch)
                }
                lock.unlock()

                enqueueDiskWrites(diskWrites)
                for t in tasksToCancel { t.cancel() }
                if needsDiskOpen {
                    openDiskStoreAsync(forKey: key)
                }
                task.resume()
            }
        } onCancel: {
            var contToResume: CheckedContinuation<BoundedPrefixFetcher.Result?, Never>?
            var taskToCancel: URLSessionDataTask?
            self.lock.lock()
            if let state = self.streams[key], let pf = state.primaryFetch, pf.id == promotedFetchID {
                contToResume = pf.primeContinuation
                pf.primeContinuation = nil
                if state.readers.isEmpty {
                    pf.cancelledExplicitly = true
                    pf.headersWatchdogWork?.cancel()
                    pf.headersWatchdogWork = nil
                    pf.livenessWatchdogWork?.cancel()
                    pf.livenessWatchdogWork = nil
                    self.fetchesByKey.removeValue(forKey: self.fetchLookupKey(sessionTag: pf.sessionTag, taskID: pf.taskID))
                    taskToCancel = pf.task
                    state.primaryFetch = nil
                }
            }
            self.lock.unlock()
            taskToCancel?.cancel()
            contToResume?.resume(returning: nil)
        }

        // Schedule orphan-stride guard (15s for continuous Drive streams, 5s otherwise) if user backs out and no reader attaches.
        if result != nil && taskRef != nil {
            let genSnapshot = expectedGen
            let orphanDelay = useContinuous ? 15 : 5
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(orphanDelay)) { [weak self] in
                self?.cleanupOrphanFetchesIfStillIdle(streamKey: key, expectedGeneration: genSnapshot)
            }
        }
        return result
    }

    /// Playback-buffer-driven demand gate (used by `AudioPlaybackEngine` on `meine-stream://` so `AVPlayer` NEVER OOMs on large FLAC/WAV!).
    func setDemandPaused(for url: URL, paused: Bool) {
        let key = Self.canonicalKey(for: url)
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []

        lock.lock()
        if let state = streams[key], state.demandPaused != paused {
            state.demandPaused = paused
            if !paused {
                let now = Date()
                // Resume any suspended continuous/unknown-length task AND arm fast 2.5s wakeup watchdog if paused >= 4s!
                for f in state.allActiveFetches() where f.isTaskSuspended {
                    let wasSuspendedLong = f.suspendedAt.map { now.timeIntervalSince($0) >= 4.0 } ?? true
                    f.isTaskSuspended = false
                    f.suspendedAt = nil
                    if let t = f.task { tasksToResume.append(t) }
                    if wasSuspendedLong && f.lane == .primary {
                        scheduleLivenessWatchdogLocked(streamKey: key, fetch: f, delaySeconds: 2.5, requireWaitingReader: false)
                    }
                }
                pumpAllReadersLocked(
                    state: state,
                    callbacks: &workItems,
                    tasksToResume: &tasksToResume,
                    tasksToCancel: &tasksToCancel,
                    diskReads: &diskReads
                )
            }
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
        dispatchDiskReads(diskReads)
    }

    /// Called immediately by Cinema/Audio player before initiating a seek: flushes valid buffered data, clears speculative Turbo + orphaned primary fetches,
    /// and opens a 2.5s seek grace window so bounded `≤ 4 MB` AVPlayer seeks are NEVER misclassified as `.metadata`!
    func notifySeekInitiated(for url: URL) {
        let key = Self.canonicalKey(for: url)
        var tasksToCancel: [URLSessionDataTask] = []
        var diskWrites: [DiskWriteJob] = []
        lock.lock()
        if let state = streams[key] {
            state.lastSeekInitiatedAt = Date()
            state.demandPaused = false
            state.consecutiveStallReopens = 0
            if let turbo = state.turboFetch {
                if !turbo.isHTML && (200..<300).contains(turbo.responseStatus) {
                    flushFetchBuffersLocked(fetch: turbo, state: state, flushIndex: true, diskWrites: &diskWrites)
                }
                turbo.cancelledExplicitly = true
                turbo.headersWatchdogWork?.cancel()
                turbo.headersWatchdogWork = nil
                turbo.livenessWatchdogWork?.cancel()
                turbo.livenessWatchdogWork = nil
                fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: turbo.sessionTag, taskID: turbo.taskID))
                if let t = turbo.task {
                    if turbo.isTaskSuspended { t.resume(); turbo.isTaskSuspended = false; turbo.suspendedAt = nil }
                    tasksToCancel.append(t)
                }
                state.turboFetch = nil
            }
            if let primary = state.primaryFetch {
                if !primary.isHTML && (200..<300).contains(primary.responseStatus) {
                    flushFetchBuffersLocked(fetch: primary, state: state, flushIndex: true, diskWrites: &diskWrites)
                }
                primary.cancelledExplicitly = true
                primary.headersWatchdogWork?.cancel()
                primary.headersWatchdogWork = nil
                primary.livenessWatchdogWork?.cancel()
                primary.livenessWatchdogWork = nil
                fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: primary.sessionTag, taskID: primary.taskID))
                if let t = primary.task {
                    if primary.isTaskSuspended { t.resume(); primary.isTaskSuspended = false; primary.suspendedAt = nil }
                    tasksToCancel.append(t)
                }
                state.primaryFetch = nil
                state.lane0FlowStartedAt = nil
            }
        }
        lock.unlock()
        enqueueDiskWrites(diskWrites)
        for t in tasksToCancel { t.cancel() }
    }

    /// Non-destructive failover reset: evicts `hotCDNURL`, clears `lastTerminalError`, cancels fetches, while PRESERVING valid NVMe disk extents!
    func resetSessionPreservingDisk(for url: URL) {
        let key = Self.canonicalKey(for: url)
        var tasksToCancel: [URLSessionDataTask] = []
        lock.lock()
        if let state = streams[key] {
            state.hotCDNURL = nil
            state.hotCDNExpiresAt = .distantPast
            state.lastTerminalError = nil
            state.isResolvingDrive = false
            state.driveRecoveryAttempts = 0
            cancelAllFetchesLocked(state: state, tasksToCancel: &tasksToCancel)
        }
        lock.unlock()
        for t in tasksToCancel { t.cancel() }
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
        badgeHint: String? = nil,
        profile: StreamProfile = .video,
        useSignedInSession: Bool = false
    ) {
        let key = Self.canonicalKey(for: originalURL)
        var tasksToCancel: [URLSessionDataTask] = []
        var tasksToResume: [URLSessionDataTask] = []
        var writeJobs: [DiskWriteJob] = []

        lock.lock()
        let state = getOrCreateStreamLocked(
            key: key,
            originalURL: originalURL,
            resolvedURL: resolvedURL,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: profile,
            tasksToCancel: &tasksToCancel
        )
        if profile == .audio { state.profile = .audio }
        if useSignedInSession || CloudMediaTypeSniffer.isPublicGoogleDriveStream(resolvedURL) {
            state.useSignedInSession = useSignedInSession
        }
        if !CloudMediaTypeSniffer.isEphemeralRedirectURL(resolvedURL) {
            state.canonicalResolvedURL = resolvedURL
        }
        if let hotCDNURL {
            state.hotCDNURL = hotCDNURL
            state.hotCDNExpiresAt = CloudMediaTypeSniffer.parseHotCDNExpiry(for: hotCDNURL, defaultTTL: Self.hotCDNTTL)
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
            if state.detectedType == nil && normalized.count >= 12 && state.hasConfirmedHeaders {
                state.detectedType = CloudMediaTypeSniffer.infer(
                    dataPrefix: Data(normalized.prefix(384)),
                    filenameHint: state.filenameHint,
                    badgeHint: state.badgeHint,
                    upstreamURL: state.originalURL
                ) ?? Self.fallbackDetectedType(for: state)
            }
            if state.diskOpened && state.diskExtentMap.contiguousEnd(from: 0) < Int64(normalized.count) {
                writeJobs.append(DiskWriteJob(streamKey: key, logicalStart: 0, data: normalized, preferHeaderSlot: true, flushIndex: true))
            }
            // Immediately trigger parallel tail `moov` / MKV `Cues` prefetch if video & contentLength known!
            if normalized.count >= 64 && state.profile == .video && !state.didScheduleIndexPrefetch {
                maybeScheduleContainerIndexPrefetchLocked(state: state, headBytes: normalized, tasksToResume: &tasksToResume)
            }
        }
        state.resolvedAt = Date()
        state.lastTerminalError = nil
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for t in tasksToResume { t.resume() }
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

    /// If `url` is 100% cached in our NVMe `.seg` store, materializes a standalone copy across multi-slot epochs to `destinationURL` (0 extra network!).
    func exportCompleteLocalCopy(for url: URL, to destinationURL: URL) async -> Bool {
        let key = Self.canonicalKey(for: url)
        let snapshot: (slotFDs: [Int: RefCountedFD], map: CloudExtentMap, totalLen: Int64)? = lock.withLock {
            guard let st = streams[key],
                  !st.diskSlotFDs.isEmpty,
                  let len = st.contentLength,
                  len > 0,
                  st.diskExtentMap.coversCompletely(totalLength: len) else {
                return nil
            }
            return (st.diskSlotFDs, st.diskExtentMap, len)
        }
        guard let snapshot else { return false }
        return await withCheckedContinuation { cont in
            CloudStreamDiskStore.shared.readQueue.async {
                let ok = CloudStreamDiskStore.shared.exportCompleteCopySync(
                    slotFDs: snapshot.slotFDs,
                    extentMap: snapshot.map,
                    totalLength: snapshot.totalLen,
                    to: destinationURL
                )
                cont.resume(returning: ok)
            }
        }
    }

    /// Pre-warms lightweight metadata for non-Drive hosts. Skips Google Drive to avoid burning 24h anonymous quota before Play.
    func prewarm(url: URL, filenameHint: String? = nil, badgeHint: String? = nil) async {
        guard !ProcessInfo.processInfo.isLowPowerModeEnabled,
              !PlaybackBandwidthGate.isActive else { return }
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return
        }
        _ = filenameHint
        _ = badgeHint
    }

    /// Cancellable deep pre-warm (`512 KB`–`1.5 MB` head + parallel `moov`/MKV `Cues` index) for non-Drive hosts.
    /// Intentionally skips Google Drive URLs so opening a detail page or browsing never burns Google Drive's 24h download quota.
    func prewarmHead(
        url: URL,
        targetBytes: Int = 524_288,
        filenameHint: String? = nil,
        badgeHint: String? = nil,
        profile: StreamProfile = .video
    ) async {
        guard !Task.isCancelled, !ProcessInfo.processInfo.isLowPowerModeEnabled else { return }
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) {
            return
        }
        let effectiveURL = url
        let cappedBytes = min(max(65_536, targetBytes), 2 * 1_048_576)
        if let snap = cachedSnapshot(for: url), snap.headPrefixBytes >= cappedBytes {
            return
        }
        guard !Task.isCancelled else { return }
        guard let res = await probePrefix(url: effectiveURL, maxBinaryBytes: cappedBytes, maxHTMLBytes: 16_384, timeout: 10),
              !Task.isCancelled else { return }
        let ct = (res.response.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        guard (200..<300).contains(res.response.statusCode),
              !ct.contains("text/html"),
              !res.data.isEmpty else { return }
        let totalLen = CloudStreamResourceLoader.parseTotalContentLength(from: res.response)
        let disp = res.response.value(forHTTPHeaderField: "Content-Disposition")
        let detected = CloudMediaTypeSniffer.infer(
            dataPrefix: Data(res.data.prefix(384)),
            serverContentType: ct,
            contentDisposition: disp,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            upstreamURL: url
        )
        let finalURL = res.response.url ?? effectiveURL
        let hotCDN = CloudMediaTypeSniffer.isEphemeralRedirectURL(finalURL) ? finalURL : nil
        seedPrefetchedData(
            for: url,
            resolvedURL: hotCDN == nil ? finalURL : effectiveURL,
            hotCDNURL: hotCDN,
            contentLength: totalLen,
            detectedType: detected,
            headData: res.data,
            filenameHint: filenameHint,
            badgeHint: badgeHint,
            profile: profile
        )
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

    /// Opens a streaming reader backed by hot RAM ring + epoch-rotated NVMe disk extents + exact-offset bounded strides.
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
        if !state.diskOpened && !state.diskOpening {
            state.diskOpening = true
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
        // NEVER block reader startup waiting for disk open — pump RAM/live/network IMMEDIATELY while `.userInitiated` open runs in parallel!
        pumpReaderLocked(
            state: state,
            reader: reader,
            callbacks: &workItems,
            tasksToResume: &tasksToResume,
            tasksToCancel: &tasksToCancel,
            diskReads: &diskReads
        )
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
        CloudStreamDiskStore.shared.openQueue.async { [weak self] in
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
                state.diskOpened = true
                state.diskOpening = false
                if let opened {
                    state.diskSlotFDs = opened.slotFDs
                    state.diskSlotPhysicalEnds = opened.slotPhysicalEnds
                    state.diskActiveEpoch = opened.activeEpoch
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
                        writeJobs.append(DiskWriteJob(streamKey: key, logicalStart: 0, data: head, preferHeaderSlot: true, flushIndex: true))
                    }
                    // Flush any early bytes accumulated during Direct Stride Promotion before diskFD attached!
                    for fetch in state.allActiveFetches() where !fetch.pendingDiskData.isEmpty && !fetch.isHTML && fetch.responseStatus < 400 {
                        let preferHdr = self.shouldPreferHeaderSlot(state: state, logicalStart: fetch.pendingDiskStart)
                        writeJobs.append(DiskWriteJob(
                            streamKey: key,
                            logicalStart: fetch.pendingDiskStart,
                            data: fetch.pendingDiskData,
                            preferHeaderSlot: preferHdr,
                            flushIndex: false
                        ))
                        fetch.pendingDiskStart = fetch.writtenEnd
                        fetch.pendingDiskData.removeAll(keepingCapacity: true)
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

    private func shouldPreferHeaderSlot(state: StreamState, logicalStart: Int64) -> Bool {
        if logicalStart < 2 * 1_048_576 { return true }
        if let pinned = state.pinnedTailIndexRange, pinned.contains(logicalStart) { return true }
        return false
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

    private func shouldAllowFullSmallAudioFinish(_ state: StreamState) -> Bool {
        guard state.profile == .audio,
              let totalLen = state.contentLength,
              totalLen > 0,
              totalLen <= Self.smallAudioFullBufferThreshold else {
            return false
        }
        return true
    }

    func cancelReader(_ token: ReaderToken) {
        var scheduleGraceCleanup: (key: String, generation: UInt64, delayMs: Int)? = nil
        var taskToSuspend: URLSessionDataTask? = nil
        var diskWrites: [DiskWriteJob] = []
        lock.lock()
        if let state = streams[token.streamKey], let reader = state.readers.removeValue(forKey: token.readerID) {
            if !reader.isContentInfoOnly && !isMetadataOrTailReader(reader, state: state) {
                state.lastActiveReaderCursor = max(state.lastActiveReaderCursor, reader.cursor)
            }
            reader.cancelled = true
            reader.finished = true
            if state.readers.isEmpty {
                let isContinuousPrimary = (state.primaryFetch?.isContinuousStream == true)
                let allowSmallAudioFinish = shouldAllowFullSmallAudioFinish(state)
                if isContinuousPrimary, !allowSmallAudioFinish, let pf = state.primaryFetch, !pf.isTaskSuspended, let t = pf.task {
                    let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                    let highW: Int64 = (state.profile == .audio)
                        ? Self.audioHighWater
                        : (isLowPower ? Self.videoLowPowerHighWater : Self.videoHighWater)
                    if state.demandPaused || (pf.writtenEnd - state.lastActiveReaderCursor) > highW {
                        flushFetchBuffersLocked(fetch: pf, state: state, flushIndex: true, diskWrites: &diskWrites)
                        pf.isTaskSuspended = true
                        pf.suspendedAt = Date()
                        pf.livenessWatchdogWork?.cancel()
                        pf.livenessWatchdogWork = nil
                        taskToSuspend = t
                    }
                }
                // Preserve Google Drive 1-GET continuous connection across AVPlayer's bursty loopback TCP closes (20s grace when idle/paused)!
                scheduleGraceCleanup = (
                    key: token.streamKey,
                    generation: state.readerGeneration,
                    delayMs: isContinuousPrimary ? 20_000 : 250
                )
            }
        }
        lock.unlock()

        enqueueDiskWrites(diskWrites)
        taskToSuspend?.suspend()
        if let grace = scheduleGraceCleanup {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .milliseconds(grace.delayMs)) { [weak self] in
                self?.cleanupOrphanFetchesIfStillIdle(streamKey: grace.key, expectedGeneration: grace.generation)
            }
        }
    }

    /// Immediately cancels active network fetches & readers for a single stream (preserving its NVMe `.seg` cache!).
    func cancelStream(for url: URL) {
        let key = Self.canonicalKey(for: url)
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        var droppedPrimes: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var diskWrites: [DiskWriteJob] = []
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
            cancelAllFetchesLocked(state: state, preserveDiskData: true, tasksToCancel: &tasksToCancel, droppedPrimes: &droppedPrimes, diskWrites: &diskWrites)
            state.clearRAMKeepHead()
            state.isResolvingDrive = false
            state.demandPaused = false
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        enqueueDiskWrites(diskWrites)
        for t in tasksToCancel { t.cancel() }
        for c in droppedPrimes { c.resume(returning: nil) }
    }

    private func cleanupOrphanFetchesIfStillIdle(streamKey: String, expectedGeneration: UInt64) {
        var tasksToCancel: [URLSessionDataTask] = []
        var droppedPrimes: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var diskWrites: [DiskWriteJob] = []
        lock.lock()
        if let state = streams[streamKey],
           state.readers.isEmpty,
           state.readerGeneration == expectedGeneration {
            cancelAllFetchesLocked(state: state, preserveDiskData: true, tasksToCancel: &tasksToCancel, droppedPrimes: &droppedPrimes, diskWrites: &diskWrites)
            state.clearRAMKeepHead()
        }
        lock.unlock()
        enqueueDiskWrites(diskWrites)
        for t in tasksToCancel { t.cancel() }
        for c in droppedPrimes { c.resume(returning: nil) }
    }

    /// Cancels ALL active readers across every stream (preventing zombie readers during player switches/rebinds!),
    /// while preserving primed `primaryFetch` + `metadataFetches` on `preservingStreamKey` so `primePlayStream` 1-GET & `moov`/`Cues` prefetch survive `CinemaPlaybackHost.load()`!
    func cancelAllReadersAndPrefetches(preservingStreamKey: String? = nil) {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        var droppedPrimes: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var diskWrites: [DiskWriteJob] = []
        var preservedOrphanGuard: (key: String, gen: UInt64)? = nil
        let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)

        lock.lock()
        for (streamKey, state) in streams {
            state.readerGeneration &+= 1
            for r in state.readers.values where !r.finished {
                r.cancelled = true
                r.finished = true
                let cb = r.onComplete
                workItems.append((r.dispatchQueue, { cb(err) }))
            }
            state.readers.removeAll()
            if let preserve = preservingStreamKey, streamKey == preserve {
                // Keep primed primaryFetch & moov/Cues metadataFetches alive for the imminent player handoff!
                state.demandPaused = false
                if state.primaryFetch != nil || !state.metadataFetches.isEmpty {
                    preservedOrphanGuard = (key: streamKey, gen: state.readerGeneration)
                }
                continue
            }
            cancelAllFetchesLocked(state: state, preserveDiskData: true, tasksToCancel: &tasksToCancel, droppedPrimes: &droppedPrimes, diskWrites: &diskWrites)
            state.clearRAMKeepHead()
            state.isResolvingDrive = false
            state.demandPaused = false
        }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        enqueueDiskWrites(diskWrites)
        for t in tasksToCancel { t.cancel() }
        for c in droppedPrimes { c.resume(returning: nil) }
        if let guardInfo = preservedOrphanGuard {
            DispatchQueue.global(qos: .utility).asyncAfter(deadline: .now() + .seconds(15)) { [weak self] in
                self?.cleanupOrphanFetchesIfStillIdle(streamKey: guardInfo.key, expectedGeneration: guardInfo.gen)
            }
        }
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
        var droppedPrimes: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var ignoredDiskWrites: [DiskWriteJob] = []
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
            cancelAllFetchesLocked(state: state, preserveDiskData: false, tasksToCancel: &tasksToCancel, droppedPrimes: &droppedPrimes, diskWrites: &ignoredDiskWrites)
        }
        streamOrder.removeAll { $0 == key }
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for c in droppedPrimes { c.resume(returning: nil) }
        CloudStreamDiskStore.shared.removeFiles(for: key)
    }

    func purgeAll() {
        var tasksToCancel: [URLSessionDataTask] = []
        var workItems: [(DispatchQueue, () -> Void)] = []
        var droppedPrimes: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var ignoredDiskWrites: [DiskWriteJob] = []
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
            cancelAllFetchesLocked(state: state, preserveDiskData: false, tasksToCancel: &tasksToCancel, droppedPrimes: &droppedPrimes, diskWrites: &ignoredDiskWrites)
        }
        streams.removeAll()
        streamOrder.removeAll()
        fetchesByKey.removeAll()
        dispatchCallbacksLocked(workItems)
        lock.unlock()

        for t in tasksToCancel { t.cancel() }
        for c in droppedPrimes { c.resume(returning: nil) }
        CloudStreamDiskStore.shared.purgeAllFiles()
    }

    // MARK: - Internal Locked Engine

    private func cancelAllFetchesLocked(
        state: StreamState,
        preserveDiskData: Bool = false,
        tasksToCancel: inout [URLSessionDataTask],
        droppedPrimes: inout [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>],
        diskWrites: inout [DiskWriteJob]
    ) {
        for f in state.allActiveFetches() {
            if preserveDiskData && !f.isHTML && (200..<300).contains(f.responseStatus) {
                flushFetchBuffersLocked(fetch: f, state: state, flushIndex: true, diskWrites: &diskWrites)
            }
            if f.isContainerIndexPrefetch && f.writtenEnd < f.expectedEndByte {
                state.didScheduleIndexPrefetch = false
            }
            f.cancelledExplicitly = true
            f.headersWatchdogWork?.cancel()
            f.headersWatchdogWork = nil
            f.livenessWatchdogWork?.cancel()
            f.livenessWatchdogWork = nil
            if let cont = f.primeContinuation {
                f.primeContinuation = nil
                droppedPrimes.append(cont)
            }
            fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: f.sessionTag, taskID: f.taskID))
            if let t = f.task {
                if f.isTaskSuspended { t.resume(); f.isTaskSuspended = false; f.suspendedAt = nil }
                tasksToCancel.append(t)
            }
        }
        state.primaryFetch = nil
        state.turboFetch = nil
        state.metadataFetches.removeAll()
    }

    private func cancelAllFetchesLocked(state: StreamState, tasksToCancel: inout [URLSessionDataTask]) {
        var dropped: [CheckedContinuation<BoundedPrefixFetcher.Result?, Never>] = []
        var diskWrites: [DiskWriteJob] = []
        cancelAllFetchesLocked(state: state, preserveDiskData: true, tasksToCancel: &tasksToCancel, droppedPrimes: &dropped, diskWrites: &diskWrites)
        if !diskWrites.isEmpty {
            enqueueDiskWrites(diskWrites)
        }
        if !dropped.isEmpty {
            DispatchQueue.global(qos: .userInitiated).async {
                for c in dropped { c.resume(returning: nil) }
            }
        }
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

        // Fix L4: Never deadlock if head bytes + headers were already seeded without leading magic bytes!
        if state.detectedType == nil,
           state.hasConfirmedHeaders,
           let head = state.headPrefixData,
           head.count >= 12 {
            state.detectedType = CloudMediaTypeSniffer.infer(
                dataPrefix: Data(head.prefix(384)),
                filenameHint: state.filenameHint,
                badgeHint: state.badgeHint,
                upstreamURL: state.originalURL
            ) ?? Self.fallbackDetectedType(for: state)
        }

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
                let probeSpan: Int64 = (state.profile == .audio) ? Self.audioInitialStride : 262_144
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

        // 3) Audio / Non-pull-paced Demand Gate (Fixes C4 Jetsam OOM on large Drive FLAC/WAV while keeping 30-min Lock Screen AirPods resume!)
        if !reader.pullPaced && state.demandPaused && reader.deliveredMetadata && reader.cursor > 65_536 {
            return
        }

        // 4) Strict Metadata-Before-Data invariant: if caller wants metadata and we don't have it yet, wait for headers!
        let canEmitData = (reader.onMetadata == nil || reader.deliveredMetadata)

        if canEmitData {
            var progressed = true
            let nonPullBatchCap = 524_288

            while progressed && !reader.finished && !reader.cancelled && !reader.diskReadInFlight {
                progressed = false
                if let tEnd = targetEnd, reader.cursor >= tEnd {
                    reader.finished = true
                    state.readers.removeValue(forKey: reader.id)
                    let cb = reader.onComplete
                    callbacks.append((q, { cb(nil) }))
                    scheduleStreamingWorkLocked(state: state, anchorCursor: reader.cursor, reader: reader, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel, force: true)
                    return
                }

                if reader.pullPaced && reader.pendingPullBytes <= 0 {
                    break
                }
                if !reader.pullPaced && state.demandPaused && reader.cursor > 65_536 {
                    break
                }

                // Overflow-proof step budget (NEVER adds Int64.max to reader.cursor!)
                let remainingToTarget: Int64 = targetEnd.map { max(0, $0 - reader.cursor) } ?? Int64(nonPullBatchCap)
                let stepBudget: Int = reader.pullPaced
                    ? Int(min(remainingToTarget, Int64(max(0, reader.pendingPullBytes))))
                    : Int(min(remainingToTarget, Int64(nonPullBatchCap)))
                guard stepBudget > 0 else { break }

                // Tier 1 + Tier 2 coalesced: gather contiguous RAM + live bytes up to `stepBudget` into ONE callback!
                // Eliminates tiny 16 KB loopback stop-and-wait round-trips while keeping exact 1-emission-per-pull invariant!
                var assembled = Data()
                var probeCursor = reader.cursor
                var remainingBudget = stepBudget
                while remainingBudget > 0 {
                    if let ramSlice = state.lookupRAM(at: probeCursor, maxBytes: remainingBudget), !ramSlice.isEmpty {
                        if assembled.isEmpty {
                            assembled = ramSlice
                        } else {
                            assembled.append(ramSlice)
                        }
                        probeCursor += Int64(ramSlice.count)
                        remainingBudget -= ramSlice.count
                        continue
                    }
                    if let liveSlice = lookupLiveInFlightLocked(state: state, at: probeCursor, maxBytes: remainingBudget), !liveSlice.isEmpty {
                        if assembled.isEmpty {
                            assembled = liveSlice
                        } else {
                            assembled.append(liveSlice)
                        }
                        probeCursor += Int64(liveSlice.count)
                        remainingBudget -= liveSlice.count
                        continue
                    }
                    break
                }

                if !assembled.isEmpty {
                    reader.cursor = probeCursor
                    if !reader.isContentInfoOnly && !isMetadataOrTailReader(reader, state: state) {
                        state.lastActiveReaderCursor = probeCursor
                        maybeResumeSuspendedContinuousPrimaryLocked(
                            state: state,
                            anchorCursor: probeCursor,
                            tasksToResume: &tasksToResume
                        )
                    }
                    if reader.pullPaced { reader.pendingPullBytes = 0 }
                    let payload = assembled
                    let onData = reader.onData
                    callbacks.append((q, { onData(payload) }))
                    progressed = !reader.pullPaced
                    continue
                }

                // Tier 3: Epoch-rotated NVMe disk `.seg` extent (< 0.5 ms async pread via RefCountedFD, zero lock I/O!)
                if let diskHit = state.diskExtentMap.lookupWithSlot(at: reader.cursor, maxBytes: min(stepBudget, 262_144)),
                   let fd = state.diskSlotFDs[diskHit.slot] {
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
            scheduleStreamingWorkLocked(state: state, anchorCursor: reader.cursor, reader: reader, tasksToResume: &tasksToResume, tasksToCancel: &tasksToCancel, force: true)
            return
        }

        // 5) Schedule bounded exact-offset network stride / metadata fetch / adaptive dual-socket turbo!
        if !reader.diskReadInFlight {
            scheduleStreamingWorkLocked(
                state: state,
                anchorCursor: reader.cursor,
                reader: reader,
                tasksToResume: &tasksToResume,
                tasksToCancel: &tasksToCancel,
                force: false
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

        // Open-ended (`endOffset == nil`) reader handling (VLCKit 4 libvlc HTTP ALWAYS sends `Range: bytes=<offset>-`):
        // 1) Genuine user seek (even to the last 6 MB outro!) ALWAYS owns `.primary`!
        // 2) Any open-ended reader that has already consumed >= 2 MB is proven sequential playback -> auto-promote to `.primary`!
        // 3) Otherwise, tail `Cues`/`Attachments`/`moov` probes near EOF or startup forward jumps route to bounded `.metadata`
        //    so VLC never cancels & restarts `primaryFetch` 5-8 times during MKV open!
        if reader.endOffset == nil {
            if let seekAt = state.lastSeekInitiatedAt, Date().timeIntervalSince(seekAt) < 2.5 {
                return false
            }
            if (reader.cursor - reader.startOffset) >= 2 * 1_048_576 {
                return false
            }
            if let pinned = state.pinnedTailIndexRange,
               reader.startOffset >= pinned.lowerBound && reader.startOffset < pinned.upperBound {
                let isPlaybackNearEOF = state.contentLength.map { totalLen in
                    state.lastActiveReaderCursor >= max(Int64(0), totalLen - 12 * 1_048_576)
                } ?? false
                if !isPlaybackNearEOF {
                    return true
                }
            }
            if let totalLen = state.contentLength {
                let tailWindow: Int64 = (state.profile == .audio) ? 524_288 : min(6 * 1_048_576, max(524_288, totalLen / 8))
                let isPlaybackNearEOF = state.lastActiveReaderCursor >= max(Int64(0), totalLen - tailWindow - 6 * 1_048_576)
                if totalLen > tailWindow * 2, reader.startOffset >= totalLen - tailWindow, !isPlaybackNearEOF {
                    return true
                }
            }
            if let primary = state.primaryFetch,
               primary.startByte == 0,
               state.lastActiveReaderCursor < 2 * 1_048_576,
               reader.startOffset > primary.writtenEnd + 2 * 1_048_576 {
                return true
            }
            return false
        }

        guard let end = reader.endOffset else { return false }
        let span = end - reader.startOffset
        guard span > 0 && span <= 4 * 1_048_576 else { return false }

        // Check genuine user-seek grace FIRST so outro seeks own `.primary` cleanly
        if let seekAt = state.lastSeekInitiatedAt, Date().timeIntervalSince(seekAt) < 2.5 {
            return false
        }

        // Tail index detection (`moov` / ID3v1 / MKV `Cues`): ONLY treat as metadata when playback is NOT already near EOF!
        if let totalLen = state.contentLength {
            let tailWindow: Int64 = (state.profile == .audio)
                ? 524_288
                : min(8 * 1_048_576, max(524_288, totalLen / 8))
            let isPlaybackNearEOF = state.lastActiveReaderCursor >= max(Int64(0), totalLen - tailWindow - 8 * 1_048_576)
            if totalLen > tailWindow, reader.startOffset >= totalLen - tailWindow, !isPlaybackNearEOF {
                return true
            }
        }

        if let primary = state.primaryFetch, abs(reader.startOffset - primary.writtenEnd) > 2 * 1_048_576 {
            let primaryUpper = Self.saturatingAdd(primary.isContinuousStream ? primary.writtenEnd : primary.expectedEndByte, Self.continuousForwardWindow)
            let anotherReaderAnchorsPrimary = state.readers.values.contains { other in
                other.id != reader.id
                    && !other.finished
                    && !other.cancelled
                    && other.cursor >= primary.startByte - 1_048_576
                    && other.cursor <= primaryUpper
            }
            if anotherReaderAnchorsPrimary || span <= 524_288 {
                return true
            }
        }
        return false
    }

    /// Computes the true playback anchor cursor for a primary continuous/unknown-length fetch,
    /// ignoring tail metadata readers (`moov` / `Cues`) and preserving accuracy during brief reader gaps.
    private func primaryAnchorCursorLocked(state: StreamState, fetch: StrideFetch) -> Int64 {
        let lowerBound = max(Int64(0), fetch.startByte - 2 * 1_048_576)
        let upperBound = Self.saturatingAdd(fetch.writtenEnd, Self.continuousForwardWindow)
        var best: Int64? = nil
        for reader in state.readers.values where !reader.finished && !reader.cancelled && !reader.isContentInfoOnly {
            if isMetadataOrTailReader(reader, state: state) { continue }
            if reader.cursor >= lowerBound && reader.cursor <= upperBound {
                best = best.map { min($0, reader.cursor) } ?? reader.cursor
            }
        }
        if let best { return best }
        if state.lastActiveReaderCursor >= lowerBound && state.lastActiveReaderCursor <= upperBound {
            return state.lastActiveReaderCursor
        }
        return fetch.startByte
    }

    /// Resumes a suspended continuous / unknown-length primary fetch as soon as playback drains below `lowWater`,
    /// arming a fast 2.5s post-resume wakeup watchdog if it was suspended `>= 4s` (eliminates 60s dead-socket freezes!).
    private func maybeResumeSuspendedContinuousPrimaryLocked(
        state: StreamState,
        anchorCursor: Int64,
        tasksToResume: inout [URLSessionDataTask]
    ) {
        guard !state.demandPaused,
              let pf = state.primaryFetch,
              pf.isContinuousStream || pf.isUnknownLengthStream,
              pf.isTaskSuspended,
              let task = pf.task else { return }
        let lowerBound = max(Int64(0), pf.startByte - 2 * 1_048_576)
        let upperBound = Self.saturatingAdd(pf.writtenEnd, Self.continuousForwardWindow)
        guard anchorCursor >= lowerBound && anchorCursor <= upperBound else { return }
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let lowWater: Int64 = (state.profile == .audio)
            ? Self.audioLowWater
            : (isLowPower ? Self.videoLowPowerLowWater : Self.videoLowWater)
        if (pf.writtenEnd - anchorCursor) < lowWater {
            let wasSuspendedLong = pf.suspendedAt.map { Date().timeIntervalSince($0) >= 4.0 } ?? true
            pf.isTaskSuspended = false
            pf.suspendedAt = nil
            tasksToResume.append(task)
            if wasSuspendedLong {
                scheduleLivenessWatchdogLocked(streamKey: state.canonicalKey, fetch: pf, delaySeconds: 2.5, requireWaitingReader: false)
            }
        }
    }

    private func adaptiveVideoPrimaryStride(for state: StreamState) -> Int64 {
        if state.lane0FlowStartedAt == nil || state.lane0EMA < 8.0 * 1_048_576.0 {
            return Self.videoInitialStride // 4 MB fast-turnaround stride on startup/seek or < 8 MB/s!
        }
        if state.lane0EMA < 12.0 * 1_048_576.0 {
            return Self.videoMediumStride // 8 MB
        }
        return Self.videoPrimaryStride // 16 MB on fast Wi-Fi >= 12 MB/s!
    }

    private func scheduleStreamingWorkLocked(
        state: StreamState,
        anchorCursor: Int64,
        reader: ActiveReader,
        tasksToResume: inout [URLSessionDataTask],
        tasksToCancel: inout [URLSessionDataTask],
        force: Bool
    ) {
        guard !state.isResolvingDrive else { return }

        // Fire parallel MP4 `moov` / MKV `Cues` prefetch as soon as head bytes + contentLength exist!
        if !state.didScheduleIndexPrefetch, let head = state.headPrefixData, head.count >= 64 {
            maybeScheduleContainerIndexPrefetchLocked(state: state, headBytes: head, tasksToResume: &tasksToResume)
        }

        // A) Metadata / Tail `moov` / MKV `Cues` / 2-byte probe -> route to dedicated Metadata Lane (never cancels or thrashes Lane 0!)
        if isMetadataOrTailReader(reader, state: state) {
            let needStart = state.contiguousCoveredOrScheduledEnd(from: anchorCursor)
            let reqEnd: Int64
            let maxSpan: Int64
            if let explicitEnd = reader.endOffset {
                reqEnd = explicitEnd
                maxSpan = 4 * 1_048_576
            } else if let totalLen = state.contentLength, totalLen - needStart <= 6 * 1_048_576 {
                // Single bounded GET straight to EOF for open-ended VLC tail reads (zero 262 KB fragmentation!)
                reqEnd = totalLen
                maxSpan = 6 * 1_048_576
            } else if let pinned = state.pinnedTailIndexRange, needStart >= pinned.lowerBound && needStart < pinned.upperBound {
                reqEnd = pinned.upperBound
                maxSpan = 6 * 1_048_576
            } else {
                // Startup forward jump: fetch 2 MB chunk matching the auto-promotion boundary cleanly
                reqEnd = needStart + 2 * 1_048_576
                maxSpan = 2 * 1_048_576
            }
            let clampedEnd = state.contentLength.map { min(reqEnd, $0) } ?? reqEnd
            if needStart < clampedEnd && state.metadataFetches.count < 2 {
                let desiredSpan = max(clampedEnd - needStart, (needStart == 0 ? 65_536 : 0))
                if let t = startStrideFetchLocked(
                    state: state,
                    lane: .metadata,
                    startByte: needStart,
                    spanBytes: min(desiredSpan, maxSpan),
                    retryCount: 0,
                    didRecoverDrive: false
                ) {
                    tasksToResume.append(t)
                }
            }
            return
        }

        state.lastActiveReaderCursor = anchorCursor

        // Always check continuous-stream resume BEFORE the 120ms fast-path throttle so suspended Drive tasks wake immediately!
        maybeResumeSuspendedContinuousPrimaryLocked(
            state: state,
            anchorCursor: anchorCursor,
            tasksToResume: &tasksToResume
        )

        // Fast-path throttle: avoid O(N log N) span sorting on every 16 KB packet when primary + turbo are already saturated & aligned!
        let now = Date()
        if !force,
           let activePrimary = state.primaryFetch {
            let fastWindowEnd = Self.saturatingAdd(
                activePrimary.isContinuousStream ? activePrimary.writtenEnd : activePrimary.expectedEndByte,
                activePrimary.isContinuousStream ? Self.continuousForwardWindow : 1_048_576
            )
            if anchorCursor >= activePrimary.startByte && anchorCursor <= fastWindowEnd,
               now.timeIntervalSince(state.lastScheduleSortAt) < 0.12 {
                return
            }
        }
        state.lastScheduleSortAt = now

        // B) Primary playback cursor -> exact-offset adaptive stride (or continuous open-ended stream on Google Drive) + watermark!
        let isAudio = (state.profile == .audio)
        let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
        let lowWater = isAudio ? Self.audioLowWater : (isLowPower ? Self.videoLowPowerLowWater : Self.videoLowWater)
        let highWater = isAudio ? Self.audioHighWater : (isLowPower ? Self.videoLowPowerHighWater : Self.videoHighWater)
        let primaryStride = isAudio ? Self.audioPrimaryStride : adaptiveVideoPrimaryStride(for: state)

        // Check if Lane 0 is stale (user seeked far away from Lane 0's active window!)
        if let activePrimary = state.primaryFetch {
            let activeUpper = Self.saturatingAdd(
                activePrimary.isContinuousStream ? activePrimary.writtenEnd : activePrimary.expectedEndByte,
                activePrimary.isContinuousStream ? Self.continuousForwardWindow : 1_048_576
            )
            let behindOrFar = (anchorCursor < activePrimary.startByte) || (anchorCursor > activeUpper)
            if behindOrFar {
                var flushedJobs: [DiskWriteJob] = []
                if !activePrimary.isHTML && (200..<300).contains(activePrimary.responseStatus) {
                    flushFetchBuffersLocked(fetch: activePrimary, state: state, flushIndex: true, diskWrites: &flushedJobs)
                }
                activePrimary.cancelledExplicitly = true
                activePrimary.headersWatchdogWork?.cancel()
                activePrimary.headersWatchdogWork = nil
                activePrimary.livenessWatchdogWork?.cancel()
                activePrimary.livenessWatchdogWork = nil
                fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: activePrimary.sessionTag, taskID: activePrimary.taskID))
                if let t = activePrimary.task {
                    if activePrimary.isTaskSuspended { t.resume(); activePrimary.isTaskSuspended = false; activePrimary.suspendedAt = nil }
                    tasksToCancel.append(t)
                }
                state.primaryFetch = nil
                if let activeTurbo = state.turboFetch {
                    if !activeTurbo.isHTML && (200..<300).contains(activeTurbo.responseStatus) {
                        flushFetchBuffersLocked(fetch: activeTurbo, state: state, flushIndex: true, diskWrites: &flushedJobs)
                    }
                    activeTurbo.cancelledExplicitly = true
                    activeTurbo.headersWatchdogWork?.cancel()
                    activeTurbo.headersWatchdogWork = nil
                    activeTurbo.livenessWatchdogWork?.cancel()
                    activeTurbo.livenessWatchdogWork = nil
                    fetchesByKey.removeValue(forKey: fetchLookupKey(sessionTag: activeTurbo.sessionTag, taskID: activeTurbo.taskID))
                    if let t = activeTurbo.task {
                        if activeTurbo.isTaskSuspended { t.resume(); activeTurbo.isTaskSuspended = false; activeTurbo.suspendedAt = nil }
                        tasksToCancel.append(t)
                    }
                    state.turboFetch = nil
                }
                if !flushedJobs.isEmpty { enqueueDiskWrites(flushedJobs) }
                state.lane0FlowStartedAt = nil
                state.turboStartedAt = nil
            }
        }

        // Start Lane 0 at exact uncached offset if below lowWater (and strictly capped by highWater!)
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

        // Decay transient 5xx throttle counter after 120s of clean streaming (NEVER decay HTTP 429!)
        if state.recentThrottleEvents > 0 && !state.had429Error,
           let last5 = state.last5xxAt,
           now.timeIntervalSince(last5) >= 120.0 {
            state.recentThrottleEvents = 0
            state.last5xxAt = nil
        }

        // C) Adaptive True-Dual-Socket Turbo Lane 1 (strictly max 2 sockets: primary + turbo, non-LAN, non-public-Drive, >= 1.0s past slow-start, < 4.0 MB/s!)
        if !isAudio,
           !isLowPower,
           !state.turboDisabledForStream,
           !state.had429Error,
           state.recentThrottleEvents == 0,
           !CloudMediaTypeSniffer.isPublicGoogleDriveStream(state.originalURL),
           !CloudMediaTypeSniffer.isPublicGoogleDriveStream(state.canonicalResolvedURL),
           !CloudMediaTypeSniffer.isLocalNetworkHost(state.canonicalResolvedURL),
           state.turboFetch == nil,
           let activePrimary = state.primaryFetch,
           !activePrimary.isContinuousStream,
           let totalLen = state.contentLength,
           totalLen > 16 * 1_048_576,
           let flowStart = state.lane0FlowStartedAt,
           now.timeIntervalSince(flowStart) >= 1.0,
           state.lane0EMA > 10_000,
           state.lane0EMA < Self.turboActivationThresholdBPS {
            let cachedAhead = max(0, state.contiguousCachedEnd(from: anchorCursor) - anchorCursor)
            let nextBlockStart = state.contiguousCoveredOrScheduledEnd(from: activePrimary.expectedEndByte)
            if cachedAhead < lowWater && nextBlockStart < totalLen && (nextBlockStart - anchorCursor) < highWater {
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
                    if state.soloLane0EMA <= 0 {
                        state.soloLane0EMA = state.lane0EMA
                    }
                    state.turboStartedAt = now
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

        // 1) 3-state MP4/MOV `moov` locator (never prematurely locks out when `.needMoreBytes`!)
        switch MP4MoovLocator.locate(in: headBytes, totalLength: totalLen) {
        case .faststartFound:
            state.didScheduleIndexPrefetch = true
            return
        case .needMoreBytes:
            // Retry once more head bytes (up to 64 KB) arrive!
            if headBytes.count >= 65_536 {
                state.didScheduleIndexPrefetch = true
            }
            return
        case .tailAt(let moovOffset):
            state.didScheduleIndexPrefetch = true
            let remaining = totalLen - moovOffset
            let prefetchSpan = min(remaining, 12 * 1_048_576) // Handles large 4K/2h multi-track `moov` atoms up to 12 MB!
            if prefetchSpan > 0 {
                state.pinnedTailIndexRange = moovOffset..<(moovOffset + prefetchSpan)
                if state.diskExtentMap.contiguousEnd(from: moovOffset) < moovOffset + prefetchSpan,
                   let t = startStrideFetchLocked(
                        state: state,
                        lane: .metadata,
                        startByte: moovOffset,
                        spanBytes: prefetchSpan,
                        retryCount: 0,
                        didRecoverDrive: false,
                        isContainerIndexPrefetch: true
                   ) {
                    tasksToResume.append(t)
                }
            }
            return
        case .notMP4:
            break
        }

        // 2) Matroska MKV / WebM (`1A 45 DF A3`): parse exact EBML `SeekHead` `Cues` offset first, fallback to final 2 MB!
        let normalized = headBytes.startIndex == 0 ? headBytes : Data(headBytes)
        if normalized.count >= 4,
           normalized[0] == 0x1A, normalized[1] == 0x45, normalized[2] == 0xDF, normalized[3] == 0xA3 {
            state.didScheduleIndexPrefetch = true
            if let cuesOffset = MKVSeekHeadLocator.locateCuesOffset(in: normalized, totalLength: totalLen) {
                let cuesSpan = min(totalLen - cuesOffset, 2 * 1_048_576)
                if cuesSpan > 0 {
                    state.pinnedTailIndexRange = cuesOffset..<(cuesOffset + cuesSpan)
                    if state.diskExtentMap.contiguousEnd(from: cuesOffset) < cuesOffset + cuesSpan,
                       let t = startStrideFetchLocked(
                            state: state,
                            lane: .metadata,
                            startByte: cuesOffset,
                            spanBytes: cuesSpan,
                            retryCount: 0,
                            didRecoverDrive: false,
                            isContainerIndexPrefetch: true
                       ) {
                        tasksToResume.append(t)
                    }
                    return
                }
            }
            let tailLen = min(totalLen, 2 * 1_048_576)
            let tailStart = max(Int64(0), totalLen - tailLen)
            if tailStart > 65_536 {
                state.pinnedTailIndexRange = tailStart..<totalLen
                if state.diskExtentMap.contiguousEnd(from: tailStart) < totalLen,
                   let t = startStrideFetchLocked(
                        state: state,
                        lane: .metadata,
                        startByte: tailStart,
                        spanBytes: totalLen - tailStart,
                        retryCount: 0,
                        didRecoverDrive: false,
                        isContainerIndexPrefetch: true
                   ) {
                    tasksToResume.append(t)
                }
            }
            return
        }

        state.didScheduleIndexPrefetch = true
    }

    private func startStrideFetchLocked(
        state: StreamState,
        lane: LaneKind,
        startByte: Int64,
        spanBytes: Int64,
        retryCount: Int,
        didRecoverDrive: Bool,
        isContainerIndexPrefetch: Bool = false
    ) -> URLSessionDataTask? {
        guard spanBytes > 0 else { return nil }
        let hot = state.activeHotCDN()
        let targetURL = hot ?? state.canonicalResolvedURL
        let usedHot = (hot != nil)
        let isPublicDrive = CloudMediaTypeSniffer.isPublicGoogleDriveStream(targetURL)
        let useContinuous = (lane == .primary) && isPublicDrive

        let expectedEnd: Int64
        if useContinuous {
            if let totalLen = state.contentLength, totalLen > 0 {
                if startByte >= totalLen { return nil }
                expectedEnd = totalLen
            } else {
                expectedEnd = Int64.max
            }
        } else {
            let rawEnd = Self.saturatingAdd(startByte, spanBytes)
            if let totalLen = state.contentLength, totalLen > 0 {
                if startByte >= totalLen { return nil }
                expectedEnd = min(rawEnd, totalLen)
            } else {
                expectedEnd = rawEnd
            }
        }
        guard expectedEnd > startByte else { return nil }

        var req = URLRequest(url: targetURL)
        req.httpMethod = "GET"
        req.timeoutInterval = useContinuous ? 60 : 24
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if useContinuous {
            req.setValue("bytes=\(startByte)-", forHTTPHeaderField: "Range")
        } else {
            req.setValue("bytes=\(startByte)-\(expectedEnd - 1)", forHTTPHeaderField: "Range")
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
        fetch.isContinuousStream = useContinuous
        fetch.isContainerIndexPrefetch = isContainerIndexPrefetch
        let sessionTag: Int
        let targetSession: URLSession
        if isPublicDrive && state.useSignedInSession && GoogleDriveAuthSession.shared.hasSignedInSession {
            sessionTag = 3
            targetSession = signedInDriveSession
        } else if isPublicDrive {
            sessionTag = 2
            targetSession = publicDriveSession
        } else if lane == .turbo {
            sessionTag = 1
            targetSession = turboSessionLocked()
        } else {
            sessionTag = 0
            targetSession = primarySession
        }
        let task = targetSession.dataTask(with: req)
        switch lane {
        case .primary: task.priority = URLSessionTask.highPriority
        case .metadata: task.priority = 0.85
        case .turbo: task.priority = URLSessionTask.defaultPriority
        }
        fetch.task = task
        fetch.taskID = task.taskIdentifier
        fetch.sessionTag = sessionTag

        switch lane {
        case .primary: state.primaryFetch = fetch
        case .turbo: state.turboFetch = fetch
        case .metadata: state.metadataFetches.append(fetch)
        }
        fetchesByKey[fetchLookupKey(sessionTag: fetch.sessionTag, taskID: fetch.taskID)] = fetch
        if useContinuous {
            schedulePreHeadersWatchdog(streamKey: state.canonicalKey, fetchID: fid, fetch: fetch)
        }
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
                if !reader.isContentInfoOnly && !isMetadataOrTailReader(reader, state: state) {
                    state.lastActiveReaderCursor = reader.cursor
                    maybeResumeSuspendedContinuousPrimaryLocked(
                        state: state,
                        anchorCursor: reader.cursor,
                        tasksToResume: &tasksToResume
                    )
                }
                if reader.pullPaced { reader.pendingPullBytes = 0 }
                let onData = reader.onData
                workItems.append((reader.dispatchQueue, { onData(data) }))
            } else if data == nil || data?.isEmpty == true {
                // Fix L10: Prune corrupted/evicted extent so reader falls back cleanly to network instead of spinning forever!
                state.diskExtentMap.removeExtent(covering: job.expectedCursor)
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
                // 1) Decide target slot & handle safe epoch rotation (new file + Darwin.unlink, NEVER O_TRUNC an open FD!)
                var targetSlot: Int = 0
                var targetFD: RefCountedFD? = nil
                var writeOffset: Int64 = 0
                var needsNewEpoch: Int? = nil

                self.lock.lock()
                if let st = self.streams[job.streamKey], st.diskOpened {
                    let hdrEnd = st.diskSlotPhysicalEnds[0] ?? 0
                    if job.preferHeaderSlot,
                       let hdrFD = st.diskSlotFDs[0],
                       hdrEnd + Int64(job.data.count) <= CloudStreamDiskStore.headerSlotMaxBytes {
                        targetSlot = 0
                        targetFD = hdrFD
                        writeOffset = hdrEnd
                    } else {
                        let ep = max(1, st.diskActiveEpoch)
                        let epEnd = st.diskSlotPhysicalEnds[ep] ?? 0
                        if let epFD = st.diskSlotFDs[ep],
                           epEnd + Int64(job.data.count) <= CloudStreamDiskStore.epochSlotMaxBytes {
                            targetSlot = ep
                            targetFD = epFD
                            writeOffset = epEnd
                        } else {
                            // Rotate to next epoch slot (`ep + 1`), keeping `ep` alive and retiring `<= ep - 1`
                            needsNewEpoch = ep + 1
                        }
                    }
                }
                self.lock.unlock()

                if let nextEp = needsNewEpoch {
                    guard let opened = CloudStreamDiskStore.shared.openSlotSync(canonicalKey: job.streamKey, slot: nextEp) else {
                        continue
                    }
                    var slotsToUnlink: [Int] = []
                    self.lock.lock()
                    if let st = self.streams[job.streamKey] {
                        st.diskActiveEpoch = nextEp
                        st.diskSlotFDs[nextEp] = opened.fd
                        st.diskSlotPhysicalEnds[nextEp] = opened.physicalEnd
                        // Retire any epoch strictly older than `nextEp - 1` (keeps 64–128 MB rolling window around playhead!)
                        let obsolete = st.diskSlotFDs.keys.filter { $0 > 0 && $0 < nextEp - 1 }
                        for oldSlot in obsolete {
                            st.diskSlotFDs.removeValue(forKey: oldSlot)
                            st.diskSlotPhysicalEnds.removeValue(forKey: oldSlot)
                            st.diskExtentMap.removeExtents(inSlot: oldSlot)
                            slotsToUnlink.append(oldSlot)
                        }
                        targetSlot = nextEp
                        targetFD = opened.fd
                        writeOffset = opened.physicalEnd
                    }
                    self.lock.unlock()
                    for oldSlot in slotsToUnlink {
                        CloudStreamDiskStore.shared.unlinkSlotSync(canonicalKey: job.streamKey, slot: oldSlot)
                    }
                }

                guard let fd = targetFD else { continue }
                let written = CloudStreamDiskStore.shared.pwriteAll(fd: fd, data: job.data, at: writeOffset)
                guard written == job.data.count else { continue }

                var indexSnapshot: (len: Int64?, type: CloudMediaTypeSniffer.DetectedType?, activeEpoch: Int, extents: [CloudDiskExtent])?
                self.lock.lock()
                if let st = self.streams[job.streamKey] {
                    st.diskSlotPhysicalEnds[targetSlot] = writeOffset + Int64(written)
                    let ex = CloudDiskExtent(
                        logicalStart: job.logicalStart,
                        logicalEnd: job.logicalStart + Int64(written),
                        physicalOffset: writeOffset,
                        slot: targetSlot
                    )
                    st.diskExtentMap.insert(ex)
                    st.bytesWrittenSinceIndexFlush += written
                    let now = Date()
                    if job.flushIndex
                        || st.bytesWrittenSinceIndexFlush >= (4 * 1_048_576)
                        || (st.bytesWrittenSinceIndexFlush > 0 && now.timeIntervalSince(st.lastIndexPersistAt) >= 3.0) {
                        st.bytesWrittenSinceIndexFlush = 0
                        st.lastIndexPersistAt = now
                        indexSnapshot = (st.contentLength, st.detectedType, st.diskActiveEpoch, st.diskExtentMap.extents)
                    }
                }
                self.lock.unlock()

                if let snap = indexSnapshot {
                    CloudStreamDiskStore.shared.persistIndex(
                        canonicalKey: job.streamKey,
                        contentLength: snap.len,
                        detectedType: snap.type,
                        activeEpoch: snap.activeEpoch,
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

    // MARK: - SessionDelegateAdapter Callbacks

    private func handleDidReceiveResponse(
        sessionTag: Int,
        dataTask: URLSessionDataTask,
        response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        guard let http = response as? HTTPURLResponse else {
            completionHandler(.allow)
            return
        }

        if sessionTag == 3 {
            GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
        }
        let status = http.statusCode
        let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
        let disp = http.value(forHTTPHeaderField: "Content-Disposition")
        var totalLen = CloudStreamResourceLoader.parseTotalContentLength(from: http)
        if totalLen == nil, status == 200, http.expectedContentLength > 0 {
            totalLen = http.expectedContentLength
        }
        let isHTML = ctype.contains("text/html") || ctype.contains("application/xhtml+xml")
        let key = fetchLookupKey(sessionTag: sessionTag, taskID: dataTask.taskIdentifier)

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

        fetch.headersWatchdogWork?.cancel()
        fetch.headersWatchdogWork = nil

        if fetch.cancelledExplicitly {
            shouldCancelTask = true
        } else {
            fetch.responseStatus = status
            fetch.responseContentType = ctype
            fetch.responseContentDisposition = disp
            fetch.responseURL = http.url
            fetch.httpResponse = http
            fetch.isHTML = isHTML

            if !isHTML && (200..<300).contains(status) {
                fetch.headersConfirmed = true
                state.hasConfirmedHeaders = true
                state.driveRecoveryAttempts = 0
                if let totalLen, totalLen > 0 {
                    state.contentLength = totalLen
                    fetch.expectedEndByte = min(fetch.expectedEndByte, totalLen)
                }
                if let finalURL = http.url, !finalURL.absoluteString.isEmpty {
                    if CloudMediaTypeSniffer.isEphemeralRedirectURL(finalURL) {
                        state.hotCDNURL = finalURL
                        state.hotCDNExpiresAt = CloudMediaTypeSniffer.parseHotCDNExpiry(for: finalURL, defaultTTL: Self.hotCDNTTL)
                    } else if finalURL != state.originalURL {
                        state.canonicalResolvedURL = finalURL
                    }
                }
                if status == 200 && fetch.startByte > 0 {
                    fetch.skipLeadingBytes = fetch.startByte
                    fetch.serverIgnoredRange = true
                } else if status == 200 && fetch.startByte == 0 {
                    if let totalLen, totalLen > fetch.expectedEndByte && !fetch.isContinuousStream {
                        fetch.serverIgnoredRange = true
                    } else if totalLen == nil {
                        // Fix L6: HTTP 200 without Content-Length — stream dynamically with suspend/resume backpressure!
                        fetch.isUnknownLengthStream = true
                    }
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

    private func handleDidReceiveData(sessionTag: Int, dataTask: URLSessionDataTask, data: Data) {
        guard !data.isEmpty else { return }
        let key = fetchLookupKey(sessionTag: sessionTag, taskID: dataTask.taskIdentifier)

        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []
        var diskWrites: [DiskWriteJob] = []
        var shouldCancelThisTask = false
        var shouldSuspendThisTask = false
        var primeReady: (cont: CheckedContinuation<BoundedPrefixFetcher.Result?, Never>, result: BoundedPrefixFetcher.Result)? = nil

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

        // Fix L6: For HTTP 200 unknown-length streams, dynamically grow expectedEndByte instead of discarding bytes at 4 MB!
        if fetch.isUnknownLengthStream && Self.saturatingAdd(fetch.writtenEnd, Int64(usable.count)) > fetch.expectedEndByte {
            fetch.expectedEndByte = Self.saturatingAdd(Self.saturatingAdd(fetch.writtenEnd, Int64(usable.count)), 4 * 1_048_576)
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
            state.driveRecoveryAttempts = 0
            let chunkLogicalStart = fetch.writtenEnd
            fetch.writtenEnd += Int64(accepted.count)
            fetch.liveBuffer.append(accepted)
            fetch.pendingDiskData.append(accepted)

            // Update Lane 0 / Lane 1 throughput EMA every 350ms + 2s Turbo auto-standdown when ISP is the bottleneck!
            if fetch.lane == .primary || fetch.lane == .turbo {
                fetch.bytesSinceThroughputMark += Int64(accepted.count)
                let now = Date()
                let dt = now.timeIntervalSince(fetch.throughputMarkAt)
                if dt >= 0.35 {
                    let instantBPS = Double(fetch.bytesSinceThroughputMark) / dt
                    if fetch.lane == .primary {
                        state.lane0EMA = (state.lane0EMA <= 0) ? instantBPS : (state.lane0EMA * 0.65 + instantBPS * 0.35)
                    } else {
                        state.lane1EMA = (state.lane1EMA <= 0) ? instantBPS : (state.lane1EMA * 0.65 + instantBPS * 0.35)
                        if let tStart = state.turboStartedAt,
                           now.timeIntervalSince(tStart) >= 2.0,
                           state.soloLane0EMA > 10_000,
                           (state.lane0EMA + state.lane1EMA) < (state.soloLane0EMA * 1.2) {
                            state.turboDisabledForStream = true
                        }
                    }
                    fetch.bytesSinceThroughputMark = 0
                    fetch.throughputMarkAt = now
                }
            }

            // Keep hot RAM ring fed in 256 KB batches
            if fetch.liveBuffer.count >= 262_144 {
                state.storeRAMSlice(logicalStart: fetch.liveBufferStart, data: fetch.liveBuffer)
                fetch.liveBufferStart = fetch.writtenEnd
                fetch.liveBuffer.removeAll(keepingCapacity: true)
            }

            // Batch disk writes at 192 KB granularity onto serial diskWriteQueue (once disk store opened)
            if fetch.pendingDiskData.count >= 196_608, state.diskOpened, !state.diskSlotFDs.isEmpty {
                let preferHdr = shouldPreferHeaderSlot(state: state, logicalStart: fetch.pendingDiskStart)
                diskWrites.append(DiskWriteJob(
                    streamKey: state.canonicalKey,
                    logicalStart: fetch.pendingDiskStart,
                    data: fetch.pendingDiskData,
                    preferHeaderSlot: preferHdr,
                    flushIndex: false
                ))
                fetch.pendingDiskStart = fetch.writtenEnd
                fetch.pendingDiskData.removeAll(keepingCapacity: true)
            }

            // Capture leading head bytes (up to 64 KB) for magic-byte sniffing & parallel MP4 `moov` / MKV `Cues` prefetch!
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

            // Direct Stride Promotion wakeup: return headers + first 16 KB to caller immediately while keeping this exact QUIC stream running!
            if fetch.isPromotedPlayFetch,
               let cont = fetch.primeContinuation,
               let http = fetch.httpResponse,
               fetch.writtenEnd >= Int64(fetch.primeMinBytes) {
                fetch.primeContinuation = nil
                let prefixCopy = Data((state.headPrefixData ?? accepted).prefix(fetch.primeMinBytes))
                primeReady = (cont, BoundedPrefixFetcher.Result(data: prefixCopy, response: http))
            }

            // TCP flow-control backpressure for continuous Google Drive & unknown-length HTTP 200 streams when ahead > highWater.
            // Normal audio tracks (`<= 25 MB`) finish completely into NVMe on 1 GET (immune to Lock Screen dead-socket hangs + 0ms replay/EQ!).
            if (fetch.isUnknownLengthStream || fetch.isContinuousStream) && !fetch.isTaskSuspended {
                state.consecutiveStallReopens = 0
                let allowSmallAudioFinish = shouldAllowFullSmallAudioFinish(state)
                let anchor = primaryAnchorCursorLocked(state: state, fetch: fetch)
                let isLowPower = ProcessInfo.processInfo.isLowPowerModeEnabled
                let highW: Int64 = (state.profile == .audio)
                    ? Self.audioHighWater
                    : (isLowPower ? Self.videoLowPowerHighWater : Self.videoHighWater)
                if !allowSmallAudioFinish && (state.demandPaused || (fetch.writtenEnd - anchor) > highW) {
                    flushFetchBuffersLocked(fetch: fetch, state: state, flushIndex: true, diskWrites: &diskWrites)
                    fetch.isTaskSuspended = true
                    fetch.suspendedAt = Date()
                    fetch.livenessWatchdogWork?.cancel()
                    fetch.livenessWatchdogWork = nil
                    shouldSuspendThisTask = true
                } else if fetch.lane == .primary {
                    // Arm gated 5.0s active stall watchdog while flowing so dead mid-stream sockets recover automatically!
                    scheduleLivenessWatchdogLocked(streamKey: state.canonicalKey, fetch: fetch, delaySeconds: 5.0, requireWaitingReader: true)
                }
            }
        }

        // If server ignored Range (HTTP 200 full-file dump with known length) and we filled this bounded stride, cancel cleanly!
        if fetch.serverIgnoredRange && !fetch.isUnknownLengthStream && !fetch.isContinuousStream && fetch.writtenEnd >= fetch.expectedEndByte {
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

        if let pr = primeReady {
            pr.cont.resume(returning: pr.result)
        }
        if shouldCancelThisTask {
            dataTask.cancel()
        } else if shouldSuspendThisTask {
            dataTask.suspend()
        }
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
        if !fetch.pendingDiskData.isEmpty, state.diskOpened, !state.diskSlotFDs.isEmpty {
            let preferHdr = shouldPreferHeaderSlot(state: state, logicalStart: fetch.pendingDiskStart)
            diskWrites.append(DiskWriteJob(
                streamKey: state.canonicalKey,
                logicalStart: fetch.pendingDiskStart,
                data: fetch.pendingDiskData,
                preferHeaderSlot: preferHdr,
                flushIndex: flushIndex
            ))
            fetch.pendingDiskStart = fetch.writtenEnd
            fetch.pendingDiskData.removeAll(keepingCapacity: false)
        }
    }

    private func handleDidComplete(sessionTag: Int, task: URLSessionTask, error: Error?) {
        let key = fetchLookupKey(sessionTag: sessionTag, taskID: task.taskIdentifier)
        var workItems: [(DispatchQueue, () -> Void)] = []
        var tasksToResume: [URLSessionDataTask] = []
        var tasksToCancel: [URLSessionDataTask] = []
        var diskReads: [DiskReadJob] = []
        var diskWrites: [DiskWriteJob] = []
        var triggerDriveRecovery: (streamKey: String, origURL: URL, html: String, status: Int, filenameHint: String?, badgeHint: String?)? = nil
        var delayedRetry: (streamKey: String, lane: LaneKind, startByte: Int64, spanBytes: Int64, retryCount: Int, didRecover: Bool)? = nil
        var primeCompletion: (cont: CheckedContinuation<BoundedPrefixFetcher.Result?, Never>, result: BoundedPrefixFetcher.Result?)? = nil

        lock.lock()
        guard let fetch = fetchesByKey[key],
              let state = streams[fetch.streamKey] else {
            lock.unlock()
            return
        }
        fetch.headersWatchdogWork?.cancel()
        fetch.headersWatchdogWork = nil
        fetch.livenessWatchdogWork?.cancel()
        fetch.livenessWatchdogWork = nil
        detachFetchLocked(fetch, from: state)

        // If this was a Direct Stride Promotion fetch whose caller is still awaiting headers/HTML/small-file EOF, resolve it NOW!
        if let cont = fetch.primeContinuation {
            fetch.primeContinuation = nil
            if let http = fetch.httpResponse {
                let bodyData: Data
                if fetch.isHTML || fetch.responseStatus >= 400 {
                    bodyData = fetch.htmlBuffer
                } else {
                    bodyData = state.headPrefixData ?? fetch.liveBuffer
                }
                if !bodyData.isEmpty || error == nil || fetch.cancelledForHTMLCap {
                    primeCompletion = (cont, BoundedPrefixFetcher.Result(data: bodyData, response: http))
                } else {
                    primeCompletion = (cont, nil)
                }
            } else {
                primeCompletion = (cont, nil)
            }
        }

        if fetch.cancelledExplicitly {
            lock.unlock()
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
            return
        }

        // Flush any already-received valid bytes to RAM & disk even if upstream truncated/dropped mid-stride!
        if !fetch.isHTML && fetch.responseStatus >= 200 && fetch.responseStatus < 300 {
            flushFetchBuffersLocked(fetch: fetch, state: state, flushIndex: true, diskWrites: &diskWrites)
        }

        // If a Direct Stride Promotion fetch returned HTML/error (e.g. Drive virus-scan form on hop 1), let the caller handle it cleanly!
        if primeCompletion != nil && (fetch.isHTML || fetch.responseStatus >= 400 || error != nil) {
            lock.unlock()
            enqueueDiskWrites(diskWrites)
            primeCompletion?.cont.resume(returning: primeCompletion?.result)
            return
        }

        let status = fetch.responseStatus
        let isHTML = fetch.isHTML
        let htmlText = String(data: fetch.htmlBuffer, encoding: .utf8) ?? ""
        let isOAuthGoogleAPI = (state.canonicalResolvedURL.host ?? "").lowercased() == "www.googleapis.com"
        let isGoogleDriveStream = DrivePublicResolver.isGoogleDriveDownloadURL(state.originalURL)
            || (state.originalURL.host?.lowercased().contains("googleusercontent.com") ?? false)

        // 0) Continuous Google Drive stream idle-timeout or server clean-EOF after delivering bytes (e.g. paused >60s):
        // Detach cleanly without failing readers and without eager-opening a new Drive GET until playback drains below lowWater!
        let nsErr = error as NSError?
        let isIdleOrServerDrop: Bool = {
            if error == nil { return true }
            guard nsErr?.domain == NSURLErrorDomain, let code = nsErr?.code else { return false }
            return code == NSURLErrorTimedOut
                || code == NSURLErrorNetworkConnectionLost
                || code == NSURLErrorCannotParseResponse
        }()
        if fetch.isContinuousStream
            && !isHTML
            && (200..<300).contains(status)
            && isIdleOrServerDrop
            && (fetch.isTaskSuspended || fetch.writtenEnd > fetch.startByte) {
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
            if state.contentLength == nil && error == nil && fetch.isUnknownLengthStream && fetch.writtenEnd > fetch.startByte {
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
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
            enqueueDiskWrites(diskWrites)
            for t in tasksToCancel { t.cancel() }
            for t in tasksToResume { t.resume() }
            dispatchDiskReads(diskReads)
            return
        }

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
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
            enqueueDiskWrites(diskWrites)
            for t in tasksToResume { t.resume() }
            return
        }

        // 2) Public Google Drive returned HTML confirm page or 401/403/410/429 -> bounded deduplicated Drive recovery (max 2 attempts, Drive hosts only!)
        if isGoogleDriveStream && !isOAuthGoogleAPI && (isHTML || status == 401 || status == 403 || status == 410 || status == 429) && !fetch.didRecoverDrive && state.driveRecoveryAttempts < 2 {
            state.driveRecoveryAttempts += 1
            if status == 429 {
                state.had429Error = true
                state.recentThrottleEvents += 1
                state.turboDisabledForStream = true
            }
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
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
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
            guard !fetch.isUnknownLengthStream && !fetch.isContinuousStream else { return false }
            guard fetch.writtenEnd < fetch.expectedEndByte else { return false }
            if let totalLen = state.contentLength, fetch.writtenEnd >= totalLen { return false }
            return state.contentLength != nil && fetch.writtenEnd > fetch.startByte
        }()
        let isTransientFailure = (status >= 500 || status == 429 || (error != nil && !isCancelledErr && !fetch.cancelledForHTMLCap) || isTruncatedEarly)
        if status == 429 {
            state.had429Error = true
            state.recentThrottleEvents += 1
        } else if status >= 500 {
            state.recentThrottleEvents += 1
            state.last5xxAt = Date()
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
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
            enqueueDiskWrites(diskWrites)
            if let retry = delayedRetry {
                let delayMs = isTruncatedEarly ? 80 : (retry.retryCount == 1 ? 250 : 700)
                DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + .milliseconds(delayMs)) { [weak self] in
                    self?.executeDelayedStrideRetry(retry)
                }
            }
            return
        }

        // 4) Hard HTTP >= 400, unrecovered HTML page (Fix L5!), or unrecoverable transport error -> record structured error & fail waiting readers!
        if isHTML || status >= 400 || (error != nil && !fetch.cancelledForHTMLCap) {
            let err: Error
            if status == 401 && isOAuthGoogleAPI {
                let msg = "OAuth Access Token Google Drive đã hết hạn (60 phút). Hãy cập nhật token để xem tiếp."
                state.lastTerminalError = TerminalErrorRecord(httpStatus: 401, message: msg, recordedAt: Date())
                err = NSError(domain: "app.meine.cloudstream", code: 401, userInfo: [NSLocalizedDescriptionKey: msg, "httpStatus": 401])
            } else if isHTML || status >= 400 {
                let effStatus = status >= 400 ? status : 403
                let msg = CloudStreamResourceLoader.diagnosticErrorMessage(status: effStatus, html: htmlText)
                state.lastTerminalError = TerminalErrorRecord(httpStatus: effStatus, message: msg, recordedAt: Date())
                err = NSError(domain: "app.meine.cloudstream", code: effStatus, userInfo: [NSLocalizedDescriptionKey: msg, "httpStatus": effStatus])
            } else {
                let transportErr = error ?? NSError(domain: "app.meine.cloudstream", code: -1)
                let nsErr = transportErr as NSError
                let isCancelledErr = (nsErr.domain == NSURLErrorDomain && nsErr.code == NSURLErrorCancelled)
                if fetch.lane != .turbo && !isCancelledErr {
                    let hasFreshHTTPError: Bool = {
                        guard let prev = state.lastTerminalError else { return false }
                        let isAuthOrQuota = [401, 403, 429].contains(prev.httpStatus)
                        return isAuthOrQuota && Date().timeIntervalSince(prev.recordedAt) < 120
                    }()
                    if !hasFreshHTTPError {
                        state.lastTerminalError = TerminalErrorRecord(
                            httpStatus: nsErr.code <= 0 ? nsErr.code : -1,
                            message: nsErr.localizedDescription,
                            recordedAt: Date()
                        )
                    }
                }
                err = transportErr
            }
            if fetch.lane != .turbo {
                failBlockedReadersLocked(state: state, fetch: fetch, error: err, callbacks: &workItems)
            }
            dispatchCallbacksLocked(workItems)
            lock.unlock()
            if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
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
        // Infer total file length cleanly when unknown-length HTTP 200 reached true EOF (not explicitly cancelled)
        if state.contentLength == nil && error == nil && fetch.writtenEnd > fetch.startByte {
            if fetch.isUnknownLengthStream || fetch.writtenEnd < fetch.expectedEndByte {
                state.contentLength = fetch.writtenEnd
            }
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

        if let pc = primeCompletion { pc.cont.resume(returning: pc.result) }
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

        let wasSignedIn: Bool = lock.withLock {
            streams[rec.streamKey]?.useSignedInSession ?? false
        }
        let canFallbackToSignedIn = !wasSignedIn && GoogleDriveAuthSession.shared.hasSignedInSession

        let isQuotaHTML = DrivePublicResolver.isQuotaExceededHTML(rec.html)
        let isLoginHTML = lowerHTML.contains("accounts.google.com") || lowerHTML.contains("servicelogin")

        if isQuotaHTML && !wasSignedIn, let fid {
            GoogleDriveAuthSession.shared.markAnonymousQuotaHit(fileID: fid)
        }

        if confirmedFromHTML == nil && !canFallbackToSignedIn {
            if isQuotaHTML {
                let msg = DrivePublicResolver.classifyError(
                    statusCode: 429,
                    html: rec.html,
                    finalHost: orig.host ?? "",
                    isOAuth: false,
                    usedSignedInSession: wasSignedIn
                ) ?? "Tệp Google Drive đã vượt giới hạn lượt tải ẩn danh 24 giờ của Google. Hãy Đăng nhập Google hoặc Mở trình phát Drive để xem ngay."
                finishDriveRecoveryWithError(streamKey: rec.streamKey, code: 429, message: msg)
                return
            }
            if isLoginHTML {
                let msg = DrivePublicResolver.classifyError(
                    statusCode: 403,
                    html: rec.html,
                    finalHost: "accounts.google.com",
                    isOAuth: false,
                    usedSignedInSession: wasSignedIn
                ) ?? "Tệp Google Drive yêu cầu quyền truy cập. Hãy Đăng nhập Google hoặc bật 'Bất kỳ ai có đường liên kết đều có thể xem'."
                finishDriveRecoveryWithError(streamKey: rec.streamKey, code: 403, message: msg)
                return
            }
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            if !wasSignedIn && (rec.status == 401 || rec.status == 403 || rec.status == 410 || rec.status == 429) {
                self.resetPublicDriveCookies()
            }
            var previousResolvedURL: URL? = nil
            self.lock.lock()
            if canFallbackToSignedIn {
                self.streams[rec.streamKey]?.useSignedInSession = true
            }
            previousResolvedURL = self.streams[rec.streamKey]?.canonicalResolvedURL
            self.lock.unlock()

            await DrivePublicResolver.invalidateCachedDirectURL(for: orig.absoluteString)
            if let prev = previousResolvedURL {
                await DrivePublicResolver.invalidateCachedDirectURL(for: prev.absoluteString)
            }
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
                    badgeHint: rec.badgeHint,
                    alternateFromURL: (!canFallbackToSignedIn && (rec.status == 429 || rec.status == 401 || rec.status == 403)) ? (previousResolvedURL ?? orig) : nil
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

            let signedInAfterResolve = await DrivePublicResolver.shouldUseSignedInSession(for: retryURL)
            var workItems: [(DispatchQueue, () -> Void)] = []
            var tasksToResume: [URLSessionDataTask] = []
            var tasksToCancel: [URLSessionDataTask] = []
            var diskReads: [DiskReadJob] = []

            self.lock.lock()
            if let state = self.streams[rec.streamKey] {
                if signedInAfterResolve || canFallbackToSignedIn {
                    state.useSignedInSession = true
                }
                if !CloudMediaTypeSniffer.isEphemeralRedirectURL(retryURL) {
                    state.canonicalResolvedURL = retryURL
                }
                state.lastTerminalError = nil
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

    func cancelActiveTransfers(preservingURL: URL? = nil) {
        let preserveKey = preservingURL.map { CloudMediaChunkBuffer.canonicalKey(for: $0) }
        stateLock.lock()
        activeTokens.removeAll()
        var dropped: [QueuedColdProbe] = []
        if let preserveKey {
            let kept = inFlightDriveProbes[preserveKey]
            for (k, probes) in inFlightDriveProbes where k != preserveKey {
                dropped.append(contentsOf: probes)
            }
            inFlightDriveProbes.removeAll()
            if let kept { inFlightDriveProbes[preserveKey] = kept }
        } else {
            dropped = inFlightDriveProbes.values.flatMap { $0 }
            inFlightDriveProbes.removeAll()
        }
        stateLock.unlock()

        // Cancel all readers with NSURLErrorCancelled so pending AVAssetResourceLoadingRequests finish cleanly!
        CloudMediaChunkBuffer.shared.cancelAllReadersAndPrefetches(preservingStreamKey: preserveKey)

        if !dropped.isEmpty {
            let err = NSError(domain: NSURLErrorDomain, code: NSURLErrorCancelled)
            loaderQueue.async {
                for q in dropped where !q.requestBox.value.isFinished {
                    q.requestBox.value.finishLoading(with: err)
                }
            }
        }
    }

    func setDemandPaused(for url: URL, paused: Bool) {
        let target = Self.decodeOriginalURL(from: url) ?? url
        CloudMediaChunkBuffer.shared.setDemandPaused(for: target, paused: paused)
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
        if CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url) { return false }
        let hdrs = CloudHTTPAuthRegistry.shared.headers(for: url)
        if DrivePublicResolver.isGoogleDriveDownloadURL(url) || CloudMediaTypeSniffer.isCloudHost(url) {
            if hdrs.isEmpty && isAirPlayOutputActive() {
                return false
            }
            return true
        }
        return LocalMediaHeaderProxy.needsRelay(for: url, headers: hdrs, includeReferer: true)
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
                    badgeHint: descriptor.badgeHint,
                    playIntent: true,
                    profile: descriptor.profile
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
                        if #available(iOS 16.0, *) {
                            infoReq.isEntireLengthAvailableOnDemand = true
                        }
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
        if DrivePublicResolver.isQuotaExceededHTML(html) || status == 429 {
            return "Vượt giới hạn tải (HTTP \(status))."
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
