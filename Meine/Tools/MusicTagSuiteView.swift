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
        let tmpURL = url.deletingLastPathComponent().appendingPathComponent(".meine_tag_\(UUID().uuidString).m4a")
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
        if !draft.comment.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            addItem(identifier: .iTunesMetadataUserComment, value: draft.comment as NSString)
        }
        if let art = draft.artworkData, !art.isEmpty {
            addItem(identifier: .commonIdentifierArtwork, value: art as NSData)
        }

        exporter.metadata = items
        do {
            try await exporter.export(to: tmpURL, as: .m4a)
            _ = try FileManager.default.replaceItemAt(url, withItemAt: tmpURL)
        } catch {
            try? FileManager.default.removeItem(at: tmpURL)
            throw MusicTagFileError.exportFailed(error.localizedDescription)
        }
    }

    static func discoverLocalAudioFiles() -> [URL] {
        let fm = FileManager.default
        guard let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first else { return [] }
        let searchRoots = [
            docs,
            docs.appendingPathComponent("Downloads", isDirectory: true),
            docs.appendingPathComponent("ExtractedAudio", isDirectory: true),
            docs.appendingPathComponent("Music", isDirectory: true)
        ]
        var seen: Set<String> = []
        var found: [URL] = []
        for root in searchRoots where fm.fileExists(atPath: root.path) {
            guard let enumerator = fm.enumerator(
                at: root,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for case let fileURL as URL in enumerator {
                if fileURL.path.contains("/.Trash/") || fileURL.path.contains("/LocalAIModels/") || fileURL.path.contains("/MeineVoicePacks/") {
                    continue
                }
                if audioExtensions.contains(fileURL.pathExtension.lowercased()),
                   seen.insert(fileURL.standardizedFileURL.path).inserted {
                    found.append(fileURL)
                }
                if found.count >= 400 { break }
            }
        }
        return found.sorted { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }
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
    @State private var isSaving = false
    @State private var statusMessage: String?
    @State private var showLibraryPicker = false
    @State private var libraryFiles: [URL] = []

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#EC4899") }
    private var isBatchMode: Bool { selectedURLs.count > 1 }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                fileSelectionCard

                if selectedURLs.isEmpty {
                    emptyPickerCard
                } else if isLoading {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text("Đang đọc thẻ âm thanh…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 100)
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
        .navigationTitle("Sửa thẻ nhạc · MP3tag")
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
                        statusMessage = "Đã chọn ảnh bìa mới (\(ByteCountFormatter.string(fromByteCount: Int64(jpeg.count), countStyle: .file)))."
                    }
                }
            }
        }
        .sheet(isPresented: $showLibraryPicker) {
            NavigationStack {
                List {
                    if libraryFiles.isEmpty {
                        Text("Chưa có tệp nhạc cục bộ trong Thư mục ứng dụng / Downloads.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(libraryFiles, id: \.path) { url in
                            let picked = selectedURLs.contains(url)
                            Button {
                                HapticTap.selection()
                                if picked {
                                    selectedURLs.removeAll { $0 == url }
                                } else {
                                    selectedURLs.append(url)
                                }
                            } label: {
                                HStack {
                                    Image(systemName: picked ? "checkmark.circle.fill" : "circle")
                                        .foregroundStyle(picked ? accent : .secondary)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(url.lastPathComponent)
                                            .font(.subheadline.weight(.medium))
                                            .foregroundStyle(.primary)
                                            .lineLimit(1)
                                        Text(url.pathExtension.uppercased())
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .navigationTitle("Nhạc cục bộ (\(libraryFiles.count))")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Xong") {
                            showLibraryPicker = false
                            activeIndex = 0
                            Task { await loadCurrentTrack() }
                        }
                        .fontWeight(.semibold)
                    }
                }
            }
            .meineSheetPresentation()
        }
    }

    private var fileSelectionCard: some View {
        HStack(spacing: 10) {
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
                Label("Chọn từ Tệp", systemImage: "folder.badge.plus")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(accent)
            }
            .buttonStyle(.plain)

            Button {
                HapticTap.light()
                libraryFiles = MusicTagFileEngine.discoverLocalAudioFiles()
                showLibraryPicker = true
            } label: {
                Label("Chọn nhạc trong máy", systemImage: "music.note.list")
                    .font(.caption.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 42)
                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .foregroundStyle(.primary)
            }
            .buttonStyle(.plain)
        }
    }

    private var emptyPickerCard: some View {
        VStack(spacing: 12) {
            MeineIconBadge(systemName: "tag.fill", tint: accent, size: 54, cornerRadius: 16)
            Text("Sửa thẻ nhạc ID3 / M4A / FLAC")
                .font(.headline.weight(.bold))
            Text("Chỉnh sửa tiêu đề, nghệ sĩ, album, ảnh bìa, lời bài hát nhúng, tách thẻ từ tên tệp hoặc đổi tên tệp hàng loạt.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(24)
        .meineSurface(.scrollCard, cornerRadius: 20)
    }

    private var batchStripCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("Chế độ sửa hàng loạt (\(selectedURLs.count) tệp)", systemImage: "square.stack.3d.up.fill")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(accent)
                Spacer()
                Button("Xóa danh sách") {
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
                    HStack(spacing: 6) {
                        specBadge(rec.formatLabel)
                        if rec.bitrateKbps > 0 { specBadge("\(rec.bitrateKbps) kbps") }
                        specBadge("\(String(format: "%.1f", Double(rec.sampleRateHz) / 1000.0)) kHz")
                        specBadge(rec.channels == 1 ? "Mono" : "Stereo")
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
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18)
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
    var matchedTitle: String?
    var matchedArtist: String?
    var matchedAlbum: String?
    var matchedGenre: String?
    var matchedYear: String?
    var matchedArtworkURL: URL?
    var statusText: String = "Chọn tệp nhạc hoặc bấm nghe micro để nhận diện bằng ShazamKit."

    @ObservationIgnored private var session: SHSession?
    @ObservationIgnored private var audioEngine: AVAudioEngine?

    func matchFile(at url: URL) async {
        stopMic()
        isMatching = true
        statusText = "Đang trích xuất dấu vân tay âm thanh (ShazamKit)…"
        do {
            let signature = try await Task.detached(priority: .userInitiated) {
                try Self.generateSignature(from: url)
            }.value
            let shSession = SHSession()
            shSession.delegate = self
            self.session = shSession
            shSession.match(signature)
        } catch {
            isMatching = false
            statusText = "Không thể tạo dấu vân tay từ tệp: \(error.localizedDescription)"
        }
    }

    func toggleMicRecognition() {
        if isListeningMic {
            stopMic()
            statusText = "Đã dừng nghe micro."
            return
        }
        isMatching = true
        isListeningMic = true
        statusText = "Đang lắng nghe bài hát xung quanh…"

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
            statusText = "Không thể mở micro: \(error.localizedDescription)"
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

    func searchITunesMetadata(query: String) async {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isMatching = true
        statusText = "Đang tìm thông tin bài hát & ảnh bìa HD từ iTunes…"
        defer { isMatching = false }

        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: trimmed),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = comps?.url else { return }
        do {
            let (data, _) = try await URLSession.shared.data(from: url)
            if let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
               let results = root["results"] as? [[String: Any]],
               let first = results.first {
                matchedTitle = first["trackName"] as? String
                matchedArtist = first["artistName"] as? String
                matchedAlbum = first["collectionName"] as? String
                matchedGenre = first["primaryGenreName"] as? String
                if let release = first["releaseDate"] as? String, release.count >= 4 {
                    matchedYear = String(release.prefix(4))
                }
                if let artStr = first["artworkUrl100"] as? String {
                    matchedArtworkURL = URL(string: artStr.replacingOccurrences(of: "100x100bb", with: "1000x1000bb"))
                }
                statusText = "Đã tìm thấy thông tin khớp từ iTunes!"
            } else {
                statusText = "Không tìm thấy bài hát khớp trên iTunes."
            }
        } catch {
            statusText = "Lỗi tìm kiếm iTunes: \(error.localizedDescription)"
        }
    }

    nonisolated private static func generateSignature(from url: URL) throws -> SHSignature {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let file = try AVAudioFile(forReading: url)
        let format = file.processingFormat
        let generator = SHSignatureGenerator()
        // Sample up to ~12 seconds starting 10s in (or from 0 if short track)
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
            throw NSError(domain: "MeineShazam", code: -1, userInfo: [NSLocalizedDescriptionKey: "Không khởi tạo được bộ đệm âm thanh"])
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
        let title = item?.title
        let artist = item?.artist
        let genre = item?.genres.first
        let artworkURL = item?.artworkURL
        Task { @MainActor in
            self.stopMic()
            self.matchedTitle = title
            self.matchedArtist = artist
            self.matchedGenre = genre
            self.matchedArtworkURL = artworkURL
            self.statusText = "Đã nhận diện thành công qua ShazamKit!"
            // Enrich album & release year via iTunes in background
            if let q = [artist, title].compactMap({ $0 }).joined(separator: " ").nilIfEmpty {
                await self.enrichMissingAlbumAndYear(query: q)
            }
        }
    }

    nonisolated func session(_ session: SHSession, didNotFindMatchFor signature: SHSignature, error: Error?) {
        let msg = error?.localizedDescription ?? "Không nhận diện được bài hát này."
        Task { @MainActor in
            self.stopMic()
            self.statusText = msg
        }
    }

    private func enrichMissingAlbumAndYear(query: String) async {
        var comps = URLComponents(string: "https://itunes.apple.com/search")
        comps?.queryItems = [
            URLQueryItem(name: "term", value: query),
            URLQueryItem(name: "entity", value: "song"),
            URLQueryItem(name: "limit", value: "1")
        ]
        guard let url = comps?.url,
              let (data, _) = try? await URLSession.shared.data(from: url),
              let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let first = (root["results"] as? [[String: Any]])?.first else { return }
        if matchedAlbum == nil { matchedAlbum = first["collectionName"] as? String }
        if matchedYear == nil, let rel = first["releaseDate"] as? String, rel.count >= 4 {
            matchedYear = String(rel.prefix(4))
        }
        if matchedArtworkURL == nil, let artStr = first["artworkUrl100"] as? String {
            matchedArtworkURL = URL(string: artStr.replacingOccurrences(of: "100x100bb", with: "1000x1000bb"))
        }
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct MusicAutoMatchView: View {
    @Environment(AppModel.self) private var app: AppModel?
    @State private var coordinator = ShazamAutoMatchCoordinator()
    @State private var targetFileURL: URL?
    @State private var manualQuery = ""
    @State private var fillMissingOnly = true
    @State private var isWriting = false

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#0EA5E9") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Nhận diện bài hát (ShazamKit)")
                        .font(.subheadline.weight(.bold))

                    HStack(spacing: 10) {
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
                            Label("Quét tệp nhạc", systemImage: "waveform.badge.magnifyingglass")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(accent.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(accent)
                        }
                        .buttonStyle(.plain)

                        Button {
                            HapticTap.light()
                            coordinator.toggleMicRecognition()
                        } label: {
                            Label(coordinator.isListeningMic ? "Dừng nghe" : "Nghe micro", systemImage: coordinator.isListeningMic ? "stop.circle.fill" : "mic.fill")
                                .font(.caption.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background((coordinator.isListeningMic ? Color.red : Color.purple).opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .foregroundStyle(coordinator.isListeningMic ? .red : .purple)
                        }
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        TextField("Hoặc gõ tên bài hát / ca sĩ để tìm bìa HD…", text: $manualQuery)
                            .font(.subheadline)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Button("Tìm") {
                            HapticTap.light()
                            Task { await coordinator.searchITunesMetadata(query: manualQuery) }
                        }
                        .font(.caption.weight(.bold))
                        .padding(.horizontal, 14)
                        .frame(minHeight: 38)
                        .background(accent, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .foregroundStyle(.white)
                        .buttonStyle(.plain)
                    }

                    HStack(spacing: 8) {
                        if coordinator.isMatching {
                            ProgressView().controlSize(.small).tint(accent)
                        }
                        Text(coordinator.statusText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 18)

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
                                .frame(width: 76, height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                            }
                            VStack(alignment: .leading, spacing: 4) {
                                Text(title)
                                    .font(.headline.weight(.bold))
                                if let artist = coordinator.matchedArtist {
                                    Text(artist)
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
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

                        Toggle("Chỉ bổ sung trường còn thiếu (không ghi đè thẻ cũ)", isOn: $fillMissingOnly)
                            .font(.caption.weight(.medium))

                        if let fileURL = targetFileURL {
                            Button {
                                HapticTap.light()
                                Task { await applyMatchToFile(fileURL) }
                            } label: {
                                HStack {
                                    if isWriting { ProgressView().tint(.white) }
                                    Image(systemName: "arrow.down.doc.fill")
                                    Text("Ghi thẻ & ảnh bìa vào \(fileURL.lastPathComponent)")
                                        .font(.caption.weight(.bold))
                                        .lineLimit(1)
                                }
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .background(accent.gradient, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            }
                            .buttonStyle(.plain)
                            .disabled(isWriting)
                        } else {
                            Button {
                                UIKitFolderPickerPresenter.shared.presentFilePicker(
                                    contentTypes: [.audio, .mp3, .mpeg4Audio, .wav, .data],
                                    asCopy: false,
                                    onPick: { url in targetFileURL = url },
                                    onCancel: {}
                                )
                            } label: {
                                Label("Chọn tệp nhạc để áp dụng thẻ này", systemImage: "folder")
                                    .font(.caption.weight(.semibold))
                                    .frame(maxWidth: .infinity, minHeight: 42)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(.plain)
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
        .navigationTitle("Nhận diện & Tự điền thẻ")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onDisappear { coordinator.stopMic() }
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
            coordinator.statusText = "Đã tự động điền thẻ & ảnh bìa vào tệp thành công!"
            app?.showHUD("Đã tự điền thẻ bài hát")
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
    @State private var selectedFilter = 0 // 0 = Missing, 1 = Duplicates, 2 = Complete
    @State private var editingURL: URL?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#10B981") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Kiểm tra sức khỏe thư viện nhạc")
                            .font(.subheadline.weight(.bold))
                        Text("Phát hiện tệp thiếu nghệ sĩ/album/ảnh bìa và bài hát trùng lặp.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button {
                        HapticTap.light()
                        Task { await runScan() }
                    } label: {
                        Label("Quét lại", systemImage: "arrow.clockwise")
                            .font(.caption.weight(.semibold))
                            .padding(.horizontal, 12)
                            .padding(.vertical, 8)
                            .background(accent.opacity(0.14), in: Capsule())
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 18)

                if isScanning {
                    HStack(spacing: 10) {
                        ProgressView().tint(accent)
                        Text("Đang quét thẻ ID3 / M4A trong kho cục bộ…")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, minHeight: 90)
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
                            emptyState("Tuyệt vời! Mọi tệp nhạc cục bộ đều có đủ thẻ cơ bản.")
                        } else {
                            ForEach(report.missingTagTracks) { track in
                                trackCheckupRow(track)
                            }
                        }
                    } else if selectedFilter == 1 {
                        if report.duplicateGroups.isEmpty {
                            emptyState("Không phát hiện bài hát trùng lặp nào.")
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
                                                app?.showHUD("Đã chuyển vào Thùng rác (30 ngày)")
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
                            emptyState("Chưa có tệp nhạc nào đủ toàn bộ thẻ.")
                        } else {
                            ForEach(report.completeTracks) { track in
                                trackCheckupRow(track)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 32)
        }
        .navigationTitle("Kiểm tra thư viện nhạc")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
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
                .foregroundStyle(tint)
            Text(title)
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 12)
        .meineSurface(.scrollCard, cornerRadius: 16)
    }

    private func trackCheckupRow(_ track: MusicTagTrackRecord) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 4) {
                Text(track.title.isEmpty ? track.fileName : track.title)
                    .font(.subheadline.weight(.semibold))
                    .lineLimit(1)
                Text(track.artist.isEmpty ? track.fileName : "\(track.artist) · \(track.formatLabel)")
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
    @State private var durationSeconds: Double = 0
    @State private var outputFormat: String = "m4a" // "m4a" | "wav"
    @State private var autoTrimOutro3s = true
    @State private var isExporting = false
    @State private var exportedAudioURL: URL?
    @State private var statusMessage: String?

    private var accent: Color { app?.theme.filledAccentColor ?? Color(hex: "#8B5CF6") }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    PhotosPicker(selection: $selectedPhotoVideo, matching: .videos) {
                        Label("Chọn từ Ảnh", systemImage: "photo.on.rectangle")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(accent)
                    }
                    .buttonStyle(.plain)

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
                        Label("Chọn từ Tệp", systemImage: "folder")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .foregroundStyle(.primary)
                    }
                    .buttonStyle(.plain)
                }

                VStack(alignment: .leading, spacing: 12) {
                    if let url = sourceVideoURL {
                        HStack {
                            Image(systemName: "film.fill").foregroundStyle(accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(url.lastPathComponent).font(.subheadline.weight(.bold)).lineLimit(1)
                                Text(durationSeconds > 0 ? "Thời lượng: \(Int(durationSeconds)) giây" : "Sẵn sàng trích xuất")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                        }
                    } else {
                        Text("Chọn video bất kỳ từ Thư viện Ảnh hoặc ứng dụng Tệp để tách âm thanh chất lượng cao.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Picker("Định dạng âm thanh xuất", selection: $outputFormat) {
                        Text("M4A (AAC · Nhẹ & Tương thích)").tag("m4a")
                        Text("WAV (PCM gốc · Không nén)").tag("wav")
                    }
                    .pickerStyle(.segmented)

                    Toggle("Tự động cắt 3 giây cuối (outro TikTok / Douyin)", isOn: $autoTrimOutro3s)
                        .font(.caption.weight(.medium))

                    Button {
                        HapticTap.light()
                        Task { await extractAudio() }
                    } label: {
                        HStack {
                            if isExporting { ProgressView().tint(.white) }
                            Image(systemName: "waveform.path.badge.plus")
                            Text(isExporting ? "Đang trích xuất âm thanh…" : "Trích xuất âm thanh ngay")
                                .font(.subheadline.weight(.bold))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 46)
                        .background(accent.gradient, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .disabled(sourceVideoURL == nil || isExporting)
                }
                .padding(14)
                .meineSurface(.scrollCard, cornerRadius: 18)

                if let exportedAudioURL {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Đã lưu tại Documents/ExtractedAudio/\(exportedAudioURL.lastPathComponent)", systemImage: "checkmark.circle.fill")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.green)

                        HStack(spacing: 10) {
                            NavigationLink {
                                MusicTagEditorView(preselectedURLs: [exportedAudioURL])
                            } label: {
                                Label("Sửa thẻ MP3tag ngay", systemImage: "tag.fill")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(accent.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                                    .foregroundStyle(accent)
                            }
                            .buttonStyle(.plain)

                            ShareLink(item: exportedAudioURL) {
                                Label("Chia sẻ", systemImage: "square.and.arrow.up")
                                    .font(.caption.weight(.bold))
                                    .frame(maxWidth: .infinity, minHeight: 40)
                                    .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }
                            .buttonStyle(.plain)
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
        .navigationTitle("Trích xuất âm thanh từ Video")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .onChange(of: selectedPhotoVideo) { _, item in
            guard let item else { return }
            Task {
                if let movieData = try? await item.loadTransferable(type: Data.self) {
                    let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("meine_vid_\(UUID().uuidString).mp4")
                    try? movieData.write(to: tmp, options: .atomic)
                    await MainActor.run { sourceVideoURL = tmp }
                    await inspectVideo(tmp)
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
            statusMessage = "Trích xuất thành công!"
            app?.showHUD("Đã trích xuất \(outURL.lastPathComponent)")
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
