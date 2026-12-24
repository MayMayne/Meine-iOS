import CryptoKit
import Foundation
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - UserSavedLyricsStore (Disk-Backed .lrc Store & Sidecar Helper)

enum UserSavedLyricsStore {
    private static let folderName = "MeineSavedLyrics"

    static func directoryURL() -> URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = base.appendingPathComponent(folderName, isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func stableKey(trackID: String, trackURL: URL? = nil) -> String {
        let trimmedID = trackID.trimmingCharacters(in: .whitespacesAndNewlines)
        let seed: String
        if !trimmedID.isEmpty {
            seed = trimmedID
        } else if let trackURL {
            seed = trackURL.standardizedFileURL.absoluteString
        } else {
            seed = "meine-default-track"
        }
        let digest = SHA256.hash(data: Data(seed.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    static func storedFileURL(trackID: String, trackURL: URL? = nil) -> URL {
        let key = stableKey(trackID: trackID, trackURL: trackURL)
        return directoryURL().appendingPathComponent("\(key).lrc")
    }

    @discardableResult
    static func save(_ lyricsText: String, trackID: String, trackURL: URL? = nil) throws -> URL {
        let dest = storedFileURL(trackID: trackID, trackURL: trackURL)
        let normalized = lyricsText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        try Data(normalized.utf8).write(to: dest, options: .atomic)
        return dest
    }

    static func load(trackID: String, trackURL: URL? = nil) -> String? {
        let file = storedFileURL(trackID: trackID, trackURL: trackURL)
        guard FileManager.default.fileExists(atPath: file.path),
              let data = try? Data(contentsOf: file),
              let text = String(data: data, encoding: .utf8),
              !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            return nil
        }
        return text
    }

    static func hasSavedLyrics(trackID: String, trackURL: URL? = nil) -> Bool {
        let file = storedFileURL(trackID: trackID, trackURL: trackURL)
        return FileManager.default.fileExists(atPath: file.path)
    }

    static func remove(trackID: String, trackURL: URL? = nil) {
        let file = storedFileURL(trackID: trackID, trackURL: trackURL)
        try? FileManager.default.removeItem(at: file)
    }

    /// Saves a `.lrc` sidecar file right beside a local audio file (`song.mp3` -> `song.lrc`).
    @discardableResult
    static func saveSidecarLRC(_ lyricsText: String, alongside audioURL: URL) throws -> URL {
        guard audioURL.isFileURL else {
            throw AudioEmbeddedLyricsError.notLocalFile
        }
        let accessed = audioURL.startAccessingSecurityScopedResource()
        defer { if accessed { audioURL.stopAccessingSecurityScopedResource() } }

        let parentDir = audioURL.deletingLastPathComponent()
        let parentAccessed = parentDir.startAccessingSecurityScopedResource()
        defer { if parentAccessed { parentDir.stopAccessingSecurityScopedResource() } }

        let sidecarURL = audioURL.deletingPathExtension().appendingPathExtension("lrc")
        let normalized = lyricsText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        try Data(normalized.utf8).write(to: sidecarURL, options: .atomic)
        return sidecarURL
    }

    static func loadSidecarLRC(alongside audioURL: URL) -> String? {
        guard audioURL.isFileURL else { return nil }
        let accessed = audioURL.startAccessingSecurityScopedResource()
        defer { if accessed { audioURL.stopAccessingSecurityScopedResource() } }
        let sidecarURL = audioURL.deletingPathExtension().appendingPathExtension("lrc")
        guard FileManager.default.fileExists(atPath: sidecarURL.path),
              let data = try? Data(contentsOf: sidecarURL) else {
            return nil
        }
        return String(data: data, encoding: .utf8)
    }

    /// Serializes parsed `LyricLine` values back into clean standard LRC / ELRC text.
    static func serializeToLRC(lines: [LyricLine]) -> String {
        guard !lines.isEmpty else { return "" }
        let hasSync = LyricParser.hasRealAdvancingTimestamps(lines)
        var out: [String] = []
        out.reserveCapacity(lines.count)
        for line in lines {
            if !hasSync {
                out.append(line.text)
            } else if line.words.count >= 2 {
                let prefix = LRCTimestampTools.formatTimestamp(line.time)
                let body = line.words.map { w in
                    "\(LRCTimestampTools.formatWordTimestamp(w.time))\(w.displaySegment)"
                }.joined()
                out.append(prefix + body)
            } else {
                out.append("\(LRCTimestampTools.formatTimestamp(line.time))\(line.text)")
            }
        }
        return out.joined(separator: "\n")
    }
}

// MARK: - LRC Timestamp Formatting & Manipulation Tools

enum LRCTimestampTools {
    private static let lineTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"\[(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?\]"#,
        options: []
    )
    private static let wordTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"<(\d{1,3}):(\d{1,2})(?:[.:](\d{1,3}))?>"#,
        options: []
    )
    private static let leadingLineTagRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"^(\s*(?:\[\d{1,3}:\d{1,2}(?:[.:]\d{1,3})?\]\s*)+)"#,
        options: []
    )

    static func formatTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds.isFinite ? seconds : 0)
        let totalCentis = Int((clamped * 100.0).rounded())
        let mins = totalCentis / 6000
        let secs = (totalCentis % 6000) / 100
        let centis = totalCentis % 100
        return String(format: "[%02d:%02d.%02d]", mins, secs, centis)
    }

    static func formatWordTimestamp(_ seconds: Double) -> String {
        let clamped = max(0, seconds.isFinite ? seconds : 0)
        let totalCentis = Int((clamped * 100.0).rounded())
        let mins = totalCentis / 6000
        let secs = (totalCentis % 6000) / 100
        let centis = totalCentis % 100
        return String(format: "<%02d:%02d.%02d>", mins, secs, centis)
    }

    static func shiftTimestamps(in text: String, by deltaSeconds: Double) -> String {
        let afterLine = replaceTimestamps(in: text, regex: lineTagRegex, delta: deltaSeconds, wordStyle: false)
        return replaceTimestamps(in: afterLine, regex: wordTagRegex, delta: deltaSeconds, wordStyle: true)
    }

    static func autoFormat(_ text: String) -> String {
        let normalizedNewlines = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        let normalizedTags = replaceTimestamps(
            in: replaceTimestamps(in: normalizedNewlines, regex: lineTagRegex, delta: 0, wordStyle: false),
            regex: wordTagRegex,
            delta: 0,
            wordStyle: true
        )
        let lines = normalizedTags.components(separatedBy: "\n").map { rawLine -> String in
            let trimmedRight = rawLine.replacingOccurrences(of: #"[ \t]+$"#, with: "", options: .regularExpression)
            // Collapse redundant whitespace right after closing bracket `]`
            return trimmedRight.replacingOccurrences(of: #"\]\s{2,}"#, with: "] ", options: .regularExpression)
        }
        return lines.joined(separator: "\n")
    }

    static func stampLine(at lineIndex: Int, with seconds: Double, in text: String) -> (text: String, nextLineIndex: Int) {
        let normalized = text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
        var lines = normalized.components(separatedBy: "\n")
        let tag = formatTimestamp(seconds)
        if lines.isEmpty {
            return (tag + " ", 0)
        }
        let safeIdx = min(max(0, lineIndex), lines.count - 1)
        let line = lines[safeIdx]
        let nsLine = line as NSString
        let stripped: String
        if let rx = leadingLineTagRegex,
           let match = rx.firstMatch(in: line, range: NSRange(location: 0, length: nsLine.length)) {
            stripped = nsLine.substring(from: match.range.upperBound)
        } else {
            stripped = line.trimmingCharacters(in: .whitespaces)
        }
        lines[safeIdx] = "\(tag)\(stripped)"
        let next = min(safeIdx + 1, max(0, lines.count - 1))
        return (lines.joined(separator: "\n"), next)
    }

    private static func replaceTimestamps(
        in input: String,
        regex: NSRegularExpression?,
        delta: Double,
        wordStyle: Bool
    ) -> String {
        guard let regex else { return input }
        let ns = input as NSString
        let matches = regex.matches(in: input, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return input }

        let mutable = NSMutableString(string: input)
        for match in matches.reversed() {
            guard match.numberOfRanges >= 3 else { continue }
            let mStr = ns.substring(with: match.range(at: 1))
            let sStr = ns.substring(with: match.range(at: 2))
            guard let mins = Int(mStr), let secs = Int(sStr) else { continue }
            var frac = 0.0
            if match.numberOfRanges >= 4, match.range(at: 3).location != NSNotFound {
                let fStr = ns.substring(with: match.range(at: 3))
                if let fVal = Double(fStr) {
                    switch fStr.count {
                    case 1: frac = fVal / 10.0
                    case 2: frac = fVal / 100.0
                    default: frac = fVal / 1000.0
                    }
                }
            }
            let total = max(0.0, Double(mins) * 60.0 + Double(secs) + frac + delta)
            let formatted = wordStyle ? formatWordTimestamp(total) : formatTimestamp(total)
            mutable.replaceCharacters(in: match.range, with: formatted)
        }
        return mutable as String
    }
}

// MARK: - Pure-Swift Atomic Binary Embedded Lyrics Writer (MP3 / M4A-MP4-M4B / FLAC)

enum AudioEmbeddedLyricsError: LocalizedError, Sendable {
    case notLocalFile
    case fileNotFound
    case emptyLyrics
    case unsupportedFormat(String)
    case corruptedContainer(String)
    case payloadTooLarge
    case offsetOverflow
    case ioFailure(String)

    var errorDescription: String? {
        switch self {
        case .notLocalFile:
            return "Chỉ hỗ trợ ghi nhúng lời vào tệp âm thanh lưu cục bộ trên máy."
        case .fileNotFound:
            return "Không tìm thấy tệp âm thanh gốc."
        case .emptyLyrics:
            return "Nội dung lời bài hát đang trống."
        case .unsupportedFormat(let ext):
            return "Định dạng '\(ext.uppercased())' chưa hỗ trợ ghi nhúng lời (hỗ trợ MP3, M4A/MP4/M4B, FLAC)."
        case .corruptedContainer(let detail):
            return "Cấu trúc tệp âm thanh không hợp lệ (\(detail))."
        case .payloadTooLarge:
            return "Kích thước lời bài hát hoặc khối metadata vượt quá giới hạn chuẩn định dạng."
        case .offsetOverflow:
            return "Tệp MP4/M4A quá lớn cho bảng chỉ mục 32-bit stco."
        case .ioFailure(let detail):
            return "Không thể ghi tệp âm thanh: \(detail)"
        }
    }
}

enum AudioEmbeddedLyricsWriter {
    enum SupportedContainer: String, Sendable {
        case mp3
        case mp4
        case flac

        var displayLabel: String {
            switch self {
            case .mp3: return "MP3 (ID3v2 USLT)"
            case .mp4: return "M4A/MP4 (©lyr)"
            case .flac: return "FLAC (Vorbis LYRICS)"
            }
        }
    }

    private static let streamChunkSize = 262_144 // 256 KB streaming chunks (zero OOM on large lossless files)
    private static let maxInMemoryMetadataBytes = 64 * 1024 * 1024

    static func detectContainer(for url: URL) -> SupportedContainer? {
        guard url.isFileURL else { return nil }
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        if let fh = try? FileHandle(forReadingFrom: url) {
            defer { try? fh.close() }
            if let head = try? fh.read(upToCount: 16), head.count >= 4 {
                if head[0] == 0x66, head[1] == 0x4C, head[2] == 0x61, head[3] == 0x43 { // "fLaC"
                    return .flac
                }
                if head.count >= 8,
                   head[4] == 0x66, head[5] == 0x74, head[6] == 0x79, head[7] == 0x70 { // "ftyp"
                    return .mp4
                }
                if head[0] == 0x49, head[1] == 0x44, head[2] == 0x33 { // "ID3"
                    // Check if FLAC wrapped behind a leading ID3 tag
                    let ext = url.pathExtension.lowercased()
                    if ext == "flac" { return .flac }
                    return .mp3
                }
                if head[0] == 0xFF, (head[1] & 0xE0) == 0xE0 { // Raw MPEG audio sync
                    return .mp3
                }
            }
        }

        switch url.pathExtension.lowercased() {
        case "mp3": return .mp3
        case "m4a", "mp4", "m4b", "m4p", "aac": return .mp4
        case "flac": return .flac
        default: return nil
        }
    }

    static func canEmbed(url: URL?) -> Bool {
        guard let url, url.isFileURL else { return false }
        return detectContainer(for: url) != nil
    }

    static func embedLyricsAsync(_ lyrics: String, into url: URL) async throws -> SupportedContainer {
        try await Task.detached(priority: .userInitiated) {
            try embedLyrics(lyrics, into: url)
        }.value
    }

    @discardableResult
    static func embedLyrics(_ lyrics: String, into url: URL) throws -> SupportedContainer {
        guard url.isFileURL else { throw AudioEmbeddedLyricsError.notLocalFile }
        let cleanedLyrics = lyrics
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanedLyrics.isEmpty else { throw AudioEmbeddedLyricsError.emptyLyrics }

        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let parentDir = url.deletingLastPathComponent()
        let parentAccessed = parentDir.startAccessingSecurityScopedResource()
        defer { if parentAccessed { parentDir.stopAccessingSecurityScopedResource() } }

        guard FileManager.default.fileExists(atPath: url.path) else {
            throw AudioEmbeddedLyricsError.fileNotFound
        }
        guard let container = detectContainer(for: url) else {
            throw AudioEmbeddedLyricsError.unsupportedFormat(url.pathExtension)
        }

        switch container {
        case .mp3:
            try embedMP3Lyrics(cleanedLyrics, into: url)
        case .mp4:
            try embedMP4Lyrics(cleanedLyrics, into: url)
        case .flac:
            try embedFLACLyrics(cleanedLyrics, into: url)
        }
        return container
    }

    // MARK: - 1) MP3 ID3v2.3 / ID3v2.4 USLT Atomic Writer

    private static func embedMP3Lyrics(_ lyrics: String, into url: URL) throws {
        let srcFH = try FileHandle(forReadingFrom: url)
        defer { try? srcFH.close() }

        let fileSize = try fileByteSize(of: url)
        guard fileSize > 0 else { throw AudioEmbeddedLyricsError.corruptedContainer("tệp rỗng") }

        try srcFH.seek(toOffset: 0)
        let header10 = (try srcFH.read(upToCount: 10)) ?? Data()

        var targetMajor: UInt8 = 4
        var preservedFrames = Data()
        var audioPayloadOffset: UInt64 = 0

        if header10.count == 10, header10[0] == 0x49, header10[1] == 0x44, header10[2] == 0x33 { // "ID3"
            let major = header10[3]
            let flags = header10[5]
            let tagSize = decodeSyncsafe32(header10, at: 6)
            let hasFooter = (major == 4) && ((flags & 0x10) != 0)
            let totalHeaderRegion = UInt64(10 + tagSize + (hasFooter ? 10 : 0))

            if (major == 2 || major == 3 || major == 4),
               tagSize >= 0,
               tagSize <= maxInMemoryMetadataBytes,
               totalHeaderRegion <= fileSize {
                targetMajor = major
                audioPayloadOffset = totalHeaderRegion
                if tagSize > 0 {
                    let rawBody = (try srcFH.read(upToCount: tagSize)) ?? Data()
                    let body = ((flags & 0x80) != 0) ? deunsynchronizeID3(rawBody) : rawBody
                    preservedFrames = extractNonLyricsID3Frames(from: body, major: major, flags: flags)
                }
            } else {
                throw AudioEmbeddedLyricsError.corruptedContainer("ID3v2 header không hợp lệ")
            }
        }

        let usltFrame = buildID3LyricsFrame(lyrics: lyrics, major: targetMajor)
        var newTagBody = Data(capacity: preservedFrames.count + usltFrame.count)
        newTagBody.append(preservedFrames)
        newTagBody.append(usltFrame)

        guard newTagBody.count <= 0x0FFF_FFFF else {
            throw AudioEmbeddedLyricsError.payloadTooLarge
        }

        var newHeader = Data(capacity: 10)
        newHeader.append(contentsOf: [0x49, 0x44, 0x33, targetMajor, 0x00, 0x00]) // "ID3", major, minor=0, flags=0
        newHeader.append(encodeSyncsafe32(newTagBody.count))

        try writeAtomically(replacing: url) { dstFH in
            try dstFH.write(contentsOf: newHeader)
            try dstFH.write(contentsOf: newTagBody)
            if audioPayloadOffset < fileSize {
                try srcFH.seek(toOffset: audioPayloadOffset)
                try streamCopy(from: srcFH, to: dstFH, byteCount: fileSize - audioPayloadOffset)
            }
        }
    }

    private static func deunsynchronizeID3(_ data: Data) -> Data {
        var out = Data()
        out.reserveCapacity(data.count)
        let bytes = Array(data)
        var i = 0
        while i < bytes.count {
            out.append(bytes[i])
            if bytes[i] == 0xFF, i + 1 < bytes.count, bytes[i + 1] == 0x00 {
                i += 2
            } else {
                i += 1
            }
        }
        return out
    }

    private static func extractNonLyricsID3Frames(from raw: Data, major: UInt8, flags: UInt8) -> Data {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        var pos = 0

        if (flags & 0x40) != 0, (major == 3 || major == 4), pos + 4 <= data.count {
            if major == 4 {
                pos += max(4, decodeSyncsafe32(data, at: pos))
            } else {
                pos += 4 + max(0, decodeBE32Int(data, at: pos))
            }
        }

        let headerLen = (major == 2) ? 6 : 10
        var kept = Data()
        kept.reserveCapacity(data.count)

        while pos + headerLen <= data.count {
            if data[pos] == 0x00 { break } // ID3 padding reached

            let idLen = (major == 2) ? 3 : 4
            guard let frameID = String(bytes: data[pos..<(pos + idLen)], encoding: .ascii),
                  isValidID3FrameID(frameID) else {
                break
            }

            let frameSize: Int
            if major == 2 {
                frameSize = (Int(data[pos + 3]) << 16) | (Int(data[pos + 4]) << 8) | Int(data[pos + 5])
            } else if major == 4 {
                let ss = decodeSyncsafe32(data, at: pos + 4)
                let be = decodeBE32Int(data, at: pos + 4)
                if ss >= 0 && pos + headerLen + ss <= data.count {
                    frameSize = ss
                } else if be >= 0 && pos + headerLen + be <= data.count {
                    frameSize = be
                } else {
                    break
                }
            } else {
                frameSize = decodeBE32Int(data, at: pos + 4)
            }

            guard frameSize >= 0, pos + headerLen + frameSize <= data.count else { break }
            let frameEnd = pos + headerLen + frameSize

            if frameID != "USLT" && frameID != "SYLT" && frameID != "ULT" && frameID != "SLT" {
                if major == 4 {
                    // Ensure normalized syncsafe frame size in output ID3v2.4
                    kept.append(data[pos..<(pos + 4)])
                    kept.append(encodeSyncsafe32(frameSize))
                    kept.append(data[(pos + 8)..<frameEnd])
                } else {
                    kept.append(data[pos..<frameEnd])
                }
            }
            pos = frameEnd
        }

        return kept
    }

    private static func isValidID3FrameID(_ id: String) -> Bool {
        guard id.count == 3 || id.count == 4 else { return false }
        return id.unicodeScalars.allSatisfy { scalar in
            (scalar.value >= 0x30 && scalar.value <= 0x39) || (scalar.value >= 0x41 && scalar.value <= 0x5A)
        }
    }

    private static func buildID3LyricsFrame(lyrics: String, major: UInt8) -> Data {
        var payload = Data()
        if major == 4 {
            // ID3v2.4 native UTF-8 USLT frame
            payload.append(0x03) // UTF-8
            payload.append(contentsOf: [0x75, 0x6E, 0x64]) // "und"
            payload.append(0x00) // empty descriptor null terminator
            payload.append(Data(lyrics.utf8))

            var frame = Data(capacity: 10 + payload.count)
            frame.append(contentsOf: [0x55, 0x53, 0x4C, 0x54]) // "USLT"
            frame.append(encodeSyncsafe32(payload.count))
            frame.append(contentsOf: [0x00, 0x00]) // flags
            frame.append(payload)
            return frame
        } else if major == 3 {
            // ID3v2.3 UTF-16LE with BOM (universally supported by Apple AVFoundation, iTunes, Android, Windows)
            payload.append(0x01) // UTF-16 with BOM
            payload.append(contentsOf: [0x75, 0x6E, 0x64]) // "und"
            payload.append(contentsOf: [0x00, 0x00]) // empty UTF-16 descriptor null terminator
            payload.append(contentsOf: [0xFF, 0xFE]) // UTF-16LE BOM
            payload.append(lyrics.data(using: .utf16LittleEndian) ?? Data())

            var frame = Data(capacity: 10 + payload.count)
            frame.append(contentsOf: [0x55, 0x53, 0x4C, 0x54]) // "USLT"
            frame.append(encodeBE32(UInt32(payload.count)))
            frame.append(contentsOf: [0x00, 0x00])
            frame.append(payload)
            return frame
        } else {
            // ID3v2.2 ULT frame (6-byte frame header)
            payload.append(0x01) // UTF-16 with BOM
            payload.append(contentsOf: [0x75, 0x6E, 0x64]) // "und"
            payload.append(contentsOf: [0x00, 0x00])
            payload.append(contentsOf: [0xFF, 0xFE])
            payload.append(lyrics.data(using: .utf16LittleEndian) ?? Data())

            let len = payload.count
            var frame = Data(capacity: 6 + len)
            frame.append(contentsOf: [0x55, 0x4C, 0x54]) // "ULT"
            frame.append(UInt8((len >> 16) & 0xFF))
            frame.append(UInt8((len >> 8) & 0xFF))
            frame.append(UInt8(len & 0xFF))
            frame.append(payload)
            return frame
        }
    }

    // MARK: - 2) MP4 / M4A / M4B (`moov -> udta -> meta -> ilst -> ©lyr -> data`) + `stco`/`co64` Offset Relocation

    private struct MP4BoxSlice {
        let offset: UInt64
        let size: UInt64
        let headerLen: UInt64
        let typeBytes: [UInt8]

        var typeString: String {
            String(bytes: typeBytes, encoding: .isoLatin1) ?? ""
        }
    }

    private static func embedMP4Lyrics(_ lyrics: String, into url: URL) throws {
        let srcFH = try FileHandle(forReadingFrom: url)
        defer { try? srcFH.close() }

        let fileSize = try fileByteSize(of: url)
        guard fileSize >= 16 else { throw AudioEmbeddedLyricsError.corruptedContainer("tệp MP4 quá ngắn") }

        // Scan top-level boxes via FileHandle so multi-100MB `mdat` never enters RAM
        var pos: UInt64 = 0
        var moovBox: MP4BoxSlice?
        var hasFtyp = false
        var guardCounter = 0

        while pos + 8 <= fileSize && guardCounter < 256 {
            guardCounter += 1
            try srcFH.seek(toOffset: pos)
            guard let hdr = try srcFH.read(upToCount: 8), hdr.count == 8 else { break }
            let size32 = decodeBE32UInt(hdr, at: 0)
            let typeBytes = [hdr[4], hdr[5], hdr[6], hdr[7]]

            var headerLen: UInt64 = 8
            var boxSize: UInt64
            if size32 == 0 {
                boxSize = fileSize - pos
            } else if size32 == 1 {
                guard pos + 16 <= fileSize,
                      let ext = try srcFH.read(upToCount: 8), ext.count == 8 else {
                    throw AudioEmbeddedLyricsError.corruptedContainer("box 64-bit bị cắt cụt")
                }
                headerLen = 16
                boxSize = decodeBE64UInt(ext, at: 0)
            } else {
                boxSize = UInt64(size32)
            }

            guard boxSize >= headerLen, boxSize <= fileSize - pos else {
                throw AudioEmbeddedLyricsError.corruptedContainer("kích thước box MP4 sai lệch")
            }

            if typeBytes == [0x66, 0x74, 0x79, 0x70] { // "ftyp"
                hasFtyp = true
            } else if typeBytes == [0x6D, 0x6F, 0x6F, 0x76] { // "moov"
                moovBox = MP4BoxSlice(offset: pos, size: boxSize, headerLen: headerLen, typeBytes: typeBytes)
            }
            pos += boxSize
        }

        guard hasFtyp, let moov = moovBox else {
            throw AudioEmbeddedLyricsError.corruptedContainer("không tìm thấy atom moov/ftyp")
        }
        guard moov.size <= UInt64(maxInMemoryMetadataBytes) else {
            throw AudioEmbeddedLyricsError.payloadTooLarge
        }

        try srcFH.seek(toOffset: moov.offset + moov.headerLen)
        let originalMoovPayloadLen = Int(moov.size - moov.headerLen)
        guard let moovPayload = try srcFH.read(upToCount: originalMoovPayloadLen),
              moovPayload.count == originalMoovPayloadLen else {
            throw AudioEmbeddedLyricsError.corruptedContainer("không đọc được payload moov")
        }

        let updatedMoovPayload = try upsertLyricsIntoMoovPayload(moovPayload, lyrics: lyrics)
        guard updatedMoovPayload.count + 8 <= Int(UInt32.max) else {
            throw AudioEmbeddedLyricsError.payloadTooLarge
        }
        var newMoovBox = buildMP4Box(type: [0x6D, 0x6F, 0x6F, 0x76], payload: updatedMoovPayload)

        let originalMoovEnd = moov.offset + moov.size
        let delta = Int64(newMoovBox.count) - Int64(moov.size)

        // Critical: whenever `moov` changes size and precedes `mdat`, shift every stco/co64 chunk offset >= originalMoovEnd!
        if delta != 0 {
            try relocateMP4ChunkOffsets(
                in: &newMoovBox,
                range: 8..<newMoovBox.count,
                originalMoovEnd: originalMoovEnd,
                delta: delta,
                depth: 0
            )
        }

        try writeAtomically(replacing: url) { dstFH in
            if moov.offset > 0 {
                try srcFH.seek(toOffset: 0)
                try streamCopy(from: srcFH, to: dstFH, byteCount: moov.offset)
            }
            try dstFH.write(contentsOf: newMoovBox)
            if originalMoovEnd < fileSize {
                try srcFH.seek(toOffset: originalMoovEnd)
                try streamCopy(from: srcFH, to: dstFH, byteCount: fileSize - originalMoovEnd)
            }
        }
    }

    private static func upsertLyricsIntoMoovPayload(_ moovPayload: Data, lyrics: String) throws -> Data {
        let udtaType: [UInt8] = [0x75, 0x64, 0x74, 0x61] // "udta"
        let metaType: [UInt8] = [0x6D, 0x65, 0x74, 0x61] // "meta"
        let ilstType: [UInt8] = [0x69, 0x6C, 0x73, 0x74] // "ilst"
        let lyrType: [UInt8]  = [0xA9, 0x6C, 0x79, 0x72] // "©lyr"
        let dataType: [UInt8] = [0x64, 0x61, 0x74, 0x61] // "data"

        // Build `data` atom (type=1 UTF-8, locale=0) wrapped inside `©lyr`
        var dataPayload = Data(capacity: 8 + lyrics.utf8.count)
        dataPayload.append(contentsOf: [0x00, 0x00, 0x00, 0x01]) // UTF-8 indicator
        dataPayload.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // locale
        dataPayload.append(Data(lyrics.utf8))
        let dataBox = buildMP4Box(type: dataType, payload: dataPayload)
        let lyrBox = buildMP4Box(type: lyrType, payload: dataBox)

        let existingUdtaPayload = findChildBoxPayload(in: moovPayload, type: udtaType)
        let existingMetaPayload = existingUdtaPayload.flatMap { findChildBoxPayload(in: $0, type: metaType) }

        let newMetaBox: Data
        if let metaPayload = existingMetaPayload {
            let hasFullHeader = metaPayloadHasFullBoxHeader(metaPayload)
            let headerPrefix = hasFullHeader ? Data(metaPayload.prefix(4)) : Data()
            let childrenBytes = hasFullHeader ? Data(metaPayload.dropFirst(4)) : metaPayload

            let newIlstBox: Data
            if let existingIlstPayload = findChildBoxPayload(in: childrenBytes, type: ilstType) {
                let updatedIlstPayload = try replaceOrAppendChildBox(in: existingIlstPayload, targetType: lyrType, replacement: lyrBox)
                newIlstBox = buildMP4Box(type: ilstType, payload: updatedIlstPayload)
            } else {
                newIlstBox = buildMP4Box(type: ilstType, payload: lyrBox)
            }

            let updatedMetaChildren = try replaceOrAppendChildBox(in: childrenBytes, targetType: ilstType, replacement: newIlstBox)
            var fullMetaPayload = Data(capacity: headerPrefix.count + updatedMetaChildren.count)
            fullMetaPayload.append(headerPrefix)
            fullMetaPayload.append(updatedMetaChildren)
            newMetaBox = buildMP4Box(type: metaType, payload: fullMetaPayload)
        } else {
            // Fresh ISO BMFF / iTunes-compliant `meta` FullBox with `hdlr` ("mdir"/"appl") + `ilst`
            let hdlrPayload = Data([
                0x00, 0x00, 0x00, 0x00, // version/flags
                0x00, 0x00, 0x00, 0x00, // pre_defined
                0x6D, 0x64, 0x69, 0x72, // "mdir"
                0x61, 0x70, 0x70, 0x6C, // "appl"
                0x00, 0x00, 0x00, 0x00,
                0x00, 0x00, 0x00, 0x00,
                0x00                    // null-terminated name
            ])
            let hdlrBox = buildMP4Box(type: [0x68, 0x64, 0x6C, 0x72], payload: hdlrPayload)
            let ilstBox = buildMP4Box(type: ilstType, payload: lyrBox)

            var metaPayload = Data(capacity: 4 + hdlrBox.count + ilstBox.count)
            metaPayload.append(contentsOf: [0x00, 0x00, 0x00, 0x00]) // FullBox version/flags
            metaPayload.append(hdlrBox)
            metaPayload.append(ilstBox)
            newMetaBox = buildMP4Box(type: metaType, payload: metaPayload)
        }

        let newUdtaBox: Data
        if let udtaPayload = existingUdtaPayload {
            let updatedUdtaPayload = try replaceOrAppendChildBox(in: udtaPayload, targetType: metaType, replacement: newMetaBox)
            newUdtaBox = buildMP4Box(type: udtaType, payload: updatedUdtaPayload)
        } else {
            newUdtaBox = buildMP4Box(type: udtaType, payload: newMetaBox)
        }

        return try replaceOrAppendChildBox(in: moovPayload, targetType: udtaType, replacement: newUdtaBox)
    }

    private static func metaPayloadHasFullBoxHeader(_ raw: Data) -> Bool {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        guard data.count >= 12 else { return true }
        // If offset 4..8 is a valid size and 8..12 is a known child box type (`hdlr`, `ilst`, `keys`, `free`), it's a FullBox
        let childSizeAt4 = decodeBE32UInt(data, at: 4)
        let childTypeAt8 = String(bytes: data[8..<12], encoding: .isoLatin1) ?? ""
        if childSizeAt4 >= 8 && Int(childSizeAt4) <= data.count - 4 &&
           (childTypeAt8 == "hdlr" || childTypeAt8 == "ilst" || childTypeAt8 == "keys" || childTypeAt8 == "free") {
            return true
        }
        // Check if offset 0..4 is directly a child box (rare QuickTime non-FullBox `meta`)
        let childSizeAt0 = decodeBE32UInt(data, at: 0)
        let childTypeAt4 = String(bytes: data[4..<8], encoding: .isoLatin1) ?? ""
        if childSizeAt0 >= 8 && Int(childSizeAt0) <= data.count &&
           (childTypeAt4 == "hdlr" || childTypeAt4 == "ilst" || childTypeAt4 == "keys" || childTypeAt4 == "free") {
            return false
        }
        return true
    }

    private static func findChildBoxPayload(in raw: Data, type targetType: [UInt8]) -> Data? {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        var pos = 0
        while pos + 8 <= data.count {
            let (headerLen, boxSize) = parseMP4BoxHeader(in: data, at: pos, end: data.count)
            guard boxSize >= headerLen, pos + boxSize <= data.count else { break }
            if data[pos + 4] == targetType[0],
               data[pos + 5] == targetType[1],
               data[pos + 6] == targetType[2],
               data[pos + 7] == targetType[3] {
                return Data(data[(pos + headerLen)..<(pos + boxSize)])
            }
            pos += boxSize
        }
        return nil
    }

    private static func replaceOrAppendChildBox(in raw: Data, targetType: [UInt8], replacement: Data) throws -> Data {
        let data = raw.startIndex == 0 ? raw : Data(raw)
        var out = Data(capacity: data.count + replacement.count)
        var pos = 0
        var replaced = false

        while pos + 8 <= data.count {
            let (headerLen, boxSize) = parseMP4BoxHeader(in: data, at: pos, end: data.count)
            guard boxSize >= headerLen, pos + boxSize <= data.count else {
                throw AudioEmbeddedLyricsError.corruptedContainer("cây atom MP4 bị hỏng")
            }
            let isMatch = data[pos + 4] == targetType[0]
                && data[pos + 5] == targetType[1]
                && data[pos + 6] == targetType[2]
                && data[pos + 7] == targetType[3]
            if isMatch {
                if !replaced {
                    out.append(replacement)
                    replaced = true
                }
            } else {
                out.append(data[pos..<(pos + boxSize)])
            }
            pos += boxSize
        }
        if !replaced {
            out.append(replacement)
        }
        return out
    }

    private static func parseMP4BoxHeader(in data: Data, at pos: Int, end: Int) -> (headerLen: Int, boxSize: Int) {
        guard pos + 8 <= end else { return (0, 0) }
        let size32 = decodeBE32UInt(data, at: pos)
        if size32 == 0 {
            return (8, end - pos)
        } else if size32 == 1 {
            guard pos + 16 <= end else { return (0, 0) }
            let size64 = decodeBE64UInt(data, at: pos + 8)
            guard size64 <= UInt64(end - pos) else { return (0, 0) }
            return (16, Int(size64))
        } else {
            return (8, Int(size32))
        }
    }

    private static func buildMP4Box(type: [UInt8], payload: Data) -> Data {
        let totalSize = UInt32(8 + payload.count)
        var out = Data(capacity: Int(totalSize))
        out.append(encodeBE32(totalSize))
        out.append(contentsOf: type)
        out.append(payload)
        return out
    }

    private static func relocateMP4ChunkOffsets(
        in moov: inout Data,
        range: Range<Int>,
        originalMoovEnd: UInt64,
        delta: Int64,
        depth: Int
    ) throws {
        guard depth <= 8 else { return }
        var pos = range.lowerBound
        while pos + 8 <= range.upperBound {
            let (headerLen, boxSize) = parseMP4BoxHeader(in: moov, at: pos, end: range.upperBound)
            guard boxSize >= headerLen, pos + boxSize <= range.upperBound else { break }

            let typeStr = String(bytes: moov[(pos + 4)..<(pos + 8)], encoding: .isoLatin1) ?? ""
            let payloadStart = pos + headerLen
            let boxEnd = pos + boxSize

            if typeStr == "trak" || typeStr == "mdia" || typeStr == "minf" || typeStr == "stbl" || typeStr == "edts" {
                try relocateMP4ChunkOffsets(
                    in: &moov,
                    range: payloadStart..<boxEnd,
                    originalMoovEnd: originalMoovEnd,
                    delta: delta,
                    depth: depth + 1
                )
            } else if typeStr == "stco" {
                guard payloadStart + 8 <= boxEnd else { pos = boxEnd; continue }
                let entryCount = Int(decodeBE32UInt(moov, at: payloadStart + 4))
                let tableStart = payloadStart + 8
                guard entryCount >= 0, tableStart + entryCount * 4 <= boxEnd else {
                    throw AudioEmbeddedLyricsError.corruptedContainer("bảng stco không hợp lệ")
                }
                for idx in 0..<entryCount {
                    let offPos = tableStart + idx * 4
                    let oldOff = UInt64(decodeBE32UInt(moov, at: offPos))
                    if oldOff >= originalMoovEnd {
                        let shifted = Int64(oldOff) + delta
                        guard shifted >= 0, shifted <= Int64(UInt32.max) else {
                            throw AudioEmbeddedLyricsError.offsetOverflow
                        }
                        writeBE32(UInt32(shifted), into: &moov, at: offPos)
                    }
                }
            } else if typeStr == "co64" {
                guard payloadStart + 8 <= boxEnd else { pos = boxEnd; continue }
                let entryCount = Int(decodeBE32UInt(moov, at: payloadStart + 4))
                let tableStart = payloadStart + 8
                guard entryCount >= 0, tableStart + entryCount * 8 <= boxEnd else {
                    throw AudioEmbeddedLyricsError.corruptedContainer("bảng co64 không hợp lệ")
                }
                for idx in 0..<entryCount {
                    let offPos = tableStart + idx * 8
                    let oldOff = decodeBE64UInt(moov, at: offPos)
                    if oldOff >= originalMoovEnd {
                        let shifted: UInt64
                        if delta >= 0 {
                            let (sum, ov) = oldOff.addingReportingOverflow(UInt64(delta))
                            if ov { throw AudioEmbeddedLyricsError.offsetOverflow }
                            shifted = sum
                        } else {
                            let mag = UInt64(-delta)
                            guard oldOff >= mag else { throw AudioEmbeddedLyricsError.offsetOverflow }
                            shifted = oldOff - mag
                        }
                        writeBE64(shifted, into: &moov, at: offPos)
                    }
                }
            }

            pos = boxEnd
        }
    }

    // MARK: - 3) FLAC VORBIS_COMMENT (`LYRICS=<text>`) Atomic Writer

    private struct FLACMetadataBlock {
        var type: UInt8
        var data: Data
    }

    private static func embedFLACLyrics(_ lyrics: String, into url: URL) throws {
        let srcFH = try FileHandle(forReadingFrom: url)
        defer { try? srcFH.close() }

        let fileSize = try fileByteSize(of: url)
        guard fileSize >= 42 else { throw AudioEmbeddedLyricsError.corruptedContainer("tệp FLAC quá ngắn") }

        try srcFH.seek(toOffset: 0)
        var leadingPrefix = Data()
        var flacStartOffset: UInt64 = 0

        if let head10 = try srcFH.read(upToCount: 10), head10.count >= 4 {
            if head10.count == 10, head10[0] == 0x49, head10[1] == 0x44, head10[2] == 0x33 { // optional leading ID3v2
                let id3Size = decodeSyncsafe32(head10, at: 6)
                let skip = UInt64(10 + max(0, id3Size))
                if skip + 4 <= fileSize {
                    try srcFH.seek(toOffset: 0)
                    leadingPrefix = (try srcFH.read(upToCount: Int(skip))) ?? Data()
                    flacStartOffset = skip
                }
            }
        }

        try srcFH.seek(toOffset: flacStartOffset)
        guard let magic = try srcFH.read(upToCount: 4),
              magic.count == 4,
              magic[0] == 0x66, magic[1] == 0x4C, magic[2] == 0x61, magic[3] == 0x43 else {
            throw AudioEmbeddedLyricsError.corruptedContainer("thiếu chữ ký fLaC")
        }

        var blocks: [FLACMetadataBlock] = []
        var pos = flacStartOffset + 4
        var foundLast = false
        var blockGuard = 0

        while pos + 4 <= fileSize && !foundLast && blockGuard < 128 {
            blockGuard += 1
            try srcFH.seek(toOffset: pos)
            guard let hdr = try srcFH.read(upToCount: 4), hdr.count == 4 else {
                throw AudioEmbeddedLyricsError.corruptedContainer("header block FLAC bị cắt cụt")
            }
            let isLast = (hdr[0] & 0x80) != 0
            let blockType = hdr[0] & 0x7F
            let blockLen = (Int(hdr[1]) << 16) | (Int(hdr[2]) << 8) | Int(hdr[3])
            pos += 4

            guard blockType != 127, UInt64(blockLen) <= fileSize - pos else {
                throw AudioEmbeddedLyricsError.corruptedContainer("metadata block FLAC sai kích thước")
            }
            let payload: Data
            if blockLen > 0 {
                guard let readData = try srcFH.read(upToCount: blockLen), readData.count == blockLen else {
                    throw AudioEmbeddedLyricsError.corruptedContainer("không đọc đủ metadata block FLAC")
                }
                payload = readData
            } else {
                payload = Data()
            }
            blocks.append(FLACMetadataBlock(type: blockType, data: payload))
            pos += UInt64(blockLen)
            foundLast = isLast
        }

        guard foundLast, !blocks.isEmpty, blocks[0].type == 0 else {
            throw AudioEmbeddedLyricsError.corruptedContainer("thiếu khối STREAMINFO chuẩn FLAC")
        }

        let audioFramesOffset = pos

        if let vcIndex = blocks.firstIndex(where: { $0.type == 4 }) {
            let updatedVC = try updateVorbisCommentPayload(blocks[vcIndex].data, lyrics: lyrics)
            guard updatedVC.count <= 0xFF_FFFF else { throw AudioEmbeddedLyricsError.payloadTooLarge }
            blocks[vcIndex].data = updatedVC
        } else {
            let freshVC = try updateVorbisCommentPayload(nil, lyrics: lyrics)
            guard freshVC.count <= 0xFF_FFFF else { throw AudioEmbeddedLyricsError.payloadTooLarge }
            let insertAt = min(1, blocks.count)
            blocks.insert(FLACMetadataBlock(type: 4, data: freshVC), at: insertAt)
        }

        try writeAtomically(replacing: url) { dstFH in
            if !leadingPrefix.isEmpty {
                try dstFH.write(contentsOf: leadingPrefix)
            }
            try dstFH.write(contentsOf: Data([0x66, 0x4C, 0x61, 0x43])) // "fLaC"
            for (idx, block) in blocks.enumerated() {
                let isLast = (idx == blocks.count - 1)
                let len = block.data.count
                guard len <= 0xFF_FFFF else { throw AudioEmbeddedLyricsError.payloadTooLarge }
                let b0 = (isLast ? UInt8(0x80) : UInt8(0x00)) | (block.type & 0x7F)
                let header = Data([
                    b0,
                    UInt8((len >> 16) & 0xFF),
                    UInt8((len >> 8) & 0xFF),
                    UInt8(len & 0xFF)
                ])
                try dstFH.write(contentsOf: header)
                if !block.data.isEmpty {
                    try dstFH.write(contentsOf: block.data)
                }
            }
            if audioFramesOffset < fileSize {
                try srcFH.seek(toOffset: audioFramesOffset)
                try streamCopy(from: srcFH, to: dstFH, byteCount: fileSize - audioFramesOffset)
            }
        }
    }

    private static func updateVorbisCommentPayload(_ existing: Data?, lyrics: String) throws -> Data {
        var vendorBytes = Data("Meine iOS".utf8)
        var keptComments: [Data] = []

        if let raw = existing, raw.count >= 8 {
            let data = raw.startIndex == 0 ? raw : Data(raw)
            var pos = 0
            let vendorLen = decodeLE32Int(data, at: pos)
            pos += 4
            if vendorLen >= 0 && pos + vendorLen + 4 <= data.count {
                vendorBytes = Data(data[pos..<(pos + vendorLen)])
                pos += vendorLen
                let commentCount = decodeLE32Int(data, at: pos)
                pos += 4
                if commentCount >= 0 && commentCount <= 10_000 {
                    for _ in 0..<commentCount {
                        guard pos + 4 <= data.count else { break }
                        let cLen = decodeLE32Int(data, at: pos)
                        pos += 4
                        guard cLen >= 0, pos + cLen <= data.count else { break }
                        let commentData = Data(data[pos..<(pos + cLen)])
                        pos += cLen

                        let isLyricsKey: Bool = {
                            if let s = String(data: commentData, encoding: .utf8),
                               let eqIdx = s.firstIndex(of: "=") {
                                let key = s[..<eqIdx].uppercased()
                                return key == "LYRICS" || key == "UNSYNCEDLYRICS" || key == "SYNCEDLYRICS"
                            }
                            return false
                        }()
                        if !isLyricsKey {
                            keptComments.append(commentData)
                        }
                    }
                }
            }
        }

        keptComments.append(Data(("LYRICS=" + lyrics).utf8))

        var out = Data()
        out.append(encodeLE32(UInt32(vendorBytes.count)))
        out.append(vendorBytes)
        out.append(encodeLE32(UInt32(keptComments.count)))
        for comment in keptComments {
            out.append(encodeLE32(UInt32(comment.count)))
            out.append(comment)
        }
        return out
    }

    // MARK: - Atomic Temp File & Streaming Copy Primitives

    private static func writeAtomically(replacing targetURL: URL, writer: (FileHandle) throws -> Void) throws {
        let dir = targetURL.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".\(targetURL.lastPathComponent).meine-tag-\(UUID().uuidString)")
        var replaced = false
        defer {
            if !replaced {
                try? FileManager.default.removeItem(at: tempURL)
            }
        }

        FileManager.default.createFile(atPath: tempURL.path, contents: nil)
        do {
            let dstFH = try FileHandle(forWritingTo: tempURL)
            do {
                try writer(dstFH)
                try dstFH.synchronize()
                try dstFH.close()
            } catch {
                try? dstFH.close()
                throw error
            }
            _ = try FileManager.default.replaceItemAt(
                targetURL,
                withItemAt: tempURL,
                backupItemName: nil,
                options: []
            )
            replaced = true
        } catch let err as AudioEmbeddedLyricsError {
            throw err
        } catch {
            throw AudioEmbeddedLyricsError.ioFailure(error.localizedDescription)
        }
    }

    private static func streamCopy(from src: FileHandle, to dst: FileHandle, byteCount: UInt64) throws {
        var remaining = byteCount
        while remaining > 0 {
            let toRead = Int(min(UInt64(streamChunkSize), remaining))
            guard let chunk = try src.read(upToCount: toRead), !chunk.isEmpty else { break }
            try dst.write(contentsOf: chunk)
            remaining -= UInt64(chunk.count)
        }
    }

    private static func fileByteSize(of url: URL) throws -> UInt64 {
        let vals = try url.resourceValues(forKeys: [.fileSizeKey])
        return UInt64(max(0, vals.fileSize ?? 0))
    }

    // MARK: - Binary Integer Codecs

    private static func decodeSyncsafe32(_ data: Data, at i: Int) -> Int {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        return ((Int(data[i]) & 0x7F) << 21)
            | ((Int(data[i + 1]) & 0x7F) << 14)
            | ((Int(data[i + 2]) & 0x7F) << 7)
            | (Int(data[i + 3]) & 0x7F)
    }

    private static func encodeSyncsafe32(_ value: Int) -> Data {
        let v = max(0, value)
        return Data([
            UInt8((v >> 21) & 0x7F),
            UInt8((v >> 14) & 0x7F),
            UInt8((v >> 7) & 0x7F),
            UInt8(v & 0x7F)
        ])
    }

    private static func decodeBE32UInt(_ data: Data, at i: Int) -> UInt32 {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        return (UInt32(data[i]) << 24)
            | (UInt32(data[i + 1]) << 16)
            | (UInt32(data[i + 2]) << 8)
            | UInt32(data[i + 3])
    }

    private static func decodeBE32Int(_ data: Data, at i: Int) -> Int {
        Int(decodeBE32UInt(data, at: i))
    }

    private static func encodeBE32(_ v: UInt32) -> Data {
        Data([
            UInt8((v >> 24) & 0xFF),
            UInt8((v >> 16) & 0xFF),
            UInt8((v >> 8) & 0xFF),
            UInt8(v & 0xFF)
        ])
    }

    private static func writeBE32(_ v: UInt32, into data: inout Data, at i: Int) {
        data[i]     = UInt8((v >> 24) & 0xFF)
        data[i + 1] = UInt8((v >> 16) & 0xFF)
        data[i + 2] = UInt8((v >> 8) & 0xFF)
        data[i + 3] = UInt8(v & 0xFF)
    }

    private static func decodeBE64UInt(_ data: Data, at i: Int) -> UInt64 {
        guard i >= 0, i + 8 <= data.count else { return 0 }
        var v: UInt64 = 0
        for k in 0..<8 {
            v = (v << 8) | UInt64(data[i + k])
        }
        return v
    }

    private static func writeBE64(_ v: UInt64, into data: inout Data, at i: Int) {
        for k in 0..<8 {
            data[i + k] = UInt8((v >> UInt64((7 - k) * 8)) & 0xFF)
        }
    }

    private static func decodeLE32Int(_ data: Data, at i: Int) -> Int {
        guard i >= 0, i + 4 <= data.count else { return 0 }
        let u = UInt32(data[i])
            | (UInt32(data[i + 1]) << 8)
            | (UInt32(data[i + 2]) << 16)
            | (UInt32(data[i + 3]) << 24)
        return Int(u)
    }

    private static func encodeLE32(_ v: UInt32) -> Data {
        Data([
            UInt8(v & 0xFF),
            UInt8((v >> 8) & 0xFF),
            UInt8((v >> 16) & 0xFF),
            UInt8((v >> 24) & 0xFF)
        ])
    }
}

// MARK: - FileDocument for System .lrc Export Fallback

struct ExportableLRCDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }

    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        if let data = configuration.file.regularFileContents,
           let str = String(data: data, encoding: .utf8) {
            self.text = str
        } else {
            self.text = ""
        }
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

// MARK: - SwiftUI Lyrics Editor & Embedded Tag Writer Sheet

@MainActor
struct LyricsEditorSheet: View {
    var trackTitle: String
    var trackArtist: String? = nil
    var trackID: String
    var localAudioURL: URL? = nil
    var initialText: String
    var embeddedInNavigationStack: Bool = false
    var currentTimeProvider: @MainActor () -> Double
    var onApplyLyrics: @MainActor (_ rawText: String, _ parsed: LyricParseResult) -> Void

    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    private enum EditorMode: String, CaseIterable, Identifiable {
        case rawText = "Soạn thảo"
        case tapSync = "Gắn mốc nhanh"
        var id: String { rawValue }
    }

    @State private var editorText: String = ""
    @State private var editorMode: EditorMode = .rawText
    @State private var selectedLineIndex: Int = 0
    @State private var isEmbedding: Bool = false
    @State private var statusBanner: String? = nil
    @State private var errorBanner: String? = nil
    @State private var showLRCExporter: Bool = false
    @State private var previewLineCount: Int = 0
    @State private var previewSyncLabel: String = "Thường"
    @State private var didLoadInitialText: Bool = false

    private var rawLines: [String] {
        let lines = editorText
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .components(separatedBy: "\n")
        return lines
    }

    private var detectedEmbedContainer: AudioEmbeddedLyricsWriter.SupportedContainer? {
        guard let localAudioURL else { return nil }
        return AudioEmbeddedLyricsWriter.detectContainer(for: localAudioURL)
    }

    private var defaultExportFilename: String {
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-_ "))
        let scalars = trackTitle.unicodeScalars.filter { allowed.contains($0) }
        let cleaned = String(String.UnicodeScalarView(scalars)).trimmingCharacters(in: .whitespacesAndNewlines)
        return (cleaned.isEmpty ? "lyrics" : cleaned) + ".lrc"
    }

    private var editorContent: some View {
        VStack(spacing: 0) {
            headerSummaryBar
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)

            if embeddedInNavigationStack {
                Picker("Chế độ", selection: $editorMode) {
                    ForEach(EditorMode.allCases) { m in
                        Text(m.rawValue).tag(m)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.bottom, 8)
            }

            if let statusBanner {
                feedbackPill(text: statusBanner, isError: false)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }
            if let errorBanner {
                feedbackPill(text: errorBanner, isError: true)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
            }

            // Quick timestamp editing toolbar
            editingToolbar
                .padding(.bottom, 8)

            // Main editor or tap-to-sync list
            if editorMode == .rawText {
                TextEditor(text: $editorText)
                    .font(.system(.callout, design: .monospaced))
                    .compatScrollContentBackground(.hidden)
                    .padding(12)
                    .background(
                        app.theme.surfaceCardFill,
                        in: RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: app.theme.cardCornerRadius, style: .continuous)
                            .strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.7)
                    )
                    .padding(.horizontal, 16)
            } else {
                tapToSyncList
                    .padding(.horizontal, 16)
            }

            actionFooter
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 14)
        }
        .navigationTitle("Biên tập Lyrics")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $showLRCExporter,
            document: ExportableLRCDocument(text: editorText),
            contentType: .plainText,
            defaultFilename: defaultExportFilename
        ) { result in
            switch result {
            case .success(let savedURL):
                showStatus("Đã xuất tệp \(savedURL.lastPathComponent)")
            case .failure(let err):
                showError("Xuất tệp .lrc thất bại: \(err.localizedDescription)")
            }
        }
        .onAppear {
            guard !didLoadInitialText else { return }
            didLoadInitialText = true
            if editorText.isEmpty {
                if let saved = UserSavedLyricsStore.load(trackID: trackID, trackURL: localAudioURL) {
                    editorText = saved
                } else {
                    editorText = initialText
                }
            }
            refreshPreviewStats(for: editorText)
        }
        .task(id: editorText) {
            let snapshot = editorText
            try? await Task.sleep(nanoseconds: 110_000_000)
            guard !Task.isCancelled else { return }
            let parsed = await Task.detached(priority: .utility) {
                LyricParser.parseWithMode(snapshot)
            }.value
            guard !Task.isCancelled else { return }
            previewLineCount = parsed.lines.count
            previewSyncLabel = parsed.syncMode.label
            let lineCount = max(1, rawLines.count)
            if selectedLineIndex >= lineCount {
                selectedLineIndex = max(0, lineCount - 1)
            }
        }
    }

    private func refreshPreviewStats(for text: String) {
        let parsed = LyricParser.parseWithMode(text)
        previewLineCount = parsed.lines.count
        previewSyncLabel = parsed.syncMode.label
    }

    @ViewBuilder
    var body: some View {
        if embeddedInNavigationStack {
            editorContent
        } else {
            CompatNavigationStack {
                editorContent
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Đóng") { dismiss() }
                        }
                        ToolbarItem(placement: .navigationBarTrailing) {
                            Picker("Chế độ", selection: $editorMode) {
                                ForEach(EditorMode.allCases) { m in
                                    Text(m.rawValue).tag(m)
                                }
                            }
                            .pickerStyle(.segmented)
                            .frame(width: 196)
                        }
                    }
            }
            .compatPresentationDetents([.large])
        }
    }

    // MARK: - Header Summary

    private var headerSummaryBar: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(trackTitle)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                if let artist = trackArtist, !artist.isEmpty {
                    Text(artist)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            Text("\(previewLineCount) dòng · \(previewSyncLabel)")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(app.theme.filledAccentColor)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(app.theme.chipUnselectedFill, in: Capsule())
        }
    }

    // MARK: - Editing Toolbar

    private var editingToolbar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                toolbarChip(title: "Chèn mốc [mm:ss.xx]", symbol: "clock.badge.plus", accent: true) {
                    HapticTap.light()
                    let now = currentTimeProvider()
                    let stampedLineNumber = selectedLineIndex + 1
                    let res = LRCTimestampTools.stampLine(at: selectedLineIndex, with: now, in: editorText)
                    editorText = res.text
                    selectedLineIndex = res.nextLineIndex
                    showStatus("Đã gắn mốc \(LRCTimestampTools.formatTimestamp(now)) vào dòng \(stampedLineNumber)")
                }

                toolbarChip(title: "-0.5s", symbol: "gobackward") {
                    HapticTap.selection()
                    editorText = LRCTimestampTools.shiftTimestamps(in: editorText, by: -0.5)
                    showStatus("Đã lùi toàn bộ mốc thời gian -0.5s")
                }

                toolbarChip(title: "+0.5s", symbol: "goforward") {
                    HapticTap.selection()
                    editorText = LRCTimestampTools.shiftTimestamps(in: editorText, by: 0.5)
                    showStatus("Đã tiến toàn bộ mốc thời gian +0.5s")
                }

                toolbarChip(title: "Chuẩn hóa", symbol: "wand.and.stars") {
                    HapticTap.selection()
                    editorText = LRCTimestampTools.autoFormat(editorText)
                    showStatus("Đã chuẩn hóa định dạng mốc [mm:ss.xx]")
                }

                toolbarChip(title: "Dán", symbol: "doc.on.clipboard") {
                    if let pasted = UIPasteboard.general.string, !pasted.isEmpty {
                        HapticTap.light()
                        editorText = pasted
                        selectedLineIndex = 0
                        showStatus("Đã dán lời bài hát từ bộ nhớ tạm")
                    }
                }
            }
            .padding(.horizontal, 16)
        }
    }

    private func toolbarChip(title: String, symbol: String, accent: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.caption.weight(.semibold))
                .foregroundStyle(accent ? app.theme.filledAccentInkColor : app.theme.inkColor)
                .padding(.horizontal, 11)
                .frame(minHeight: 36)
                .background(
                    accent ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                    in: Capsule(style: .continuous)
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(accent ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.65)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tap-to-Sync Interactive Line List

    private var tapToSyncList: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 6) {
                    ForEach(Array(rawLines.enumerated()), id: \.offset) { idx, line in
                        let isSelected = idx == selectedLineIndex
                        Button {
                            HapticTap.light()
                            let now = currentTimeProvider()
                            let res = LRCTimestampTools.stampLine(at: idx, with: now, in: editorText)
                            editorText = res.text
                            selectedLineIndex = res.nextLineIndex
                            withAnimation(.easeInOut(duration: 0.2)) {
                                proxy.scrollTo(res.nextLineIndex, anchor: .center)
                            }
                        } label: {
                            HStack(spacing: 10) {
                                Text("\(idx + 1)")
                                    .font(.caption2.monospacedDigit().weight(.bold))
                                    .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : .secondary)
                                    .frame(width: 26, height: 26)
                                    .background(
                                        isSelected ? app.theme.filledAccentColor : app.theme.chipUnselectedFill,
                                        in: Circle()
                                    )

                                Text(line.isEmpty ? "(Dòng trống)" : line)
                                    .font(.system(.subheadline, design: .monospaced))
                                    .foregroundStyle(line.isEmpty ? .secondary : .primary)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .multilineTextAlignment(.leading)

                                Image(systemName: "clock.badge.plus")
                                    .font(.caption)
                                    .foregroundStyle(app.theme.filledAccentColor)
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 10)
                            .background(
                                isSelected ? app.theme.filledAccentColor.opacity(0.14) : app.theme.surfaceCardFill,
                                in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                            )
                            .overlay(
                                RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
                                    .strokeBorder(isSelected ? app.theme.filledAccentColor : app.theme.hairlineBorderColor, lineWidth: isSelected ? 1.1 : 0.65)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(idx)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }

    // MARK: - Action Footer (3 Save Modes)

    private var actionFooter: some View {
        VStack(spacing: 8) {
            Button {
                applyNow()
            } label: {
                Label("Áp dụng ngay", systemImage: "checkmark.circle.fill")
            }
            .buttonStyle(MeineButtonStyle(.primary))
            .disabled(editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

            HStack(spacing: 8) {
                Button {
                    saveSidecarOrExport()
                } label: {
                    Label(
                        localAudioURL != nil ? "Lưu file .lrc cạnh bài hát" : "Xuất file .lrc",
                        systemImage: "doc.badge.arrow.up"
                    )
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                .disabled(editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)

                Button {
                    Task { await embedIntoAudioFile() }
                } label: {
                    if isEmbedding {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("Đang ghi…")
                        }
                    } else {
                        Label("Ghi nhúng vào file nhạc", systemImage: "waveform.badge.plus")
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                }
                .buttonStyle(MeineButtonStyle(.secondary, compact: true))
                .disabled(
                    isEmbedding
                    || detectedEmbedContainer == nil
                    || editorText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                )
            }

            if let container = detectedEmbedContainer {
                Text("Hỗ trợ ghi nhúng trực tiếp chuẩn \(container.displayLabel) (an toàn nguyên tử).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Text("Ghi nhúng trực tiếp khả dụng cho tệp cục bộ .mp3, .m4a/.mp4/.m4b và .flac.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    // MARK: - Actions

    private func applyNow() {
        let trimmed = editorText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        do {
            try UserSavedLyricsStore.save(editorText, trackID: trackID, trackURL: localAudioURL)
            let parsed = LyricParser.parseWithMode(editorText)
            onApplyLyrics(editorText, parsed)
            let parts = trackID.components(separatedBy: "::")
            let sid = parts.count >= 2 ? parts[0] : "local"
            let iid = parts.count >= 2 ? parts.dropFirst().joined(separator: "::") : trackID
            let titleCopy = trackTitle
            let artistCopy = trackArtist
            let textCopy = editorText
            Task.detached(priority: .utility) {
                _ = try? await PersonalOverlayVault.shared.savePersonalEdit(
                    kind: .lyrics,
                    sourceID: sid,
                    itemID: iid,
                    displayTitle: titleCopy,
                    creatorName: artistCopy,
                    textPayload: textCopy
                )
            }
            HapticTap.success()
            showStatus("Đã lưu vào Kho chỉnh sửa cá nhân (\(parsed.lines.count) dòng · \(parsed.syncMode.label)).")
            app.showHUD("Đã lưu lời vào Kho cá nhân")
        } catch {
            showError("Không thể lưu lời: \(error.localizedDescription)")
        }
    }

    private func saveSidecarOrExport() {
        let trimmed = editorText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        if let localAudioURL {
            do {
                let saved = try UserSavedLyricsStore.saveSidecarLRC(editorText, alongside: localAudioURL)
                HapticTap.success()
                showStatus("Đã lưu file .lrc cạnh bài hát: \(saved.lastPathComponent)")
            } catch {
                // Sandbox or read-only folder fallback -> system fileExporter
                showLRCExporter = true
            }
        } else {
            showLRCExporter = true
        }
    }

    private func embedIntoAudioFile() async {
        guard let localAudioURL else { return }
        isEmbedding = true
        errorBanner = nil
        defer { isEmbedding = false }
        do {
            let container = try await AudioEmbeddedLyricsWriter.embedLyricsAsync(editorText, into: localAudioURL)
            try? UserSavedLyricsStore.save(editorText, trackID: trackID, trackURL: localAudioURL)
            let parts = trackID.components(separatedBy: "::")
            let sid = parts.count >= 2 ? parts[0] : "local"
            let iid = parts.count >= 2 ? parts.dropFirst().joined(separator: "::") : trackID
            _ = try? await PersonalOverlayVault.shared.savePersonalEdit(
                kind: .lyrics,
                sourceID: sid,
                itemID: iid,
                displayTitle: trackTitle,
                creatorName: trackArtist,
                textPayload: editorText
            )
            let parsed = LyricParser.parseWithMode(editorText)
            onApplyLyrics(editorText, parsed)
            HapticTap.success()
            showStatus("Đã ghi nhúng lời thành công vào tệp \(container.displayLabel)!")
            app.showHUD("Đã ghi nhúng lời vào tệp nhạc")
        } catch {
            HapticTap.warning()
            showError(error.localizedDescription)
        }
    }

    private func showStatus(_ msg: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            errorBanner = nil
            statusBanner = msg
        }
    }

    private func showError(_ msg: String) {
        withAnimation(.easeInOut(duration: 0.2)) {
            statusBanner = nil
            errorBanner = msg
        }
    }

    private func feedbackPill(text: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? app.theme.warningColor : app.theme.successColor)
            Text(text)
                .font(.caption.weight(.medium))
                .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                withAnimation(.easeOut(duration: 0.18)) {
                    statusBanner = nil
                    errorBanner = nil
                }
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(
            (isError ? app.theme.warningColor : app.theme.successColor).opacity(0.14),
            in: RoundedRectangle(cornerRadius: app.theme.controlCornerRadius, style: .continuous)
        )
    }
}
