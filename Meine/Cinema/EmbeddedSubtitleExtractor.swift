import AVFoundation
import Compression
import CoreMedia
import Foundation

// MARK: - Embedded Subtitle Track Descriptor

struct EmbeddedSubtitleTrackInfo: Identifiable, Hashable, Sendable {
    var id: String
    var trackIndex: Int
    var trackNumber: Int
    var language: String
    var title: String
    var codec: String
    var container: String

    /// True when the codec stores text-based subtitles convertible to `.srt` (false for bitmap PGS/VobSub/DVB).
    var isTextSubtitle: Bool {
        let upper = codec.uppercased()
        if upper.contains("PGS") || upper.contains("VOBSUB") || upper.contains("DVBSUB") || upper.contains("TEXTST") {
            return false
        }
        return true
    }

    var displayLabel: String {
        var parts: [String] = []
        let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanLang = language.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanTitle.isEmpty {
            parts.append(cleanTitle)
        }
        if !cleanLang.isEmpty && cleanLang.lowercased() != "und" {
            if cleanTitle.isEmpty || !cleanTitle.localizedCaseInsensitiveContains(cleanLang) {
                parts.append(cleanLang.uppercased())
            }
        }
        if parts.isEmpty {
            parts.append("Phụ đề #\(trackNumber)")
        }
        if !codec.isEmpty {
            parts.append("[\(codec)]")
        }
        return parts.joined(separator: " · ")
    }
}

// MARK: - Errors

enum EmbeddedSubtitleExtractorError: LocalizedError, Sendable {
    case unreadableFile(String)
    case unsupportedContainer(String)
    case unsupportedCodec(String)
    case trackNotFound
    case noSubtitleCuesFound
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unreadableFile(let detail):
            return "Không thể đọc tệp video: \(detail)"
        case .unsupportedContainer(let ext):
            return "Định dạng \(ext.isEmpty ? "tệp" : ext.uppercased()) chưa hỗ trợ trích xuất phụ đề nhúng."
        case .unsupportedCodec(let codec):
            return "Track phụ đề dạng hình ảnh (\(codec)) không thể xuất trực tiếp sang văn bản SRT."
        case .trackNotFound:
            return "Không tìm thấy track phụ đề đã chọn trong tệp video."
        case .noSubtitleCuesFound:
            return "Không trích xuất được dòng phụ đề nào từ track này."
        case .cancelled:
            return "Đã hủy trích xuất phụ đề."
        }
    }
}

// MARK: - Embedded Subtitle Extractor (MP4 / MOV / M4V + Streaming EBML MKV / WebM)

enum EmbeddedSubtitleExtractor {

    private enum ContainerKind {
        case matroska
        case isoBMFF
    }

    /// Default persistent folder for exported SRT files (`Documents/MeineSubtitles/`).
    static func defaultSubtitlesDirectory() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = docs.appendingPathComponent("MeineSubtitles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    /// Lists all embedded subtitle tracks found inside an MKV, WebM, MP4, MOV, or M4V file.
    static func listTracks(in url: URL) async -> [EmbeddedSubtitleTrackInfo] {
        guard url.isFileURL else { return [] }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        switch detectContainer(at: url) {
        case .matroska:
            return await Task.detached(priority: .userInitiated) {
                (try? MatroskaEBMLParser.listSubtitleTracks(at: url)) ?? []
            }.value
        case .isoBMFF:
            return await listAVFoundationSubtitleTracks(in: url)
        }
    }

    /// Extracts timed `[SubtitleCue]` entries from an embedded subtitle track.
    static func extractCues(
        from url: URL,
        track: EmbeddedSubtitleTrackInfo,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [SubtitleCue] {
        guard url.isFileURL else {
            throw EmbeddedSubtitleExtractorError.unreadableFile("Đường dẫn không phải tệp cục bộ.")
        }
        guard track.isTextSubtitle else {
            throw EmbeddedSubtitleExtractorError.unsupportedCodec(track.codec)
        }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        onProgress?(0.01)
        let cues: [SubtitleCue]
        switch detectContainer(at: url) {
        case .matroska:
            cues = try await Task.detached(priority: .userInitiated) {
                try MatroskaEBMLParser.extractCues(from: url, trackNumber: track.trackNumber, onProgress: onProgress)
            }.value
        case .isoBMFF:
            cues = try await extractAVFoundationCues(from: url, track: track, onProgress: onProgress)
        }

        if Task.isCancelled {
            throw EmbeddedSubtitleExtractorError.cancelled
        }
        guard !cues.isEmpty else {
            throw EmbeddedSubtitleExtractorError.noSubtitleCuesFound
        }
        onProgress?(1.0)
        return cues
    }

    /// Extracts an embedded subtitle track and writes a standard UTF-8 `.srt` file.
    /// Saves alongside the source video when writable (and not ephemeral `/tmp`), otherwise under `Documents/MeineSubtitles/`.
    static func exportSRT(
        from url: URL,
        track: EmbeddedSubtitleTrackInfo,
        destinationURL: URL? = nil,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> URL {
        let cues = try await extractCues(from: url, track: track, onProgress: onProgress)

        if let explicitDest = destinationURL {
            try SubtitleSerializer.writeSRT(cues, to: explicitDest)
            return explicitDest
        }

        let fileName = makeExportFileName(for: url, track: track)
        let parentDir = url.deletingLastPathComponent()
        let tempRoot = URL(fileURLWithPath: NSTemporaryDirectory()).standardizedFileURL.path
        let isEphemeralTemp = parentDir.standardizedFileURL.path.hasPrefix(tempRoot)

        if !isEphemeralTemp && FileManager.default.isWritableFile(atPath: parentDir.path) {
            let alongsideURL = parentDir.appendingPathComponent(fileName)
            do {
                try SubtitleSerializer.writeSRT(cues, to: alongsideURL)
                return alongsideURL
            } catch {
                // Fall back to Documents/MeineSubtitles/ when sandbox forbids sibling writes.
            }
        }

        let fallbackURL = defaultSubtitlesDirectory().appendingPathComponent(fileName)
        try SubtitleSerializer.writeSRT(cues, to: fallbackURL)
        return fallbackURL
    }

    // MARK: - Container Detection & Naming

    private static func detectContainer(at url: URL) -> ContainerKind {
        if let handle = try? FileHandle(forReadingFrom: url) {
            defer { try? handle.close() }
            if let head = try? handle.read(upToCount: 16), head.count >= 4 {
                let b = [UInt8](head)
                // EBML magic header: 0x1A 0x45 0xDF 0xA3
                if b[0] == 0x1A && b[1] == 0x45 && b[2] == 0xDF && b[3] == 0xA3 {
                    return .matroska
                }
            }
        }
        let ext = url.pathExtension.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if ext == "mkv" || ext == "webm" || ext == "mks" || ext == "mk3d" {
            return .matroska
        }
        return .isoBMFF
    }

    private static func makeExportFileName(for videoURL: URL, track: EmbeddedSubtitleTrackInfo) -> String {
        let rawBase = videoURL.deletingPathExtension().lastPathComponent
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_. "))
        let cleanBase = rawBase.unicodeScalars
            .map { allowed.contains($0) ? Character($0) : "_" }
            .reduce(into: "") { $0.append($1) }
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let safeBase = cleanBase.isEmpty ? "subtitle" : cleanBase

        let rawLang = track.language
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .filter { $0.isLetter || $0.isNumber || $0 == "-" }
        let suffix = (!rawLang.isEmpty && rawLang != "und")
            ? "\(rawLang).t\(track.trackNumber)"
            : "track\(track.trackNumber)"
        return "\(safeBase).\(suffix).srt"
    }

    // MARK: - MP4 / MOV / M4V Extraction (AVFoundation + AVAssetReader)

    private static func listAVFoundationSubtitleTracks(in url: URL) async -> [EmbeddedSubtitleTrackInfo] {
        let asset = AVURLAsset(url: url)
        let mediaTypes: [AVMediaType] = [.subtitle, .text, .closedCaption]
        var seenTrackIDs: Set<CMPersistentTrackID> = []
        var tracks: [AVAssetTrack] = []

        for mediaType in mediaTypes {
            if let loaded = try? await asset.loadTracks(withMediaType: mediaType) {
                for track in loaded where seenTrackIDs.insert(track.trackID).inserted {
                    tracks.append(track)
                }
            }
        }
        guard !tracks.isEmpty else { return [] }

        let container: String = {
            switch url.pathExtension.lowercased() {
            case "mov", "qt": return "MOV"
            case "m4v": return "M4V"
            default: return "MP4"
            }
        }()

        var results: [EmbeddedSubtitleTrackInfo] = []
        results.reserveCapacity(tracks.count)

        for (index, avTrack) in tracks.enumerated() {
            let trackID = Int(avTrack.trackID)
            let extLang = try? await avTrack.load(.extendedLanguageTag)
            let codeLang = try? await avTrack.load(.languageCode)
            let lang = extLang ?? codeLang ?? "und"
            let title = await resolveTrackTitle(avTrack) ?? ""
            let formatDescs = (try? await avTrack.load(.formatDescriptions)) ?? []
            let codec: String = {
                if let first = formatDescs.first {
                    return fourCCString(CMFormatDescriptionGetMediaSubType(first))
                }
                return "tx3g"
            }()

            results.append(
                EmbeddedSubtitleTrackInfo(
                    id: "\(container.lowercased())-\(trackID)-\(index)",
                    trackIndex: index,
                    trackNumber: trackID,
                    language: lang,
                    title: title,
                    codec: codec,
                    container: container
                )
            )
        }
        return results
    }

    private static func resolveTrackTitle(_ track: AVAssetTrack) async -> String? {
        let common = (try? await track.load(.commonMetadata)) ?? []
        for item in common where item.commonKey == .commonKeyTitle {
            if let value = try? await item.load(.stringValue) {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        let allMeta = (try? await track.load(.metadata)) ?? []
        for item in allMeta {
            if let keyStr = item.key as? String,
               (keyStr.lowercased().contains("name") || keyStr.lowercased().contains("title")),
               let value = try? await item.load(.stringValue) {
                let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { return trimmed }
            }
        }
        return nil
    }

    private static func extractAVFoundationCues(
        from url: URL,
        track: EmbeddedSubtitleTrackInfo,
        onProgress: (@Sendable (Double) -> Void)?
    ) async throws -> [SubtitleCue] {
        let asset = AVURLAsset(url: url)
        let mediaTypes: [AVMediaType] = [.subtitle, .text, .closedCaption]
        var matchedTrack: AVAssetTrack? = nil
        var allTracks: [AVAssetTrack] = []
        var seen: Set<CMPersistentTrackID> = []

        for mediaType in mediaTypes {
            if let loaded = try? await asset.loadTracks(withMediaType: mediaType) {
                for candidate in loaded where seen.insert(candidate.trackID).inserted {
                    allTracks.append(candidate)
                    if Int(candidate.trackID) == track.trackNumber {
                        matchedTrack = candidate
                    }
                }
            }
        }
        if matchedTrack == nil && track.trackIndex >= 0 && track.trackIndex < allTracks.count {
            matchedTrack = allTracks[track.trackIndex]
        }
        guard let targetTrack = matchedTrack else {
            throw EmbeddedSubtitleExtractorError.trackNotFound
        }

        let totalDuration = (try? await asset.load(.duration))?.seconds ?? 0
        let reader: AVAssetReader
        do {
            reader = try AVAssetReader(asset: asset)
        } catch {
            throw EmbeddedSubtitleExtractorError.unreadableFile(error.localizedDescription)
        }

        let output = AVAssetReaderTrackOutput(track: targetTrack, outputSettings: nil)
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else {
            throw EmbeddedSubtitleExtractorError.unreadableFile("Không thể đọc track phụ đề #\(track.trackNumber).")
        }
        reader.add(output)
        guard reader.startReading() else {
            throw EmbeddedSubtitleExtractorError.unreadableFile(reader.error?.localizedDescription ?? "AVAssetReader không thể khởi chạy.")
        }

        var rawCues: [(start: Double, end: Double?, text: String)] = []
        var lastReportedProgress: Double = 0.01

        while let sampleBuffer = output.copyNextSampleBuffer() {
            if Task.isCancelled {
                reader.cancelReading()
                throw EmbeddedSubtitleExtractorError.cancelled
            }

            let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer).seconds
            let dur = CMSampleBufferGetDuration(sampleBuffer).seconds
            guard pts.isFinite && pts >= 0 else { continue }

            let sampleCodec: String = {
                if let desc = CMSampleBufferGetFormatDescription(sampleBuffer) {
                    return fourCCString(CMFormatDescriptionGetMediaSubType(desc)).lowercased()
                }
                return track.codec.lowercased()
            }()

            guard let dataBuffer = CMSampleBufferGetDataBuffer(sampleBuffer) else { continue }
            let byteCount = CMBlockBufferGetDataLength(dataBuffer)
            guard byteCount > 0 else {
                // Empty sample clears any open cue with indefinite duration.
                if let lastIdx = rawCues.indices.last, rawCues[lastIdx].end == nil, pts > rawCues[lastIdx].start + 0.04 {
                    rawCues[lastIdx].end = pts
                }
                continue
            }

            var payload = [UInt8](repeating: 0, count: byteCount)
            let copyStatus = payload.withUnsafeMutableBytes { rawPtr -> OSStatus in
                guard let base = rawPtr.baseAddress else { return kCMBlockBufferBadLengthParameterErr }
                return CMBlockBufferCopyDataBytes(dataBuffer, atOffset: 0, dataLength: byteCount, destination: base)
            }
            guard copyStatus == kCMBlockBufferNoErr else { continue }

            let decodedText = decodeMP4SamplePayload(payload, codec: sampleCodec)
            if let text = decodedText, !text.isEmpty {
                // Close any previous open-ended cue right before this cue starts.
                if let lastIdx = rawCues.indices.last, rawCues[lastIdx].end == nil {
                    let clampedEnd = max(rawCues[lastIdx].start + 0.3, min(rawCues[lastIdx].start + 5.0, pts))
                    rawCues[lastIdx].end = clampedEnd
                }
                let explicitEnd: Double? = (dur.isFinite && dur > 0.04) ? (pts + dur) : nil
                rawCues.append((start: pts, end: explicitEnd, text: text))
            } else {
                // Empty tx3g (length == 0) or WebVTT vtte box marks explicit end of the preceding cue.
                if let lastIdx = rawCues.indices.last {
                    let prevStart = rawCues[lastIdx].start
                    if pts > prevStart + 0.04 {
                        if let existingEnd = rawCues[lastIdx].end {
                            rawCues[lastIdx].end = min(existingEnd, pts)
                        } else {
                            rawCues[lastIdx].end = pts
                        }
                    }
                }
            }

            if totalDuration > 0 {
                let p = min(0.98, max(0.01, pts / totalDuration))
                if p - lastReportedProgress >= 0.02 {
                    lastReportedProgress = p
                    onProgress?(p)
                }
            }
        }

        if reader.status == .failed && rawCues.isEmpty {
            throw EmbeddedSubtitleExtractorError.unreadableFile(reader.error?.localizedDescription ?? "Lỗi đọc track phụ đề.")
        }

        return finalizeCues(rawCues)
    }

    /// Decodes a single MP4/MOV/M4V subtitle CMSampleBuffer (`tx3g`, `text`, `wvtt`, `stpp`, or plain UTF-8).
    private static func decodeMP4SamplePayload(_ bytes: [UInt8], codec: String) -> String? {
        guard !bytes.isEmpty else { return nil }

        // 1. tx3g / QuickTime text: 2-byte big-endian length prefix + UTF-8 text (+ optional modifier boxes)
        if codec == "tx3g" || codec == "text" {
            guard bytes.count >= 2 else { return nil }
            let textLen = (Int(bytes[0]) << 8) | Int(bytes[1])
            if textLen == 0 {
                return nil
            }
            if 2 + textLen <= bytes.count {
                let slice = Data(bytes[2..<(2 + textLen)])
                let decoded = decodeTextBytes(slice)
                return cleanSubtitleMarkup(decoded)
            }
            // Fallback when sample omits 2-byte length prefix
            let fallback = decodeTextBytes(Data(bytes))
            return cleanSubtitleMarkup(fallback)
        }

        // 2. wvtt (ISO BMFF WebVTT): nested `vttc` -> `payl` boxes or `vtte` empty cue box
        if codec == "wvtt" {
            let parsed = parseWVTTBoxes(bytes)
            guard !parsed.isEmpty else { return nil }
            return cleanSubtitleMarkup(parsed)
        }

        // 3. stpp (TTML XML in MP4)
        if codec == "stpp" {
            let xml = decodeTextBytes(Data(bytes))
            let brNorm = xml.replacingOccurrences(
                of: #"<br\s*/?>"#,
                with: "\n",
                options: [.regularExpression, .caseInsensitive]
            )
            return cleanSubtitleMarkup(brNorm)
        }

        // 4. Plain UTF-8 / generic text sample fallback
        let trimmedBytes = bytes.prefix { $0 != 0 }
        guard !trimmedBytes.isEmpty else { return nil }
        let raw = decodeTextBytes(Data(trimmedBytes))
        return cleanSubtitleMarkup(raw)
    }

    /// Extracts concatenated `payl` UTF-8 text from ISO BMFF WebVTT `vttc` / `payl` boxes.
    private static func parseWVTTBoxes(_ bytes: [UInt8]) -> String {
        var chunks: [String] = []
        var offset = 0
        let total = bytes.count

        while offset + 8 <= total {
            let rawSize = (UInt64(bytes[offset]) << 24)
                | (UInt64(bytes[offset + 1]) << 16)
                | (UInt64(bytes[offset + 2]) << 8)
                | UInt64(bytes[offset + 3])
            let boxType = String(bytes: bytes[(offset + 4)..<(offset + 8)], encoding: .ascii) ?? ""

            var headerLen = 8
            var boxEnd: Int
            if rawSize == 0 {
                boxEnd = total
            } else if rawSize == 1 {
                guard offset + 16 <= total else { break }
                var extSize: UInt64 = 0
                for i in 0..<8 {
                    extSize = (extSize << 8) | UInt64(bytes[offset + 8 + i])
                }
                headerLen = 16
                boxEnd = (extSize > UInt64(total - offset)) ? total : (offset + Int(extSize))
            } else {
                guard rawSize >= 8 else { break }
                boxEnd = (rawSize > UInt64(total - offset)) ? total : (offset + Int(rawSize))
            }

            let bodyStart = offset + headerLen
            if bodyStart <= boxEnd {
                if boxType == "payl" {
                    let text = decodeTextBytes(Data(bytes[bodyStart..<boxEnd]))
                    let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !trimmed.isEmpty {
                        chunks.append(trimmed)
                    }
                } else if boxType == "vttc" {
                    let nested = parseWVTTBoxes(Array(bytes[bodyStart..<boxEnd]))
                    if !nested.isEmpty {
                        chunks.append(nested)
                    }
                }
                // `vtte` (empty cue), `vttx`, `sttg`, `iden` intentionally ignored
            }

            if boxEnd <= offset { break }
            offset = boxEnd
        }

        return chunks.joined(separator: "\n")
    }

    // MARK: - Shared Text Cleaning & Cue Finalization

    fileprivate static func fourCCString(_ code: FourCharCode) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        let printable = bytes.map { (32...126).contains($0) ? $0 : 32 }
        return (String(bytes: printable, encoding: .ascii) ?? "").trimmingCharacters(in: .whitespaces)
    }

    fileprivate static func decodeTextBytes(_ data: Data) -> String {
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        return TextEncodingDecoder.decode(data) ?? String(decoding: data, as: UTF8.self)
    }

    private static let assVectorDrawingRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\{[^}]*\\p[1-9]\d*[^}]*\}[\s\S]*?(?:\{[^}]*\\p0[^}]*\}|$)"#
    )

    fileprivate static func cleanSubtitleMarkup(_ raw: String) -> String {
        var text = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"<br\s*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "\\N", with: "\n")
            .replacingOccurrences(of: "\\n", with: "\n")
            .replacingOccurrences(of: "\\h", with: " ")
        if text.contains("\\p"), let rx = assVectorDrawingRegex {
            let ns = text as NSString
            text = rx.stringByReplacingMatches(in: text, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        text = text.replacingOccurrences(of: #"\{\\[^}]*\}"#, with: "", options: .regularExpression)
        text = text.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        if text.contains("&") {
            text = EditorialMetadataSanitizer.decodeHTMLEntities(text)
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Cleans a single Matroska ASS/SSA block payload (`ReadOrder,Layer,Style,Name,MarginL,MarginR,MarginV,Effect,Text`)
    /// into plain readable subtitle text with vector drawings and `{...}` override tags stripped.
    fileprivate static func cleanMatroskaASSPayload(_ raw: String, commasBeforeText: Int) -> String {
        var working = raw
            .replacingOccurrences(of: "\u{FEFF}", with: "")
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !working.isEmpty else { return "" }

        if working.lowercased().hasPrefix("dialogue:") {
            let payload = String(working.dropFirst("dialogue:".count)).trimmingCharacters(in: .whitespaces)
            let fields = payload.split(separator: ",", maxSplits: 9, omittingEmptySubsequences: false)
            if fields.count >= 10 {
                working = String(fields[9])
            }
        } else if commasBeforeText > 0 {
            let fields = working.split(separator: ",", maxSplits: commasBeforeText, omittingEmptySubsequences: false)
            if fields.count > commasBeforeText {
                working = String(fields[commasBeforeText])
            } else if fields.count >= 9 {
                working = String(fields[8])
            }
        }

        if working.contains("\\p"), let rx = assVectorDrawingRegex {
            let ns = working as NSString
            working = rx.stringByReplacingMatches(in: working, range: NSRange(location: 0, length: ns.length), withTemplate: "")
        }
        working = working.replacingOccurrences(of: #"\{[^}]*\}"#, with: "", options: .regularExpression)
        working = working.replacingOccurrences(of: "\\N", with: "\n")
        working = working.replacingOccurrences(of: "\\n", with: "\n")
        working = working.replacingOccurrences(of: "\\h", with: " ")
        working = working.replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        if working.contains("&") {
            working = EditorialMetadataSanitizer.decodeHTMLEntities(working)
        }
        return working.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    fileprivate static func finalizeCues(_ raw: [(start: Double, end: Double?, text: String)]) -> [SubtitleCue] {
        let sorted = raw
            .filter { $0.start.isFinite && $0.start >= 0 && !$0.text.isEmpty }
            .sorted { $0.start < $1.start }
        var output: [SubtitleCue] = []
        output.reserveCapacity(sorted.count)

        for i in 0..<sorted.count {
            let start = sorted[i].start
            let resolvedEnd: Double
            if let explicit = sorted[i].end, explicit.isFinite, explicit > start + 0.04 {
                resolvedEnd = explicit
            } else {
                let nextStart = (i + 1 < sorted.count) ? sorted[i + 1].start : (start + 4.0)
                let boundedNext = max(start + 0.5, min(nextStart - 0.04, start + 5.0))
                resolvedEnd = boundedNext > start + 0.1 ? boundedNext : (start + 2.5)
            }
            output.append(
                SubtitleCue(
                    id: output.count,
                    start: start,
                    end: resolvedEnd,
                    text: sorted[i].text
                )
            )
        }
        return output
    }
}

// MARK: - Pure-Swift Streaming EBML Parser for MKV / WebM (O(1) RAM)

private enum MatroskaEBMLParser {

    // Core EBML & Matroska Element IDs
    private enum ElementID {
        static let ebml: UInt32                = 0x1A45DFA3
        static let docType: UInt32             = 0x4282
        static let segment: UInt32             = 0x18538067
        static let seekHead: UInt32            = 0x114D9B74
        static let seek: UInt32                = 0x4DBB
        static let seekID: UInt32              = 0x53AB
        static let seekPosition: UInt32        = 0x53AC
        static let info: UInt32                = 0x1549A966
        static let timecodeScale: UInt32       = 0x2AD7B1
        static let duration: UInt32            = 0x4489
        static let tracks: UInt32              = 0x1654AE6B
        static let trackEntry: UInt32          = 0xAE
        static let trackNumber: UInt32         = 0xD7
        static let trackType: UInt32           = 0x83
        static let defaultDuration: UInt32     = 0x23E383
        static let trackName: UInt32           = 0x536E
        static let language: UInt32            = 0x22B59C
        static let languageIETF: UInt32        = 0x22B59D
        static let codecID: UInt32             = 0x86
        static let codecPrivate: UInt32        = 0x63A2
        static let contentEncodings: UInt32    = 0x6D80
        static let contentEncoding: UInt32     = 0x6240
        static let contentCompression: UInt32  = 0x5034
        static let contentCompAlgo: UInt32     = 0x4254
        static let contentCompSettings: UInt32 = 0x4255
        static let cluster: UInt32             = 0x1F43B675
        static let clusterTimecode: UInt32     = 0xE7
        static let simpleBlock: UInt32         = 0xA3
        static let blockGroup: UInt32          = 0xA0
        static let block: UInt32               = 0xA1
        static let blockDuration: UInt32       = 0x9B
        static let cues: UInt32                = 0x1C53BB6B
        static let attachments: UInt32         = 0x1941A469
        static let chapters: UInt32            = 0x1043A770
        static let tags: UInt32                = 0x1254C367
    }

    private static let segmentChildTopIDs: Set<UInt32> = [
        ElementID.ebml,
        ElementID.segment,
        ElementID.seekHead,
        ElementID.info,
        ElementID.tracks,
        ElementID.cluster,
        ElementID.cues,
        ElementID.attachments,
        ElementID.chapters,
        ElementID.tags
    ]

    private struct TrackMetadata {
        var trackNumber: Int = 0
        var trackType: Int = 0
        var language: String = "und"
        var languageIETF: String = ""
        var title: String = ""
        var codecID: String = ""
        var defaultDurationNs: UInt64 = 0
        var codecPrivateData: Data = Data()
        var compressionAlgo: Int? = nil // 0 = zlib, 3 = header stripping
        var compressionSettings: Data = Data()

        var effectiveLanguage: String {
            let ietf = languageIETF.trimmingCharacters(in: .whitespacesAndNewlines)
            if !ietf.isEmpty { return ietf }
            let iso = language.trimmingCharacters(in: .whitespacesAndNewlines)
            return iso.isEmpty ? "und" : iso
        }
    }

    private struct SegmentHeaderMetadata {
        var container: String = "MKV"
        var segmentDataStart: UInt64 = 0
        var segmentEnd: UInt64 = 0
        var timecodeScaleNs: UInt64 = 1_000_000 // Matroska default: 1,000,000 ns (1 ms)
        var subtitleTracks: [TrackMetadata] = []
    }

    // MARK: - Buffered Streaming Reader (256 KB Fixed Window)

    private final class StreamingEBMLReader {
        private let handle: FileHandle
        let fileSize: UInt64
        private var buffer: [UInt8] = []
        private var bufferFileOffset: UInt64 = 0
        private var bufferCursor: Int = 0
        private var handlePosition: UInt64 = 0
        private let chunkSize: Int = 262_144

        init(url: URL) throws {
            let fh = try FileHandle(forReadingFrom: url)
            self.handle = fh
            let size = try fh.seekToEnd()
            try fh.seek(toOffset: 0)
            self.fileSize = size
            self.handlePosition = 0
            self.buffer.reserveCapacity(chunkSize)
        }

        deinit {
            try? handle.close()
        }

        var offset: UInt64 {
            bufferFileOffset + UInt64(bufferCursor)
        }

        var isAtEOF: Bool {
            offset >= fileSize
        }

        func seek(to target: UInt64) throws {
            let clamped = min(target, fileSize)
            let bufferEnd = bufferFileOffset + UInt64(buffer.count)
            if clamped >= bufferFileOffset && clamped <= bufferEnd {
                bufferCursor = Int(clamped - bufferFileOffset)
                return
            }
            try handle.seek(toOffset: clamped)
            handlePosition = clamped
            buffer.removeAll(keepingCapacity: true)
            bufferFileOffset = clamped
            bufferCursor = 0
        }

        func skip(_ byteCount: UInt64) throws {
            guard byteCount > 0 else { return }
            let (dest, overflow) = offset.addingReportingOverflow(byteCount)
            try seek(to: overflow ? fileSize : min(dest, fileSize))
        }

        private func ensureAvailable(_ needed: Int) throws -> Bool {
            guard needed > 0 else { return true }
            while buffer.count - bufferCursor < needed {
                if bufferCursor > 0 {
                    if bufferCursor < buffer.count {
                        buffer.removeFirst(bufferCursor)
                    } else {
                        buffer.removeAll(keepingCapacity: true)
                    }
                    bufferFileOffset += UInt64(bufferCursor)
                    bufferCursor = 0
                }

                let nextDiskOffset = bufferFileOffset + UInt64(buffer.count)
                if nextDiskOffset >= fileSize {
                    return buffer.count >= needed
                }

                if handlePosition != nextDiskOffset {
                    try handle.seek(toOffset: nextDiskOffset)
                    handlePosition = nextDiskOffset
                }

                let missing = needed - buffer.count
                let readSize = max(chunkSize, missing)
                guard let chunk = try handle.read(upToCount: readSize), !chunk.isEmpty else {
                    break
                }
                handlePosition += UInt64(chunk.count)
                buffer.append(contentsOf: chunk)
            }
            return (buffer.count - bufferCursor) >= needed
        }

        func readByte() throws -> UInt8? {
            guard try ensureAvailable(1) else { return nil }
            let value = buffer[bufferCursor]
            bufferCursor += 1
            return value
        }

        func readBytes(_ count: Int) throws -> [UInt8]? {
            guard count >= 0, count <= 32 * 1024 * 1024 else { return nil }
            if count == 0 { return [] }
            guard try ensureAvailable(count) else { return nil }
            let result = Array(buffer[bufferCursor..<(bufferCursor + count)])
            bufferCursor += count
            return result
        }

        func readElementID() throws -> (id: UInt32, length: Int)? {
            guard let b0 = try readByte(), b0 != 0 else { return nil }
            let length = b0.leadingZeroBitCount + 1
            guard (1...4).contains(length) else { return nil }
            var value = UInt32(b0)
            if length > 1 {
                for _ in 1..<length {
                    guard let b = try readByte() else { return nil }
                    value = (value << 8) | UInt32(b)
                }
            }
            return (value, length)
        }

        func readVINTSize() throws -> (size: UInt64?, length: Int)? {
            guard let b0 = try readByte(), b0 != 0 else { return nil }
            let length = b0.leadingZeroBitCount + 1
            guard (1...8).contains(length) else { return nil }
            let firstMask: UInt8 = (length == 8) ? 0x00 : UInt8(0xFF >> length)
            var value = UInt64(b0 & firstMask)
            var allOnes = UInt64(firstMask)
            if length > 1 {
                for _ in 1..<length {
                    guard let b = try readByte() else { return nil }
                    value = (value << 8) | UInt64(b)
                    allOnes = (allOnes << 8) | 0xFF
                }
            }
            if value == allOnes {
                return (nil, length)
            }
            return (value, length)
        }

        func readUInt(byteCount: Int) throws -> UInt64 {
            guard byteCount > 0, byteCount <= 8, let bytes = try readBytes(byteCount) else {
                if byteCount > 8 { try skip(UInt64(byteCount)) }
                return 0
            }
            var result: UInt64 = 0
            for b in bytes {
                result = (result << 8) | UInt64(b)
            }
            return result
        }

        func readString(byteCount: Int) throws -> String {
            guard byteCount > 0, byteCount <= 1_048_576, let bytes = try readBytes(byteCount) else {
                if byteCount > 0 { try skip(UInt64(byteCount)) }
                return ""
            }
            var end = bytes.count
            while end > 0 && bytes[end - 1] == 0 {
                end -= 1
            }
            guard end > 0 else { return "" }
            return EmbeddedSubtitleExtractor.decodeTextBytes(Data(bytes[0..<end]))
        }
    }

    // MARK: - Public Entry Points

    static func listSubtitleTracks(at url: URL) throws -> [EmbeddedSubtitleTrackInfo] {
        let reader = try StreamingEBMLReader(url: url)
        let meta = try readSegmentHeader(using: reader)
        return meta.subtitleTracks.enumerated().map { idx, track in
            EmbeddedSubtitleTrackInfo(
                id: "\(meta.container.lowercased())-\(track.trackNumber)-\(idx)",
                trackIndex: idx,
                trackNumber: track.trackNumber,
                language: track.effectiveLanguage,
                title: track.title,
                codec: track.codecID,
                container: meta.container
            )
        }
    }

    static func extractCues(
        from url: URL,
        trackNumber: Int,
        onProgress: (@Sendable (Double) -> Void)?
    ) throws -> [SubtitleCue] {
        let reader = try StreamingEBMLReader(url: url)
        let meta = try readSegmentHeader(using: reader)

        guard let targetTrack = meta.subtitleTracks.first(where: { $0.trackNumber == trackNumber }) else {
            throw EmbeddedSubtitleExtractorError.trackNotFound
        }

        let upperCodec = targetTrack.codecID.uppercased()
        if upperCodec.contains("PGS") || upperCodec.contains("VOBSUB") || upperCodec.contains("DVBSUB") || upperCodec.contains("TEXTST") {
            throw EmbeddedSubtitleExtractorError.unsupportedCodec(targetTrack.codecID)
        }

        let isASS = upperCodec.contains("ASS") || upperCodec.contains("SSA")
        let commasBeforeText = isASS ? resolveASSBlockCommaCount(codecPrivate: targetTrack.codecPrivateData) : 0
        let scaleSecondsPerUnit = Double(meta.timecodeScaleNs) / 1_000_000_000.0
        let defaultDurationSec: Double? = (targetTrack.defaultDurationNs > 0)
            ? (Double(targetTrack.defaultDurationNs) / 1_000_000_000.0)
            : nil

        // Stream through Segment from its start looking only at Clusters
        try reader.seek(to: meta.segmentDataStart)

        var rawCues: [(start: Double, end: Double?, text: String)] = []
        var lastReportedProgress: Double = 0.02
        let totalBytes = Double(max(1, reader.fileSize))

        while reader.offset < meta.segmentEnd && !reader.isAtEOF {
            if Task.isCancelled {
                throw EmbeddedSubtitleExtractorError.cancelled
            }
            guard let (elemID, _) = try reader.readElementID(),
                  let (elemSize, _) = try reader.readVINTSize() else {
                break
            }
            let dataStart = reader.offset

            if elemID == ElementID.cluster {
                let clusterEnd: UInt64? = elemSize.map { min(meta.segmentEnd, dataStart &+ $0) }
                try parseCluster(
                    reader: reader,
                    clusterEnd: clusterEnd,
                    segmentEnd: meta.segmentEnd,
                    targetTrackNumber: trackNumber,
                    track: targetTrack,
                    isASS: isASS,
                    commasBeforeText: commasBeforeText,
                    scaleSecondsPerUnit: scaleSecondsPerUnit,
                    defaultDurationSec: defaultDurationSec,
                    cuesOut: &rawCues
                )
                if let knownEnd = clusterEnd, reader.offset < knownEnd {
                    try reader.seek(to: knownEnd)
                }
            } else if let size = elemSize {
                try reader.skip(size)
            } else {
                // Unknown-size non-cluster element: cannot safely skip blindly
                break
            }

            let progress = min(0.98, max(0.02, Double(reader.offset) / totalBytes))
            if progress - lastReportedProgress >= 0.02 {
                lastReportedProgress = progress
                onProgress?(progress)
            }
        }

        return EmbeddedSubtitleExtractor.finalizeCues(rawCues)
    }

    // MARK: - Header / SeekHead / Info / Tracks Parsing

    private static func readSegmentHeader(using reader: StreamingEBMLReader) throws -> SegmentHeaderMetadata {
        var meta = SegmentHeaderMetadata()
        try reader.seek(to: 0)

        var foundSegment = false
        while !reader.isAtEOF {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize() else {
                break
            }
            let dataStart = reader.offset

            if id == ElementID.ebml {
                let headerEnd = sizeOpt.map { min(reader.fileSize, dataStart &+ $0) } ?? reader.fileSize
                while reader.offset < headerEnd {
                    guard let (childID, _) = try reader.readElementID(),
                          let (childSizeOpt, _) = try reader.readVINTSize(),
                          let childSize = childSizeOpt else { break }
                    if childID == ElementID.docType {
                        let docType = try reader.readString(byteCount: Int(min(childSize, 64))).lowercased()
                        meta.container = docType.contains("webm") ? "WebM" : "MKV"
                    } else {
                        try reader.skip(childSize)
                    }
                }
                try reader.seek(to: headerEnd)
            } else if id == ElementID.segment {
                meta.segmentDataStart = dataStart
                meta.segmentEnd = sizeOpt.map { min(reader.fileSize, dataStart &+ $0) } ?? reader.fileSize
                foundSegment = true
                break
            } else if let size = sizeOpt {
                try reader.skip(size)
            } else {
                break
            }
        }

        guard foundSegment else {
            throw EmbeddedSubtitleExtractorError.unsupportedContainer("MKV")
        }

        var foundInfo = false
        var foundTracks = false
        var seekInfoPos: UInt64? = nil
        var seekTracksPos: UInt64? = nil

        while reader.offset < meta.segmentEnd && !reader.isAtEOF {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize() else {
                break
            }
            let dataStart = reader.offset

            switch id {
            case ElementID.seekHead:
                if let size = sizeOpt {
                    let end = min(meta.segmentEnd, dataStart &+ size)
                    let seeks = try parseSeekHead(reader: reader, end: end)
                    if seekInfoPos == nil { seekInfoPos = seeks[ElementID.info] }
                    if seekTracksPos == nil { seekTracksPos = seeks[ElementID.tracks] }
                    try reader.seek(to: end)
                }

            case ElementID.info:
                if let size = sizeOpt {
                    let end = min(meta.segmentEnd, dataStart &+ size)
                    meta.timecodeScaleNs = try parseInfoTimecodeScale(reader: reader, end: end)
                    foundInfo = true
                    try reader.seek(to: end)
                }

            case ElementID.tracks:
                if let size = sizeOpt {
                    let end = min(meta.segmentEnd, dataStart &+ size)
                    meta.subtitleTracks = try parseTracks(reader: reader, end: end)
                    foundTracks = true
                    try reader.seek(to: end)
                }

            case ElementID.cluster:
                // Hit media data: if Tracks/Info haven't been seen yet, jump via SeekHead if available!
                if !foundInfo, let pos = seekInfoPos {
                    let absPos = meta.segmentDataStart &+ pos
                    if absPos < meta.segmentEnd {
                        try reader.seek(to: absPos)
                        if let (sID, _) = try reader.readElementID(), sID == ElementID.info,
                           let (sSize, _) = try reader.readVINTSize(), let sz = sSize {
                            meta.timecodeScaleNs = try parseInfoTimecodeScale(reader: reader, end: min(meta.segmentEnd, reader.offset &+ sz))
                            foundInfo = true
                        }
                    }
                }
                if !foundTracks, let pos = seekTracksPos {
                    let absPos = meta.segmentDataStart &+ pos
                    if absPos < meta.segmentEnd {
                        try reader.seek(to: absPos)
                        if let (sID, _) = try reader.readElementID(), sID == ElementID.tracks,
                           let (sSize, _) = try reader.readVINTSize(), let sz = sSize {
                            meta.subtitleTracks = try parseTracks(reader: reader, end: min(meta.segmentEnd, reader.offset &+ sz))
                            foundTracks = true
                        }
                    }
                }
                return meta

            default:
                if let size = sizeOpt {
                    try reader.skip(size)
                } else {
                    return meta
                }
            }

            if foundInfo && foundTracks {
                return meta
            }
        }

        return meta
    }

    private static func parseSeekHead(reader: StreamingEBMLReader, end: UInt64) throws -> [UInt32: UInt64] {
        var result: [UInt32: UInt64] = [:]
        while reader.offset < end {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize(),
                  let size = sizeOpt else { break }
            let childEnd = min(end, reader.offset &+ size)
            if id == ElementID.seek {
                var targetID: UInt32? = nil
                var targetPos: UInt64? = nil
                while reader.offset < childEnd {
                    guard let (fID, _) = try reader.readElementID(),
                          let (fSizeOpt, _) = try reader.readVINTSize(),
                          let fSize = fSizeOpt else { break }
                    if fID == ElementID.seekID && fSize <= 4 {
                        targetID = UInt32(try reader.readUInt(byteCount: Int(fSize)))
                    } else if fID == ElementID.seekPosition && fSize <= 8 {
                        targetPos = try reader.readUInt(byteCount: Int(fSize))
                    } else {
                        try reader.skip(fSize)
                    }
                }
                if let tid = targetID, let pos = targetPos, result[tid] == nil {
                    result[tid] = pos
                }
            }
            try reader.seek(to: childEnd)
        }
        return result
    }

    private static func parseInfoTimecodeScale(reader: StreamingEBMLReader, end: UInt64) throws -> UInt64 {
        var scale: UInt64 = 1_000_000
        while reader.offset < end {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize(),
                  let size = sizeOpt else { break }
            let childEnd = min(end, reader.offset &+ size)
            if id == ElementID.timecodeScale && size <= 8 {
                let parsed = try reader.readUInt(byteCount: Int(size))
                if parsed > 0 { scale = parsed }
            }
            try reader.seek(to: childEnd)
        }
        return scale
    }

    private static func parseTracks(reader: StreamingEBMLReader, end: UInt64) throws -> [TrackMetadata] {
        var subtitleTracks: [TrackMetadata] = []
        while reader.offset < end {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize(),
                  let size = sizeOpt else { break }
            let entryEnd = min(end, reader.offset &+ size)
            if id == ElementID.trackEntry {
                let entry = try parseTrackEntry(reader: reader, end: entryEnd)
                // Matroska TrackType 17 (0x11) == Subtitle
                if entry.trackType == 17 && entry.trackNumber > 0 {
                    subtitleTracks.append(entry)
                }
            }
            try reader.seek(to: entryEnd)
        }
        return subtitleTracks
    }

    private static func parseTrackEntry(reader: StreamingEBMLReader, end: UInt64) throws -> TrackMetadata {
        var track = TrackMetadata()
        while reader.offset < end {
            guard let (id, _) = try reader.readElementID(),
                  let (sizeOpt, _) = try reader.readVINTSize(),
                  let size = sizeOpt else { break }
            let fieldEnd = min(end, reader.offset &+ size)

            switch id {
            case ElementID.trackNumber:
                track.trackNumber = Int(try reader.readUInt(byteCount: Int(min(size, 8))))
            case ElementID.trackType:
                track.trackType = Int(try reader.readUInt(byteCount: Int(min(size, 8))))
            case ElementID.defaultDuration:
                track.defaultDurationNs = try reader.readUInt(byteCount: Int(min(size, 8)))
            case ElementID.trackName:
                track.title = try reader.readString(byteCount: Int(min(size, 4096)))
            case ElementID.language:
                track.language = try reader.readString(byteCount: Int(min(size, 64)))
            case ElementID.languageIETF:
                track.languageIETF = try reader.readString(byteCount: Int(min(size, 64)))
            case ElementID.codecID:
                track.codecID = try reader.readString(byteCount: Int(min(size, 128)))
            case ElementID.codecPrivate:
                if size <= 2_097_152, let bytes = try reader.readBytes(Int(size)) {
                    track.codecPrivateData = Data(bytes)
                }
            case ElementID.contentEncodings:
                parseContentEncodings(reader: reader, end: fieldEnd, track: &track)
            default:
                break
            }
            try reader.seek(to: fieldEnd)
        }
        return track
    }

    private static func parseContentEncodings(reader: StreamingEBMLReader, end: UInt64, track: inout TrackMetadata) {
        while reader.offset < end {
            guard let (id, _) = try? reader.readElementID(),
                  let (sizeOpt, _) = try? reader.readVINTSize(),
                  let size = sizeOpt else { break }
            let childEnd = min(end, reader.offset &+ size)
            if id == ElementID.contentEncoding {
                while reader.offset < childEnd {
                    guard let (eID, _) = try? reader.readElementID(),
                          let (eSizeOpt, _) = try? reader.readVINTSize(),
                          let eSize = eSizeOpt else { break }
                    let compEnd = min(childEnd, reader.offset &+ eSize)
                    if eID == ElementID.contentCompression {
                        // Matroska default ContentCompAlgo when omitted inside ContentCompression is 0 (zlib)
                        var algo = 0
                        var settings = Data()
                        while reader.offset < compEnd {
                            guard let (cID, _) = try? reader.readElementID(),
                                  let (cSizeOpt, _) = try? reader.readVINTSize(),
                                  let cSize = cSizeOpt else { break }
                            let leafEnd = min(compEnd, reader.offset &+ cSize)
                            if cID == ElementID.contentCompAlgo {
                                algo = Int((try? reader.readUInt(byteCount: Int(min(cSize, 8)))) ?? 0)
                            } else if cID == ElementID.contentCompSettings, cSize <= 65_536,
                                      let bytes = try? reader.readBytes(Int(cSize)) {
                                settings = Data(bytes)
                            }
                            try? reader.seek(to: leafEnd)
                        }
                        track.compressionAlgo = algo
                        track.compressionSettings = settings
                    }
                    try? reader.seek(to: compEnd)
                }
            }
            try? reader.seek(to: childEnd)
        }
    }

    // MARK: - Cluster & Block Parsing

    private static func parseCluster(
        reader: StreamingEBMLReader,
        clusterEnd: UInt64?,
        segmentEnd: UInt64,
        targetTrackNumber: Int,
        track: TrackMetadata,
        isASS: Bool,
        commasBeforeText: Int,
        scaleSecondsPerUnit: Double,
        defaultDurationSec: Double?,
        cuesOut: inout [(start: Double, end: Double?, text: String)]
    ) throws {
        var clusterTimecode: UInt64 = 0
        let limit = clusterEnd ?? segmentEnd

        while reader.offset < limit && !reader.isAtEOF {
            if Task.isCancelled {
                throw EmbeddedSubtitleExtractorError.cancelled
            }
            let elemStart = reader.offset
            guard let (id, _) = try reader.readElementID() else { break }

            // Unknown-size Cluster ends as soon as the next Segment-level element begins
            if clusterEnd == nil && segmentChildTopIDs.contains(id) {
                try reader.seek(to: elemStart)
                break
            }

            guard let (sizeOpt, _) = try reader.readVINTSize() else { break }
            guard let size = sizeOpt else { break }
            let dataStart = reader.offset
            let (rawElemEnd, elemOverflow) = dataStart.addingReportingOverflow(size)
            let elemEnd = elemOverflow ? limit : min(limit, rawElemEnd)

            switch id {
            case ElementID.clusterTimecode:
                clusterTimecode = try reader.readUInt(byteCount: Int(min(size, 8)))

            case ElementID.simpleBlock:
                // Fast-path: peek TrackNumber VINT first and skip 99.9% of video/audio blocks in O(1)
                if size >= 4, size <= 4_194_304,
                   let (blockTrackNumOpt, trackLen) = try reader.readVINTSize(),
                   let blockTrackNum = blockTrackNumOpt,
                   Int(blockTrackNum) == targetTrackNumber {
                    let remaining = Int(size) - trackLen
                    if remaining >= 3, let rest = try reader.readBytes(remaining) {
                        appendBlockFrames(
                            restBytes: rest,
                            clusterTimecode: clusterTimecode,
                            explicitDurationSec: defaultDurationSec,
                            track: track,
                            isASS: isASS,
                            commasBeforeText: commasBeforeText,
                            scaleSecondsPerUnit: scaleSecondsPerUnit,
                            cuesOut: &cuesOut
                        )
                    }
                }

            case ElementID.blockGroup:
                var matchedBlockRest: [UInt8]? = nil
                var blockDurationUnits: UInt64? = nil
                var nonMatchingTrack = false

                while reader.offset < elemEnd {
                    guard let (childID, _) = try reader.readElementID(),
                          let (childSizeOpt, _) = try reader.readVINTSize(),
                          let childSize = childSizeOpt else { break }
                    let (rawChildEnd, childOverflow) = reader.offset.addingReportingOverflow(childSize)
                    let childEnd = childOverflow ? elemEnd : min(elemEnd, rawChildEnd)

                    if childID == ElementID.block {
                        if childSize >= 4, childSize <= 4_194_304,
                           let (bTrackOpt, trackLen) = try reader.readVINTSize(),
                           let bTrack = bTrackOpt {
                            if Int(bTrack) == targetTrackNumber {
                                let rem = Int(childSize) - trackLen
                                if rem >= 3 {
                                    matchedBlockRest = try reader.readBytes(rem)
                                }
                            } else {
                                nonMatchingTrack = true
                                break
                            }
                        }
                    } else if childID == ElementID.blockDuration && !nonMatchingTrack {
                        blockDurationUnits = try reader.readUInt(byteCount: Int(min(childSize, 8)))
                    }
                    try reader.seek(to: childEnd)
                }

                if let blockRest = matchedBlockRest, !nonMatchingTrack {
                    let durationSec: Double? = {
                        if let durUnits = blockDurationUnits, durUnits > 0 {
                            return Double(durUnits) * scaleSecondsPerUnit
                        }
                        return defaultDurationSec
                    }()
                    appendBlockFrames(
                        restBytes: blockRest,
                        clusterTimecode: clusterTimecode,
                        explicitDurationSec: durationSec,
                        track: track,
                        isASS: isASS,
                        commasBeforeText: commasBeforeText,
                        scaleSecondsPerUnit: scaleSecondsPerUnit,
                        cuesOut: &cuesOut
                    )
                }

            default:
                break
            }

            try reader.seek(to: elemEnd)
        }
    }

    private static func appendBlockFrames(
        restBytes: [UInt8],
        clusterTimecode: UInt64,
        explicitDurationSec: Double?,
        track: TrackMetadata,
        isASS: Bool,
        commasBeforeText: Int,
        scaleSecondsPerUnit: Double,
        cuesOut: inout [(start: Double, end: Double?, text: String)]
    ) {
        guard restBytes.count >= 3 else { return }
        let relRaw = (UInt16(restBytes[0]) << 8) | UInt16(restBytes[1])
        let relTime = Int16(bitPattern: relRaw)
        let flags = restBytes[2]
        let lacing = (flags >> 1) & 0x03

        let absUnits = Int64(clusterTimecode) + Int64(relTime)
        let startSec = max(0.0, Double(absUnits) * scaleSecondsPerUnit)
        let endSec: Double? = explicitDurationSec.map { startSec + max(0.05, $0) }

        let frames = extractLacedFrames(from: restBytes, payloadStart: 3, lacing: lacing)
        for frame in frames {
            let decodedData = decompressTrackPayload(frame, track: track)
            guard !decodedData.isEmpty else { continue }
            let rawText = EmbeddedSubtitleExtractor.decodeTextBytes(decodedData)
            let cleanText = isASS
                ? EmbeddedSubtitleExtractor.cleanMatroskaASSPayload(rawText, commasBeforeText: commasBeforeText)
                : EmbeddedSubtitleExtractor.cleanSubtitleMarkup(rawText)
            guard !cleanText.isEmpty else { continue }
            cuesOut.append((start: startSec, end: endSec, text: cleanText))
        }
    }

    private static func extractLacedFrames(from bytes: [UInt8], payloadStart: Int, lacing: UInt8) -> [Data] {
        guard payloadStart < bytes.count else { return [] }
        if lacing == 0 {
            return [Data(bytes[payloadStart..<bytes.count])]
        }

        let frameCount = Int(bytes[payloadStart]) + 1
        var cursor = payloadStart + 1
        guard frameCount >= 1, cursor < bytes.count else { return [] }

        switch lacing {
        case 1: // Xiph lacing
            var sizes: [Int] = []
            sizes.reserveCapacity(frameCount)
            for _ in 0..<(frameCount - 1) {
                var sum = 0
                while cursor < bytes.count {
                    let b = Int(bytes[cursor])
                    cursor += 1
                    sum += b
                    if b != 255 { break }
                }
                sizes.append(sum)
            }
            var frames: [Data] = []
            for sz in sizes {
                guard cursor + sz <= bytes.count else { break }
                frames.append(Data(bytes[cursor..<(cursor + sz)]))
                cursor += sz
            }
            if cursor < bytes.count {
                frames.append(Data(bytes[cursor..<bytes.count]))
            }
            return frames

        case 2: // Fixed-size lacing
            let remaining = bytes.count - cursor
            let eachSize = remaining / frameCount
            guard eachSize > 0 else { return [] }
            var frames: [Data] = []
            for i in 0..<frameCount {
                let s = cursor + i * eachSize
                let e = min(bytes.count, s + eachSize)
                if s < e { frames.append(Data(bytes[s..<e])) }
            }
            return frames

        case 3: // EBML lacing
            guard let (firstSize, nextCursor) = readInlineVINT(bytes: bytes, offset: cursor) else {
                return [Data(bytes[payloadStart..<bytes.count])]
            }
            cursor = nextCursor
            var sizes: [Int] = [Int(firstSize)]
            var prev = Int64(firstSize)
            for _ in 1..<(frameCount - 1) {
                guard let (deltaUnsigned, deltaLen, nextPos) = readInlineVINTWithLen(bytes: bytes, offset: cursor) else {
                    break
                }
                cursor = nextPos
                let bias: Int64 = (1 << (7 * deltaLen - 1)) - 1
                let signedDelta = Int64(deltaUnsigned) - bias
                prev += signedDelta
                guard prev >= 0 else { break }
                sizes.append(Int(prev))
            }
            var frames: [Data] = []
            for sz in sizes {
                guard sz >= 0, cursor + sz <= bytes.count else { break }
                frames.append(Data(bytes[cursor..<(cursor + sz)]))
                cursor += sz
            }
            if cursor < bytes.count {
                frames.append(Data(bytes[cursor..<bytes.count]))
            }
            return frames

        default:
            return [Data(bytes[payloadStart..<bytes.count])]
        }
    }

    private static func readInlineVINT(bytes: [UInt8], offset: Int) -> (UInt64, Int)? {
        guard let (val, _, next) = readInlineVINTWithLen(bytes: bytes, offset: offset) else { return nil }
        return (val, next)
    }

    private static func readInlineVINTWithLen(bytes: [UInt8], offset: Int) -> (UInt64, Int, Int)? {
        guard offset < bytes.count else { return nil }
        let b0 = bytes[offset]
        guard b0 != 0 else { return nil }
        let len = b0.leadingZeroBitCount + 1
        guard (1...8).contains(len), offset + len <= bytes.count else { return nil }
        let mask: UInt8 = (len == 8) ? 0x00 : UInt8(0xFF >> len)
        var value = UInt64(b0 & mask)
        for i in 1..<len {
            value = (value << 8) | UInt64(bytes[offset + i])
        }
        return (value, len, offset + len)
    }

    // MARK: - Track ContentCompression & ASS CodecPrivate Helpers

    private static func decompressTrackPayload(_ data: Data, track: TrackMetadata) -> Data {
        guard let algo = track.compressionAlgo else { return data }
        switch algo {
        case 3: // Header Stripping
            var combined = track.compressionSettings
            combined.append(data)
            return combined
        case 0: // zlib (RFC 1950 header + raw deflate + Adler-32 trailer)
            return inflateZlib(data) ?? data
        default:
            return data
        }
    }

    private static func inflateZlib(_ data: Data) -> Data? {
        let bytes = [UInt8](data)
        guard bytes.count >= 2 else { return nil }
        var deflateSlice = data
        if bytes.count > 6,
           (bytes[0] & 0x0F) == 8,
           ((Int(bytes[0]) << 8) | Int(bytes[1])) % 31 == 0 {
            let headerLen = (bytes[1] & 0x20) != 0 ? 6 : 2
            let bodyEnd = bytes.count - 4
            if headerLen < bodyEnd {
                deflateSlice = data.subdata(in: headerLen..<bodyEnd)
            }
        }
        if let inflated = inflateRawDeflate(deflateSlice) {
            return inflated
        }
        return inflateRawDeflate(data)
    }

    private static func inflateRawDeflate(_ compressed: Data) -> Data? {
        guard !compressed.isEmpty else { return Data() }
        var capacity = min(max(compressed.count * 6, 4096), 4 * 1024 * 1024)
        for _ in 0..<4 {
            var out = Data(count: capacity)
            let count: Int = compressed.withUnsafeBytes { src in
                guard let srcBase = src.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return out.withUnsafeMutableBytes { dst in
                    guard let dstBase = dst.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                    return compression_decode_buffer(dstBase, capacity, srcBase, compressed.count, nil, COMPRESSION_ZLIB)
                }
            }
            if count > 0 && count < capacity {
                out.count = count
                return out
            }
            if count == capacity && capacity < 8 * 1024 * 1024 {
                capacity *= 2
                continue
            }
            if count > 0 {
                out.count = count
                return out
            }
            break
        }
        return nil
    }

    /// Computes how many commas precede `Text` in Matroska ASS/SSA blocks (`ReadOrder` replaces `Start` & `End`).
    private static func resolveASSBlockCommaCount(codecPrivate: Data) -> Int {
        guard !codecPrivate.isEmpty else { return 8 }
        let header = EmbeddedSubtitleExtractor.decodeTextBytes(codecPrivate)
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var inEvents = false
        for rawLine in header.split(separator: "\n") {
            let line = String(rawLine).trimmingCharacters(in: .whitespacesAndNewlines)
            if line.caseInsensitiveCompare("[Events]") == .orderedSame {
                inEvents = true
                continue
            }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                inEvents = false
                continue
            }
            if inEvents && line.lowercased().hasPrefix("format:") {
                let cols = line.dropFirst("format:".count)
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                if let textIdx = cols.firstIndex(of: "text") {
                    var removedBeforeText = 0
                    if let sIdx = cols.firstIndex(of: "start"), sIdx < textIdx { removedBeforeText += 1 }
                    if let eIdx = cols.firstIndex(of: "end"), eIdx < textIdx { removedBeforeText += 1 }
                    // Matroska prepends `ReadOrder` (+1) and omits `Start`/`End` (-removedBeforeText)
                    return max(0, textIdx - removedBeforeText + 1)
                }
            }
        }
        return 8
    }
}
