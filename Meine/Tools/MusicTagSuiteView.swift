import AVFAudio
import AVFoundation
import Network
import PhotosUI
import ShazamKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - Pure Testable MP3tag Filename Parser, Formatter & Library Checkup Engine

enum MusicTagFilenamePattern: String, CaseIterable, Identifiable, Sendable {
    case autoSmart
    case artistDashTitle
    case trackDotArtistTitle
    case titleDashArtist
    case artistAlbumTitle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .autoSmart: return "Tự động nhận diện"
        case .artistDashTitle: return "{Nghệ sĩ} - {Tên bài}"
        case .trackDotArtistTitle: return "{Số}. {Nghệ sĩ} - {Tên bài}"
        case .titleDashArtist: return "{Tên bài} - {Nghệ sĩ}"
        case .artistAlbumTitle: return "{Nghệ sĩ} - {Album} - {Tên bài}"
        }
    }
}

struct ParsedFilenameTags: Equatable, Sendable {
    var title: String?
    var artist: String?
    var album: String?
    var trackNumber: Int?
}

struct MusicTagTrackRecord: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    let url: URL
    var fileName: String
    var fileSizeBytes: Int64
    var title: String
    var artist: String
    var album: String
    var genre: String
    var year: String
    var trackNumber: String
    var comment: String
    var lyrics: String
    var hasArtwork: Bool
    var durationSeconds: Double
    var bitrateKbps: Int
    var sampleRateHz: Int
    var channels: Int
    var formatLabel: String

    var missingFields: [String] {
        var missing: [String] = []
        if title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Tên bài") }
        if artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Nghệ sĩ") }
        if album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { missing.append("Album") }
        if !hasArtwork { missing.append("Ảnh bìa") }
        return missing
    }

    var isComplete: Bool { missingFields.isEmpty }
}

struct MusicDuplicateGroup: Identifiable, Hashable, Sendable {
    let id: String
    let normalizedTitle: String
    let normalizedArtist: String
    let tracks: [MusicTagTrackRecord]
}

struct MusicLibraryCheckupReport: Equatable, Sendable {
    let totalCount: Int
    let completeTracks: [MusicTagTrackRecord]
    let missingTagTracks: [MusicTagTrackRecord]
    let duplicateGroups: [MusicDuplicateGroup]

    var duplicateTrackCount: Int {
        duplicateGroups.reduce(0) { $0 + $1.tracks.count }
    }
}

enum MusicTagParserEngine {
    static let instrumentalMarker = "[Nhạc không lời · Instrumental]"

    static func cleanBaseName(_ rawFilename: String) -> String {
        var base = (rawFilename as NSString).deletingPathExtension
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let noisePatterns = [
            #"\s*[\[\(](?:128|192|256|320)\s*kbps[\]\)]"#,
            #"\s*[\[\(](?:FLAC|Lossless|Hi-Res|Official\s*(?:MV|Video|Audio)|Lyrics?\s*Video|HQ|HD)[\]\)]"#
        ]
        for pattern in noisePatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                let range = NSRange(base.startIndex..., in: base)
                base = regex.stringByReplacingMatches(in: base, range: range, withTemplate: "")
            }
        }
        return base.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func parseTagsFromFilename(
        _ rawFilename: String,
        pattern: MusicTagFilenamePattern = .autoSmart
    ) -> ParsedFilenameTags {
        var working = cleanBaseName(rawFilename)
        guard !working.isEmpty else { return ParsedFilenameTags() }

        var trackNum: Int?
        // Extract leading track number such as "01. ", "02 - ", "3) "
        if let regex = try? NSRegularExpression(pattern: #"^(\d{1,3})\s*(?:[\.\)\-]|\s+-)\s*(.+)$"#),
           let match = regex.firstMatch(in: working, range: NSRange(working.startIndex..., in: working)),
           let numRange = Range(match.range(at: 1), in: working),
           let restRange = Range(match.range(at: 2), in: working) {
            trackNum = Int(working[numRange])
            working = String(working[restRange]).trimmingCharacters(in: .whitespacesAndNewlines)
        }

        let dashSeparators = [" - ", " – ", " — "]
        var parts: [String] = [working]
        for sep in dashSeparators {
            if working.contains(sep) {
                parts = working
                    .components(separatedBy: sep)
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                break
            }
        }

        let effectivePattern: MusicTagFilenamePattern = {
            if pattern != .autoSmart { return pattern }
            if parts.count >= 3 { return .artistAlbumTitle }
            if parts.count == 2 { return .artistDashTitle }
            return .artistDashTitle
        }()

        switch effectivePattern {
        case .autoSmart, .artistDashTitle, .trackDotArtistTitle:
            if parts.count >= 2 {
                return ParsedFilenameTags(
                    title: parts.dropFirst().joined(separator: " - "),
                    artist: parts[0],
                    album: nil,
                    trackNumber: trackNum
                )
            }
            return ParsedFilenameTags(title: working, artist: nil, album: nil, trackNumber: trackNum)

        case .titleDashArtist:
            if parts.count >= 2 {
                return ParsedFilenameTags(
                    title: parts[0],
                    artist: parts.dropFirst().joined(separator: " - "),
                    album: nil,
                    trackNumber: trackNum
                )
            }
            return ParsedFilenameTags(title: working, artist: nil, album: nil, trackNumber: trackNum)

        case .artistAlbumTitle:
            if parts.count >= 3 {
                return ParsedFilenameTags(
                    title: parts.dropFirst(2).joined(separator: " - "),
                    artist: parts[0],
                    album: parts[1],
                    trackNumber: trackNum
                )
            } else if parts.count == 2 {
                return ParsedFilenameTags(
                    title: parts[1],
                    artist: parts[0],
                    album: nil,
                    trackNumber: trackNum
                )
            }
            return ParsedFilenameTags(title: working, artist: nil, album: nil, trackNumber: trackNum)
        }
    }

    static func sanitizeFilenameComponent(_ raw: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\r\n")
        let cleaned = raw
            .components(separatedBy: forbidden)
            .joined(separator: " ")
            .replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ".")))
        return cleaned
    }

    static func formatFilenameFromTags(
        title: String,
        artist: String,
        album: String,
        trackNumber: String,
        fileExtension: String,
        pattern: MusicTagFilenamePattern
    ) -> String {
        let cleanTitle = sanitizeFilenameComponent(title)
        let cleanArtist = sanitizeFilenameComponent(artist)
        let cleanAlbum = sanitizeFilenameComponent(album)
        let digitsOnly = trackNumber.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        let paddedTrack: String = {
            guard let n = Int(digitsOnly), n > 0 else { return "" }
            return String(format: "%02d", n)
        }()

        let stem: String
        switch pattern {
        case .autoSmart, .artistDashTitle:
            stem = [cleanArtist, cleanTitle].filter { !$0.isEmpty }.joined(separator: " - ")
        case .trackDotArtistTitle:
            let core = [cleanArtist, cleanTitle].filter { !$0.isEmpty }.joined(separator: " - ")
            stem = paddedTrack.isEmpty ? core : "\(paddedTrack). \(core)"
        case .titleDashArtist:
            stem = [cleanTitle, cleanArtist].filter { !$0.isEmpty }.joined(separator: " - ")
        case .artistAlbumTitle:
            stem = [cleanArtist, cleanAlbum, cleanTitle].filter { !$0.isEmpty }.joined(separator: " - ")
        }

        let safeStem = stem.isEmpty ? "Track" : stem
        let cleanExt = fileExtension.trimmingCharacters(in: CharacterSet(charactersIn: ". ")).lowercased()
        return cleanExt.isEmpty ? safeStem : "\(safeStem).\(cleanExt)"
    }

    static func analyzeLibraryCheckup(tracks: [MusicTagTrackRecord]) -> MusicLibraryCheckupReport {
        var complete: [MusicTagTrackRecord] = []
        var missing: [MusicTagTrackRecord] = []
        var groupedBySignature: [String: [MusicTagTrackRecord]] = [:]

        for track in tracks {
            if track.isComplete {
                complete.append(track)
            } else {
                missing.append(track)
            }
            let normTitle = normalizeDuplicateKey(track.title.isEmpty ? cleanBaseName(track.fileName) : track.title)
            let normArtist = normalizeDuplicateKey(track.artist)
            guard !normTitle.isEmpty else { continue }
            let sig = "\(normTitle)||\(normArtist)"
            groupedBySignature[sig, default: []].append(track)
        }

        let duplicates: [MusicDuplicateGroup] = groupedBySignature.compactMap { sig, items in
            guard items.count >= 2 else { return nil }
            let parts = sig.components(separatedBy: "||")
            return MusicDuplicateGroup(
                id: sig,
                normalizedTitle: parts.first ?? "",
                normalizedArtist: parts.count > 1 ? parts[1] : "",
                tracks: items.sorted { $0.fileSizeBytes > $1.fileSizeBytes }
            )
        }
        .sorted { $0.tracks.count > $1.tracks.count }

        return MusicLibraryCheckupReport(
            totalCount: tracks.count,
            completeTracks: complete,
            missingTagTracks: missing,
            duplicateGroups: duplicates
        )
    }

    private static func normalizeDuplicateKey(_ text: String) -> String {
        text
            .folding(options: [.diacriticInsensitive, .caseInsensitive], locale: .current)
            .lowercased()
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }
}

// MARK: - Native Audio Tag Reader & Atomic Binary Tag Writer (MP3 ID3v2.4 + M4A/MP4 + FLAC)

struct MusicTagDraft: Equatable, Sendable {
    var title: String = ""
    var artist: String = ""
    var album: String = ""
    var genre: String = ""
    var year: String = ""
    var trackNumber: String = ""
    var comment: String = ""
    var lyrics: String = ""
    var artworkData: Data? = nil
    var artworkChanged: Bool = false
}

enum MusicTagFileError: LocalizedError {
    case unsupportedFormat(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsupportedFormat(let ext):
            return "Định dạng .\(ext) chưa hỗ trợ ghi thẻ trực tiếp."
        case .exportFailed(let msg):
            return "Không thể ghi thẻ vào tệp: \(msg)"
        }
    }
}

enum MusicTagFileEngine {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "mp4", "m4b", "aac", "flac", "wav", "aiff", "ogg", "opus"]

    static func loadRecord(for url: URL) async -> (record: MusicTagTrackRecord, artworkData: Data?) {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let fileSize = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
        let asset = AVURLAsset(url: url)

        var title = ""
        var artist = ""
        var album = ""
        var genre = ""
        var year = ""
        var trackNumber = ""
        var comment = ""
        var lyrics = ""
        var artworkData: Data?

        if let common = try? await asset.load(.commonMetadata) {
            for item in common {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { title = v }
                case .commonKeyArtist:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { artist = v }
                case .commonKeyAlbumName:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { album = v }
                case .commonKeyType:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { genre = v }
                case .commonKeyCreationDate:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { year = String(v.prefix(4)) }
                case .commonKeyArtwork:
                    if let d = try? await item.load(.dataValue), !d.isEmpty { artworkData = d }
                default:
                    break
                }
            }
        }

        if let allMeta = try? await asset.load(.metadata) {
            for item in allMeta {
                let idRaw = item.identifier?.rawValue.lowercased() ?? ""
                if idRaw.contains("lyrics") || idRaw.contains("uslt") || idRaw.contains("©lyr") {
                    if let v = try? await item.load(.stringValue), !v.isEmpty, lyrics.isEmpty {
                        lyrics = v
                    }
                } else if idRaw.contains("tracknumber") || idRaw.contains("trck") || idRaw.contains("trkn") {
                    if let v = try? await item.load(.stringValue), !v.isEmpty, trackNumber.isEmpty {
                        trackNumber = v
                    } else if let n = try? await item.load(.numberValue), trackNumber.isEmpty {
                        trackNumber = "\(n.intValue)"
                    }
                } else if idRaw.contains("comment") || idRaw.contains("comm") || idRaw.contains("©cmt") {
                    if let v = try? await item.load(.stringValue), !v.isEmpty, comment.isEmpty {
                        comment = v
                    }
                } else if idRaw.contains("genre") || idRaw.contains("tcon") || idRaw.contains("©gen") {
                    if let v = try? await item.load(.stringValue), !v.isEmpty, genre.isEmpty {
                        genre = v
                    }
                } else if idRaw.contains("year") || idRaw.contains("tdrc") || idRaw.contains("tyer") || idRaw.contains("©day") {
                    if let v = try? await item.load(.stringValue), !v.isEmpty, year.isEmpty {
                        year = String(v.prefix(4))
                    }
                }
            }
        }

        let duration = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
        var bitrateKbps = 0
        var sampleRateHz = 44100
        var channels = 2

        if let audioTrack = (try? await asset.loadTracks(withMediaType: .audio))?.first {
            if let rate = try? await audioTrack.load(.estimatedDataRate), rate > 0 {
                bitrateKbps = Int((rate / 1000.0).rounded())
            }
            if let descriptions = try? await audioTrack.load(.formatDescriptions),
               let firstDesc = descriptions.first,
               let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(firstDesc)?.pointee {
                if asbd.mSampleRate > 0 { sampleRateHz = Int(asbd.mSampleRate.rounded()) }
                if asbd.mChannelsPerFrame > 0 { channels = Int(asbd.mChannelsPerFrame) }
            }
        }
        if bitrateKbps == 0, duration > 0.5, fileSize > 0 {
            bitrateKbps = Int((Double(fileSize * 8) / duration / 1000.0).rounded())
        }

        let record = MusicTagTrackRecord(
            url: url,
            fileName: url.lastPathComponent,
            fileSizeBytes: fileSize,
            title: title,
            artist: artist,
            album: album,
            genre: genre,
            year: year,
            trackNumber: trackNumber,
            comment: comment,
            lyrics: lyrics,
            hasArtwork: artworkData != nil,
            durationSeconds: duration.isFinite ? max(0, duration) : 0,
            bitrateKbps: bitrateKbps,
            sampleRateHz: sampleRateHz,
            channels: channels,
            formatLabel: url.pathExtension.uppercased()
        )
        return (record, artworkData)
    }

    static func writeTags(_ draft: MusicTagDraft, to url: URL) async throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let parent = url.deletingLastPathComponent()
        let parentAccessed = parent.startAccessingSecurityScopedResource()
        defer { if parentAccessed { parent.stopAccessingSecurityScopedResource() } }

        let ext = url.pathExtension.lowercased()
        switch ext {
        case "mp3":
            try await Task.detached(priority: .userInitiated) {
                try writeMP3ID3v24Tags(draft, to: url)
            }.value
        case "m4a", "mp4", "m4b":
            try await writeMP4PassthroughTags(draft, to: url)
            if !draft.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try? await AudioEmbeddedLyricsWriter.embedLyricsAsync(draft.lyrics, into: url)
            }
        case "flac":
            if !draft.lyrics.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                _ = try await AudioEmbeddedLyricsWriter.embedLyricsAsync(draft.lyrics, into: url)
            } else {
                throw MusicTagFileError.unsupportedFormat(ext)
            }
        default:
            throw MusicTagFileError.unsupportedFormat(ext)
        }
    }

    // Atomic MP3 ID3v2.4 writer (zero audio re-encoding, preserves untouched frames cleanly)
    private static func writeMP3ID3v24Tags(_ draft: MusicTagDraft, to url: URL) throws {
        let original = try Data(contentsOf: url, options: .mappedIfSafe)
        var audioOffset = 0
        var existingAPIC: Data?

        if original.count >= 10, original[0] == 0x49, original[1] == 0x44, original[2] == 0x33 {
            let tagSize =
                (Int(original[6] & 0x7F) << 21)
                | (Int(original[7] & 0x7F) << 14)
                | (Int(original[8] & 0x7F) << 7)
                | Int(original[9] & 0x7F)
            let hasFooter = (original[3] == 4) && ((original[5] & 0x10) != 0)
            let totalTag = 10 + tagSize + (hasFooter ? 10 : 0)
            if totalTag <= original.count {
                // Keep existing artwork frame if user didn't modify artwork
                if !draft.artworkChanged {
                    existingAPIC = extractRawID3Frame(named: "APIC", from: original, major: original[3], bodyLength: tagSize)
                }
                audioOffset = totalTag
            }
        }

        var body = Data()
        func appendTextFrame(_ id: String, value: String) {
            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let idBytes = id.data(using: .ascii), idBytes.count == 4 else { return }
            var payload = Data([0x03]) // UTF-8
            payload.append(Data(trimmed.utf8))
            body.append(idBytes)
            body.append(encodeSyncsafe32(payload.count))
            body.append(contentsOf: [0x00, 0x00])
            body.append(payload)
        }

        appendTextFrame("TIT2", value: draft.title)
        appendTextFrame("TPE1", value: draft.artist)
        appendTextFrame("TALB", value: draft.album)
        appendTextFrame("TCON", value: draft.genre)
        appendTextFrame("TDRC", value: draft.year)
        appendTextFrame("TRCK", value: draft.trackNumber)

        let trimmedComment = draft.comment.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedComment.isEmpty {
            var payload = Data([0x03]) // UTF-8
            payload.append(Data("eng".utf8))
            payload.append(0x00)
            payload.append(Data(trimmedComment.utf8))
            body.append(Data("COMM".utf8))
            body.append(encodeSyncsafe32(payload.count))
            body.append(contentsOf: [0x00, 0x00])
            body.append(payload)
        }

        let trimmedLyrics = draft.lyrics.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedLyrics.isEmpty {
            var payload = Data([0x03]) // UTF-8
            payload.append(Data("und".utf8))
            payload.append(0x00)
            payload.append(Data(trimmedLyrics.utf8))
            body.append(Data("USLT".utf8))
            body.append(encodeSyncsafe32(payload.count))
            body.append(contentsOf: [0x00, 0x00])
            body.append(payload)
        }

        if let art = draft.artworkData, !art.isEmpty {
            let mime = (art.prefix(4) == Data([0x89, 0x50, 0x4E, 0x47])) ? "image/png" : "image/jpeg"
            var payload = Data([0x03]) // UTF-8
            payload.append(Data(mime.utf8))
            payload.append(0x00)
            payload.append(0x03) // Front Cover
            payload.append(0x00) // Empty description
            payload.append(art)
            body.append(Data("APIC".utf8))
            body.append(encodeSyncsafe32(payload.count))
            body.append(contentsOf: [0x00, 0x00])
            body.append(payload)
        } else if !draft.artworkChanged, let preservedAPIC = existingAPIC {
            body.append(preservedAPIC)
        }

        var out = Data(capacity: 10 + body.count + (original.count - audioOffset))
        out.append(contentsOf: [0x49, 0x44, 0x33, 0x04, 0x00, 0x00])
        out.append(encodeSyncsafe32(body.count))
        out.append(body)
        out.append(original.subdata(in: audioOffset..<original.count))

        let tmpURL = url.deletingLastPathComponent().appendingPathComponent(".meine_tag_\(UUID().uuidString).mp3")
        try out.write(to: tmpURL, options: .atomic)
        _ = try FileManager.default.replaceItemAt(url, withItemAt: tmpURL)
    }

    private static func extractRawID3Frame(named targetID: String, from data: Data, major: UInt8, bodyLength: Int) -> Data? {
        guard major == 3 || major == 4, data.count >= 10 + bodyLength else { return nil }
        var pos = 10
        let end = 10 + bodyLength
        while pos + 10 <= end {
            guard data[pos] != 0 else { break }
            let frameID = String(bytes: data[pos..<(pos + 4)], encoding: .ascii) ?? ""
            let size: Int
            if major == 4 {
                size = (Int(data[pos + 4] & 0x7F) << 21)
                    | (Int(data[pos + 5] & 0x7F) << 14)
                    | (Int(data[pos + 6] & 0x7F) << 7)
                    | Int(data[pos + 7] & 0x7F)
            } else {
                size = (Int(data[pos + 4]) << 24)
                    | (Int(data[pos + 5]) << 16)
                    | (Int(data[pos + 6]) << 8)
                    | Int(data[pos + 7])
            }
            guard size > 0, pos + 10 + size <= end else { break }
            if frameID == targetID {
                let payload = data.subdata(in: (pos + 10)..<(pos + 10 + size))
                var rebuilt = Data(Data(targetID.utf8))
                rebuilt.append(encodeSyncsafe32(payload.count))
                rebuilt.append(contentsOf: [0x00, 0x00])
                rebuilt.append(payload)
                return rebuilt
            }
            pos += 10 + size
        }
        return nil
    }

    private static func encodeSyncsafe32(_ value: Int) -> Data {
        Data([
            UInt8((value >> 21) & 0x7F),
            UInt8((value >> 14) & 0x7F),
            UInt8((value >> 7) & 0x7F),
            UInt8(value & 0x7F)
        ])
    }

    private static func writeMP4PassthroughTags(_ draft: MusicTagDraft, to url: URL) async throws {
        let asset = AVURLAsset(url: url)
        guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough) else {
            throw MusicTagFileError.exportFailed("AVAssetExportSession không khả dụng.")
        }
        let ext = url.pathExtension.lowercased()
        let outFileType: AVFileType = (ext == "mp4") ? .mp4 : .m4a
        let tmpExt = (ext == "mp4") ? "mp4" : "m4a"
        let tmpURL = url.deletingLastPathComponent().appendingPathComponent(".meine_tag_\(UUID().uuidString).\(tmpExt)")
        try? FileManager.default.removeItem(at: tmpURL)

        var items: [AVMutableMetadataItem] = []
        func addItem(identifier: AVMetadataIdentifier, value: (NSCopying & NSObjectProtocol)?) {
            guard let value else { return }
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value
            item.extendedLanguageTag = "und"
            items.append(item)
        }

        if !draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .commonIdentifierTitle, value: draft.title as NSString)
        }
        if !draft.artist.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .commonIdentifierArtist, value: draft.artist as NSString)
        }
        if !draft.album.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .commonIdentifierAlbumName, value: draft.album as NSString)
        }
        if !draft.genre.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .iTunesMetadataUserGenre, value: draft.genre as NSString)
        }
        if !draft.year.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .iTunesMetadataReleaseDate, value: draft.year as NSString)
        }
        let digitsOnly = draft.trackNumber.components(separatedBy: CharacterSet.decimalDigits.inverted).joined()
        if let trkNum = Int(digitsOnly), trkNum > 0 {
            addItem(identifier: .iTunesMetadataTrackNumber, value: NSNumber(value: trkNum))
        }
        if !draft.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .iTunesMetadataUserComment, value: draft.comment as NSString)
        }
        if let art = draft.artworkData, !art.isEmpty {
            addItem(identifier: .commonIdentifierArtwork, value: art as NSData)
        }

        exporter.metadata = items
        do {
            try await exporter.export(to: tmpURL, as: outFileType)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmpURL)
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            throw MusicTagFileError.exportFailed(error.localizedDescription)
        }
    }

    static let videoExtensions: Set<String> = ["mp4", "mov", "m4v", "mkv", "webm", "ts"]

    static func discoverLocalAudioFiles() -> [URL] {
        discoverLocalFiles(extensions: audioExtensions)
    }

    static func discoverLocalVideoFiles() -> [URL] {
        discoverLocalFiles(extensions: videoExtensions)
    }

    private static func discoverLocalFiles(extensions: Set<String>) -> [URL] {
        let fm = FileManager.default
        var searchRoots: [URL] = []
        if let support = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask).first {
            // Actual Meine DownloadsManager offline media root!
            searchRoots.append(support.appendingPathComponent("Meine/Downloads/Files", isDirectory: true))
        }
        if let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first {
            searchRoots.append(docs.appendingPathComponent("ExtractedAudio", isDirectory: true))
            searchRoots.append(docs.appendingPathComponent("Music", isDirectory: true))
            searchRoots.append(docs.appendingPathComponent("Downloads", isDirectory: true))
            searchRoots.append(docs)
        }
        var seen: Set<String> = []
        var found: [URL] = []
        for root in searchRoots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let fileURL as URL in enumerator {
                let p = fileURL.path
                if p.contains("/.Trash/") || p.contains("/LocalAIModels/") || p.contains("/MeineVoicePacks/") || p.contains("/MeineLocalAI/") {
                    continue
                }
                if extensions.contains(fileURL.pathExtension.lowercased()),
                   seen.insert(fileURL.standardizedFileURL.path).inserted {
                    found.append(fileURL)
                }
                if found.count >= 500 { break }
            }
        }
        return found.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
    }

    /// Parallel iTunes + Deezer metadata & HD artwork search (works 100% on unsigned sideloaded IPAs without ShazamKit entitlements).
    static func searchOnlineMetadata(query: String, limit: Int = 5) async -> [MusicAutoMatchCandidate] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }

        async let itunesTask = fetchITunesCandidates(query: trimmed, limit: limit)
        async let deezerTask = fetchDeezerCandidates(query: trimmed, limit: limit)
        let (itList, dzList) = await (itunesTask, deezerTask)

        var seen: Set<String> = []
        var merged: [MusicAutoMatchCandidate] = []
        for cand in (itList + dzList) {
            let key = "\(cand.title.lowercased())|\(cand.artist.lowercased())"
            if seen.insert(key).inserted {
                merged.append(cand)
            }
            if merged.count >= limit { break }
        }
        return merged
    }

    private static func fetchITunesCandidates(query: String, limit: Int) async -> [MusicAutoMatchCandidate] {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "country", value: "vn"),
            URLQueryItem(name: "media", value: "music"),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        guard let url = comps?.url,
              let (data, resp) = try? await URLSession.shared.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["results"] as? [[String: Any]] else {
            return []
        }
        return rows.compactMap { row -> MusicAutoMatchCandidate? in
            guard let title = row["trackName"] as? String, !title.isEmpty else { return nil }
            let artist = (row["artistName"] as? String) ?? ""
            let album = row["collectionName"] as? String
            let genre = row["primaryGenreName"] as? String
            let year: String? = {
                guard let rel = row["releaseDate"] as? String, rel.count >= 4 else { return nil }
                return String(rel.prefix(4))
            }()
            let artURL: URL? = {
                guard let raw = (row["artworkUrl100"] as? String) ?? (row["artworkUrl60"] as? String) else { return nil }
                let hd = raw.replacingOccurrences(of: "100x100bb", with: "1000x1000bb")
                    .replacingOccurrences(of: "60x60bb", with: "1000x1000bb")
                return URL(string: hd)
            }()
            return MusicAutoMatchCandidate(
                id: "it_\(row["trackId"] ?? title)",
                title: title,
                artist: artist,
                album: album,
                genre: genre,
                year: year,
                artworkURL: artURL,
                sourceLabel: "iTunes"
            )
        }
    }

    private static func fetchDeezerCandidates(query: String, limit: Int) async -> [MusicAutoMatchCandidate] {
        var comps = URLComponents(string: "https://api.deezer.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "limit", value: "\(limit)")
        ]
        guard let url = comps?.url,
              let (data, resp) = try? await URLSession.shared.data(from: url),
              let http = resp as? HTTPURLResponse, (200...299).contains(http.statusCode),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let rows = root["data"] as? [[String: Any]] else {
            return []
        }
        return rows.compactMap { row -> MusicAutoMatchCandidate? in
            guard let title = row["title"] as? String, !title.isEmpty else { return nil }
            let artist = (row["artist"] as? [String: Any])?["name"] as? String ?? ""
            let albumObj = row["album"] as? [String: Any]
            let album = albumObj?["title"] as? String
            let artStr = (albumObj?["cover_xl"] as? String) ?? (albumObj?["cover_big"] as? String) ?? (albumObj?["cover_medium"] as? String)
            return MusicAutoMatchCandidate(
                id: "dz_\(row["id"] ?? title)",
                title: title,
                artist: artist,
                album: album,
                genre: nil,
                year: nil,
                artworkURL: artStr.flatMap(URL.init(string:)),
                sourceLabel: "Deezer"
            )
        }
    }
}

struct MusicAutoMatchCandidate: Identifiable, Hashable, Sendable {
    let id: String
    let title: String
    let artist: String
    let album: String?
    let genre: String?
    let year: String?
    let artworkURL: URL?
    let sourceLabel: String
}

// MARK: - Shared Meine Library & Local Media Picker (Downloads + Active Player + Local Documents)

enum MeineMediaPickerKind: Sendable {
    case audio
    case video
}

struct MeineMediaPickerItem: Identifiable, Hashable, Sendable {
    var id: String { url.standardizedFileURL.path }
    let url: URL
    let title: String
    let subtitle: String
    let badge: String
    let isFromDownloads: Bool
}

struct MeineMediaFilePickerSheet: View {
    let kind: MeineMediaPickerKind
    let allowsMultiple: Bool
    let initiallySelected: Set<URL>
    let onConfirm: ([URL]) -> Void

    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var pickedPaths: Set<String> = []
    @State private var items: [MeineMediaPickerItem] = []

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#EC4899") }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = q.isEmpty ? items : items.filter {
            $0.title.lowercased().contains(q) || $0.subtitle.lowercased().contains(q) || $0.badge.lowercased().contains(q)
        }
        let downloadedItems = filtered.filter(\.isFromDownloads)
        let localItems = filtered.filter { !$0.isFromDownloads }

        NavigationStack {
            List {
                if kind == .audio,
                   let activeItem = app?.activeAudioItem,
                   let localURL = app?.audioEngine.resolvedLocalEngineURL,
                   FileManager.default.fileExists(atPath: localURL.path) {
                    Section("Đang phát") {
                        pickerRow(MeineMediaPickerItem(
                            url: localURL,
                            title: activeItem.title,
                            subtitle: activeItem.artist ?? activeItem.subtitle,
                            badge: localURL.pathExtension.uppercased(),
                            isFromDownloads: true
                        ))
                    }
                }

                if !downloadedItems.isEmpty {
                    Section("Đã tải trong Meine (\(downloadedItems.count))") {
                        ForEach(downloadedItems) { item in
                            pickerRow(item)
                        }
                    }
                }

                if !localItems.isEmpty {
                    Section("Tệp cục bộ (\(localItems.count))") {
                        ForEach(localItems) { item in
                            pickerRow(item)
                        }
                    }
                }

                if downloadedItems.isEmpty && localItems.isEmpty {
                    Text(kind == .audio ? "Chưa có tệp nhạc nào trong Kho Meine." : "Chưa có video nào trong Kho Meine.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
            .searchable(text: $query, prompt: kind == .audio ? "Tìm bài hát…" : "Tìm video…")
            .navigationTitle(kind == .audio ? "Kho nhạc Meine" : "Kho video Meine")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Đóng") { dismiss() }
                }
                if allowsMultiple {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Chọn (\(pickedPaths.count))") {
                            let selected = items.filter { pickedPaths.contains($0.id) }.map(\.url)
                            onConfirm(selected)
                            dismiss()
                        }
                        .fontWeight(.semibold)
                        .disabled(pickedPaths.isEmpty)
                    }
                }
            }
        }
        .meineSheetPresentation()
        .onAppear {
            pickedPaths = Set(initiallySelected.map { $0.standardizedFileURL.path })
            items = buildItems()
        }
    }

    @ViewBuilder
    private func pickerRow(_ item: MeineMediaPickerItem) -> some View {
        let isPicked = pickedPaths.contains(item.id)
        Button {
            HapticTap.selection()
            if allowsMultiple {
                if isPicked { pickedPaths.remove(item.id) } else { pickedPaths.insert(item.id) }
            } else {
                onConfirm([item.url])
                dismiss()
            }
        } label: {
            HStack(spacing: 10) {
                if allowsMultiple {
                    Image(systemName: isPicked ? "checkmark.circle.fill" : "circle")
                        .foregroundStyle(isPicked ? accent : .secondary)
                } else {
                    Image(systemName: kind == .audio ? "music.note" : "film")
                        .foregroundStyle(accent)
                        .frame(width: 24)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    Text(item.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer()
                Text(item.badge)
                    .font(.system(size: 10, weight: .bold, design: .rounded))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(accent.opacity(0.14), in: Capsule())
                    .foregroundStyle(accent)
            }
        }
        .buttonStyle(.plain)
    }

    private func buildItems() -> [MeineMediaPickerItem] {
        var seen: Set<String> = []
        var out: [MeineMediaPickerItem] = []

        if let app {
            for rec in app.downloads.records {
                let matchesKind = (kind == .audio && rec.kind == .music)
                    || (kind == .video && (rec.kind == .cinema || rec.kind == .shortFilm || rec.kind == .shorts))
                guard matchesKind,
                      let url = app.downloads.localMediaURL(sourceID: rec.sourceID, itemID: rec.itemID),
                      FileManager.default.fileExists(atPath: url.path) else {
                    continue
                }
                let std = url.standardizedFileURL.path
                if seen.insert(std).inserted {
                    let sizeText = ByteCountFormatter.string(fromByteCount: rec.fileSizeBytes, countStyle: .file)
                    let sub = [rec.artist ?? rec.subtitle, sizeText].filter { !$0.isEmpty }.joined(separator: " · ")
                    out.append(MeineMediaPickerItem(
                        url: url,
                        title: rec.title,
                        subtitle: sub,
                        badge: url.pathExtension.uppercased(),
                        isFromDownloads: true
                    ))
                }
            }
        }

        let localURLs = kind == .audio
            ? MusicTagFileEngine.discoverLocalAudioFiles()
            : MusicTagFileEngine.discoverLocalVideoFiles()
        for url in localURLs {
            let std = url.standardizedFileURL.path
            guard seen.insert(std).inserted else { continue }
            let sz = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            out.append(MeineMediaPickerItem(
                url: url,
                title: url.deletingPathExtension().lastPathComponent,
                subtitle: ByteCountFormatter.string(fromByteCount: sz, countStyle: .file),
                badge: url.pathExtension.uppercased(),
                isFromDownloads: false
            ))
        }
        return out
    }
}

/// Zero-OOM Transferable video representation for `PhotosPicker` (streams directly to temp file instead of loading Data into RAM).
private struct MeinePickedVideoTransferable: Transferable {
    let url: URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(contentType: .movie) { movie in
            SentTransferredFile(movie.url)
        } importing: { received in
            let ext = received.file.pathExtension.isEmpty ? "mov" : received.file.pathExtension
            let dest = FileManager.default.temporaryDirectory
                .appendingPathComponent("meine_pick_\(UUID().uuidString).\(ext)")
            try? FileManager.default.removeItem(at: dest)
            try FileManager.default.copyItem(at: received.file, to: dest)
            return Self(url: dest)
        }
    }
}

// MARK: - 1. Single & Batch Music Tag Editor (MP3tag Suite)

struct MusicTagEditorView: View {
    var preselectedURLs: [URL] = []

    @Environment(AppModel.self) private var app: AppModel?
    @State private var selectedURLs: [URL] = []
    @State private var activeIndex: Int = 0
    @State private var activeRecord: MusicTagTrackRecord?
    @State private var draft = MusicTagDraft()
    @State private var filenamePattern: MusicTagFilenamePattern = .autoSmart
    @State private var selectedPhotoItem: PhotosPickerItem?
    @State private var isLoading = false
    @State private var isAutoMatching = false
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var showLibraryPicker = false

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#EC4899") }
    private var isBatchMode: Bool { selectedURLs.count > 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                fileSelectionCard

                if selectedURLs.isEmpty {
                    emptyPickerCard
                } else if isLoading {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text("Đang đọc thẻ…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 90)
                    .meineSurface(.scrollCard, cornerRadius: 18)
                } else {
                    if isBatchMode {
                        batchStripCard
                    }
                    artworkAndSpecsCard
                    metadataFormCard
                    lyricsFormCard
                    filenameToolsCard
                    saveActionButton
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .navigationTitle("Thẻ nhạc & Bìa HD")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onAppear {
            if !preselectedURLs.isEmpty && selectedURLs.isEmpty {
                selectedURLs = preselectedURLs
                Task { await loadCurrentTrack() }
            }
        }
        .onChange(of: selectedPhotoItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let img = UIImage(data: data),
                   let jpeg = img.jpegData(compressionQuality: 0.88) {
                    await MainActor.run {
                        draft.artworkData = jpeg
                        draft.artworkChanged = true
                        statusMessage = "Đã chọn ảnh bìa (\(ByteCountFormatter.string(fromByteCount: Int64(jpeg.count), countStyle: .file)))."
                    }
                }
            }
        }
        .sheet(isPresented: $showLibraryPicker) {
            MeineMediaFilePickerSheet(
                kind: .audio,
                allowsMultiple: true,
                initiallySelected: Set(selectedURLs)
            ) { urls in
                selectedURLs = urls
                activeIndex = 0
                Task { await loadCurrentTrack() }
            }
        }
    }

    private var fileSelectionCard: some View {
        HStack(spacing: 8) {
            Button {
                HapticTap.light()
                showLibraryPicker = true
            } label: {
                Label("Kho Meine", systemImage: "music.note.list")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(accent)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

            Button {
                HapticTap.light()
                UIKitFolderPickerPresenter.shared.presentFilePicker(
                    contentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .data],
                    asCopy: false,
                    onPick: { url in
                        if !selectedURLs.contains(url) {
                            selectedURLs.append(url)
                            activeIndex = selectedURLs.count - 1
                        }
                        Task { await loadCurrentTrack() }
                    },
                    onCancel: {}
                )
            } label: {
                Label("Từ Tệp", systemImage: "folder.badge.plus")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
        }
    }

    private var emptyPickerCard: some View {
        VStack(spacing: 10) {
            MeineIconBadge(systemName: "tag.fill", tint: accent, size: 48, cornerRadius: 14)
            Text("Chọn bài hát để sửa thẻ")
                .font(.subheadline.weight(.semibold))
            Text("ID3 · M4A · Bìa HD · Lời nhúng")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .meineSurface(.scrollCard, cornerRadius: 20)
    }

    private var batchStripCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Hàng loạt (\(selectedURLs.count) tệp)", systemImage: "square.stack.3d.up.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
                Spacer()
                Button("Xóa hết") {
                    selectedURLs.removeAll()
                    activeRecord = nil
                    draft = MusicTagDraft()
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.red)
            }
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(Array(selectedURLs.enumerated()), id: \.element.path) { idx, url in
                        Button {
                            activeIndex = idx
                            Task { await loadCurrentTrack() }
                        } label: {
                            Text(url.lastPathComponent)
                                .font(.caption2.weight(idx == activeIndex ? .bold : .medium))
                                .lineLimit(1)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(idx == activeIndex ? accent : Color.primary.opacity(0.08), in: Capsule())
                                .foregroundStyle(idx == activeIndex ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 16)
    }

    private var artworkAndSpecsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 14) {
                PhotosPicker(selection: $selectedPhotoItem, matching: .images) {
                    ZStack(alignment: .bottomTrailing) {
                        if let art = draft.artworkData, let img = UIImage(data: art) {
                            Image(uiImage: img)
                                .resizable()
                                .scaledToFill()
                                .frame(width: 82, height: 82)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        } else {
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .fill(accent.opacity(0.14))
                                .frame(width: 82, height: 82)
                                .overlay {
                                    Image(systemName: "photo.badge.plus")
                                        .font(.title2)
                                        .foregroundStyle(accent)
                                }
                        }
                        Image(systemName: "pencil.circle.fill")
                            .font(.subheadline)
                            .foregroundStyle(.white, accent)
                            .offset(x: 4, y: 4)
                    }
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 5) {
                    Text(activeRecord?.fileName ?? "Tệp âm thanh")
                        .font(.subheadline.weight(.bold))
                        .lineLimit(2)
                    if let rec = activeRecord {
                        HStack(spacing: 5) {
                            specBadge(rec.formatLabel)
                            if rec.bitrateKbps > 0 { specBadge("\(rec.bitrateKbps) kbps") }
                            specBadge("\(String(format: "%.1f", Double(rec.sampleRateHz) / 1000.0)) kHz")
                        }
                        Text(ByteCountFormatter.string(fromByteCount: rec.fileSizeBytes, countStyle: .file))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                    if draft.artworkData != nil {
                        Button("Xóa ảnh bìa", role: .destructive) {
                            draft.artworkData = nil
                            draft.artworkChanged = true
                        }
                        .font(.caption2.weight(.semibold))
                    }
                }
                Spacer(minLength: 0)
            }

            HStack(spacing: 8) {
                Button {
                    HapticTap.light()
                    Task { await autoFetchHDMetadataAndCover() }
                } label: {
                    HStack(spacing: 6) {
                        if isAutoMatching {
                            ProgressView().controlSize(.mini).tint(accent)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text("Tự tìm bìa & thẻ HD")
                    }
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                    .foregroundStyle(accent)
                }
                .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                .disabled(isAutoMatching)

                if selectedURLs.indices.contains(activeIndex) {
                    let url = selectedURLs[activeIndex]
                    Button {
                        HapticTap.light()
                        let localItem = CatalogItem(
                            id: "tag_preview_\(url.lastPathComponent)",
                            title: draft.title.nilIfEmpty ?? url.deletingPathExtension().lastPathComponent,
                            subtitle: draft.artist.nilIfEmpty ?? "Tệp cục bộ",
                            kind: .music,
                            symbol: "music.note",
                            streamURL: url.absoluteString,
                            badge: url.pathExtension.uppercased(),
                            artist: draft.artist.nilIfEmpty
                        )
                        app?.startMusicPlaybackFromWidget(
                            sourceID: SourceID(rawValue: "meine.local.tagger"),
                            item: localItem,
                            openPlayer: true
                        )
                    } label: {
                        Label("Nghe thử", systemImage: "play.fill")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 36)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                }
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18)
    }

    private func autoFetchHDMetadataAndCover() async {
        guard let rec = activeRecord else { return }
        isAutoMatching = true
        defer { isAutoMatching = false }
        let parsed = MusicTagParserEngine.parseTagsFromFilename(rec.fileName)
        let qTitle = draft.title.nilIfEmpty ?? parsed.title ?? MusicTagParserEngine.cleanBaseName(rec.fileName)
        let qArtist = draft.artist.nilIfEmpty ?? parsed.artist ?? ""
        let query = [qTitle, qArtist].filter { !$0.isEmpty }.joined(separator: " ")
        let matches = await MusicTagFileEngine.searchOnlineMetadata(query: query, limit: 1)
        guard let best = matches.first else {
            statusMessage = "Không tìm thấy thông tin khớp."
            return
        }
        if draft.title.isEmpty { draft.title = best.title }
        if draft.artist.isEmpty { draft.artist = best.artist }
        if draft.album.isEmpty, let al = best.album { draft.album = al }
        if draft.genre.isEmpty, let ge = best.genre { draft.genre = ge }
        if draft.year.isEmpty, let yr = best.year { draft.year = yr }
        if let artURL = best.artworkURL,
           let data = try? await URLSession.shared.data(from: artURL).0,
           !data.isEmpty {
            draft.artworkData = data
            draft.artworkChanged = true
        }
        statusMessage = "Đã lấy bìa & thẻ từ \(best.sourceLabel) — bấm Lưu để ghi vào tệp."
    }

    private func specBadge(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(accent.opacity(0.14), in: Capsule())
            .foregroundStyle(accent)
    }

    private var metadataFormCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(isBatchMode ? "Thông tin thẻ (để trống = giữ nguyên từng tệp)" : "Thông tin thẻ âm thanh")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            tagField("Tên bài hát", text: $draft.title)
            tagField("Nghệ sĩ", text: $draft.artist)
            tagField("Album", text: $draft.album)
            HStack(spacing: 10) {
                tagField("Thể loại", text: $draft.genre)
                tagField("Năm", text: $draft.year, keyboard: .numberPad)
                tagField("Số bài", text: $draft.trackNumber, keyboard: .numberPad)
            }
            tagField("Ghi chú (Comment)", text: $draft.comment)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18)
    }

    private func tagField(_ title: String, text: Binding<String>, keyboard: UIKeyboardType = .default) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
            TextField(title, text: text)
                .font(.subheadline)
                .keyboardType(keyboard)
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var lyricsFormCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Lời bài hát nhúng (USLT / ©lyr)")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Spacer()
                Button {
                    HapticTap.selection()
                    draft.lyrics = MusicTagParserEngine.instrumentalMarker
                } label: {
                    Label("Nhạc không lời", systemImage: "pianokeys")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(accent.opacity(0.14), in: Capsule())
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
            TextEditor(text: $draft.lyrics)
                .font(.caption.monospaced())
                .frame(minHeight: 96)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18)
    }

    private var filenameToolsCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Công cụ tên tệp thông minh")
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            Picker("Mẫu tên tệp", selection: $filenamePattern) {
                ForEach(MusicTagFilenamePattern.allCases) { p in
                    Text(p.title).tag(p)
                }
            }
            .pickerStyle(.menu)

            HStack(spacing: 10) {
                Button {
                    HapticTap.light()
                    guard let rec = activeRecord else { return }
                    let parsed = MusicTagParserEngine.parseTagsFromFilename(rec.fileName, pattern: filenamePattern)
                    if let t = parsed.title, !t.isEmpty { draft.title = t }
                    if let a = parsed.artist, !a.isEmpty { draft.artist = a }
                    if let al = parsed.album, !al.isEmpty { draft.album = al }
                    if let tr = parsed.trackNumber { draft.trackNumber = "\(tr)" }
                    statusMessage = "Đã tách thẻ từ tên tệp \"\(rec.fileName)\"."
                } label: {
                    Label("Tách thẻ từ tên tệp", systemImage: "wand.and.stars")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                .buttonStyle(.plain)

                Button {
                    HapticTap.light()
                    Task { await renameFilesFromTags() }
                } label: {
                    Label(isBatchMode ? "Đổi tên hàng loạt" : "Đổi tên tệp", systemImage: "pencil.and.outline")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(accent)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18)
    }

    private var saveActionButton: some View {
        Button {
            HapticTap.light()
            Task { await saveTags() }
        } label: {
            HStack {
                if isSaving {
                    ProgressView().tint(.white)
                } else {
                    Image(systemName: "checkmark.seal.fill")
                }
                Text(isBatchMode ? "Ghi thẻ cho \(selectedURLs.count) tệp" : "Lưu thẻ vào tệp âm thanh")
                    .font(.subheadline.weight(.bold))
            }
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(accent.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(isSaving)
    }

    private func loadCurrentTrack() async {
        guard !selectedURLs.isEmpty else { return }
        let safeIdx = min(max(0, activeIndex), selectedURLs.count - 1)
        activeIndex = safeIdx
        isLoading = true
        let (rec, art) = await MusicTagFileEngine.loadRecord(for: selectedURLs[safeIdx])
        activeRecord = rec
        draft = MusicTagDraft(
            title: rec.title,
            artist: rec.artist,
            album: rec.album,
            genre: rec.genre,
            year: rec.year,
            trackNumber: rec.trackNumber,
            comment: rec.comment,
            lyrics: rec.lyrics,
            artworkData: art,
            artworkChanged: false
        )
        isLoading = false
    }

    private func saveTags() async {
        guard !selectedURLs.isEmpty else { return }
        isSaving = true
        defer { isSaving = false }

        var okCount = 0
        var lastError: String?
        if isBatchMode {
            for url in selectedURLs {
                let (existing, existingArt) = await MusicTagFileEngine.loadRecord(for: url)
                let merged = MusicTagDraft(
                    title: draft.title.isEmpty ? existing.title : draft.title,
                    artist: draft.artist.isEmpty ? existing.artist : draft.artist,
                    album: draft.album.isEmpty ? existing.album : draft.album,
                    genre: draft.genre.isEmpty ? existing.genre : draft.genre,
                    year: draft.year.isEmpty ? existing.year : draft.year,
                    trackNumber: draft.trackNumber.isEmpty ? existing.trackNumber : draft.trackNumber,
                    comment: draft.comment.isEmpty ? existing.comment : draft.comment,
                    lyrics: draft.lyrics.isEmpty ? existing.lyrics : draft.lyrics,
                    artworkData: draft.artworkChanged ? draft.artworkData : existingArt,
                    artworkChanged: draft.artworkChanged
                )
                do {
                    try await MusicTagFileEngine.writeTags(merged, to: url)
                    okCount += 1
                } catch {
                    lastError = error.localizedDescription
                }
            }
        } else {
            do {
                try await MusicTagFileEngine.writeTags(draft, to: selectedURLs[activeIndex])
                okCount = 1
            } catch {
                lastError = error.localizedDescription
            }
        }

        if okCount > 0 {
            let msg = "Đã ghi thẻ thành công cho \(okCount)/\(selectedURLs.count) tệp."
            statusMessage = lastError == nil ? msg : "\(msg) Lỗi: \(lastError!)"
            app?.showHUD(msg)
            await loadCurrentTrack()
        } else if let lastError {
            statusMessage = lastError
            app?.showHUD(lastError)
        }
    }

    private func renameFilesFromTags() async {
        var renamed = 0
        for idx in selectedURLs.indices {
            let url = selectedURLs[idx]
            let (rec, _) = await MusicTagFileEngine.loadRecord(for: url)
            let useTitle = idx == activeIndex ? draft.title : rec.title
            let useArtist = idx == activeIndex ? draft.artist : rec.artist
            let useAlbum = idx == activeIndex ? draft.album : rec.album
            let useTrack = idx == activeIndex ? draft.trackNumber : rec.trackNumber
            let newName = MusicTagParserEngine.formatFilenameFromTags(
                title: useTitle,
                artist: useArtist,
                album: useAlbum,
                trackNumber: useTrack,
                fileExtension: url.pathExtension,
                pattern: filenamePattern
            )
            let dest = url.deletingLastPathComponent().appendingPathComponent(newName)
            guard dest.standardizedFileURL != url.standardizedFileURL else { continue }
            do {
                try FileManager.default.moveItem(at: url, to: dest)
                selectedURLs[idx] = dest
                renamed += 1
            } catch {
                statusMessage = "Không thể đổi tên \(url.lastPathComponent): \(error.localizedDescription)"
            }
        }
        if renamed > 0 {
            let msg = "Đã đổi tên \(renamed) tệp theo thẻ nhạc."
            statusMessage = msg
            app?.showHUD(msg)
            await loadCurrentTrack()
        }
    }
}

// MARK: - 2. ShazamKit Audio Fingerprinting & Online Auto-Match Tagger

@MainActor
@Observable
private final class ShazamAutoMatchCoordinator: NSObject, SHSessionDelegate {
    var isMatching = false
    var isListeningMic = false
    var candidates: [MusicAutoMatchCandidate] = []
    var selectedCandidate: MusicAutoMatchCandidate?
    var statusText: String? = nil

    var matchedTitle: String? { selectedCandidate?.title }
    var matchedArtist: String? { selectedCandidate?.artist }
    var matchedAlbum: String? { selectedCandidate?.album }
    var matchedGenre: String? { selectedCandidate?.genre }
    var matchedYear: String? { selectedCandidate?.year }
    var matchedArtworkURL: URL? { selectedCandidate?.artworkURL }

    @ObservationIgnored private var session: SHSession?
    @ObservationIgnored private var audioEngine: AVAudioEngine?
    @ObservationIgnored private var pendingFileFallbackURL: URL?

    func matchFile(at url: URL) async {
        stopMic()
        pendingFileFallbackURL = url
        isMatching = true
        statusText = "Đang nhận diện…"
        do {
            let signature = try await Task.detached(priority: .userInitiated) {
                try Self.generateSignature(from: url)
            }.value
            let shSession = SHSession()
            shSession.delegate = self
            self.session = shSession
            shSession.match(signature)
        } catch {
            await fallbackMatchFromFilenameAndTags(url: url)
        }
    }

    func toggleMicRecognition() {
        if isListeningMic {
            stopMic()
            statusText = nil
            return
        }
        Task {
            let granted = await AVAudioApplication.requestRecordPermission()
            guard granted else {
                statusText = "Chưa cấp quyền Micro trong Cài đặt iPhone."
                return
            }
            startMicListening()
        }
    }

    private func startMicListening() {
        pendingFileFallbackURL = nil
        isMatching = true
        isListeningMic = true
        statusText = "Đang nghe…"

        let shSession = SHSession()
        shSession.delegate = self
        self.session = shSession

        let engine = AVAudioEngine()
        self.audioEngine = engine
        do {
            let audioSession = AVAudioSession.sharedInstance()
            try audioSession.setCategory(.playAndRecord, mode: .measurement, options: [.defaultToSpeaker, .allowBluetoothA2DP])
            try audioSession.setActive(true)

            let input = engine.inputNode
            let format = input.outputFormat(forBus: 0)
            Self.installMicTap(on: input, format: format, session: shSession)
            engine.prepare()
            try engine.start()
        } catch {
            stopMic()
            statusText = "Không mở được micro: \(error.localizedDescription)"
        }
    }

    nonisolated private static func installMicTap(on input: AVAudioInputNode, format: AVAudioFormat, session: SHSession) {
        nonisolated(unsafe) let targetSession = session
        input.installTap(onBus: 0, bufferSize: 2048, format: format) { buffer, time in
            targetSession.matchStreamingBuffer(buffer, at: time)
        }
    }

    func stopMic() {
        audioEngine?.inputNode.removeTap(onBus: 0)
        audioEngine?.stop()
        audioEngine = nil
        isListeningMic = false
        isMatching = false
    }

    func searchOnlineMetadata(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        stopMic()
        isMatching = true
        statusText = "Đang tìm…"
        defer { isMatching = false }

        let found = await MusicTagFileEngine.searchOnlineMetadata(query: trimmed, limit: 5)
        candidates = found
        selectedCandidate = found.first
        statusText = found.isEmpty ? "Không tìm thấy bài hát khớp." : nil
    }

    private func fallbackMatchFromFilenameAndTags(url: URL) async {
        let (rec, _) = await MusicTagFileEngine.loadRecord(for: url)
        let parsed = MusicTagParserEngine.parseTagsFromFilename(rec.fileName)
        let title = rec.title.nilIfEmpty ?? parsed.title ?? MusicTagParserEngine.cleanBaseName(rec.fileName)
        let artist = rec.artist.nilIfEmpty ?? parsed.artist ?? ""
        let query = [title, artist].filter { !$0.isEmpty }.joined(separator: " ")
        let found = await MusicTagFileEngine.searchOnlineMetadata(query: query, limit: 5)
        isMatching = false
        candidates = found
        selectedCandidate = found.first
        statusText = found.isEmpty ? "Không khớp tự động — thử nhập tên bài bên trên." : nil
    }

    nonisolated private static func generateSignature(from url: URL) throws -> SHSignature {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let generator = SHSignatureGenerator()
        let sampleRate = format.sampleRate
        let totalFrames = file.length
        let startFrame: AVAudioFramePosition = totalFrames > AVAudioFramePosition(sampleRate * 24)
            ? AVAudioFramePosition(sampleRate * 10)
            : 0
        file.framePosition = startFrame
        let maxFramesToRead = AVAudioFrameCount(min(Int64(sampleRate * 12), totalFrames - startFrame))
        let chunkSize: AVAudioFrameCount = 8192
        var readTotal: AVAudioFrameCount = 0

        guard let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: chunkSize) else {
            throw NSError(domain: "MeineShazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không tạo được bộ đệm âm thanh"])
        }
        while readTotal < maxFramesToRead {
            let remaining = min(chunkSize, maxFramesToRead - readTotal)
            try file.read(into: pcm, frameCount: remaining)
            if pcm.frameLength == 0 { break }
            try generator.append(pcm, at: nil)
            readTotal += pcm.frameLength
        }
        return generator.signature()
    }

    nonisolated func session(_ session: SHSession, didFind match: SHMatch) {
        let item = match.mediaItems.first
        let title = item?.title ?? ""
        let artist = item?.artist ?? ""
        let genre = item?.genres.first
        let artworkURL = item?.artworkURL
        Task { @MainActor in
            self.stopMic()
            let primary = MusicAutoMatchCandidate(
                id: "shazam_\(title)_\(artist)",
                title: title,
                artist: artist,
                album: nil,
                genre: genre,
                year: nil,
                artworkURL: artworkURL,
                sourceLabel: "Shazam"
            )
            self.candidates = [primary]
            self.selectedCandidate = primary
            self.statusText = nil
            if let q = [title, artist].filter({ !$0.isEmpty }).joined(separator: " ").nilIfEmpty {
                let enriched = await MusicTagFileEngine.searchOnlineMetadata(query: q, limit: 3)
                if let best = enriched.first {
                    let merged = MusicAutoMatchCandidate(
                        id: primary.id,
                        title: primary.title.nilIfEmpty ?? best.title,
                        artist: primary.artist.nilIfEmpty ?? best.artist,
                        album: best.album,
                        genre: primary.genre ?? best.genre,
                        year: best.year,
                        artworkURL: best.artworkURL ?? primary.artworkURL,
                        sourceLabel: "Shazam"
                    )
                    self.selectedCandidate = merged
                    self.candidates = [merged] + enriched.dropFirst()
                }
            }
        }
    }

    nonisolated func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        Task { @MainActor in
            self.stopMic()
            if let fileURL = self.pendingFileFallbackURL {
                // Unsigned sideloaded IPAs lack ShazamKit App ID entitlement — transparently fall back to iTunes/Deezer matching!
                self.pendingFileFallbackURL = nil
                self.isMatching = true
                await self.fallbackMatchFromFilenameAndTags(url: fileURL)
            } else {
                self.statusText = "Không nhận diện được qua Shazam (IPA cài ngoài cần tìm theo tên hoặc tệp)."
            }
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct MusicAutoMatchView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @Environment(\.dismiss) private var dismiss
    @State private var coordinator = ShazamAutoMatchCoordinator()
    @State private var targetFileURL: URL?
    @State private var showMeineAudioPicker = false
    @State private var manualQuery = ""
    @State private var fillMissingOnly = true
    @State private var isWriting = false

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#0EA5E9") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 8) {
                        Button {
                            HapticTap.light()
                            showMeineAudioPicker = true
                        } label: {
                            Label("Kho Meine", systemImage: "music.note.list")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(accent)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                        Button {
                            HapticTap.light()
                            UIKitFolderPickerPresenter.shared.presentFilePicker(
                                contentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .data],
                                asCopy: false,
                                onPick: { url in
                                    targetFileURL = url
                                    Task { await coordinator.matchFile(at: url) }
                                },
                                onCancel: {}
                            )
                        } label: {
                            Label("Tệp", systemImage: "folder")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                        Button {
                            HapticTap.light()
                            coordinator.toggleMicRecognition()
                        } label: {
                            Label(coordinator.isListeningMic ? "Dừng" : "Micro", systemImage: coordinator.isListeningMic ? "stop.circle.fill" : "mic.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background((coordinator.isListeningMic ? Color.red : Color.purple).opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(coordinator.isListeningMic ? .red : .purple)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                    }

                    HStack(spacing: 8) {
                        TextField("Tên bài hát, ca sĩ…", text: $manualQuery)
                            .font(.subheadline)
                            .submitLabel(.search)
                            .onSubmit {
                                Task { await coordinator.searchOnlineMetadata(query: manualQuery) }
                            }
                            .padding(.horizontal, 12)
                            .padding(.vertical, 9)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        Button("Tìm") {
                            HapticTap.light()
                            Task { await coordinator.searchOnlineMetadata(query: manualQuery) }
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(accent, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(.white)
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.95))
                    }

                    if coordinator.isMatching || coordinator.statusText != nil {
                        HStack(spacing: 8) {
                            if coordinator.isMatching {
                                ProgressView().controlSize(.small).tint(accent)
                            }
                            if let st = coordinator.statusText {
                                Text(st)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 18)

                if coordinator.candidates.count > 1 {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(coordinator.candidates) { cand in
                                let picked = coordinator.selectedCandidate?.id == cand.id
                                Button {
                                    HapticTap.selection()
                                    withAnimation(MeineMotion.quickState) {
                                        coordinator.selectedCandidate = cand
                                    }
                                } label: {
                                    Text("\(cand.title) · \(cand.sourceLabel)")
                                        .font(.caption2.weight(picked ? .bold : .medium))
                                        .lineLimit(1)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 7)
                                        .background(picked ? accent : Color.primary.opacity(0.08), in: Capsule())
                                        .foregroundStyle(picked ? .white : .primary)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                if let title = coordinator.matchedTitle {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 12) {
                            if let artURL = coordinator.matchedArtworkURL {
                                AsyncImage(url: artURL) { phase in
                                    if let img = phase.image {
                                        img.resizable().scaledToFill()
                                    } else {
                                        Color.primary.opacity(0.08)
                                    }
                                }
                                .frame(width: 78, height: 78)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title)
                                    .font(.headline.weight(.bold))
                                    .lineLimit(2)
                                if let artist = coordinator.matchedArtist, !artist.isEmpty {
                                    Text(artist)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                        .lineLimit(1)
                                }
                                HStack(spacing: 6) {
                                    if let album = coordinator.matchedAlbum {
                                        Text(album).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                                    }
                                    if let year = coordinator.matchedYear {
                                        Text("· \(year)").font(.caption2).foregroundStyle(.secondary)
                                    }
                                }
                            }
                            Spacer()
                        }

                        Button {
                            HapticTap.light()
                            let q = [title, coordinator.matchedArtist ?? ""].filter { !$0.isEmpty }.joined(separator: " ")
                            app?.pendingCrossSourceSearch = q
                            dismiss()
                        } label: {
                            Label("Tìm nghe trong Meine", systemImage: "magnifyingglass")
                                .font(.caption.weight(.bold))
                                .frame(maxWidth: .infinity, minHeight: 42)
                                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(.primary)
                        }
                        .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))

                        Toggle("Chỉ bổ sung thẻ còn thiếu", isOn: $fillMissingOnly)
                            .font(.caption.weight(.medium))

                        if let fileURL = targetFileURL {
                            Button {
                                HapticTap.light()
                                Task { await applyMatchToFile(fileURL) }
                            } label: {
                                HStack {
                                    if isWriting { ProgressView().tint(.white) }
                                    Image(systemName: "arrow.down.doc.fill")
                                    Text("Ghi thẻ vào \(fileURL.lastPathComponent)")
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(accent.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
                            .disabled(isWriting)
                        } else {
                            Button {
                                showMeineAudioPicker = true
                            } label: {
                                Label("Chọn tệp nhạc để ghi thẻ", systemImage: "music.note.list")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
                        }
                    }
                    .padding(14)
                    .meineSurface(.scrollCard, cornerRadius: 18)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .navigationTitle("Nhận diện bài hát")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onDisappear { coordinator.stopMic() }
        .sheet(isPresented: $showMeineAudioPicker) {
            MeineMediaFilePickerSheet(kind: .audio, allowsMultiple: false, initiallySelected: []) { urls in
                if let picked = urls.first {
                    targetFileURL = picked
                    Task { await coordinator.matchFile(at: picked) }
                }
            }
        }
    }

    private func applyMatchToFile(_ url: URL) async {
        isWriting = true
        defer { isWriting = false }
        let (existing, existingArt) = await MusicTagFileEngine.loadRecord(for: url)
        var fetchedArt: Data?
        if let artURL = coordinator.matchedArtworkURL {
            fetchedArt = try? await URLSession.shared.data(from: artURL).0
        }
        func pick(_ newVal: String?, old: String) -> String {
            let trimmed = (newVal ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            if fillMissingOnly && !old.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return old
            }
            return trimmed.isEmpty ? old : trimmed
        }
        let useArt: Data? = (fillMissingOnly && existingArt != nil) ? existingArt : (fetchedArt ?? existingArt)
        let draft = MusicTagDraft(
            title: pick(coordinator.matchedTitle, old: existing.title),
            artist: pick(coordinator.matchedArtist, old: existing.artist),
            album: pick(coordinator.matchedAlbum, old: existing.album),
            genre: pick(coordinator.matchedGenre, old: existing.genre),
            year: pick(coordinator.matchedYear, old: existing.year),
            trackNumber: existing.trackNumber,
            comment: existing.comment,
            lyrics: existing.lyrics,
            artworkData: useArt,
            artworkChanged: useArt != existingArt
        )
        do {
            try await MusicTagFileEngine.writeTags(draft, to: url)
            coordinator.statusText = "Đã ghi thẻ & bìa HD."
            app?.showHUD("Đã lưu thẻ bài hát")
        } catch {
            coordinator.statusText = error.localizedDescription
        }
    }
}

// MARK: - 3. Music Library Checkup (Complete / Missing Tags / Duplicates)

struct MusicLibraryCheckupView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var report: MusicLibraryCheckupReport?
    @State private var isScanning = false
    @State private var autoFillingPath: String?
    @State private var selectedFilter = 0 // 0 = Missing, 1 = Duplicates, 2 = Complete
    @State private var editingURL: URL?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#10B981") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                if isScanning {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text("Đang quét kho nhạc…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 84)
                    .meineSurface(.scrollCard, cornerRadius: 18)
                } else if let report {
                    HStack(spacing: 10) {
                        statTile(title: "Thiếu thẻ", count: report.missingTagTracks.count, tint: .orange)
                        statTile(title: "Trùng lặp", count: report.duplicateGroups.count, tint: .red)
                        statTile(title: "Đủ thẻ", count: report.completeTracks.count, tint: .green)
                    }

                    Picker("Bộ lọc", selection: $selectedFilter) {
                        Text("Thiếu thẻ (\(report.missingTagTracks.count))").tag(0)
                        Text("Trùng lặp (\(report.duplicateGroups.count))").tag(1)
                        Text("Đủ thẻ (\(report.completeTracks.count))").tag(2)
                    }
                    .pickerStyle(.segmented)

                    if selectedFilter == 0 {
                        if report.missingTagTracks.isEmpty {
                            emptyState("Mọi tệp nhạc đều đã đủ thẻ.")
                        } else {
                            ForEach(report.missingTagTracks) { track in
                                trackCheckupRow(track, showAutoFill: true)
                            }
                        }
                    } else if selectedFilter == 1 {
                        if report.duplicateGroups.isEmpty {
                            emptyState("Không có bài hát trùng lặp.")
                        } else {
                            ForEach(report.duplicateGroups) { group in
                                VStack(alignment: .leading, spacing: 8) {
                                    Text("\(group.tracks.first?.title.nilIfEmpty ?? group.normalizedTitle) (\(group.tracks.count) bản)")
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.red)
                                    ForEach(group.tracks) { track in
                                        HStack {
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(track.fileName).font(.caption.weight(.semibold)).lineLimit(1)
                                                Text("\(track.formatLabel) · \(track.bitrateKbps) kbps · \(ByteCountFormatter.string(fromByteCount: track.fileSizeBytes, countStyle: .file))")
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                            Spacer()
                                            Button(role: .destructive) {
                                                HapticTap.light()
                                                _ = try? LocalTrashManager.shared.moveToTrash(at: track.url)
                                                app?.showHUD("Đã chuyển vào Thùng rác")
                                                Task { await runScan() }
                                            } label: {
                                                Image(systemName: "trash")
                                                    .font(.caption.weight(.semibold))
                                                    .padding(8)
                                                    .background(Color.red.opacity(0.12), in: Circle())
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                }
                                .padding(12)
                                .meineSurface(.scrollCard, cornerRadius: 16)
                            }
                        }
                    } else {
                        if report.completeTracks.isEmpty {
                            emptyState("Chưa có bài hát đủ thẻ.")
                        } else {
                            ForEach(report.completeTracks) { track in
                                trackCheckupRow(track, showAutoFill: false)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .navigationTitle("Kiểm tra kho nhạc")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    HapticTap.light()
                    Task { await runScan() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .disabled(isScanning)
            }
        }
        .task { await runScan() }
        .sheet(item: Binding(
            get: { editingURL.map { IdentifiableURL(url: $0) } },
            set: { editingURL = $0?.url }
        )) { wrapped in
            NavigationStack {
                MusicTagEditorView(preselectedURLs: [wrapped.url])
                    .toolbar {
                        ToolbarItem(placement: .topBarTrailing) {
                            Button("Xong") {
                                editingURL = nil
                                Task { await runScan() }
                            }
                        }
                    }
            }
            .meineSheetPresentation()
        }
    }

    private struct IdentifiableURL: Identifiable {
        let url: URL
        var id: String { url.path }
    }

    private func statTile(title: String, count: Int, tint: Color) -> some View {
        VStack(spacing: 4) {
            Text("\(count)")
                .font(.title3.weight(.bold).monospacedDigit())
                .contentTransition(.numericText())
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .meineSurface(.scrollCard, cornerRadius: 16)
    }

    private func trackCheckupRow(_ track: MusicTagTrackRecord, showAutoFill: Bool) -> some View {
        let isFilling = autoFillingPath == track.url.path
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 3) {
                Text(track.title.isEmpty ? track.fileName : track.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(track.artist.isEmpty ? track.formatLabel : "\(track.artist) · \(track.formatLabel)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                if !track.missingFields.isEmpty {
                    Text("Thiếu: \(track.missingFields.joined(separator: ", "))")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                }
            }
            Spacer()
            if showAutoFill {
                Button {
                    HapticTap.light()
                    Task { await autoFillTrack(track) }
                } label: {
                    if isFilling {
                        ProgressView().controlSize(.mini).tint(accent)
                            .frame(width: 28, height: 28)
                    } else {
                        Image(systemName: "wand.and.stars")
                            .font(.caption.weight(.bold))
                            .frame(width: 32, height: 32)
                            .background(Color.orange.opacity(0.14), in: Circle())
                            .foregroundStyle(.orange)
                    }
                }
                .buttonStyle(.plain)
                .disabled(autoFillingPath != nil)
            }
            Button {
                HapticTap.selection()
                editingURL = track.url
            } label: {
                Text("Sửa")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 7)
                    .background(accent.opacity(0.14), in: Capsule())
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 16)
    }

    private func emptyState(_ text: String) -> some View {
        Text(text)
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(24)
            .meineSurface(.scrollCard, cornerRadius: 18)
    }

    private func autoFillTrack(_ track: MusicTagTrackRecord) async {
        autoFillingPath = track.url.path
        defer { autoFillingPath = nil }

        let parsed = MusicTagParserEngine.parseTagsFromFilename(track.fileName)
        let qTitle = track.title.nilIfEmpty ?? parsed.title ?? MusicTagParserEngine.cleanBaseName(track.fileName)
        let qArtist = track.artist.nilIfEmpty ?? parsed.artist ?? ""
        let query = [qTitle, qArtist].filter { !$0.isEmpty }.joined(separator: " ")
        let matches = await MusicTagFileEngine.searchOnlineMetadata(query: query, limit: 1)
        guard let best = matches.first else {
            app?.showHUD("Không tìm thấy thông tin khớp")
            return
        }
        let (existing, existingArt) = await MusicTagFileEngine.loadRecord(for: track.url)
        var newArt = existingArt
        if newArt == nil, let artURL = best.artworkURL {
            newArt = try? await URLSession.shared.data(from: artURL).0
        }
        let draft = MusicTagDraft(
            title: existing.title.nilIfEmpty ?? best.title,
            artist: existing.artist.nilIfEmpty ?? best.artist,
            album: existing.album.nilIfEmpty ?? (best.album ?? ""),
            genre: existing.genre.nilIfEmpty ?? (best.genre ?? ""),
            year: existing.year.nilIfEmpty ?? (best.year ?? ""),
            trackNumber: existing.trackNumber,
            comment: existing.comment,
            lyrics: existing.lyrics,
            artworkData: newArt,
            artworkChanged: newArt != existingArt
        )
        do {
            try await MusicTagFileEngine.writeTags(draft, to: track.url)
            app?.showHUD("Đã tự điền thẻ cho \(best.title)")
            await runScan()
        } catch {
            app?.showHUD(error.localizedDescription)
        }
    }

    private func runScan() async {
        isScanning = true
        let urls = MusicTagFileEngine.discoverLocalAudioFiles()
        var records: [MusicTagTrackRecord] = []
        records.reserveCapacity(urls.count)
        for u in urls {
            let (rec, _) = await MusicTagFileEngine.loadRecord(for: u)
            records.append(rec)
        }
        report = MusicTagParserEngine.analyzeLibraryCheckup(tracks: records)
        isScanning = false
    }
}

// MARK: - 4. Video -> Audio Extractor (with MP3tag Auto-Trim Last 3s Outro!)

struct VideoAudioExtractorView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var sourceVideoURL: URL?
    @State private var selectedPhotoVideo: PhotosPickerItem?
    @State private var showMeineVideoPicker = false
    @State private var durationSeconds: Double = 0
    @State private var outputFormat: String = "m4a" // "m4a" | "wav"
    @State private var autoTrimOutro3s = true
    @State private var isExporting = false
    @State private var exportedAudioURL: URL?
    @State private var statusMessage: String?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#8B5CF6") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 8) {
                    Button {
                        HapticTap.light()
                        showMeineVideoPicker = true
                    } label: {
                        Label("Kho Meine", systemImage: "arrow.down.circle.fill")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                    PhotosPicker(selection: $selectedPhotoVideo, matching: .videos) {
                        Label("Ảnh", systemImage: "photo.on.rectangle")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                    Button {
                        HapticTap.light()
                        UIKitFolderPickerPresenter.shared.presentFilePicker(
                            contentTypes: [.movie, .video, .mpeg4Movie, .quickTimeMovie, .data],
                            asCopy: true,
                            onPick: { url in
                                sourceVideoURL = url
                                Task { await inspectVideo(url) }
                            },
                            onCancel: {}
                        )
                    } label: {
                        Label("Tệp", systemImage: "folder")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 42)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                }

                VStack(alignment: .leading, spacing: 12) {
                    if let url = sourceVideoURL {
                        HStack(spacing: 10) {
                            Image(systemName: "film.fill").foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent).font(.subheadline.weight(.bold)).lineLimit(1)
                                if durationSeconds > 0 {
                                    Text(TimeCodes.format(durationSeconds))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                }
                            }
                            Spacer()
                        }
                    } else {
                        Text("Chưa chọn video")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Picker("Định dạng", selection: $outputFormat) {
                        Text("M4A (AAC)").tag("m4a")
                        Text("WAV (PCM)").tag("wav")
                    }
                    .pickerStyle(.segmented)

                    Toggle("Cắt 3 giây cuối (outro)", isOn: $autoTrimOutro3s)
                        .font(.subheadline.weight(.medium))

                    Button {
                        HapticTap.light()
                        Task { await extractAudio() }
                    } label: {
                        HStack {
                            if isExporting { ProgressView().tint(.white) }
                            Image(systemName: "waveform.path.badge.plus")
                            Text(isExporting ? "Đang tách nhạc…" : "Tách nhạc")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(accent.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(TactileCardButtonStyle(pressScale: 0.97))
                    .disabled(sourceVideoURL == nil || isExporting)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 18)

                if let exportedAudioURL {
                    VStack(alignment: .leading, spacing: 10) {
                        Label(exportedAudioURL.lastPathComponent, systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)
                            .lineLimit(1)

                        HStack(spacing: 8) {
                            Button {
                                HapticTap.light()
                                let localItem = CatalogItem(
                                    id: "extracted_\(exportedAudioURL.lastPathComponent)",
                                    title: exportedAudioURL.deletingPathExtension().lastPathComponent,
                                    subtitle: "Tách từ Video",
                                    kind: .music,
                                    symbol: "waveform",
                                    streamURL: exportedAudioURL.absoluteString,
                                    badge: outputFormat.uppercased()
                                )
                                app?.startMusicPlaybackFromWidget(
                                    sourceID: SourceID(rawValue: "meine.local.extracted"),
                                    item: localItem,
                                    openPlayer: true
                                )
                            } label: {
                                Label("Phát ngay", systemImage: "play.fill")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(.white)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                            NavigationLink {
                                MusicTagEditorView(preselectedURLs: [exportedAudioURL])
                            } label: {
                                Label("Sửa thẻ", systemImage: "tag.fill")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))

                            ShareLink(item: exportedAudioURL) {
                                Image(systemName: "square.and.arrow.up")
                                    .font(.caption.weight(.bold))
                                    .frame(width: 44, height: 40)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(TactileCardButtonStyle(pressScale: 0.96))
                        }
                    }
                    .padding(14)
                    .meineSurface(.scrollCard, cornerRadius: 18)
                }

                if let statusMessage {
                    Text(statusMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .navigationTitle("Tách nhạc từ Video")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .sheet(isPresented: $showMeineVideoPicker) {
            MeineMediaFilePickerSheet(kind: .video, allowsMultiple: false, initiallySelected: []) { urls in
                if let picked = urls.first {
                    sourceVideoURL = picked
                    Task { await inspectVideo(picked) }
                }
            }
        }
        .onChange(of: selectedPhotoVideo) { _, item in
            guard let item else { return }
            Task {
                if let picked = try? await item.loadTransferable(type: MeinePickedVideoTransferable.self) {
                    await MainActor.run { sourceVideoURL = picked.url }
                    await inspectVideo(picked.url)
                }
            }
        }
    }

    private func inspectVideo(_ url: URL) async {
        let asset = AVURLAsset(url: url)
        let dur = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 0
        await MainActor.run {
            durationSeconds = dur.isFinite ? max(0, dur) : 0
        }
    }

    private func extractAudio() async {
        guard let src = sourceVideoURL else { return }
        isExporting = true
        statusMessage = nil
        defer { isExporting = false }

        do {
            let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            let outDir = docs.appendingPathComponent("ExtractedAudio", isDirectory: true)
            try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
            let stem = MusicTagParserEngine.sanitizeFilenameComponent(src.deletingPathExtension().lastPathComponent)
            let safeStem = stem.isEmpty ? "Audio_\(Int(Date().timeIntervalSince1970))" : stem
            let outURL = outDir.appendingPathComponent("\(safeStem)_\(Int(Date().timeIntervalSince1970) % 10000).\(outputFormat)")

            let asset = AVURLAsset(url: src)
            let dur = try await asset.load(.duration)
            let durSec = CMTimeGetSeconds(dur)
            let endSec = (autoTrimOutro3s && durSec > 5.0) ? (durSec - 3.0) : durSec
            let trimRange = CMTimeRange(start: .zero, duration: CMTime(seconds: max(0.5, endSec), preferredTimescale: 600))

            if outputFormat == "wav" {
                try await Self.exportWAV(asset: asset, timeRange: trimRange, to: outURL)
            } else {
                guard let exporter = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetAppleM4A) else {
                    throw MusicTagFileError.exportFailed("Không thể tạo AVAssetExportSession M4A")
                }
                exporter.timeRange = trimRange
                try await exporter.export(to: outURL, as: .m4a)
            }

            exportedAudioURL = outURL
            statusMessage = nil
            app?.showHUD("Đã tách \(outURL.lastPathComponent)")
        } catch {
            statusMessage = error.localizedDescription
        }
    }

    nonisolated private static func exportWAV(asset: AVAsset, timeRange: CMTimeRange, to outURL: URL) async throws {
        guard let audioTrack = try await asset.loadTracks(withMediaType: .audio).first else {
            throw MusicTagFileError.exportFailed("Video không chứa luồng âm thanh.")
        }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = timeRange
        let readerOutput = AVAssetReaderTrackOutput(track: audioTrack, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        reader.add(readerOutput)

        let writer = try AVAssetWriter(outputURL: outURL, fileType: .wav)
        let writerInput = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 44100,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        writer.add(writerInput)

        reader.startReading()
        writer.startWriting()
        writer.startSession(atSourceTime: .zero)

        nonisolated(unsafe) let safeInput = writerInput
        nonisolated(unsafe) let safeOutput = readerOutput
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let queue = DispatchQueue(label: "meine.wav.extractor")
            nonisolated(unsafe) var didResume = false
            safeInput.requestMediaDataWhenReady(on: queue) {
                while safeInput.isReadyForMoreMediaData {
                    if let sample = safeOutput.copyNextSampleBuffer() {
                        safeInput.append(sample)
                    } else {
                        safeInput.markAsFinished()
                        if !didResume {
                            didResume = true
                            continuation.resume()
                        }
                        break
                    }
                }
            }
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw MusicTagFileError.exportFailed(writer.error?.localizedDescription ?? "Lỗi xuất WAV")
        }
    }
}

// MARK: - 5. Nearby SMB & WebDAV LAN Auto-Discovery (Bonjour _smb._tcp / _webdav._tcp)

struct NearbyLANDevice: Identifiable, Hashable, Sendable {
    let id: String
    let name: String
    let serviceType: String // "_smb._tcp" or "_webdav._tcp"
    let domain: String

    var defaultPort: Int { serviceType == "_smb._tcp" ? 445 : 80 }
    var suggestedHost: String {
        let slug = name
            .replacingOccurrences(of: " ", with: "-")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return slug.hasSuffix(".local") ? slug : "\(slug).local"
    }
    var protocolBadge: String { serviceType == "_smb._tcp" ? "SMB / NAS" : "WebDAV" }
}

@MainActor
@Observable
final class NearbySMBDiscoveryService {
    var devices: [NearbyLANDevice] = []
    var isScanning = false

    @ObservationIgnored private var smbBrowser: NWBrowser?
    @ObservationIgnored private var webdavBrowser: NWBrowser?

    func startScanning() {
        stopScanning()
        isScanning = true
        let queue = DispatchQueue(label: "meine.lan.bonjour.browser")

        let smb = NWBrowser(for: .bonjour(type: "_smb._tcp", domain: nil), using: .tcp)
        smb.browseResultsChangedHandler = { [weak self] results, _ in
            let parsed = Self.extractDevices(from: results, serviceType: "_smb._tcp")
            Task { @MainActor in
                self?.merge(parsed, serviceType: "_smb._tcp")
            }
        }
        smb.start(queue: queue)
        smbBrowser = smb

        let dav = NWBrowser(for: .bonjour(type: "_webdav._tcp", domain: nil), using: .tcp)
        dav.browseResultsChangedHandler = { [weak self] results, _ in
            let parsed = Self.extractDevices(from: results, serviceType: "_webdav._tcp")
            Task { @MainActor in
                self?.merge(parsed, serviceType: "_webdav._tcp")
            }
        }
        dav.start(queue: queue)
        webdavBrowser = dav
    }

    func stopScanning() {
        smbBrowser?.cancel()
        smbBrowser = nil
        webdavBrowser?.cancel()
        webdavBrowser = nil
        isScanning = false
    }

    private func merge(_ incoming: [NearbyLANDevice], serviceType: String) {
        devices.removeAll { $0.serviceType == serviceType }
        devices.append(contentsOf: incoming)
        devices.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    nonisolated private static func extractDevices(from results: Set<NWBrowser.Result>, serviceType: String) -> [NearbyLANDevice] {
        results.compactMap { result in
            if case let .service(name, type, domain, _) = result.endpoint {
                return NearbyLANDevice(
                    id: "\(type)::\(name)::\(domain)",
                    name: name,
                    serviceType: serviceType,
                    domain: domain
                )
            }
            return nil
        }
    }
}
