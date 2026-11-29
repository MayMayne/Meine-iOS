import CryptoKit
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

    static func requiresExtendedDecoder(badge: String?, url: URL?) -> Bool {
        if let ext = badge?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           extendedVLCExtensions.contains(ext) {
            return true
        }
        return requiresExtendedDecoder(url)
    }

    /// Provides AVURLAsset MIME type hints so extensionless streams (e.g. Google Drive `?id=...`) start immediately without probe stalls.
    static func mimeType(forBadge badge: String?, url: URL?) -> String? {
        let ext = (badge?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()).flatMap { $0.isEmpty ? nil : $0 }
            ?? url?.pathExtension.lowercased()
            ?? ""
        switch ext {
        case "m4a", "alac", "mp4": return "audio/mp4"
        case "mp3": return "audio/mpeg"
        case "flac": return "audio/flac"
        case "wav": return "audio/wav"
        case "aac": return "audio/aac"
        case "aiff", "aif": return "audio/aiff"
        case "ogg": return "audio/ogg"
        case "opus": return "audio/opus"
        default: return nil
        }
    }

    static func preferredFileExtension(forBadge badge: String?, url: URL?) -> String {
        if let b = badge?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
           LocalFolderScanner.audioExts.contains(b) {
            return b
        }
        if let ext = url?.pathExtension.lowercased(), LocalFolderScanner.audioExts.contains(ext) {
            return ext
        }
        return "m4a"
    }
}

/// Fast local disk audio cache + background prefetch queue so previously played or prefetched
/// network tracks start instantaneously (0ms) through AVAudioEngine with full 10-band EQ & ReplayGain.
actor AudioStreamCache {
    static let shared = AudioStreamCache()

    private let maxBytes: Int64 = 450 * 1024 * 1024 // 450 MB rolling audio cache
    private var inFlight: Set<String> = []

    private var directoryURL: URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent("meine-audio-cache", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    private func cacheKey(for item: CatalogItem) -> String {
        let raw = "\(item.id)|\(item.streamURL ?? "")"
        let digest = SHA256.hash(data: Data(raw.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    private func fileURL(cacheKey: String, ext: String) -> URL {
        directoryURL.appendingPathComponent("\(cacheKey).\(ext)")
    }

    func cachedURL(for item: CatalogItem) -> URL? {
        let remote = item.streamURL.flatMap(MediaLocator.url)
        let ext = AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: remote)
        let candidate = fileURL(cacheKey: cacheKey(for: item), ext: ext)
        guard FileManager.default.fileExists(atPath: candidate.path),
              let attrs = try? FileManager.default.attributesOfItem(atPath: candidate.path),
              let size = attrs[.size] as? Int64, size > 4096 else {
            return nil
        }
        try? FileManager.default.setAttributes([.modificationDate: Date()], ofItemAtPath: candidate.path)
        return candidate
    }

    /// Downloads remote audio track in background without blocking streaming playback.
    /// Guards against saving Google Drive HTML interstitial pages by verifying Content-Type & magic bytes.
    @discardableResult
    func cacheInBackground(item: CatalogItem) async -> URL? {
        if let existing = cachedURL(for: item) { return existing }
        guard let raw = item.streamURL, let url = MediaLocator.url(for: raw), !url.isFileURL else { return nil }
        let key = cacheKey(for: item)
        guard inFlight.insert(key).inserted else { return nil }
        defer { inFlight.remove(key) }

        let ext = AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: url)
        let destination = fileURL(cacheKey: key, ext: ext)
        var req = URLRequest(url: url)
        req.timeoutInterval = 120
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")

        do {
            let (tmpURL, response) = try await URLSession.shared.download(for: req)
            defer { try? FileManager.default.removeItem(at: tmpURL) }
            guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else {
                return nil
            }
            if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(),
               ct.contains("text/html") {
                return nil
            }
            if let handle = try? FileHandle(forReadingFrom: tmpURL) {
                let head = (try? handle.read(upToCount: 64)) ?? Data()
                try? handle.close()
                if let textHead = String(data: head, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
                   textHead.hasPrefix("<!doctype html") || textHead.hasPrefix("<html") {
                    return nil
                }
            }
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: tmpURL, to: destination)
            evictIfNeeded()
            return destination
        } catch {
            return nil
        }
    }

    /// Prefetches the next track's lyrics and audio gently in the background.
    func prefetchNext(item: CatalogItem) async {
        if let rawLyrics = item.lyricsURL, let lURL = MediaLocator.url(for: rawLyrics), !lURL.isFileURL {
            let key = "lyrics:\(lURL.absoluteString)"
            if await LRUDiskCache.shared.get(key: key) == nil,
               let (data, resp) = try? await URLSession.shared.data(from: lURL),
               (200..<300).contains((resp as? HTTPURLResponse)?.statusCode ?? 0) {
                try? await LRUDiskCache.shared.put(key: key, data: data)
            }
        }
        _ = await cacheInBackground(item: item)
    }

    func usageBytes() -> Int {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.fileSizeKey]) else {
            return 0
        }
        return urls.reduce(0) { acc, u in
            acc + ((try? u.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
        }
    }

    func clearAll() {
        let fm = FileManager.default
        if let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: nil) {
            for u in urls { try? fm.removeItem(at: u) }
        }
        inFlight.removeAll()
    }

    private func evictIfNeeded() {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(at: directoryURL, includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey]) else {
            return
        }
        var rows: [(url: URL, size: Int64, date: Date)] = []
        var total: Int64 = 0
        for u in urls {
            let vals = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = Int64(vals?.fileSize ?? 0)
            total += sz
            rows.append((u, sz, vals?.contentModificationDate ?? .distantPast))
        }
        guard total > maxBytes else { return }
        rows.sort { $0.date < $1.date }
        for row in rows where total > maxBytes {
            try? fm.removeItem(at: row.url)
            total -= row.size
        }
    }
}

struct LyricParseResult: Equatable, Sendable {
    var lines: [LyricLine]
    var isSynced: Bool
}

enum LyricParser {
    static func parse(_ raw: String) -> [LyricLine] {
        parseWithMode(raw).lines
    }

    static func parseWithMode(_ raw: String) -> LyricParseResult {
        let strippedBOM = raw.hasPrefix("\u{FEFF}") ? String(raw.dropFirst()) : raw
        let trimmed = strippedBOM.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return LyricParseResult(lines: [], isSynced: false) }
        if trimmed.contains("<tt") || trimmed.contains("<p ") || trimmed.contains("<p>") {
            let ttml = parseTTML(trimmed)
            if !ttml.isEmpty { return LyricParseResult(lines: ttml, isSynced: true) }
        }
        if trimmed.contains("-->") {
            let srt = parseSRT(trimmed)
            if !srt.isEmpty { return LyricParseResult(lines: srt, isSynced: true) }
        }
        let lrc = parseLRC(trimmed)
        if !lrc.isEmpty {
            return LyricParseResult(lines: lrc, isSynced: true)
        }
        // Fallback: plain unsynced lyrics (embedded ©lyr / USLT or plain text LRC without timestamps)
        let plain = parsePlainText(trimmed)
        return LyricParseResult(lines: plain, isSynced: false)
    }

    private static func parsePlainText(_ raw: String) -> [LyricLine] {
        // Ignore pure HTML error pages so we never show HTML markup as lyrics
        let lower = raw.prefix(200).lowercased()
        if lower.contains("<!doctype html") || lower.contains("<html") || lower.contains("<head>") {
            return []
        }
        let rows = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .split(whereSeparator: \.isNewline)
            .map { String($0).trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && !($0.hasPrefix("[") && $0.hasSuffix("]")) }
        return rows.enumerated().map { idx, text in
            LyricLine(id: idx, time: Double(idx) * 3.0, endTime: Double(idx + 1) * 3.0, text: text, words: [])
        }
    }

    private static func parseLRC(_ raw: String) -> [LyricLine] {
        var lines: [LyricLine] = []
        var offsetSeconds: Double = 0.0
        let offsetRegex = try? NSRegularExpression(pattern: #"^\[offset\s*:\s*([+-]?\d+)\s*\]$"#, options: [.caseInsensitive])
        let linePattern = #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#
        let wordPattern = #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>([^<]*)"#
        let lineRegex = try? NSRegularExpression(pattern: linePattern)
        let wordRegex = try? NSRegularExpression(pattern: wordPattern)

        for rawLine in raw.replacingOccurrences(of: "\r\n", with: "\n").split(whereSeparator: \.isNewline) {
            let line = String(rawLine).trimmingCharacters(in: .whitespaces)
            let ns = line as NSString
            let range = NSRange(location: 0, length: ns.length)

            if let om = offsetRegex?.firstMatch(in: line, range: range), om.numberOfRanges >= 2 {
                let ms = Double(ns.substring(with: om.range(at: 1))) ?? 0
                offsetSeconds = ms / 1000.0
                continue
            }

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
                    let wt = max(0, parseTimestamp(ns: rNS, mRange: wm.range(at: 1), sRange: wm.range(at: 2), fRange: wm.range(at: 3)) - offsetSeconds)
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
                let time = max(0, parseTimestamp(ns: ns, mRange: match.range(at: 1), sRange: match.range(at: 2), fRange: match.range(at: 3)) - offsetSeconds)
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
