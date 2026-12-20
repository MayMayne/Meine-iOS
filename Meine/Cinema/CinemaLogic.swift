import Compression
import CoreGraphics
import Foundation

enum CinemaAspectMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fit
    case smartCrop
    case fill
    case stretch
    case ratio4x3
    case ratio5x4
    case ratio16x9
    case ratio16x10
    case ratio18x9
    case ratio21x9
    case ratio239x1

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let raw = (try? container.decode(String.self)) ?? ""
        if let exact = CinemaAspectMode(rawValue: raw) {
            self = exact
            return
        }
        switch raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines) {
        case "4:3", "4x3":
            self = .ratio4x3
        case "5:4", "5x4":
            self = .ratio5x4
        case "16:9", "16x9":
            self = .ratio16x9
        case "16:10", "16x10":
            self = .ratio16x10
        case "18:9", "18x9", "2:1":
            self = .ratio18x9
        case "21:9", "21x9":
            self = .ratio21x9
        case "2.39:1", "239:100", "239x1", "cinemascope":
            self = .ratio239x1
        case "stretch", "fillstretch":
            self = .stretch
        case "smartcrop", "smart_crop":
            self = .smartCrop
        case "fill", "crop":
            self = .fill
        default:
            self = .fit
        }
    }

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .fit: return "aspectratio"
        case .smartCrop: return "viewfinder"
        case .fill: return "rectangle.arrowtriangle.2.outward"
        case .stretch: return "arrow.up.left.and.arrow.down.right"
        case .ratio4x3: return "tv"
        case .ratio5x4: return "rectangle"
        case .ratio16x9: return "play.rectangle"
        case .ratio16x10: return "macwindow"
        case .ratio18x9: return "rectangle.split.2x1"
        case .ratio21x9: return "pano"
        case .ratio239x1: return "film"
        }
    }

    var title: String {
        switch self {
        case .fit: return "Vừa màn hình"
        case .smartCrop: return "Cắt thông minh"
        case .fill: return "Cắt để lấp đầy"
        case .stretch: return "Kéo dãn để lấp đầy"
        case .ratio4x3: return "4:3"
        case .ratio5x4: return "5:4"
        case .ratio16x9: return "16:9"
        case .ratio16x10: return "16:10"
        case .ratio18x9: return "18:9"
        case .ratio21x9: return "21:9"
        case .ratio239x1: return "2.39:1"
        }
    }

    var explicitAspectRatio: CGFloat? {
        switch self {
        case .fit, .smartCrop, .fill, .stretch:
            return nil
        case .ratio4x3:
            return 4.0 / 3.0
        case .ratio5x4:
            return 5.0 / 4.0
        case .ratio16x9:
            return 16.0 / 9.0
        case .ratio16x10:
            return 16.0 / 10.0
        case .ratio18x9:
            return 18.0 / 9.0
        case .ratio21x9:
            return 21.0 / 9.0
        case .ratio239x1:
            return 2.39
        }
    }

    var isStretch: Bool {
        self == .stretch
    }

    /// Canonical ratio token for VLCKit `videoAspectRatio` (e.g. `"16:9"`, `"239:100"`), or `nil` for dynamic fit modes.
    var vlcAspectRatioString: String? {
        switch self {
        case .fit, .smartCrop, .fill, .stretch:
            return nil
        case .ratio4x3: return "4:3"
        case .ratio5x4: return "5:4"
        case .ratio16x9: return "16:9"
        case .ratio16x10: return "16:10"
        case .ratio18x9: return "18:9"
        case .ratio21x9: return "21:9"
        case .ratio239x1: return "239:100"
        }
    }
}

enum CinemaEngineMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case videoToolbox
    case ffmpegVLC

    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .videoToolbox: return "Mặc định"
        case .ffmpegVLC: return "Mở rộng"
        }
    }
}

enum CinemaFormatSupport {
    static let extendedVideoExtensions: Set<String> = [
        "mkv", "avi", "flv", "f4v", "wmv", "asf", "webm", "ts", "m2ts", "mts",
        "rmvb", "rm", "3gp", "3g2", "ogv", "mpg", "mpeg", "mpe", "vob",
        "divx", "xvid", "mpd", "iso", "mxf", "wtv", "nut"
    ]

    static func normalizedFormatToken(badge: String?, url: URL?) -> String {
        if let url {
            let ext = url.pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if !ext.isEmpty && ext != "download" && ext != "uc" && ext != "php" && ext != "html" {
                return ext
            }
        }
        if let badge {
            let parts = badge
                .lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let known: Set<String> = [
                "mp4", "m4v", "mov", "m3u8", "mkv", "avi", "flv", "f4v", "wmv",
                "asf", "webm", "ts", "m2ts", "mts", "mpg", "mpeg", "3gp", "ogv", "vob", "mpd"
            ]
            for token in parts where known.contains(token) {
                return token
            }
        }
        return ""
    }

    static let extendedStreamSchemes: Set<String> = [
        "rtmp", "rtmps", "rtsp", "rtsps", "udp", "rtp", "mms", "mmsh", "srt"
    ]

    static func requiresExtendedDecoder(_ url: URL?, badge: String? = nil, contentType: String? = nil) -> Bool {
        if let scheme = url?.scheme?.lowercased(), extendedStreamSchemes.contains(scheme) {
            return true
        }
        if let rawCT = contentType?.split(separator: ";").first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased(),
           !rawCT.isEmpty,
           rawCT != "application/octet-stream",
           !rawCT.contains("text/html") {
            let extendedMIMEs: Set<String> = [
                "video/x-matroska", "application/x-matroska", "video/webm",
                "video/x-msvideo", "video/avi", "video/x-flv", "video/x-ms-wmv",
                "video/mp2t", "video/mpeg", "video/ogg", "video/3gpp"
            ]
            if extendedMIMEs.contains(rawCT) || rawCT.contains("matroska") {
                return true
            }
        }
        let token = normalizedFormatToken(badge: badge, url: url)
        if !token.isEmpty {
            return extendedVideoExtensions.contains(token)
        }
        if let mime = mimeType(forBadge: badge, url: url, contentType: contentType) {
            return mime != "video/mp4"
                && mime != "video/quicktime"
                && mime != "application/vnd.apple.mpegurl"
        }
        return false
    }

    static func mimeType(forBadge badge: String?, url: URL?, contentType: String? = nil) -> String? {
        let token = normalizedFormatToken(badge: badge, url: url)
        switch token {
        case "mp4", "m4v": return "video/mp4"
        case "mov": return "video/quicktime"
        case "m3u8": return "application/vnd.apple.mpegurl"
        case "mkv": return "video/x-matroska"
        case "webm": return "video/webm"
        case "avi": return "video/x-msvideo"
        case "ts", "m2ts", "mts": return "video/MP2T"
        case "flv", "f4v": return "video/x-flv"
        case "wmv", "asf": return "video/x-ms-wmv"
        case "mpg", "mpeg", "mpe": return "video/mpeg"
        case "3gp": return "video/3gpp"
        case "ogv": return "video/ogg"
        default:
            if let ct = contentType?.split(separator: ";").first?
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .lowercased(),
               !ct.isEmpty,
               ct != "application/octet-stream",
               !ct.contains("text/html"),
               (ct.hasPrefix("video/") || ct.contains("mpegurl") || ct.contains("matroska")) {
                return ct == "video/x-m4v" ? "video/mp4" : ct
            }
            return nil
        }
    }
}

enum AspectFitCalculator {
    static func fittedRect(video: CGSize, container: CGSize) -> CGRect {
        guard video.width > 0, video.height > 0, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let scale = min(container.width / video.width, container.height / video.height)
        let size = CGSize(width: video.width * scale, height: video.height * scale)
        let origin = CGPoint(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2
        )
        return CGRect(origin: origin, size: size)
    }

    /// Gently expands letterboxed/pillarboxed video up to 1.18x (smart black-bar removal)
    /// without distorting face aspect ratio or excessively clipping actors.
    static func smartCropRect(video: CGSize, container: CGSize) -> CGRect {
        let fit = fittedRect(video: video, container: container)
        guard fit.width > 0, fit.height > 0 else { return CGRect(origin: .zero, size: container) }
        let fillScale = max(container.width / video.width, container.height / video.height)
        let fitScale = min(container.width / video.width, container.height / video.height)
        let smartScale = min(fillScale, fitScale * 1.18)
        let size = CGSize(width: video.width * smartScale, height: video.height * smartScale)
        let origin = CGPoint(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2
        )
        return CGRect(origin: origin, size: size)
    }

    /// Computes a centered rectangle with an explicit display aspect ratio (`width / height`) fitted inside `container`.
    static func forcedAspectRect(ratio: CGFloat, container: CGSize) -> CGRect {
        guard ratio > 0, ratio.isFinite, container.width > 0, container.height > 0 else {
            return CGRect(origin: .zero, size: container)
        }
        let containerRatio = container.width / container.height
        let size: CGSize
        if containerRatio > ratio {
            size = CGSize(width: container.height * ratio, height: container.height)
        } else {
            size = CGSize(width: container.width, height: container.width / ratio)
        }
        let origin = CGPoint(
            x: (container.width - size.width) / 2,
            y: (container.height - size.height) / 2
        )
        return CGRect(origin: origin, size: size)
    }
}

struct SubtitleCue: Identifiable, Hashable, Sendable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
}

enum CinemaSubtitleDecompressor {
    private static let subtitleExtensions: Set<String> = ["srt", "ass", "ssa", "vtt", "webvtt", "sub", "ttml", "dfxp", "smi", "sami", "json", "sbv", "lrc"]

    /// Transparently decompresses RFC 1952 `.gz` (`0x1F 0x8B`) or single/multi-entry `.zip` (`0x50 0x4B 0x03 0x04`) subtitle archives in-memory.
    static func decompressIfNeeded(_ data: Data) -> Data {
        guard data.count >= 4 else { return data }
        let b0 = data[data.startIndex]
        let b1 = data[data.index(data.startIndex, offsetBy: 1)]
        let b2 = data[data.index(data.startIndex, offsetBy: 2)]
        let b3 = data[data.index(data.startIndex, offsetBy: 3)]

        if b0 == 0x1F && b1 == 0x8B {
            if let inflated = gunzip(data), !inflated.isEmpty {
                return inflated
            }
        } else if b0 == 0x50 && b1 == 0x4B && b2 == 0x03 && b3 == 0x04 {
            if let extracted = extractFirstSubtitleFromZIP(data), !extracted.isEmpty {
                return extracted
            }
        }
        return data
    }

    private static func gunzip(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 18, bytes[0] == 0x1F, bytes[1] == 0x8B, bytes[2] == 0x08 else {
            return nil
        }
        let flags = bytes[3]
        var offset = 10
        if (flags & 0x04) != 0 {
            guard offset + 2 <= bytes.count else { return nil }
            let xlen = Int(bytes[offset]) | (Int(bytes[offset + 1]) << 8)
            offset += 2 + xlen
        }
        if (flags & 0x08) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flags & 0x10) != 0 {
            while offset < bytes.count && bytes[offset] != 0 { offset += 1 }
            offset += 1
        }
        if (flags & 0x02) != 0 {
            offset += 2
        }
        let payloadEnd = bytes.count - 8
        guard offset < payloadEnd else { return nil }
        let isize = Int(bytes[bytes.count - 4])
            | (Int(bytes[bytes.count - 3]) << 8)
            | (Int(bytes[bytes.count - 2]) << 16)
            | (Int(bytes[bytes.count - 1]) << 24)
        let hinted = (isize > 0 && isize <= 16 * 1024 * 1024) ? isize : max(bytes.count * 4, 16_384)
        let rawDeflate = data.subdata(in: offset..<payloadEnd)
        return inflateRawDeflate(rawDeflate, expectedSize: hinted)
    }

    private static func extractFirstSubtitleFromZIP(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        let count = bytes.count
        guard count >= 30 else { return nil }

        func u16(_ idx: Int) -> Int {
            Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8)
        }
        func u32(_ idx: Int) -> Int {
            Int(bytes[idx]) | (Int(bytes[idx + 1]) << 8) | (Int(bytes[idx + 2]) << 16) | (Int(bytes[idx + 3]) << 24)
        }

        // Prefer Central Directory at tail so streaming ZIPs with bit-3 data descriptors resolve exact compressedSize!
        let minEOCD = max(0, count - 65_557)
        var eocdPos: Int? = nil
        var scan = count - 22
        while scan >= minEOCD {
            if bytes[scan] == 0x50 && bytes[scan + 1] == 0x4B && bytes[scan + 2] == 0x05 && bytes[scan + 3] == 0x06 {
                eocdPos = scan
                break
            }
            scan -= 1
        }

        if let eocd = eocdPos, eocd + 20 <= count {
            let entryCount = u16(eocd + 10)
            var cdPos = u32(eocd + 16)
            var fallbackCandidate: (method: Int, comp: Int, uncomp: Int, localOffset: Int)? = nil
            for _ in 0..<entryCount {
                guard cdPos + 46 <= count,
                      bytes[cdPos] == 0x50, bytes[cdPos + 1] == 0x4B,
                      bytes[cdPos + 2] == 0x01, bytes[cdPos + 3] == 0x02 else { break }
                let method = u16(cdPos + 10)
                let compSize = u32(cdPos + 20)
                let uncompSize = u32(cdPos + 24)
                let nameLen = u16(cdPos + 28)
                let extraLen = u16(cdPos + 30)
                let commentLen = u16(cdPos + 32)
                let localOff = u32(cdPos + 42)
                let nameEnd = cdPos + 46 + nameLen
                guard nameEnd <= count else { break }
                let name = String(bytes: bytes[(cdPos + 46)..<nameEnd], encoding: .utf8)
                    ?? String(bytes: bytes[(cdPos + 46)..<nameEnd], encoding: .isoLatin1)
                    ?? ""
                cdPos = nameEnd + extraLen + commentLen
                if name.hasSuffix("/") || name.contains("__MACOSX") || (name as NSString).lastPathComponent.hasPrefix("._") {
                    continue
                }
                guard compSize > 0, (method == 0 || method == 8) else { continue }
                let ext = (name as NSString).pathExtension.lowercased()
                if subtitleExtensions.contains(ext) {
                    if let out = readLocalZIPEntry(bytes: bytes, data: data, localOffset: localOff, method: method, compSize: compSize, uncompSize: uncompSize) {
                        return out
                    }
                } else if fallbackCandidate == nil {
                    fallbackCandidate = (method, compSize, uncompSize, localOff)
                }
            }
            if let fb = fallbackCandidate {
                return readLocalZIPEntry(bytes: bytes, data: data, localOffset: fb.localOffset, method: fb.method, compSize: fb.comp, uncompSize: fb.uncomp)
            }
        }

        // Direct local header fallback if EOCD is absent
        if bytes[0] == 0x50 && bytes[1] == 0x4B && bytes[2] == 0x03 && bytes[3] == 0x04 {
            let method = u16(8)
            let compSize = u32(18)
            let uncompSize = u32(22)
            if compSize > 0 {
                return readLocalZIPEntry(bytes: bytes, data: data, localOffset: 0, method: method, compSize: compSize, uncompSize: uncompSize)
            }
        }
        return nil
    }

    private static func readLocalZIPEntry(
        bytes: [UInt8],
        data: Data,
        localOffset: Int,
        method: Int,
        compSize: Int,
        uncompSize: Int
    ) -> Data? {
        guard localOffset >= 0, localOffset + 30 <= bytes.count,
              bytes[localOffset] == 0x50, bytes[localOffset + 1] == 0x4B,
              bytes[localOffset + 2] == 0x03, bytes[localOffset + 3] == 0x04 else { return nil }
        let nameLen = Int(bytes[localOffset + 26]) | (Int(bytes[localOffset + 27]) << 8)
        let extraLen = Int(bytes[localOffset + 28]) | (Int(bytes[localOffset + 29]) << 8)
        let dataStart = localOffset + 30 + nameLen + extraLen
        let dataEnd = dataStart + compSize
        guard dataStart >= 0, dataEnd <= data.count else { return nil }
        let slice = data.subdata(in: dataStart..<dataEnd)
        if method == 0 { return slice }
        if method == 8 { return inflateRawDeflate(slice, expectedSize: max(uncompSize, compSize * 4)) }
        return nil
    }

    private static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) -> Data? {
        guard !compressed.isEmpty else { return Data() }
        var capacity = min(max(expectedSize + 128, 16_384), 16 * 1024 * 1024)
        for _ in 0..<5 {
            var output = Data(count: capacity)
            let decodedCount: Int = compressed.withUnsafeBytes { srcPtr in
                guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return output.withUnsafeMutableBytes { dstPtr in
                    guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(
                        dstBase,
                        capacity,
                        srcBase,
                        compressed.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decodedCount > 0 && decodedCount < capacity {
                output.count = decodedCount
                return output
            }
            if decodedCount == capacity && capacity < 32 * 1024 * 1024 {
                capacity *= 2
                continue
            }
            if decodedCount > 0 {
                output.count = decodedCount
                return output
            }
            break
        }
        return nil
    }
}

enum MicroDVDFPSOption: String, Codable, CaseIterable, Identifiable, Sendable {
    case auto
    case fps23976
    case fps24
    case fps25
    case fps2997
    case fps30
    case fps50
    case fps5994
    case fps60

    var id: String { rawValue }

    var fpsValue: Double? {
        switch self {
        case .auto: return nil
        case .fps23976: return 23.976
        case .fps24: return 24.0
        case .fps25: return 25.0
        case .fps2997: return 29.97
        case .fps30: return 30.0
        case .fps50: return 50.0
        case .fps5994: return 59.94
        case .fps60: return 60.0
        }
    }

    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .fps23976: return "23.976 fps"
        case .fps24: return "24 fps"
        case .fps25: return "25 fps"
        case .fps2997: return "29.97 fps"
        case .fps30: return "30 fps"
        case .fps50: return "50 fps"
        case .fps5994: return "59.94 fps"
        case .fps60: return "60 fps"
        }
    }
}

enum SubtitleParser {
    static func parse(_ raw: String, microDVDFPS: MicroDVDFPSOption = .auto) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let trimmedStart = normalized.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmedStart.hasPrefix("{") || trimmedStart.hasPrefix("[") {
            let jsonCues = parseJSON(trimmedStart)
            if !jsonCues.isEmpty { return jsonCues }
        }

        if normalized.range(of: "[Events]", options: .caseInsensitive) != nil
            || normalized.range(of: "Dialogue:", options: .caseInsensitive) != nil {
            let ass = parseASS(normalized)
            if !ass.isEmpty { return ass }
        }
        if normalized.range(of: "<tt", options: .caseInsensitive) != nil
            || normalized.range(of: "begin=\"", options: .caseInsensitive) != nil {
            let ttml = parseTTML(normalized)
            if !ttml.isEmpty { return ttml }
        }
        if normalized.range(of: "<SYNC", options: .caseInsensitive) != nil {
            let smi = parseSAMI(normalized)
            if !smi.isEmpty { return smi }
        }

        let srt = parseSRTAndVTT(normalized)
        if !srt.isEmpty { return srt }

        let sbv = parseSBV(normalized)
        if !sbv.isEmpty { return sbv }

        let micro = parseMicroDVD(normalized, fps: microDVDFPS.fpsValue)
        if !micro.isEmpty { return micro }

        return parseLRCFallback(normalized)
    }

    /// Parses JSON subtitle formats: Bilibili/Vax `{"body":[{"from":..,"to":..,"content":..}]}`,
    /// YouTube `json3` `{"events":[{"tStartMs":..,"dDurationMs":..,"segs":[{"utf8":..}]}]}`,
    /// and cue arrays `[{"start":..,"end":..,"text":..}]`.
    private static func parseJSON(_ rawJSON: String) -> [SubtitleCue] {
        guard let data = rawJSON.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) else {
            return []
        }

        func numericSeconds(_ val: Any?, isMilliseconds: Bool = false) -> Double? {
            let rawNum: Double?
            if let d = val as? Double {
                rawNum = d
            } else if let i = val as? Int {
                rawNum = Double(i)
            } else if let n = val as? NSNumber {
                rawNum = n.doubleValue
            } else if let s = val as? String {
                if let d = Double(s.trimmingCharacters(in: .whitespacesAndNewlines)) {
                    rawNum = d
                } else {
                    return stamp(s)
                }
            } else {
                rawNum = nil
            }
            guard let v = rawNum, v.isFinite else { return nil }
            return isMilliseconds ? (v / 1000.0) : v
        }

        var cues: [SubtitleCue] = []

        if let dict = obj as? [String: Any],
           let events = dict["events"] as? [[String: Any]] {
            for ev in events {
                guard let start = numericSeconds(ev["tStartMs"], isMilliseconds: true) else { continue }
                let dur = numericSeconds(ev["dDurationMs"], isMilliseconds: true) ?? 2.5
                let end = start + max(0.25, dur)
                var textParts: [String] = []
                if let segs = ev["segs"] as? [[String: Any]] {
                    for seg in segs {
                        if let u = seg["utf8"] as? String {
                            textParts.append(u)
                        }
                    }
                } else if let direct = ev["text"] as? String {
                    textParts.append(direct)
                }
                let joined = decodeSubtitleEntities(stripTags(textParts.joined()))
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                guard !joined.isEmpty else { continue }
                cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: joined))
            }
            if !cues.isEmpty {
                return cues.sorted { $0.start < $1.start }
            }
        }

        let rows: [[String: Any]]
        if let arr = obj as? [[String: Any]] {
            rows = arr
        } else if let dict = obj as? [String: Any] {
            if let body = dict["body"] as? [[String: Any]] {
                rows = body
            } else if let list = dict["cues"] as? [[String: Any]] {
                rows = list
            } else if let list = dict["data"] as? [[String: Any]] {
                rows = list
            } else if let list = dict["subtitles"] as? [[String: Any]] {
                rows = list
            } else {
                rows = []
            }
        } else {
            rows = []
        }

        for row in rows {
            var startOpt = numericSeconds(row["from"])
            if startOpt == nil { startOpt = numericSeconds(row["start"]) }
            if startOpt == nil { startOpt = numericSeconds(row["startTime"]) }
            if startOpt == nil { startOpt = numericSeconds(row["tStartMs"], isMilliseconds: true) }
            guard let start = startOpt else { continue }

            var endOpt = numericSeconds(row["to"])
            if endOpt == nil { endOpt = numericSeconds(row["end"]) }
            if endOpt == nil { endOpt = numericSeconds(row["endTime"]) }
            if endOpt == nil, let dur = numericSeconds(row["duration"]) {
                endOpt = start + max(0.25, dur)
            }
            if endOpt == nil, let durMs = numericSeconds(row["dDurationMs"], isMilliseconds: true) {
                endOpt = start + max(0.25, durMs)
            }
            let rawEnd = endOpt ?? (start + 2.5)
            guard rawEnd >= start else { continue }
            let end = rawEnd > start ? rawEnd : (start + 0.8)

            var rawText: String? = row["content"] as? String
            if rawText == nil { rawText = row["text"] as? String }
            if rawText == nil { rawText = row["utf8"] as? String }
            if rawText == nil { rawText = row["line"] as? String }
            guard let textVal = rawText else { continue }

            let brNormalized = textVal.replacingOccurrences(
                of: #"<br\s*/?>"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
            let cleaned = decodeSubtitleEntities(stripTags(brNormalized))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: cleaned))
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func parseCueTimingLine(_ line: String) -> (start: Double, end: Double)? {
        guard line.contains("-->") else { return nil }
        let parts = line.components(separatedBy: "-->")
        guard parts.count >= 2,
              let start = stamp(parts[0]),
              let rawEnd = stamp(parts[1]),
              rawEnd >= start else {
            return nil
        }
        let end = rawEnd > start ? rawEnd : (start + 0.8)
        return (start, end)
    }

    private static func isPureDigits(_ s: String) -> Bool {
        !s.isEmpty && s.allSatisfy { $0 >= "0" && $0 <= "9" }
    }

    /// Anchor-based SRT / WebVTT parser centered on `-->` timestamp lines.
    /// Tolerates whitespace-filled blank lines (`"   \n"`), malformed SRTs missing blank lines between cues,
    /// skips `STYLE` / `NOTE` / `REGION` metadata blocks, and decodes HTML entities cleanly.
    private static func parseSRTAndVTT(_ normalized: String) -> [SubtitleCue] {
        let rawLines = normalized
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map(String.init)
        let trimmedLines = rawLines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        let lineCount = trimmedLines.count

        var cues: [SubtitleCue] = []
        var idx = 0

        while idx < lineCount {
            let trimmed = trimmedLines[idx]
            if trimmed.isEmpty {
                idx += 1
                continue
            }

            let upper = trimmed.uppercased()
            if upper == "WEBVTT" || upper.hasPrefix("WEBVTT ") || upper.hasPrefix("WEBVTT\t")
                || upper.hasPrefix("X-TIMESTAMP-MAP") || upper.hasPrefix("KIND:") || upper.hasPrefix("LANGUAGE:") {
                idx += 1
                continue
            }

            // Skip WebVTT STYLE / NOTE / REGION metadata blocks until the next blank line (or next cue timing anchor)
            let isMetadataBlock = (upper == "STYLE" || upper.hasPrefix("STYLE ") || upper.hasPrefix("STYLE\t")
                || upper == "NOTE" || upper.hasPrefix("NOTE ") || upper.hasPrefix("NOTE\t")
                || upper == "REGION" || upper.hasPrefix("REGION ") || upper.hasPrefix("REGION\t"))
            if isMetadataBlock && !trimmed.contains("-->") {
                idx += 1
                while idx < lineCount && !trimmedLines[idx].isEmpty {
                    if parseCueTimingLine(trimmedLines[idx]) != nil { break }
                    if isPureDigits(trimmedLines[idx]) && (idx + 1 < lineCount) && parseCueTimingLine(trimmedLines[idx + 1]) != nil {
                        break
                    }
                    idx += 1
                }
                continue
            }

            guard let timing = parseCueTimingLine(trimmed) else {
                idx += 1
                continue
            }

            idx += 1
            var bodyLines: [String] = []
            while idx < lineCount {
                let candidate = trimmedLines[idx]
                if candidate.isEmpty {
                    idx += 1
                    break
                }
                // Next cue starts immediately without a blank line (`-->` line directly)
                if parseCueTimingLine(candidate) != nil {
                    break
                }
                // Malformed SRT missing blank line where an integer cue index precedes the next `-->` line
                if isPureDigits(candidate) && (idx + 1 < lineCount) && parseCueTimingLine(trimmedLines[idx + 1]) != nil {
                    idx += 1
                    break
                }
                bodyLines.append(candidate)
                idx += 1
            }

            guard !bodyLines.isEmpty else { continue }
            let joined = bodyLines.joined(separator: "\n")
                .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
            let cleaned = decodeSubtitleEntities(stripTags(joined))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: timing.start, end: timing.end, text: cleaned))
        }
        return cues
    }

    /// Parses YouTube `.sbv` blocks (`0:00:01.000,0:00:04.200\nDialogue`).
    private static func parseSBV(_ normalized: String) -> [SubtitleCue] {
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        for block in blocks {
            let lines = block.split(separator: "\n").map { String($0).trimmingCharacters(in: .whitespaces) }
            guard lines.count >= 2 else { continue }
            let parts = lines[0].split(separator: ",").map(String.init)
            guard parts.count == 2,
                  let start = stamp(parts[0]),
                  let end = stamp(parts[1]),
                  end > start else { continue }
            let body = decodeSubtitleEntities(stripTags(lines.dropFirst().joined(separator: "\n")))
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: body))
        }
        return cues
    }

    /// Parses TTML / DFXP timed-text XML (`<p begin="..." end="...">...</p>` in any attribute order or quote style).
    private static func parseTTML(_ normalized: String) -> [SubtitleCue] {
        let pPattern = #"<p\b([^>]*)>([\s\S]*?)</p>"#
        guard let pRegex = try? NSRegularExpression(pattern: pPattern, options: [.caseInsensitive]),
              let beginRegex = try? NSRegularExpression(pattern: #"\bbegin\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]),
              let endRegex = try? NSRegularExpression(pattern: #"\bend\s*=\s*["']([^"']+)["']"#, options: [.caseInsensitive]) else {
            return []
        }
        let ns = normalized as NSString
        var cues: [SubtitleCue] = []
        pRegex.enumerateMatches(in: normalized, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges >= 3 else { return }
            let attrs = ns.substring(with: m.range(at: 1))
            let attrsNS = attrs as NSString
            let attrsRange = NSRange(location: 0, length: attrsNS.length)
            guard let bMatch = beginRegex.firstMatch(in: attrs, range: attrsRange),
                  let eMatch = endRegex.firstMatch(in: attrs, range: attrsRange) else { return }
            let bStr = attrsNS.substring(with: bMatch.range(at: 1))
            let eStr = attrsNS.substring(with: eMatch.range(at: 1))
            let rawBody = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            guard let start = ttmlTime(bStr), let end = ttmlTime(eStr), end > start else { return }
            let clean = decodeSubtitleEntities(stripTags(rawBody)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { return }
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: clean))
        }
        return cues.sorted { $0.start < $1.start }
    }

    private static func ttmlTime(_ raw: String) -> Double? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if trimmed.hasSuffix("ms"), let v = Double(trimmed.dropLast(2)) { return v / 1000.0 }
        if trimmed.hasSuffix("s"), let v = Double(trimmed.dropLast(1)) { return v }
        if trimmed.hasSuffix("m"), let v = Double(trimmed.dropLast(1)) { return v * 60.0 }
        return stamp(trimmed)
    }

    /// Parses SAMI (`.smi`/`.sami`) captions (`<SYNC Start=1200><P ...>Text`).
    private static func parseSAMI(_ normalized: String) -> [SubtitleCue] {
        let pattern = #"<SYNC\s+Start\s*=\s*(\d+)[^>]*>([\s\S]*?)(?=<SYNC\s+Start=|</BODY>|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return [] }
        let ns = normalized as NSString
        var timed: [(Double, String)] = []
        regex.enumerateMatches(in: normalized, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges >= 3,
                  let ms = Double(ns.substring(with: m.range(at: 1))) else { return }
            let rawText = ns.substring(with: m.range(at: 2))
                .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: "&nbsp;", with: " ", options: .caseInsensitive)
            let clean = decodeSubtitleEntities(stripTags(rawText)).trimmingCharacters(in: .whitespacesAndNewlines)
            timed.append((ms / 1000.0, clean))
        }
        var cues: [SubtitleCue] = []
        for i in 0..<timed.count {
            let (start, text) = timed[i]
            guard !text.isEmpty else { continue }
            let nextStart = (i + 1 < timed.count) ? timed[i + 1].0 : (start + 4.0)
            let end = max(start + 0.5, min(nextStart, start + 10.0))
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: text))
        }
        return cues
    }

    private static func decodeSubtitleEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return EditorialMetadataSanitizer.decodeHTMLEntities(text)
    }

    /// Parses MicroDVD `.sub` frame-based subtitles (`{startFrame}{endFrame}Line 1|Line 2`).
    /// Auto-detects leading `{1}{1}25.000` / `{0}{0}23.976` FPS header lines when `fps` is `nil` (fallback 23.976 fps),
    /// or overrides frame rate when an explicit `fps` value is supplied.
    static func parseMicroDVD(_ raw: String, fps: Double? = nil) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        let pattern = #"^\s*\{(\d+)\}\{(\d+)\}(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = normalized as NSString
        var rows: [(f1: Double, f2: Double, payload: String)] = []
        regex.enumerateMatches(in: normalized, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges >= 4,
                  let f1 = Double(ns.substring(with: m.range(at: 1))),
                  let f2 = Double(ns.substring(with: m.range(at: 2))) else { return }
            rows.append((f1, f2, ns.substring(with: m.range(at: 3))))
        }
        guard !rows.isEmpty else { return [] }

        var detectedFPS: Double? = nil
        var headerRowIndices: Set<Int> = []
        for (idx, row) in rows.enumerated() {
            // MicroDVD FPS metadata headers typically appear on line 0 as `{1}{1}25.000`, `{0}{0}23.976`, or `{0}{1}25.000`.
            let isCandidateHeaderRange = (row.f1 == row.f2) || (idx == 0 && row.f1 <= 1 && row.f2 <= 1)
            if isCandidateHeaderRange {
                let candidateToken = row.payload
                    .replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .replacingOccurrences(of: ",", with: ".")
                if let parsedFPS = Double(candidateToken),
                   parsedFPS.isFinite,
                   (5.0...240.0).contains(parsedFPS) {
                    if detectedFPS == nil {
                        detectedFPS = parsedFPS
                    }
                    headerRowIndices.insert(idx)
                    continue
                }
            }
            if idx >= 2 { break }
        }

        let effectiveFPS: Double = {
            if let explicit = fps, explicit.isFinite, explicit > 0 {
                return explicit
            }
            if let detected = detectedFPS, detected.isFinite, detected > 0 {
                return detected
            }
            return 23.976
        }()

        var cues: [SubtitleCue] = []
        cues.reserveCapacity(rows.count)
        for (idx, row) in rows.enumerated() {
            guard !headerRowIndices.contains(idx), row.f2 > row.f1 else { continue }
            let text = row.payload
                .replacingOccurrences(of: "|", with: "\n")
                .replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }
            cues.append(
                SubtitleCue(
                    id: cues.count,
                    start: row.f1 / effectiveFPS,
                    end: row.f2 / effectiveFPS,
                    text: decodeSubtitleEntities(text)
                )
            )
        }
        return cues
    }

    /// Fallback for `.lrc` files loaded as video subtitles.
    private static func parseLRCFallback(_ normalized: String) -> [SubtitleCue] {
        let pattern = #"^\[(\d{1,2}):(\d{2}(?:[.,]\d{1,3})?)\]\s*(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = normalized as NSString
        var rows: [(Double, String)] = []
        regex.enumerateMatches(in: normalized, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges >= 4,
                  let mins = Double(ns.substring(with: m.range(at: 1))),
                  let secs = Double(ns.substring(with: m.range(at: 2)).replacingOccurrences(of: ",", with: ".")) else { return }
            let text = ns.substring(with: m.range(at: 3)).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            rows.append((mins * 60.0 + secs, decodeSubtitleEntities(text)))
        }
        rows.sort { $0.0 < $1.0 }
        var cues: [SubtitleCue] = []
        for i in 0..<rows.count {
            let start = rows[i].0
            let next = (i + 1 < rows.count) ? rows[i + 1].0 : (start + 4.0)
            cues.append(SubtitleCue(id: i, start: start, end: max(start + 0.5, min(next, start + 8.0)), text: rows[i].1))
        }
        return cues
    }

    private static let assVectorDrawingRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{[^}]*\\p[1-9]\d*[^}]*\}[\s\S]*?(?:\{[^}]*\\p0[^}]*\}|$)"#
    )

    /// Parses SubStation Alpha (`.ass` / `.ssa`) with dynamic `[Events]` `Format:` column ordering,
    /// ignoring `Comment:` rows and stripping `\p1..\p0` vector drawing commands before `{...}` override tags.
    private static func parseASS(_ normalized: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        let hasExplicitEventsHeader = normalized.range(of: "[Events]", options: .caseInsensitive) != nil
        var inEventsSection = !hasExplicitEventsHeader
        var startCol = 1
        var endCol = 2
        var textCol = 9
        var totalCols = 10

        for rawLine in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }

            if line.hasPrefix("[") && line.hasSuffix("]") {
                inEventsSection = (line.caseInsensitiveCompare("[Events]") == .orderedSame)
                continue
            }
            guard inEventsSection else { continue }

            let lower = line.lowercased()
            if lower.hasPrefix("comment:") || line.hasPrefix(";") {
                continue
            }
            if lower.hasPrefix("format:") {
                let spec = String(line.dropFirst("format:".count))
                let cols = spec.split(separator: ",").map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                }
                if let sIdx = cols.firstIndex(of: "start"),
                   let eIdx = cols.firstIndex(of: "end"),
                   let tIdx = cols.firstIndex(of: "text"),
                   cols.count >= 3 {
                    startCol = sIdx
                    endCol = eIdx
                    textCol = tIdx
                    totalCols = cols.count
                }
                continue
            }
            guard lower.hasPrefix("dialogue:") else { continue }

            let payload = String(line.dropFirst("dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let maxSplits = max(1, totalCols - 1)
            let fields = payload.split(separator: ",", maxSplits: maxSplits, omittingEmptySubsequences: false).map(String.init)
            guard startCol < fields.count, endCol < fields.count, textCol < fields.count else { continue }
            guard let start = stamp(fields[startCol]),
                  let rawEnd = stamp(fields[endCol]),
                  rawEnd > start else { continue }

            var text = fields[textCol]
            if text.contains("\\p"), let rx = assVectorDrawingRegex {
                let ns = text as NSString
                text = rx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
            }
            text = text.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\N", with: "\n")
            text = text.replacingOccurrences(of: "\\n", with: "\n")
            text = text.replacingOccurrences(of: "\\h", with: " ")
            let cleaned = decodeSubtitleEntities(text).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start, end: rawEnd, text: cleaned))
        }
        return cues.sorted { $0.start < $1.start }
    }

    static func stamp(_ raw: String) -> Double? {
        var token = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if let space = token.firstIndex(where: { $0 == " " || $0 == "\t" }) {
            token = String(token[..<space])
        }
        guard !token.isEmpty else { return nil }
        var fraction = 0.0
        if let mark = token.firstIndex(where: { $0 == "," || $0 == "." }) {
            let rawDigits = String(token[token.index(after: mark)...].prefix(3))
            let digitsOnly = String(rawDigits.prefix(while: { $0 >= "0" && $0 <= "9" }))
            if !digitsOnly.isEmpty {
                let padded = digitsOnly.padding(toLength: 3, withPad: "0", startingAt: 0)
                if let ms = Double(padded) { fraction = ms / 1000.0 }
            }
            token = String(token[..<mark])
        }
        let pieces = token.split(separator: ":").compactMap { Double($0) }
        let seconds: Double
        switch pieces.count {
        case 3: seconds = pieces[0] * 3600 + pieces[1] * 60 + pieces[2]
        case 2: seconds = pieces[0] * 60 + pieces[1]
        case 1: seconds = pieces[0]
        default: return nil
        }
        guard seconds.isFinite else { return nil }
        return seconds + fraction
    }

    private static func stripTags(_ text: String) -> String {
        text.replacingOccurrences(of: "<[^>]+>", with: "", options: .regularExpression)
    }
}

enum SubtitleSerializer {
    /// Formats a timestamp in seconds into standard SubRip (`HH:MM:SS,mmm`) notation.
    static func formatSRTTimestamp(_ seconds: Double) -> String {
        let clamped = seconds.isFinite ? max(0.0, seconds) : 0.0
        let totalMillis = Int((clamped * 1000.0).rounded())
        let ms = totalMillis % 1000
        let totalSeconds = totalMillis / 1000
        let sec = totalSeconds % 60
        let totalMinutes = totalSeconds / 60
        let min = totalMinutes % 60
        let hours = totalMinutes / 60
        return String(format: "%02d:%02d:%02d,%03d", hours, min, sec, ms)
    }

    static func toSRT(_ cues: [SubtitleCue]) -> String {
        let sorted = cues
            .filter { !$0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            .sorted { lhs, rhs in
                if lhs.start == rhs.start { return lhs.end < rhs.end }
                return lhs.start < rhs.start
            }
        var blocks: [String] = []
        blocks.reserveCapacity(sorted.count)
        for (idx, cue) in sorted.enumerated() {
            let start = cue.start.isFinite ? max(0.0, cue.start) : 0.0
            let rawEnd = cue.end.isFinite ? max(0.0, cue.end) : (start + 2.0)
            let end = rawEnd > start ? rawEnd : (start + 0.5)
            let body = cue.text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !body.isEmpty else { continue }
            blocks.append("\(idx + 1)\n\(formatSRTTimestamp(start)) --> \(formatSRTTimestamp(end))\n\(body)")
        }
        return blocks.isEmpty ? "" : (blocks.joined(separator: "\n\n") + "\n")
    }

    static func writeSRT(_ cues: [SubtitleCue], to url: URL) throws {
        let parent = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: parent, withIntermediateDirectories: true)
        let srt = toSRT(cues)
        guard let data = srt.data(using: .utf8) else {
            throw NSError(
                domain: "MeineSubtitleSerializer",
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Không thể mã hóa nội dung phụ đề UTF-8."]
            )
        }
        try data.write(to: url, options: .atomic)
    }
}

struct OpenSubtitleHit: Identifiable, Hashable, Sendable {
    var id: String
    var fileName: String
    var language: String
    var downloadURL: URL?
}

/// Searches public OpenSubtitles metadata (SubDL / OpenSubtitles REST mirror) for Vietnamese subtitles.
enum OpenSubtitlesService {
    static func search(query: String, language: String = "vie") async -> [OpenSubtitleHit] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              let encoded = trimmed.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed),
              let url = URL(string: "https://rest.opensubtitles.org/search/query-\(encoded)/sublanguageid-\(language)") else {
            return []
        }
        var req = URLRequest(url: url)
        req.timeoutInterval = 12
        req.setValue("MeineiOS v2.0", forHTTPHeaderField: "User-Agent")
        guard let (data, response) = try? await MeineNetwork.apiSession.data(for: req),
              (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0),
              let json = try? JSONDecoder().decode(JSONValue.self, from: data),
              case .array(let rows) = json else {
            return []
        }
        return rows.prefix(15).compactMap { row -> OpenSubtitleHit? in
            guard let id = row["IDSubtitleFile"]?.string,
                  let name = row["SubFileName"]?.string else { return nil }
            let lang = row["LanguageName"]?.string ?? "Tiếng Việt"
            let dl = row["SubDownloadLink"]?.string.flatMap(URL.init(string:))
            return OpenSubtitleHit(id: id, fileName: name, language: lang, downloadURL: dl)
        }
    }

    static func downloadSubtitle(_ hit: OpenSubtitleHit, fallbackReferer: String? = nil) async -> String? {
        guard let url = hit.downloadURL else { return nil }
        let customHeaders = CloudHTTPAuthRegistry.shared.headers(for: url)
        var req = URLRequest(url: url)
        req.timeoutInterval = 15
        for (k, v) in customHeaders {
            req.setValue(v, forHTTPHeaderField: k)
        }
        if req.value(forHTTPHeaderField: "User-Agent") == nil {
            let isOpenSubHost = (url.host ?? "").lowercased().contains("opensubtitles.org")
            let ua = isOpenSubHost
                ? "MeineiOS v2.0"
                : "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"
            req.setValue(ua, forHTTPHeaderField: "User-Agent")
        }
        if req.value(forHTTPHeaderField: "Referer") == nil {
            if let ref = fallbackReferer?.trimmingCharacters(in: .whitespacesAndNewlines), !ref.isEmpty {
                req.setValue(ref, forHTTPHeaderField: "Referer")
            } else if let host = url.host, let scheme = url.scheme {
                req.setValue("\(scheme)://\(host)/", forHTTPHeaderField: "Referer")
            }
        }

        var fetchedData: Data? = nil
        if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req) {
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 200
            if (200..<300).contains(code), !data.isEmpty {
                fetchedData = data
            } else if code == 403, req.value(forHTTPHeaderField: "Referer") != nil {
                var retryReq = req
                retryReq.setValue(nil, forHTTPHeaderField: "Referer")
                retryReq.setValue(nil, forHTTPHeaderField: "Origin")
                if let (retryData, retryResp) = try? await MeineNetwork.apiSession.data(for: retryReq),
                   (200..<300).contains((retryResp as? HTTPURLResponse)?.statusCode ?? 0),
                   !retryData.isEmpty {
                    fetchedData = retryData
                }
            }
        }
        guard let rawData = fetchedData else { return nil }
        let decompressed = CinemaSubtitleDecompressor.decompressIfNeeded(rawData)
        return TextEncodingDecoder.decode(decompressed)
    }
}

enum IntroOutroHint {
    static func showIntroSkip(current: Double) -> Bool {
        current < 90 && current > 1
    }

    static func inCredits(current: Double, duration: Double) -> Bool {
        guard duration > 1, current >= 0, current < duration else { return false }
        let remaining = duration - current
        return remaining <= duration * 0.08 || remaining <= 40
    }

    /// Evaluates whether playback is currently inside the series' custom (or default) Intro range
    /// and returns the exact target seek second to skip cleanly past the Intro.
    static func introSkipTarget(current: Double, duration: Double, markers: SeriesSkipMarkers?) -> Double? {
        if let markers, markers.hasIntroRange, let end = markers.introEnd {
            let start = max(0, markers.introStart ?? 0)
            let safeEnd = duration > 10 ? min(end, duration - 3) : end
            if current >= start && current < safeEnd - 0.8 {
                return safeEnd
            }
        }
        // Strictly never guess a fake 90s intro when neither real chapters/AniSkip nor manual markers exist.
        return nil
    }

    /// Resolves the Outro start second for an episode of `duration`.
    /// Prefers `outroOffsetFromEnd` (auto-adapting across episodes of different lengths, guarding short clips),
    /// falling back to fixed `outroStart` only when duration was unknown at capture time.
    static func resolvedOutroStart(duration: Double, markers: SeriesSkipMarkers?) -> Double? {
        guard let markers, markers.hasOutroMarker else { return nil }
        if let offsetFromEnd = markers.outroOffsetFromEnd, offsetFromEnd >= 5 {
            guard duration > offsetFromEnd + 5 else { return nil }
            return duration - offsetFromEnd
        }
        if let fixed = markers.outroStart, fixed > 0 {
            if duration > 10 {
                guard fixed < duration - 1 else { return nil }
                return fixed
            }
            return fixed
        }
        return nil
    }

    /// Resolves an optional Outro end timestamp (`outroEnd`) when a post-credits scene follows the ending credits (`duration - outroEnd > 15s`).
    static func postCreditsSeekTarget(current: Double, duration: Double, markers: SeriesSkipMarkers?) -> Double? {
        guard duration > 25,
              let markers,
              let outroEnd = markers.outroEnd,
              duration - outroEnd > 15.0,
              let outroStart = resolvedOutroStart(duration: duration, markers: markers),
              outroEnd > outroStart + 3.0,
              current >= outroStart,
              current < outroEnd - 0.8 else {
            return nil
        }
        return outroEnd
    }

    /// Evaluates whether playback is currently inside the series' real or custom Outro zone.
    /// Returns `false` once playback passes `outroEnd` into a post-credits scene (`duration - outroEnd > 15s`).
    static func isInOutro(current: Double, duration: Double, markers: SeriesSkipMarkers?) -> Bool {
        guard duration > 10, current >= 0, current < duration else { return false }
        guard let outroStart = resolvedOutroStart(duration: duration, markers: markers) else {
            // Strictly never guess outro/credits without real chapter/AniSkip or user markers.
            return false
        }
        if let outroEnd = markers?.outroEnd,
           outroEnd > outroStart + 3.0,
           duration - outroEnd > 15.0,
           current >= outroEnd - 0.8 {
            return false
        }
        return current >= outroStart
    }
}

// MARK: - Real Chapter & AniSkip v2 Intro/Outro Detector (Anikku Pattern, Zero Guessing)

actor AniSkipLookupCache {
    static let shared = AniSkipLookupCache()
    private var malIDCache: [String: Int] = [:] // normalized title -> mal_id (0 = negative cache)
    private var skipCache: [String: SeriesSkipMarkers?] = [:] // "malId|ep|dur" -> markers

    func cachedMALID(for key: String) -> Int? { malIDCache[key] }
    func setMALID(_ id: Int, for key: String) {
        if malIDCache.count > 150 { malIDCache.removeAll(keepingCapacity: true) }
        malIDCache[key] = id
    }

    func cachedSkip(for key: String) -> SeriesSkipMarkers?? { skipCache[key] }
    func setSkip(_ value: SeriesSkipMarkers?, for key: String) {
        if skipCache.count > 200 { skipCache.removeAll(keepingCapacity: true) }
        skipCache[key] = value
    }
}

enum RealSkipDetector {
    struct ChapterSpan: Sendable, Equatable {
        let title: String
        let start: Double
        let end: Double
    }

    static func markersFromChapters(
        _ chapters: [ChapterSpan],
        duration: Double,
        seriesKey: String
    ) -> SeriesSkipMarkers? {
        guard duration > 60, !chapters.isEmpty else { return nil }
        var introStart: Double?
        var introEnd: Double?
        var outroOffset: Double?
        var outroStart: Double?
        var outroEnd: Double?

        let introTokens = ["opening", "intro", "mở đầu", "giới thiệu", "title sequence", "theme song", "op"]
        let outroTokens = ["ending", "outro", "credits", "end credits", "kết thúc", "preview", "ed"]

        func matchesToken(_ title: String, tokens: [String]) -> Bool {
            let words = title.lowercased()
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let joined = title.lowercased()
            for tok in tokens {
                if tok.count <= 2 {
                    if words.contains(tok) { return true }
                } else if joined.contains(tok) {
                    return true
                }
            }
            return false
        }

        for ch in chapters {
            let len = ch.end - ch.start
            guard len >= 10, ch.end <= duration + 2 else { continue }
            if introEnd == nil,
               ch.start < duration * 0.45,
               (12...240).contains(len),
               matchesToken(ch.title, tokens: introTokens) {
                introStart = max(0, ch.start)
                introEnd = min(duration - 3, ch.end)
            } else if outroOffset == nil,
                      ch.start >= duration * 0.55,
                      (15...300).contains(len),
                      matchesToken(ch.title, tokens: outroTokens) {
                outroStart = max(0, ch.start)
                outroEnd = min(duration, ch.end)
                outroOffset = max(5, duration - ch.start)
            }
        }

        guard introEnd != nil || outroOffset != nil else { return nil }
        return SeriesSkipMarkers(
            seriesKey: seriesKey,
            introStart: introStart,
            introEnd: introEnd,
            outroOffsetFromEnd: outroOffset,
            outroStart: outroStart,
            outroEnd: outroEnd,
            autoSkipIntro: false,
            autoNextOnOutro: false
        )
    }

    static func parseAniSkipResponse(
        _ data: Data,
        duration: Double,
        seriesKey: String
    ) -> SeriesSkipMarkers? {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let ok = root["found"] as? Bool, ok,
              let results = root["results"] as? [[String: Any]], !results.isEmpty else {
            return nil
        }

        var introStart: Double?
        var introEnd: Double?
        var outroOffset: Double?
        var outroStart: Double?
        var outroEnd: Double?

        for row in results {
            let skipType = (row["skipType"] as? String ?? "").lowercased()
            guard let interval = row["interval"] as? [String: Any],
                  let s = interval["startTime"] as? Double,
                  let e = interval["endTime"] as? Double,
                  e > s + 5 else { continue }
            let epLen = (row["episodeLength"] as? Double) ?? duration
            let effectiveDur = max(epLen, duration, e + 2)
            if (skipType == "op" || skipType == "mixed-op") && introEnd == nil {
                introStart = max(0, s)
                introEnd = min(effectiveDur - 2, e)
            } else if (skipType == "ed" || skipType == "mixed-ed") && outroOffset == nil {
                outroStart = max(0, s)
                outroEnd = min(effectiveDur, e)
                outroOffset = max(5, effectiveDur - s)
            }
        }

        guard introEnd != nil || outroOffset != nil else { return nil }
        return SeriesSkipMarkers(
            seriesKey: seriesKey,
            introStart: introStart,
            introEnd: introEnd,
            outroOffsetFromEnd: outroOffset,
            outroStart: outroStart,
            outroEnd: outroEnd,
            autoSkipIntro: false,
            autoNextOnOutro: false
        )
    }

    static func extractEpisodeNumber(from item: CatalogItem) -> Int? {
        if let ep = item.episode, ep > 0 { return ep }
        let hay = "\(item.title) \(item.subtitle)"
        let patterns = [
            #"(?i)\b(?:tập|tap|ep\.?|episode)\s*0*(\d{1,4})\b"#,
            #"(?i)\bS\d{1,2}E0*(\d{1,4})\b"#,
            #"\s[-–]\s*0*(\d{1,4})\b"#
        ]
        for pat in patterns {
            if let rx = try? NSRegularExpression(pattern: pat),
               let m = rx.firstMatch(in: hay, range: NSRange(hay.startIndex..., in: hay)),
               let r = Range(m.range(at: 1), in: hay),
               let n = Int(hay[r]), n > 0, n < 3000 {
                return n
            }
        }
        return nil
    }

    static func cleanAnimeQuery(from title: String) -> String {
        var clean = title
        let stripPatterns = [
            #"(?i)\b(?:tập|tap|ep\.?|episode)\s*\d+\b.*"#,
            #"(?i)\[(?:vietsub|engsub|thuyết minh|fhd|hd|1080p|720p)[^\]]*\]"#,
            #"(?i)\((?:vietsub|engsub|thuyết minh|fhd|hd|1080p|720p)[^\)]*\)"#
        ]
        for pat in stripPatterns {
            if let rx = try? NSRegularExpression(pattern: pat) {
                clean = rx.stringByReplacingMatches(in: clean, range: NSRange(clean.startIndex..., in: clean), withTemplate: "")
            }
        }
        return clean.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "-–|:·")))
    }

    private static func lookupAniSkipSingleQuery(
        rawTitle: String,
        episode: Int,
        duration: Double,
        seriesKey: String
    ) async -> SeriesSkipMarkers? {
        let query = cleanAnimeQuery(from: rawTitle)
        guard query.count >= 2 else { return nil }

        let normKey = query.lowercased()
        let malID: Int
        if let cached = await AniSkipLookupCache.shared.cachedMALID(for: normKey) {
            malID = cached
        } else {
            let encoded = query.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? query
            guard let searchURL = URL(string: "https://api.jikan.moe/v4/anime?q=\(encoded)&limit=1") else { return nil }
            var req = URLRequest(url: searchURL)
            req.timeoutInterval = 6
            let foundID: Int = await {
                guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
                      (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0),
                      let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                      let list = root["data"] as? [[String: Any]],
                      let first = list.first,
                      let mid = first["mal_id"] as? Int else {
                    return 0
                }
                return mid
            }()
            await AniSkipLookupCache.shared.setMALID(foundID, for: normKey)
            malID = foundID
        }

        guard malID > 0 else { return nil }
        let epKey = "\(malID)|\(episode)|\(Int(duration))"
        if let cached = await AniSkipLookupCache.shared.cachedSkip(for: epKey) {
            return cached
        }

        guard let skipURL = URL(string: "https://api.aniskip.com/v2/skip-times/\(malID)/\(episode)?types=op&types=ed&episodeLength=\(Int(duration))") else {
            return nil
        }
        var sReq = URLRequest(url: skipURL)
        sReq.timeoutInterval = 6
        let parsed: SeriesSkipMarkers? = await {
            guard let (data, resp) = try? await MeineNetwork.apiSession.data(for: sReq),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
                return nil
            }
            return parseAniSkipResponse(data, duration: duration, seriesKey: seriesKey)
        }()
        await AniSkipLookupCache.shared.setSkip(parsed, for: epKey)
        return parsed
    }

    static func fetchAniSkip(
        title: String,
        alternateQueryTitle: String? = nil,
        episode: Int,
        duration: Double,
        seriesKey: String
    ) async -> SeriesSkipMarkers? {
        guard episode > 0, duration > 60 else { return nil }
        if let hit = await lookupAniSkipSingleQuery(rawTitle: title, episode: episode, duration: duration, seriesKey: seriesKey) {
            return hit
        }
        if let alt = alternateQueryTitle?.trimmingCharacters(in: .whitespacesAndNewlines), !alt.isEmpty {
            let primaryClean = cleanAnimeQuery(from: title).lowercased()
            let altClean = cleanAnimeQuery(from: alt).lowercased()
            if !altClean.isEmpty && altClean != primaryClean {
                return await lookupAniSkipSingleQuery(rawTitle: alt, episode: episode, duration: duration, seriesKey: seriesKey)
            }
        }
        return nil
    }
}

// MARK: - Tier-1 Headless Episode Stream Prewarm Cache (Zero WKWebView Sniffer, Joined Cleanly by CinemaPlayerView)

actor EpisodeStreamPrewarmCache {
    static let shared = EpisodeStreamPrewarmCache()

    struct HentaiParkPrewarmedStream: Sendable {
        let streamURL: String
        let mirrors: [String]
        let headers: [String: String]
    }

    private let ttlSeconds: TimeInterval = 90.0
    private var cachedVax: [String: (result: VaxResolvedVideoStream, timestamp: Date)] = [:]
    private var inFlightVax: [String: Task<VaxResolvedVideoStream?, Never>] = [:]
    private var cachedVBook: [String: (result: VBookUpstreamEngine.VBookResolvedTrack, timestamp: Date)] = [:]
    private var inFlightVBook: [String: Task<VBookUpstreamEngine.VBookResolvedTrack?, Never>] = [:]
    private var cachedHP: [String: (result: HentaiParkPrewarmedStream, timestamp: Date)] = [:]
    private var inFlightHP: [String: Task<HentaiParkPrewarmedStream?, Never>] = [:]

    /// Starts a headless-safe JS/API stream resolution (`allowWebViewSniff: false`), prewarms `LocalMediaHeaderProxy`,
    /// and optionally prewarms HLS Master/Variant/Key/Segments (`prewarmHLS == true`) before `AVPlayer` mounts.
    func prewarm(item: CatalogItem, prewarmHLS: Bool = true) {
        LocalMediaHeaderProxy.shared.startListenerInBackground()
        let detail = (item.detailURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        if !detail.isEmpty, VaxUpstreamEngine.isVideoScheme(detail) {
            if let hit = cachedVax[detail], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
                if prewarmHLS, !hit.result.streamURL.isEmpty, let u = MediaLocator.url(for: hit.result.streamURL), HLSAdCleaner.isHLSURL(u) {
                    let hdrs = hit.result.headers
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: hdrs)
                    }
                }
                return
            }
            if inFlightVax[detail] != nil { return }
            let mirrors = item.mirrors
            let task = Task<VaxResolvedVideoStream?, Never>(priority: .userInitiated) {
                let res = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                    videoSchemeURL: detail,
                    mirrors: mirrors,
                    allowWebViewSniff: false
                )
                if prewarmHLS, let res, !res.streamURL.isEmpty, let u = MediaLocator.url(for: res.streamURL), HLSAdCleaner.isHLSURL(u) {
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: res.headers)
                    }
                }
                return res
            }
            inFlightVax[detail] = task
            Task {
                let res = await task.value
                self.finishVaxPrewarm(detail: detail, result: res)
            }
            return
        }

        if detail.hasPrefix("vbook://chap|") {
            if let hit = cachedVBook[detail], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
                if prewarmHLS, let raw = hit.result.streamURL, !raw.isEmpty, let u = MediaLocator.url(for: raw), HLSAdCleaner.isHLSURL(u) {
                    let hdrs = hit.result.headers
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: hdrs)
                    }
                }
                return
            }
            if inFlightVBook[detail] != nil { return }
            let task = Task<VBookUpstreamEngine.VBookResolvedTrack?, Never>(priority: .userInitiated) {
                let res = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: detail)
                if prewarmHLS, let res, let raw = res.streamURL, !raw.isEmpty, let u = MediaLocator.url(for: raw), HLSAdCleaner.isHLSURL(u) {
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: res.headers)
                    }
                }
                return res
            }
            inFlightVBook[detail] = task
            Task {
                let res = await task.value
                self.finishVBookPrewarm(detail: detail, result: res)
            }
            return
        }

        if detail.hasPrefix("hentaipark://video|") {
            if let hit = cachedHP[detail], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
                if prewarmHLS, !hit.result.streamURL.isEmpty, let u = MediaLocator.url(for: hit.result.streamURL), HLSAdCleaner.isHLSURL(u) {
                    let hdrs = hit.result.headers
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: hdrs)
                    }
                }
                return
            }
            if inFlightHP[detail] != nil { return }
            let task = Task<HentaiParkPrewarmedStream?, Never>(priority: .userInitiated) {
                guard let raw = await HentaiParkUpstreamEngine.resolveVideoStream(videoSchemeURL: detail) else {
                    return nil
                }
                let wrapped = HentaiParkPrewarmedStream(streamURL: raw.streamURL, mirrors: raw.mirrors, headers: raw.headers)
                if prewarmHLS, !wrapped.streamURL.isEmpty, let u = MediaLocator.url(for: wrapped.streamURL), HLSAdCleaner.isHLSURL(u) {
                    Task.detached(priority: .userInitiated) {
                        await MeineHLSResourceLoader.shared.prewarmHLSStream(url: u, headers: wrapped.headers)
                    }
                }
                return wrapped
            }
            inFlightHP[detail] = task
            Task {
                let res = await task.value
                self.finishHPPrewarm(detail: detail, result: res)
            }
            return
        }

        if prewarmHLS,
           let rawStream = item.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines),
           !rawStream.isEmpty,
           let streamURL = MediaLocator.url(for: rawStream),
           !streamURL.isFileURL,
           HLSAdCleaner.isHLSURL(streamURL) {
            let hdrs = item.httpHeaders ?? [:]
            Task.detached(priority: .userInitiated) {
                await MeineHLSResourceLoader.shared.prewarmHLSStream(url: streamURL, headers: hdrs)
            }
        }
    }

    private func finishVaxPrewarm(detail: String, result: VaxResolvedVideoStream?) {
        inFlightVax.removeValue(forKey: detail)
        guard let result, (!result.streamURL.isEmpty || !result.webCandidates.isEmpty) else {
            return
        }
        // Never poison prewarm cache with a `prefersWebView` (or empty-stream) fallback when candidates are sniffable (not explicit iframe-only)!
        if (result.prefersWebView || result.streamURL.isEmpty) && result.webCandidates.contains(where: { !$0.isExplicitWebView }) {
            return
        }
        if cachedVax.count > 24 {
            cachedVax.removeAll(keepingCapacity: true)
        }
        cachedVax[detail] = (result, Date())
    }

    private func finishVBookPrewarm(detail: String, result: VBookUpstreamEngine.VBookResolvedTrack?) {
        inFlightVBook.removeValue(forKey: detail)
        guard let result, ((result.streamURL?.isEmpty == false) || !result.webCandidates.isEmpty) else {
            return
        }
        if cachedVBook.count > 24 {
            cachedVBook.removeAll(keepingCapacity: true)
        }
        cachedVBook[detail] = (result, Date())
    }

    private func finishHPPrewarm(detail: String, result: HentaiParkPrewarmedStream?) {
        inFlightHP.removeValue(forKey: detail)
        guard let result, !result.streamURL.isEmpty else {
            return
        }
        if cachedHP.count > 24 {
            cachedHP.removeAll(keepingCapacity: true)
        }
        cachedHP[detail] = (result, Date())
    }

    /// Joins an in-flight Tier-1 Vax prewarm or consumes a fresh cached result (`< 90s`).
    /// Returns `nil` if the plugin requires Tier-2 `WKWebView` sniffing so `CinemaPlayerView` falls through seamlessly.
    func joinOrCachedVax(detailURL: String) async -> VaxResolvedVideoStream? {
        let key = detailURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let hit = cachedVax[key], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
            if (hit.result.prefersWebView || hit.result.streamURL.isEmpty) && hit.result.webCandidates.contains(where: { !$0.isExplicitWebView }) {
                return nil
            }
            return hit.result
        }
        if let task = inFlightVax[key] {
            let res = await task.value
            if let res, (!res.streamURL.isEmpty || !res.webCandidates.isEmpty) {
                if (res.prefersWebView || res.streamURL.isEmpty) && res.webCandidates.contains(where: { !$0.isExplicitWebView }) {
                    return nil
                }
                return res
            }
        }
        return nil
    }

    /// Joins an in-flight Tier-1 VBook prewarm or consumes a fresh cached result (`< 90s`).
    func joinOrCachedVBook(detailURL: String) async -> VBookUpstreamEngine.VBookResolvedTrack? {
        let key = detailURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let hit = cachedVBook[key], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
            return hit.result
        }
        if let task = inFlightVBook[key] {
            let res = await task.value
            if let res, ((res.streamURL?.isEmpty == false) || !res.webCandidates.isEmpty) {
                return res
            }
        }
        return nil
    }

    /// Joins an in-flight HentaiPark video stream prewarm or consumes a fresh cached result (`< 90s`).
    func joinOrCachedHentaiPark(detailURL: String) async -> HentaiParkPrewarmedStream? {
        let key = detailURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return nil }
        if let hit = cachedHP[key], Date().timeIntervalSince(hit.timestamp) < ttlSeconds {
            return hit.result
        }
        if let task = inFlightHP[key] {
            let res = await task.value
            if let res, !res.streamURL.isEmpty {
                return res
            }
        }
        return nil
    }

    func invalidate(detailURL: String) {
        let key = detailURL.trimmingCharacters(in: .whitespacesAndNewlines)
        cachedVax.removeValue(forKey: key)
        cachedVBook.removeValue(forKey: key)
        cachedHP.removeValue(forKey: key)
    }

    func clearAll() {
        for (_, t) in inFlightVax { t.cancel() }
        for (_, t) in inFlightVBook { t.cancel() }
        for (_, t) in inFlightHP { t.cancel() }
        inFlightVax.removeAll()
        inFlightVBook.removeAll()
        inFlightHP.removeAll()
        cachedVax.removeAll()
        cachedVBook.removeAll()
        cachedHP.removeAll()
    }
}
