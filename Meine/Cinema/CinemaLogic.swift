import CoreGraphics
import Foundation

enum CinemaAspectMode: String, CaseIterable, Identifiable {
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

enum CinemaEngineMode: String, CaseIterable, Identifiable {
    case auto
    case videoToolbox
    case ffmpegVLC

    var id: String { rawValue }
    var title: String {
        switch self {
        case .auto: return "Tự động"
        case .videoToolbox: return "VideoToolbox"
        case .ffmpegVLC: return "VLC / FFmpeg"
        }
    }
}

enum CinemaFormatSupport {
    static let extendedVideoExtensions: Set<String> = [
        "mkv", "avi", "flv", "wmv", "webm", "ts", "m2ts", "rmvb", "3gp", "ogv", "iso"
    ]

    static func requiresExtendedDecoder(_ url: URL?) -> Bool {
        guard let url else { return false }
        return extendedVideoExtensions.contains(url.pathExtension.lowercased())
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
        return parseSRTAndVTT(normalized)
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
            return nil
        }
        // Fallback default hint (only on episodes >= 3 minutes long)
        if duration >= 180, current > 1.5, current < 88.0 {
            return 90.0
        }
        return nil
    }

    /// Evaluates whether playback has entered the series' custom (or default) Outro zone.
    static func isInOutro(current: Double, duration: Double, markers: SeriesSkipMarkers?) -> Bool {
        guard duration > 10, current >= 0, current < duration else { return false }
        if let markers, markers.hasOutroMarker, let offsetFromEnd = markers.outroOffsetFromEnd {
            let outroStart = max(0, duration - offsetFromEnd)
            return current >= outroStart
        }
        return inCredits(current: current, duration: duration)
    }
}
