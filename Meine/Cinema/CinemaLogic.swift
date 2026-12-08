import CoreGraphics
import Foundation

enum CinemaAspectMode: String, Codable, CaseIterable, Identifiable, Sendable {
    case fit
    case smartCrop
    case fill

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .fit: return "aspectratio"
        case .smartCrop: return "viewfinder"
        case .fill: return "rectangle.arrowtriangle.2.outward"
        }
    }
    var title: String {
        switch self {
        case .fit: return "Vừa khung"
        case .smartCrop: return "Khử viền đen thông minh"
        case .fill: return "Phủ đầy màn hình"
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
}

struct SubtitleCue: Identifiable, Hashable, Sendable {
    var id: Int
    var start: Double
    var end: Double
    var text: String
}

enum SubtitleParser {
    static func parse(_ raw: String) -> [SubtitleCue] {
        let normalized = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")

        if normalized.contains("[Events]") || normalized.contains("Dialogue:") {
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

        let micro = parseMicroDVD(normalized)
        if !micro.isEmpty { return micro }

        return parseLRCFallback(normalized)
    }

    private static func parseSRTAndVTT(_ normalized: String) -> [SubtitleCue] {
        let blocks = normalized.components(separatedBy: "\n\n")
        var cues: [SubtitleCue] = []
        cues.reserveCapacity(blocks.count)
        for block in blocks {
            let lines = block
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }
            guard let timingIndex = lines.firstIndex(where: { $0.contains("-->") }) else { continue }
            let parts = lines[timingIndex].components(separatedBy: "-->")
            guard parts.count >= 2 else { continue }
            guard let start = stamp(parts[0]), let end = stamp(parts[1]), end > start else { continue }
            let body = lines.dropFirst(timingIndex + 1)
                .filter { !$0.isEmpty && !$0.hasPrefix("NOTE") && !$0.hasPrefix("WEBVTT") }
                .joined(separator: "\n")
            let cleaned = stripTags(body).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: cleaned))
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
            let body = stripTags(lines.dropFirst().joined(separator: "\n")).trimmingCharacters(in: .whitespacesAndNewlines)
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
        var s = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
        if let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#) {
            let mutable = NSMutableString(string: s)
            let matches = regex.matches(in: s, range: NSRange(location: 0, length: mutable.length))
            for m in matches.reversed() {
                let raw = mutable.substring(with: m.range(at: 1))
                let val: UInt32? = raw.lowercased().hasPrefix("x")
                    ? UInt32(raw.dropFirst(), radix: 16)
                    : UInt32(raw, radix: 10)
                if let val, let scalar = UnicodeScalar(val) {
                    mutable.replaceCharacters(in: m.range, with: String(scalar))
                }
            }
            s = mutable as String
        }
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }

    /// Parses MicroDVD `.sub` frame-based subtitles (`{startFrame}{endFrame}Line 1|Line 2`, default 23.976 fps).
    private static func parseMicroDVD(_ normalized: String, fps: Double = 23.976) -> [SubtitleCue] {
        let pattern = #"^\{(\d+)\}\{(\d+)\}(.+)$"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.anchorsMatchLines]) else { return [] }
        let ns = normalized as NSString
        var cues: [SubtitleCue] = []
        regex.enumerateMatches(in: normalized, range: NSRange(location: 0, length: ns.length)) { m, _, _ in
            guard let m, m.numberOfRanges >= 4,
                  let f1 = Double(ns.substring(with: m.range(at: 1))),
                  let f2 = Double(ns.substring(with: m.range(at: 2))),
                  f2 > f1 else { return }
            let text = ns.substring(with: m.range(at: 3))
                .replacingOccurrences(of: "|", with: "\n")
                .replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return }
            cues.append(SubtitleCue(id: cues.count, start: f1 / fps, end: f2 / fps, text: text))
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
            rows.append((mins * 60.0 + secs, text))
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

    /// Parses SubStation Alpha (.ass / .ssa) dialogue lines while stripping `{...}` style overrides.
    private static func parseASS(_ normalized: String) -> [SubtitleCue] {
        var cues: [SubtitleCue] = []
        for rawLine in normalized.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("Dialogue:") else { continue }
            let payload = String(line.dropFirst("Dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let fields = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false).map(String.init)
            guard fields.count >= 10 else { continue }
            guard let start = stamp(fields[1]), let end = stamp(fields[2]), end > start else { continue }
            var text = fields[9]
            text = text.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
            text = text.replacingOccurrences(of: "\\N", with: "\n")
            text = text.replacingOccurrences(of: "\\n", with: "\n")
            text = text.replacingOccurrences(of: "\\h", with: " ")
            let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleaned.isEmpty else { continue }
            cues.append(SubtitleCue(id: cues.count, start: start, end: end, text: cleaned))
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
            let digits = token[token.index(after: mark)...].prefix(3)
            if let value = Double("0.\(digits)") { fraction = value }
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
        guard let (data, response) = try? await URLSession.shared.data(for: req),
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

    /// Evaluates whether playback has entered the series' real or custom Outro zone.
    static func isInOutro(current: Double, duration: Double, markers: SeriesSkipMarkers?) -> Bool {
        guard duration > 10, current >= 0, current < duration else { return false }
        guard let outroStart = resolvedOutroStart(duration: duration, markers: markers) else {
            // Strictly never guess outro/credits without real chapter/AniSkip or user markers.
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
                outroOffset = max(5, duration - ch.start)
            }
        }

        guard introEnd != nil || outroOffset != nil else { return nil }
        return SeriesSkipMarkers(
            seriesKey: seriesKey,
            introStart: introStart,
            introEnd: introEnd,
            outroOffsetFromEnd: outroOffset,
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
                outroOffset = max(5, effectiveDur - s)
            }
        }

        guard introEnd != nil || outroOffset != nil else { return nil }
        return SeriesSkipMarkers(
            seriesKey: seriesKey,
            introStart: introStart,
            introEnd: introEnd,
            outroOffsetFromEnd: outroOffset,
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

    static func fetchAniSkip(
        title: String,
        episode: Int,
        duration: Double,
        seriesKey: String
    ) async -> SeriesSkipMarkers? {
        guard episode > 0, duration > 60 else { return nil }
        let query = cleanAnimeQuery(from: title)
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
                guard let (data, resp) = try? await URLSession.shared.data(for: req),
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
            guard let (data, resp) = try? await URLSession.shared.data(for: sReq),
                  (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) else {
                return nil
            }
            return parseAniSkipResponse(data, duration: duration, seriesKey: seriesKey)
        }()
        await AniSkipLookupCache.shared.setSkip(parsed, for: epKey)
        return parsed
    }
}
