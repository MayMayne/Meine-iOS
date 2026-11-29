import Foundation

struct LyricLine: Identifiable, Hashable, Sendable {
    var id: Int
    var time: Double
    var endTime: Double?
    var text: String
    var words: [LyricWord]
}

struct LyricWord: Hashable, Sendable {
    var time: Double
    var endTime: Double?
    var text: String
}

enum AudioBackdropMode: String, Codable, CaseIterable, Identifiable {
    case fluidMesh
    case solidHSB
    case personalPhoto

    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .fluidMesh: return "water.waves"
        case .solidHSB: return "paintpalette"
        case .personalPhoto: return "photo.on.rectangle"
        }
    }
    var title: String {
        switch self {
        case .fluidMesh: return "Sóng màu 120fps"
        case .solidHSB: return "Đơn sắc HSB"
        case .personalPhoto: return "Ảnh cá nhân"
        }
    }
}

enum LyricCardAspect: String, CaseIterable, Identifiable {
    case story9x16
    case feed1x1

    var id: String { rawValue }
    var title: String {
        switch self {
        case .story9x16: return "9:16 Story"
        case .feed1x1: return "1:1 Feed"
        }
    }
    var renderSize: CGSize {
        switch self {
        case .story9x16: return CGSize(width: 360, height: 640)
        case .feed1x1: return CGSize(width: 480, height: 480)
        }
    }
}

enum AudioEQPreset: String, CaseIterable, Identifiable {
    case flat
    case bassBoost
    case vocal
    case acoustic
    case night
    case electronic

    var id: String { rawValue }
    var title: String {
        switch self {
        case .flat: return "Phẳng"
        case .bassBoost: return "Bass sâu"
        case .vocal: return "Giọng hát"
        case .acoustic: return "Acoustic"
        case .night: return "Đêm khuya"
        case .electronic: return "Điện tử"
        }
    }

    /// 10-band gains corresponding to AudioEQBands.frequencies (32Hz...16kHz).
    var gains: [Float] {
        switch self {
        case .flat:       return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
        case .bassBoost:  return [6, 5.5, 4, 2, 0, 0, 0.5, 1, 1.5, 1]
        case .vocal:      return [-2, -1, 0, 1.5, 3, 4.5, 4, 2.5, 1, 0]
        case .acoustic:   return [2, 2.5, 1.5, 0.5, 1, 1.5, 2.5, 3, 2, 1]
        case .night:      return [-3, -2, 0, 1, 2, 2, 1, -1, -2.5, -4]
        case .electronic: return [4.5, 4, 2, 0, -1, 1, 2.5, 4, 4.5, 3.5]
        }
    }
}

enum AudioFormatSupport {
    static let extendedVLCExtensions: Set<String> = ["ogg", "opus", "ape", "dsf", "dff", "wma", "mpc", "tta"]

    static func requiresExtendedDecoder(_ url: URL?) -> Bool {
        guard let url else { return false }
        return extendedVLCExtensions.contains(url.pathExtension.lowercased())
    }
}

enum LyricParser {
    static func parse(_ raw: String) -> [LyricLine] {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.contains("<tt") || trimmed.contains("<p ") || trimmed.contains("<p>") {
            let ttml = parseTTML(trimmed)
            if !ttml.isEmpty { return ttml }
        }
        if trimmed.contains("-->") {
            let srt = parseSRT(trimmed)
            if !srt.isEmpty { return srt }
        }
        return parseLRC(trimmed)
    }

    private static func parseLRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let linePattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        let wordPattern = #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)"#
        let lineRegex = try? NSRegularExpression(pattern: linePattern)
        let wordRegex = try? NSRegularExpression(pattern: wordPattern)

        for rawLine in raw.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)
            let matches = lineRegex?.matches(in: line, range: range) ?? []
            guard let last = matches.last else { continue }
            let textStart = last.range.location + last.range.length
            let rawText = ns.substring(from: textStart).trimmingCharacters(in: .whitespaces)
            guard !rawText.isEmpty else { continue }

            // Check for Enhanced LRC (<mm:ss.xx> syllable timings)
            var enhancedWords: [LyricWord] = []
            if let wordRegex {
                let rNS = rawText as NSString
                let wMatches = wordRegex.matches(in: rawText, range: NSRange(location: 0, length: rNS.length))
                for wm in wMatches where wm.numberOfRanges >= 5 {
                    let wt = parseTimestamp(ns: rNS, mRange: wm.range(at: 1), sRange: wm.range(at: 2), fRange: wm.range(at: 3))
                    let wText = rNS.substring(with: wm.range(at: 4)).trimmingCharacters(in: .whitespaces)
                    if !wText.isEmpty {
                        enhancedWords.append(LyricWord(time: wt, endTime: nil, text: wText))
                    }
                }
            }
            let cleanText = enhancedWords.isEmpty
                ? rawText
                : enhancedWords.map(\.text).joined(separator: " ")

            for match in matches {
                let time = parseTimestamp(ns: ns, mRange: match.range(at: 1), sRange: match.range(at: 2), fRange: match.range(at: 3))
                let words = enhancedWords.isEmpty ? wordTimings(in: cleanText, lineTime: time) : enhancedWords
                lines.append(LyricLine(id: lines.count, time: time, endTime: nil, text: cleanText, words: words))
            }
        }
        return finalizeOrder(lines)
    }

    private static func parseSRT(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let blocks = raw.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n\n")
        for block in blocks {
            let rows = block.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
            guard let arrow = rows.firstIndex(where: { $0.contains("-->") }) else { continue }
            let stamp = rows[arrow]
            let parts = stamp.components(separatedBy: "-->")
            guard let start = parts.first else { continue }
            let time = srtTime(start)
            let endTime = parts.count > 1 ? srtTime(parts[1]) : nil
            let text = rows.dropFirst(arrow + 1).joined(separator: " ").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            let cleaned = stripTags(text)
            lines.append(LyricLine(id: lines.count, time: time, endTime: endTime, text: cleaned, words: wordTimings(in: cleaned, lineTime: time, lineEnd: endTime)))
        }
        return finalizeOrder(lines)
    }

    private static func parseTTML(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        let pattern = #"<p\b([^>]*)>(.*?)</p>"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) else {
            return []
        }
        let ns = raw as NSString
        let matches = regex.matches(in: raw, range: NSRange(location: 0, length: ns.length))
        for match in matches where match.numberOfRanges >= 3 {
            let attrs = ns.substring(with: match.range(at: 1))
            guard let beginStr = xmlAttr("begin", in: attrs) else { continue }
            let endStr = xmlAttr("end", in: attrs)
            let rawInner = ns.substring(with: match.range(at: 2))
            let text = stripTags(rawInner).trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            let time = clockTime(beginStr)
            let endTime = endStr.map(clockTime)
            var words: [LyricWord] = []
            let wordPattern = #"<span\b([^>]*)>(.*?)</span>"#
            if let wordRegex = try? NSRegularExpression(pattern: wordPattern, options: [.dotMatchesLineSeparators, .caseInsensitive]) {
                let innerNS = rawInner as NSString
                let wordMatches = wordRegex.matches(in: rawInner, range: NSRange(location: 0, length: innerNS.length))
                for wm in wordMatches where wm.numberOfRanges >= 3 {
                    let wAttrs = innerNS.substring(with: wm.range(at: 1))
                    guard let wBegin = xmlAttr("begin", in: wAttrs) else { continue }
                    let wEnd = xmlAttr("end", in: wAttrs).map(clockTime)
                    let wText = stripTags(innerNS.substring(with: wm.range(at: 2))).trimmingCharacters(in: .whitespacesAndNewlines)
                    if !wText.isEmpty {
                        words.append(LyricWord(time: clockTime(wBegin), endTime: wEnd, text: wText))
                    }
                }
            }
            if words.isEmpty {
                words = wordTimings(in: text, lineTime: time, lineEnd: endTime)
            }
            lines.append(LyricLine(id: lines.count, time: time, endTime: endTime, text: text, words: words))
        }
        return finalizeOrder(lines)
    }

    private static func finalizeOrder(_ raw: [LyricLine]) -> [LyricLine] {
        let sorted = raw.sorted { $0.time < $1.time }
        return sorted.enumerated().map { idx, line in
            let nextTime = idx + 1 < sorted.count ? sorted[idx + 1].time : (line.endTime ?? (line.time + 3.5))
            let resolvedEnd = line.endTime ?? nextTime
            return LyricLine(id: idx, time: line.time, endTime: resolvedEnd, text: line.text, words: line.words)
        }
    }

    private static func parseTimestamp(ns: NSString, mRange: NSRange, sRange: NSRange, fRange: NSRange) -> Double {
        let minutes = double(ns.substring(with: mRange))
        let seconds = double(ns.substring(with: sRange))
        var fraction = 0.0
        if fRange.location != NSNotFound {
            let frac = ns.substring(with: fRange)
            let scale = pow(10.0, Double(frac.count))
            fraction = double(frac) / scale
        }
        return minutes * 60 + seconds + fraction
    }

    private static func xmlAttr(_ name: String, in text: String) -> String? {
        let pattern = #"\b"# + name + #"\s*=\s*["']([^"']+)["']"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let ns = text as NSString
        guard let m = regex.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)), m.numberOfRanges >= 2 else { return nil }
        return ns.substring(with: m.range(at: 1))
    }

    private static func wordTimings(in text: String, lineTime: Double, lineEnd: Double? = nil) -> [LyricWord] {
        let parts = text.split(separator: " ").map(String.init)
        guard parts.count > 1 else { return [] }
        let span = max(0.8, (lineEnd ?? (lineTime + Double(parts.count) * 0.34)) - lineTime)
        let step = span / Double(parts.count)
        return parts.enumerated().map { index, word in
            let t0 = lineTime + Double(index) * step
            return LyricWord(time: t0, endTime: t0 + step, text: word)
        }
    }

    private static func srtTime(_ raw: String) -> Double {
        let cleaned = raw.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return clockTime(cleaned)
    }

    private static func clockTime(_ raw: String) -> Double {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)
        if cleaned.hasSuffix("ms"), let value = Double(cleaned.dropLast(2)) {
            return value / 1000.0
        }
        if cleaned.hasSuffix("s"), let value = Double(cleaned.dropLast()) {
            return value
        }
        let pieces = cleaned.split(separator: ":").map(String.init)
        if pieces.count == 3 {
            return double(pieces[0]) * 3600 + double(pieces[1]) * 60 + double(pieces[2])
        }
        if pieces.count == 2 {
            return double(pieces[0]) * 60 + double(pieces[1])
        }
        return double(cleaned)
    }

    private static func double(_ raw: String) -> Double {
        Double(raw.trimmingCharacters(in: .whitespaces)) ?? 0
    }

    private static func stripTags(_ raw: String) -> String {
        raw.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: "&amp;", with: "&")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
    }
}

enum AudioEQBands {
    static let frequencies: [Float] = [32, 64, 125, 250, 500, 1000, 2000, 4000, 8000, 16000]
}

enum SleepFade {
    static func gain(now: Date, fadeStarted: Date?, window: TimeInterval = 60) -> Float {
        guard let fadeStarted else { return 1 }
        let elapsed = now.timeIntervalSince(fadeStarted)
        if elapsed <= 0 { return 1 }
        if elapsed >= window { return 0 }
        return Float(1 - elapsed / window)
    }
}
