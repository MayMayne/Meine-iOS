import Compression
import Foundation
import PDFKit

struct ZIPEntry: Codable, Hashable, Sendable, Identifiable {
    var id: String { name }
    var name: String
    var compressionMethod: UInt16
    var compressedSize: UInt64
    var uncompressedSize: UInt64
    var localHeaderOffset: UInt64

    var isDirectory: Bool { name.hasSuffix("/") }
    var isImage: Bool {
        let lower = name.lowercased()
        let exts = [".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif", ".avif", ".gif", ".bmp", ".tiff", ".tif", ".jp2"]
        return !isDirectory && !name.contains("__MACOSX") && exts.contains { lower.hasSuffix($0) }
    }
}

enum ZIPArchiveError: Error, Equatable {
    case unreadable
    case invalidEndOfCentralDirectory
    case invalidCentralDirectory
    case unsupportedCompression(UInt16)
    case inflateFailed
}

/// Zero-extraction streaming ZIP/CBZ/EPUB reader modeled on Tachimanga.
/// Indexes only the Central Directory Record from the tail of the archive
/// and inflates individual pages on demand via Apple Compression (raw DEFLATE),
/// keeping memory footprint minimal even on 500 MB–1 GB archives.
enum ZIPStreamArchive {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let centralSignature: UInt32 = 0x02014b50
    private static let localSignature: UInt32 = 0x04034b50
    private static let maxTailScan = 65_535 + 22

    static func indexEntries(at url: URL) throws -> [ZIPEntry] {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        let fileSize = try handle.seekToEnd()
        guard fileSize >= 22 else { throw ZIPArchiveError.invalidEndOfCentralDirectory }

        let scanLength = Int(min(UInt64(maxTailScan), fileSize))
        let scanStart = fileSize - UInt64(scanLength)
        try handle.seek(toOffset: scanStart)
        let tail = try handle.read(upToCount: scanLength) ?? Data()
        guard let eocdRel = findEOCD(in: tail) else {
            throw ZIPArchiveError.invalidEndOfCentralDirectory
        }

        let entryCount = Int(readUInt16(tail, at: eocdRel + 10))
        let centralSize = Int(readUInt32(tail, at: eocdRel + 12))
        let centralOffset = UInt64(readUInt32(tail, at: eocdRel + 16))
        guard centralOffset < fileSize, centralSize >= 0 else {
            throw ZIPArchiveError.invalidCentralDirectory
        }

        try handle.seek(toOffset: centralOffset)
        let cdData = try handle.read(upToCount: centralSize) ?? Data()
        return parseCentralDirectory(cdData, expectedCount: entryCount)
    }

    static func indexEntries(in data: Data) throws -> [ZIPEntry] {
        guard data.count >= 22 else { throw ZIPArchiveError.invalidEndOfCentralDirectory }
        let scanLength = min(maxTailScan, data.count)
        let scanStart = data.count - scanLength
        let tail = data.subdata(in: scanStart..<data.count)
        guard let eocdRel = findEOCD(in: tail) else {
            throw ZIPArchiveError.invalidEndOfCentralDirectory
        }
        let entryCount = Int(readUInt16(tail, at: eocdRel + 10))
        let centralSize = Int(readUInt32(tail, at: eocdRel + 12))
        let centralOffset = Int(readUInt32(tail, at: eocdRel + 16))
        guard centralOffset >= 0, centralOffset + centralSize <= data.count else {
            throw ZIPArchiveError.invalidCentralDirectory
        }
        let cdData = data.subdata(in: centralOffset..<(centralOffset + centralSize))
        return parseCentralDirectory(cdData, expectedCount: entryCount)
    }

    static func readEntry(_ entry: ZIPEntry, from url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        try handle.seek(toOffset: entry.localHeaderOffset)
        guard let localHeader = try handle.read(upToCount: 30), localHeader.count == 30 else {
            throw ZIPArchiveError.unreadable
        }
        guard readUInt32(localHeader, at: 0) == localSignature else {
            throw ZIPArchiveError.unreadable
        }
        let nameLen = UInt64(readUInt16(localHeader, at: 26))
        let extraLen = UInt64(readUInt16(localHeader, at: 28))
        let payloadOffset = entry.localHeaderOffset + 30 + nameLen + extraLen
        try handle.seek(toOffset: payloadOffset)
        let compressed = try handle.read(upToCount: Int(entry.compressedSize)) ?? Data()
        return try decompress(compressed, method: entry.compressionMethod, expectedSize: Int(entry.uncompressedSize))
    }

    static func readEntry(_ entry: ZIPEntry, from data: Data) throws -> Data {
        let headerOffset = Int(entry.localHeaderOffset)
        guard headerOffset >= 0, headerOffset + 30 <= data.count else {
            throw ZIPArchiveError.unreadable
        }
        guard readUInt32(data, at: headerOffset) == localSignature else {
            throw ZIPArchiveError.unreadable
        }
        let nameLen = Int(readUInt16(data, at: headerOffset + 26))
        let extraLen = Int(readUInt16(data, at: headerOffset + 28))
        let start = headerOffset + 30 + nameLen + extraLen
        let end = start + Int(entry.compressedSize)
        guard start >= 0, end <= data.count, end >= start else {
            throw ZIPArchiveError.unreadable
        }
        let compressed = data.subdata(in: start..<end)
        return try decompress(compressed, method: entry.compressionMethod, expectedSize: Int(entry.uncompressedSize))
    }

    static func sortedImageEntries(at url: URL) throws -> [ZIPEntry] {
        try indexEntries(at: url)
            .filter(\.isImage)
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func decompress(_ payload: Data, method: UInt16, expectedSize: Int) throws -> Data {
        switch method {
        case 0:
            return payload
        case 8:
            if payload.isEmpty { return Data() }
            return try inflateRawDeflate(payload, expectedSize: max(expectedSize, payload.count * 4))
        default:
            throw ZIPArchiveError.unsupportedCompression(method)
        }
    }

    /// Raw RFC 1951 DEFLATE decompression using Apple Compression framework.
    static func inflateRawDeflate(_ compressed: Data, expectedSize: Int) throws -> Data {
        var capacity = max(expectedSize + 64, 4096)
        for _ in 0..<4 {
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
            if decodedCount == capacity && capacity < 64 * 1024 * 1024 {
                capacity *= 2
                continue
            }
            if decodedCount > 0 {
                output.count = decodedCount
                return output
            }
            break
        }
        throw ZIPArchiveError.inflateFailed
    }

    /// Raw RFC 1951 DEFLATE compression helper (used for tests and archive building).
    static func deflateRaw(_ raw: Data) -> Data? {
        if raw.isEmpty { return Data() }
        let capacity = max(raw.count + 512, 1024)
        var output = Data(count: capacity)
        let encodedCount: Int = raw.withUnsafeBytes { srcPtr in
            guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
            return output.withUnsafeMutableBytes { dstPtr in
                guard let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else { return 0 }
                return compression_encode_buffer(
                    dstBase,
                    capacity,
                    srcBase,
                    raw.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }
        guard encodedCount > 0 else { return nil }
        output.count = encodedCount
        return output
    }

    private static func parseCentralDirectory(_ data: Data, expectedCount: Int) -> [ZIPEntry] {
        var entries: [ZIPEntry] = []
        entries.reserveCapacity(min(expectedCount, 4096))
        var cursor = 0
        while cursor + 46 <= data.count {
            guard readUInt32(data, at: cursor) == centralSignature else { break }
            let method = readUInt16(data, at: cursor + 10)
            let compSize = UInt64(readUInt32(data, at: cursor + 20))
            let uncompSize = UInt64(readUInt32(data, at: cursor + 24))
            let nameLen = Int(readUInt16(data, at: cursor + 28))
            let extraLen = Int(readUInt16(data, at: cursor + 30))
            let commentLen = Int(readUInt16(data, at: cursor + 32))
            let localOffset = UInt64(readUInt32(data, at: cursor + 42))
            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= data.count else { break }
            let name = String(data: data.subdata(in: nameStart..<nameEnd), encoding: .utf8) ?? ""
            cursor = nameEnd + extraLen + commentLen
            if !name.isEmpty {
                entries.append(
                    ZIPEntry(
                        name: name,
                        compressionMethod: method,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize,
                        localHeaderOffset: localOffset
                    )
                )
            }
        }
        return entries
    }

    private static func findEOCD(in data: Data) -> Int? {
        guard data.count >= 22 else { return nil }
        var idx = data.count - 22
        while idx >= 0 {
            if readUInt32(data, at: idx) == eocdSignature {
                return idx
            }
            idx -= 1
        }
        return nil
    }

    private static func readUInt16(_ data: Data, at offset: Int) -> UInt16 {
        guard offset >= 0, offset + 2 <= data.count else { return 0 }
        let b0 = UInt16(data[data.startIndex + offset])
        let b1 = UInt16(data[data.startIndex + offset + 1])
        return b0 | (b1 << 8)
    }

    private static func readUInt32(_ data: Data, at offset: Int) -> UInt32 {
        guard offset >= 0, offset + 4 <= data.count else { return 0 }
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1])
        let b2 = UInt32(data[data.startIndex + offset + 2])
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | (b1 << 8) | (b2 << 16) | (b3 << 24)
    }
}

/// Scans user-selected local folders using Meine's automatic naming conventions (Section 4.3).
enum LocalFolderScanner {
    static let videoExts: Set<String> = [
        "mp4", "mkv", "avi", "mov", "flv", "wmv", "webm", "ts", "m2ts", "mts",
        "rmvb", "rm", "3gp", "3g2", "ogv", "m4v", "mpg", "mpeg", "vob", "asf",
        "f4v", "divx", "mxf", "m3u8", "mpd", "m4s", "wtv"
    ]
    static let audioExts: Set<String> = [
        "mp3", "flac", "m4a", "m4b", "m4r", "wav", "aac", "ogg", "oga", "opus",
        "ape", "aiff", "aif", "aifc", "alac", "caf", "dsf", "dff", "wma", "mpc",
        "tta", "wv", "mka", "amr", "ac3", "eac3", "dts", "mp2", "mid", "midi",
        "spx", "tak"
    ]
    static let comicArchiveExts: Set<String> = ["cbz", "zip", "pdf"]
    static let imageExts: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "gif", "bmp", "tiff", "tif", "jp2"
    ]
    static let novelExts: Set<String> = [
        "epub", "txt", "md", "markdown", "docx", "fb2", "rtf", "html", "htm", "xhtml"
    ]
    static let subtitleExts: Set<String> = [
        "srt", "ass", "ssa", "vtt", "sbv", "smi", "sami", "sub", "ttml", "dfxp"
    ]

    private static let seRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"[Ss](\d{1,2})[Ee](\d{1,3})"#)
    private static let yrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\((\d{4})\)"#)

    struct ParsedFilename: Equatable, Sendable {
        var title: String
        var year: Int?
        var season: Int?
        var episode: Int?
    }

    /// Parses naming conventions like "Ten Phim (2024)" or "S01E05".
    static func parseFilename(_ name: String) -> ParsedFilename {
        let base = (name as NSString).deletingPathExtension
        var season: Int?
        var episode: Int?
        var year: Int?
        var clean = base

        if let seRegex,
           let m = seRegex.firstMatch(in: base, range: NSRange(location: 0, length: (base as NSString).length)) {
            let ns = base as NSString
            season = Int(ns.substring(with: m.range(at: 1)))
            episode = Int(ns.substring(with: m.range(at: 2)))
        }
        if let yrRegex,
           let m = yrRegex.firstMatch(in: base, range: NSRange(location: 0, length: (base as NSString).length)) {
            let ns = base as NSString
            year = Int(ns.substring(with: m.range(at: 1)))
            clean = yrRegex.stringByReplacingMatches(in: clean, range: NSRange(location: 0, length: (clean as NSString).length), withTemplate: "")
        }
        clean = clean.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedFilename(title: clean.isEmpty ? base : clean, year: year, season: season, episode: episode)
    }

    /// Resolves iCloud evicted placeholder files (`.MySong.flac.icloud`) back to their real filename/URL.
    private static func resolveICloudPlaceholder(_ url: URL) -> (logicalURL: URL, isEvictedICloud: Bool) {
        let name = url.lastPathComponent
        guard name.hasPrefix("."), name.lowercased().hasSuffix(".icloud"), name.count > 8 else {
            return (url, false)
        }
        let trimmed = String(name.dropFirst().dropLast(".icloud".count))
        guard !trimmed.isEmpty else { return (url, false) }
        return (url.deletingLastPathComponent().appendingPathComponent(trimmed), true)
    }

    /// Scans a single local file (e.g. opened from Files / Share Sheet) into a playable `CatalogItem`.
    static func scanSingleFile(_ fileURL: URL, rootFolderName: String? = nil) -> CatalogItem? {
        let ext = fileURL.pathExtension.lowercased()
        let parent = fileURL.deletingLastPathComponent()
        let parsed = parseFilename(fileURL.lastPathComponent)
        let rootName = rootFolderName ?? parent.lastPathComponent

        if videoExts.contains(ext) {
            let subtitleText = findSidecarText(
                near: fileURL,
                extensions: ["vie.srt", "vi.srt", "srt", "ass", "ssa", "vtt", "sbv", "ttml", "dfxp", "smi", "sami", "sub"]
            )
            let poster = findSiblingFile(
                in: parent,
                names: ["poster.jpg", "poster.png", "poster.webp", "cover.jpg", "cover.png", "cover.webp", "folder.jpg", "folder.png"]
            )
            let seriesName = parsed.season != nil ? parent.deletingLastPathComponent().lastPathComponent : nil
            return CatalogItem(
                id: "local-vid-\(stableID(fileURL))",
                title: parsed.title,
                subtitle: parsed.year.map { "\($0) · Cục bộ" } ?? (parsed.season.map { "Mùa \($0) · Tập \(parsed.episode ?? 1)" } ?? "Video cục bộ"),
                kind: .cinema,
                symbol: "film",
                streamURL: fileURL.absoluteString,
                coverURL: poster?.absoluteString,
                badge: ext.uppercased(),
                subtitles: subtitleText,
                seriesID: seriesName,
                episode: parsed.episode
            )
        }

        if audioExts.contains(ext) {
            let allSidecars = findAllSidecarLyrics(near: fileURL)
            let primarySidecar = allSidecars.first
            let cover = findSiblingFile(
                in: parent,
                names: ["cover.jpg", "cover.png", "cover.webp", "folder.jpg", "folder.png", "artwork.jpg", "artwork.png"]
            )
            let album = parent.lastPathComponent
            let parentArtist = parent.deletingLastPathComponent().lastPathComponent
            let split = MediaFolderGrouper.splitArtistAndTitle(parsed.title)
            let resolvedArtist = split.artist ?? (parentArtist == rootName ? nil : parentArtist)
            var tags = [MediaKind.music.accessibilityName]
            for sc in allSidecars {
                let tag = sc.formatRaw.uppercased()
                if !tag.isEmpty && !tags.contains(tag) {
                    tags.append(tag)
                }
            }
            return CatalogItem(
                id: "local-aud-\(stableID(fileURL))",
                title: split.title,
                subtitle: resolvedArtist ?? album,
                kind: .music,
                symbol: "music.note",
                streamURL: fileURL.absoluteString,
                coverURL: cover?.absoluteString,
                badge: ext.uppercased(),
                tags: tags,
                lyrics: primarySidecar?.inlineText,
                lyricsURL: primarySidecar?.url,
                lyricOptions: allSidecars,
                artist: resolvedArtist,
                album: album == rootName ? nil : album,
                seriesID: "album-\(stableID(parent))"
            )
        }

        if ext == "pdf" {
            if DocumentTextExtractor.isImageHeavyPDF(at: fileURL) {
                let pageCount = CGPDFDocument(fileURL as CFURL)?.numberOfPages ?? 0
                return CatalogItem(
                    id: "local-pdf-\(stableID(fileURL))",
                    title: parsed.title,
                    subtitle: pageCount > 0 ? "\(pageCount) trang · PDF truyện tranh" : "PDF truyện tranh · Stream trực tiếp",
                    kind: .manga,
                    symbol: "doc.richtext",
                    badge: "PDF",
                    localArchivePath: fileURL.path,
                    seriesID: parent.lastPathComponent
                )
            } else {
                let chapters = DocumentTextExtractor.extractPDFChapters(at: fileURL)
                return CatalogItem(
                    id: "local-pdfnov-\(stableID(fileURL))",
                    title: parsed.title,
                    subtitle: "\(max(chapters.count, 1)) phần · PDF sách chữ",
                    kind: .novel,
                    symbol: "doc.text",
                    badge: "PDF",
                    localArchivePath: fileURL.path,
                    chapters: chapters
                )
            }
        }

        if comicArchiveExts.contains(ext) {
            return CatalogItem(
                id: "local-cbz-\(stableID(fileURL))",
                title: parsed.title,
                subtitle: "Kho nén \(ext.uppercased()) · Stream không giải nén",
                kind: .manga,
                symbol: "book.pages",
                badge: ext.uppercased(),
                localArchivePath: fileURL.path,
                seriesID: parent.lastPathComponent
            )
        }

        if novelExts.contains(ext) {
            let chapters = DocumentTextExtractor.extractChapters(from: fileURL)
            return CatalogItem(
                id: "local-nov-\(stableID(fileURL))",
                title: parsed.title,
                subtitle: "\(max(chapters.count, 1)) chương · \(ext.uppercased())",
                kind: .novel,
                symbol: "text.book.closed",
                badge: ext.uppercased(),
                localArchivePath: fileURL.path,
                chapters: chapters
            )
        }

        if imageExts.contains(ext) {
            return CatalogItem(
                id: "local-img-\(stableID(fileURL))",
                title: parsed.title,
                subtitle: "1 ảnh · \(ext.uppercased())",
                kind: .manga,
                symbol: "photo",
                coverURL: fileURL.absoluteString,
                badge: ext.uppercased(),
                pageURLs: [fileURL.absoluteString]
            )
        }

        return nil
    }

    private struct FolderSidecarIndex {
        var coverByDir: [String: URL] = [:]
        var posterByDir: [String: URL] = [:]
        var lyricsByDir: [String: [(url: URL, ext: String, baseLower: String, strict: Set<String>, fuzzy: Set<String>)]] = [:]
        var subsByDir: [String: [(url: URL, ext: String, normStem: String)]] = [:]

        static func dirKey(_ dir: URL) -> String {
            dir.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
        }

        mutating func indexSidecar(_ fileURL: URL) {
            let ext = fileURL.pathExtension.lowercased()
            let parent = fileURL.deletingLastPathComponent()
            let key = Self.dirKey(parent)
            let nameLower = fileURL.lastPathComponent.lowercased()

            if ["cover.jpg", "cover.png", "cover.webp", "folder.jpg", "folder.png", "artwork.jpg", "artwork.png"].contains(nameLower) {
                if coverByDir[key] == nil { coverByDir[key] = fileURL }
                if posterByDir[key] == nil { posterByDir[key] = fileURL }
                return
            }
            if ["poster.jpg", "poster.png", "poster.webp"].contains(nameLower) {
                posterByDir[key] = fileURL
                return
            }

            if LocalFolderScanner.allLyricSidecarExts.contains(ext) {
                let baseLower = fileURL.deletingPathExtension().lastPathComponent
                    .precomposedStringWithCanonicalMapping.lowercased()
                let keys = MediaFolderGrouper.matchKeys(for: fileURL.lastPathComponent)
                let entry = (fileURL, ext, baseLower, Set(keys.strict), Set(keys.fuzzy))
                lyricsByDir[key, default: []].append(entry)
                // Also surface `./Lyrics/` or `./LRC/` sidecars to the parent album folder
                let parentName = parent.lastPathComponent.lowercased()
                if parentName == "lyrics" || parentName == "lrc" {
                    let grandKey = Self.dirKey(parent.deletingLastPathComponent())
                    lyricsByDir[grandKey, default: []].append(entry)
                }
            }

            if LocalFolderScanner.subtitleExts.contains(ext) {
                let stem = MediaFolderGrouper.normalizedStem(fileURL.lastPathComponent)
                subsByDir[key, default: []].append((fileURL, ext, stem))
            }
        }

        func matchedLyrics(for audioURL: URL) -> [LyricTrackOption] {
            let key = Self.dirKey(audioURL.deletingLastPathComponent())
            guard let candidates = lyricsByDir[key], !candidates.isEmpty else { return [] }
            let exactBaseLower = audioURL.deletingPathExtension().lastPathComponent
                .precomposedStringWithCanonicalMapping.lowercased()
            let wanted = MediaFolderGrouper.matchKeys(for: audioURL.lastPathComponent)
            let wantedStrict = Set(wanted.strict)
            let wantedFuzzy = Set(wanted.fuzzy)

            var seenPaths = Set<String>()
            var found: [(Int, LyricTrackOption)] = []
            for c in candidates {
                let matches = c.baseLower == exactBaseLower
                    || c.strict.contains(where: { wantedStrict.contains($0) })
                    || c.fuzzy.contains(where: { wantedFuzzy.contains($0) })
                guard matches else { continue }
                let pathKey = c.url.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
                guard seenPaths.insert(pathKey).inserted else { continue }
                let fmt = LyricParser.formatFromFilename(c.url.lastPathComponent) ?? .lrc
                let prio = MediaFolderGrouper.lyricFormatPriority(c.ext)
                let nameNoExt = c.url.deletingPathExtension().lastPathComponent.lowercased()
                let suffixTag = (nameNoExt.hasSuffix(".vi") || nameNoExt.hasSuffix(".vie")) ? " (VI)"
                    : (nameNoExt.hasSuffix(".en") || nameNoExt.hasSuffix(".eng")) ? " (EN)" : ""
                let opt = LyricTrackOption(
                    id: "local:\(LocalFolderScanner.stableID(c.url))",
                    label: "\(fmt.badge)\(suffixTag) · Cùng thư mục",
                    formatRaw: fmt.rawValue,
                    url: c.url.absoluteString,
                    inlineText: nil,
                    isEmbedded: false
                )
                found.append((prio, opt))
            }
            return found
                .sorted { $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.label < $1.1.label }
                .map(\.1)
        }

        func matchedSubtitleURL(for videoURL: URL) -> URL? {
            let key = Self.dirKey(videoURL.deletingLastPathComponent())
            guard let candidates = subsByDir[key], !candidates.isEmpty else { return nil }
            let wantedStem = MediaFolderGrouper.normalizedStem(videoURL.lastPathComponent)
            return candidates.first(where: { $0.normStem == wantedStem })?.url
        }
    }

    struct FolderScanReport: Sendable {
        var manifest: SourceManifest
        var totalFilesSeen: Int
        var unsupportedExtensions: [String]
        var permissionDenied: Bool
    }

    /// Fast, non-blocking folder scanner safe for On My iPhone, iCloud Drive, and external FileProviders.
    /// Pre-indexes all directories once (O(N)) and defers heavy book/PDF extraction until open time.
    static func scanFolder(_ folderURL: URL) -> SourceManifest {
        scanFolderDetailed(folderURL).manifest
    }

    static func scanFolderDetailed(_ folderURL: URL, customSourceID: SourceID? = nil) -> FolderScanReport {
        let accessing = folderURL.startAccessingSecurityScopedResource()
        defer { if accessing { folderURL.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        let rootName = folderURL.lastPathComponent
        var rawFiles: [(url: URL, isEvictedICloud: Bool)] = []
        var seenFilePaths = Set<String>()
        var permissionDenied = false

        func checkPermissionError(_ error: Error) {
            let ns = error as NSError
            if (ns.domain == NSCocoaErrorDomain && (ns.code == 257 || ns.code == 513))
                || (ns.domain == NSPOSIXErrorDomain && (ns.code == Int(EACCES) || ns.code == Int(EPERM))) {
                permissionDenied = true
            }
        }

        func recordFile(_ url: URL) {
            let resolved = resolveICloudPlaceholder(url)
            let name = resolved.logicalURL.lastPathComponent
            if name.hasPrefix(".") { return }
            let pathKey = resolved.logicalURL.standardizedFileURL.path.precomposedStringWithCanonicalMapping.lowercased()
            guard seenFilePaths.insert(pathKey).inserted else { return }
            rawFiles.append((resolved.logicalURL, resolved.isEvictedICloud))
        }

        func collectRecursively(from dir: URL, depth: Int) {
            guard depth <= 10 else { return }
            let entries: [URL]
            do {
                entries = try fm.contentsOfDirectory(
                    at: dir,
                    includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                    options: []
                )
            } catch {
                checkPermissionError(error)
                return
            }
            for entry in entries {
                let name = entry.lastPathComponent
                if name.hasPrefix("."), !name.lowercased().hasSuffix(".icloud") { continue }
                if let isDir = try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory, isDir {
                    if !name.hasSuffix(".app"), !name.hasSuffix(".bundle") {
                        collectRecursively(from: entry, depth: depth + 1)
                    }
                } else {
                    recordFile(entry)
                }
            }
        }

        func enumerateDirectory(_ targetURL: URL) {
            if let enumerator = fm.enumerator(
                at: targetURL,
                includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
                options: [],
                errorHandler: { _, err in
                    checkPermissionError(err)
                    return true
                }
            ) {
                for case let fileURL as URL in enumerator {
                    let name = fileURL.lastPathComponent
                    if name.hasPrefix("."), !name.lowercased().hasSuffix(".icloud") {
                        enumerator.skipDescendants()
                        continue
                    }
                    if let isDir = try? fileURL.resourceValues(forKeys: [.isDirectoryKey]).isDirectory, isDir {
                        if name.hasSuffix(".app") || name.hasSuffix(".bundle") {
                            enumerator.skipDescendants()
                        }
                        continue
                    }
                    recordFile(fileURL)
                }
            }
            if rawFiles.isEmpty {
                collectRecursively(from: targetURL, depth: 0)
            }
        }

        // Enumerate directly FIRST to avoid blocking on iCloud/FileProvider full-tree materialization.
        enumerateDirectory(folderURL)

        // Fallback: coordinate the directory URL (refreshes unmaterialized FileProvider directory listings without downloading file bodies).
        if rawFiles.isEmpty {
            var coordError: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(
                readingItemAt: folderURL,
                options: [],
                error: &coordError
            ) { coordinatedURL in
                enumerateDirectory(coordinatedURL)
            }
            if let coordError { checkPermissionError(coordError) }
        }

        // Pass 1 (O(N)): Index all sibling covers, posters, lyrics, and subtitles once.
        var sidecarIndex = FolderSidecarIndex()
        var audioStrictByDir: [String: Set<String>] = [:]
        var audioFuzzyByDir: [String: Set<String>] = [:]
        var hasTxtFiles = false
        for entry in rawFiles {
            sidecarIndex.indexSidecar(entry.url)
            let ext = entry.url.pathExtension.lowercased()
            if ext == "txt" { hasTxtFiles = true }
        }
        if hasTxtFiles {
            for entry in rawFiles {
                let ext = entry.url.pathExtension.lowercased()
                guard audioExts.contains(ext) else { continue }
                let key = FolderSidecarIndex.dirKey(entry.url.deletingLastPathComponent())
                let mk = MediaFolderGrouper.matchKeys(for: entry.url.lastPathComponent)
                audioStrictByDir[key, default: []].formUnion(mk.strict)
                audioFuzzyByDir[key, default: []].formUnion(mk.fuzzy)
            }
            // Pair `.txt` files matching an audio track in the same folder as lyrics instead of novels
            for entry in rawFiles where entry.url.pathExtension.lowercased() == "txt" {
                let parent = entry.url.deletingLastPathComponent()
                let key = FolderSidecarIndex.dirKey(parent)
                guard let strictSet = audioStrictByDir[key] else { continue }
                let fuzzySet = audioFuzzyByDir[key] ?? []
                let mk = MediaFolderGrouper.matchKeys(for: entry.url.lastPathComponent)
                if mk.strict.contains(where: strictSet.contains) || mk.fuzzy.contains(where: fuzzySet.contains) {
                    let baseLower = entry.url.deletingPathExtension().lastPathComponent
                        .precomposedStringWithCanonicalMapping.lowercased()
                    sidecarIndex.lyricsByDir[key, default: []].append(
                        (entry.url, "txt", baseLower, Set(mk.strict), Set(mk.fuzzy))
                    )
                }
            }
        }

        // Pass 2 (O(N)): Build lightweight CatalogItems with O(1) sidecar matching & deferred heavy parsing.
        var items: [CatalogItem] = []
        items.reserveCapacity(rawFiles.count)
        var imageBuckets: [URL: [URL]] = [:]
        var unsupportedExtCounts: [String: Int] = [:]

        for entry in rawFiles {
            let fileURL = entry.url
            let ext = fileURL.pathExtension.lowercased()
            let parent = fileURL.deletingLastPathComponent()
            let stem = fileURL.deletingPathExtension().lastPathComponent
            let parsed = parseFilename(fileURL.lastPathComponent)
            let dirKey = FolderSidecarIndex.dirKey(parent)

            if imageExts.contains(ext) {
                let lowerName = stem.lowercased()
                if lowerName != "poster" && lowerName != "cover" && lowerName != "folder" && lowerName != "artwork" {
                    imageBuckets[parent, default: []].append(fileURL)
                }
                continue
            }

            if videoExts.contains(ext) {
                let subURL = sidecarIndex.matchedSubtitleURL(for: fileURL)
                let poster = sidecarIndex.posterByDir[dirKey]
                let seriesName = parsed.season != nil ? parent.deletingLastPathComponent().lastPathComponent : nil
                let baseSub = parsed.year.map { "\($0) · Cục bộ" }
                    ?? (parsed.season.map { "Mùa \($0) · Tập \(parsed.episode ?? 1)" } ?? "Video cục bộ")
                items.append(CatalogItem(
                    id: "local-vid-\(stableID(fileURL))",
                    title: parsed.title,
                    subtitle: entry.isEvictedICloud ? "\(baseSub) · iCloud" : baseSub,
                    kind: .cinema,
                    symbol: "film",
                    streamURL: fileURL.absoluteString,
                    coverURL: poster?.absoluteString,
                    badge: ext.uppercased(),
                    subtitleURL: subURL?.absoluteString,
                    seriesID: seriesName,
                    episode: parsed.episode
                ))
                continue
            }

            if audioExts.contains(ext) {
                let allSidecars = sidecarIndex.matchedLyrics(for: fileURL)
                let primarySidecar = allSidecars.first
                let cover = sidecarIndex.coverByDir[dirKey]
                let album = parent.lastPathComponent
                let parentArtist = parent.deletingLastPathComponent().lastPathComponent
                let split = MediaFolderGrouper.splitArtistAndTitle(parsed.title)
                let resolvedArtist = split.artist ?? (parentArtist == rootName ? nil : parentArtist)
                var tags = [MediaKind.music.accessibilityName]
                for sc in allSidecars {
                    let tag = sc.formatRaw.uppercased()
                    if !tag.isEmpty && !tags.contains(tag) { tags.append(tag) }
                }
                items.append(CatalogItem(
                    id: "local-aud-\(stableID(fileURL))",
                    title: split.title,
                    subtitle: resolvedArtist ?? album,
                    kind: .music,
                    symbol: "music.note",
                    streamURL: fileURL.absoluteString,
                    coverURL: cover?.absoluteString,
                    badge: ext.uppercased(),
                    tags: tags,
                    lyricsURL: primarySidecar?.url,
                    lyricOptions: allSidecars,
                    artist: resolvedArtist,
                    album: album == rootName ? nil : album,
                    seriesID: "album-\(stableID(parent))"
                ))
                continue
            }

            if ext == "pdf" {
                let isComic = !entry.isEvictedICloud && DocumentTextExtractor.isImageHeavyPDF(at: fileURL)
                if isComic {
                    let pageCount = CGPDFDocument(fileURL as CFURL)?.numberOfPages ?? 0
                    items.append(CatalogItem(
                        id: "local-pdf-\(stableID(fileURL))",
                        title: parsed.title,
                        subtitle: pageCount > 0 ? "\(pageCount) trang · PDF truyện tranh" : "PDF truyện tranh",
                        kind: .manga,
                        symbol: "doc.richtext",
                        badge: "PDF",
                        localArchivePath: fileURL.path,
                        seriesID: parent.lastPathComponent
                    ))
                } else {
                    items.append(CatalogItem(
                        id: "local-pdfnov-\(stableID(fileURL))",
                        title: parsed.title,
                        subtitle: entry.isEvictedICloud ? "PDF sách chữ · iCloud" : "PDF sách chữ · Nạp khi mở",
                        kind: .novel,
                        symbol: "doc.text",
                        badge: "PDF",
                        localArchivePath: fileURL.path
                    ))
                }
                continue
            }

            if comicArchiveExts.contains(ext) {
                if ext == "zip", !entry.isEvictedICloud {
                    let hasImages = (try? ZIPStreamArchive.sortedImageEntries(at: fileURL).isEmpty == false) ?? true
                    if !hasImages {
                        unsupportedExtCounts["zip (không chứa ảnh)", default: 0] += 1
                        continue
                    }
                }
                items.append(CatalogItem(
                    id: "local-cbz-\(stableID(fileURL))",
                    title: parsed.title,
                    subtitle: "Kho nén \(ext.uppercased()) · Stream không giải nén",
                    kind: .manga,
                    symbol: "book.pages",
                    badge: ext.uppercased(),
                    localArchivePath: fileURL.path,
                    seriesID: parent.lastPathComponent
                ))
                continue
            }

            if novelExts.contains(ext) {
                if ext == "txt" {
                    let lowerName = fileURL.lastPathComponent.lowercased()
                    if lowerName == "readme.txt" || lowerName == "huong_dan.txt" { continue }
                    if let strictSet = audioStrictByDir[dirKey] {
                        let fuzzySet = audioFuzzyByDir[dirKey] ?? []
                        let mk = MediaFolderGrouper.matchKeys(for: fileURL.lastPathComponent)
                        if mk.strict.contains(where: strictSet.contains) || mk.fuzzy.contains(where: fuzzySet.contains) {
                            continue // Already paired as song lyrics
                        }
                    }
                }
                items.append(CatalogItem(
                    id: "local-nov-\(stableID(fileURL))",
                    title: parsed.title,
                    subtitle: entry.isEvictedICloud ? "\(ext.uppercased()) · iCloud" : "Sách \(ext.uppercased()) · Nạp khi mở",
                    kind: .novel,
                    symbol: "text.book.closed",
                    badge: ext.uppercased(),
                    localArchivePath: fileURL.path
                ))
                continue
            }

            if !allLyricSidecarExts.contains(ext) && !subtitleExts.contains(ext) && !ext.isEmpty {
                unsupportedExtCounts[ext, default: 0] += 1
            }
        }

        // Group image folders (>= 1 image) into Manga entries
        for (dir, urls) in imageBuckets where !urls.isEmpty {
            let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            items.append(CatalogItem(
                id: "local-imgdir-\(stableID(dir))",
                title: dir.lastPathComponent,
                subtitle: sorted.count == 1 ? "1 ảnh · Thư mục ảnh" : "\(sorted.count) trang · Thư mục ảnh",
                kind: .manga,
                symbol: "book.pages",
                coverURL: sorted.first?.absoluteString,
                badge: "\(sorted.count)p",
                pageURLs: sorted.map(\.absoluteString)
            ))
        }

        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let sourceID = customSourceID ?? SourceID(rawValue: "local.\(stableID(folderURL))")
        let manifest = SourceManifest(
            id: sourceID,
            name: folderURL.lastPathComponent,
            version: "local-5",
            updateURL: nil,
            passwordProtected: false,
            upstreams: [UpstreamDescriptor(id: "local-folder", kind: .local, config: .object(["path": .string(folderURL.path)]))],
            mirrors: [],
            home: nil,
            catalog: items
        )
        let sortedUnsupported = unsupportedExtCounts
            .sorted { $0.value > $1.value }
            .prefix(4)
            .map { $0.key }
        return FolderScanReport(
            manifest: manifest,
            totalFilesSeen: rawFiles.count,
            unsupportedExtensions: sortedUnsupported,
            permissionDenied: permissionDenied && rawFiles.isEmpty
        )
    }

    static let allLyricSidecarExts: Set<String> = [
        "ttml", "dfxp", "xml", "yrc", "krc", "qrc", "elrc", "lrcx", "lrc", "ass", "ssa", "srt", "vtt", "sbv", "smi", "sami", "sub"
    ]

    /// Finds EVERY matching sidecar lyric file in the same folder as `fileURL` in < 1ms
    /// (zero full-file reads during discovery — only checks non-empty file size & filename stems!).
    static func findAllSidecarLyrics(near fileURL: URL) -> [LyricTrackOption] {
        guard fileURL.isFileURL else { return [] }
        let parent = fileURL.deletingLastPathComponent()
        let parentAccessed = parent.startAccessingSecurityScopedResource()
        let fileAccessed = fileURL.startAccessingSecurityScopedResource()
        defer {
            if parentAccessed { parent.stopAccessingSecurityScopedResource() }
            if fileAccessed { fileURL.stopAccessingSecurityScopedResource() }
        }

        let wantedKeys = MediaFolderGrouper.matchKeys(for: fileURL.lastPathComponent)
        let wantedStrictSet = Set(wantedKeys.strict)
        let wantedFuzzySet = Set(wantedKeys.fuzzy)
        let exactBaseLower = fileURL.deletingPathExtension().lastPathComponent
            .precomposedStringWithCanonicalMapping
            .lowercased()

        var seenFileIDs = Set<AnyHashable>()
        var seenPaths = Set<String>()
        var found: [(priority: Int, option: LyricTrackOption)] = []

        func consider(_ candidate: URL) {
            let resolved = candidate.resolvingSymlinksInPath().standardizedFileURL
            let canonicalLower = resolved.path.precomposedStringWithCanonicalMapping.lowercased()
            let ext = resolved.pathExtension.lowercased()
            guard allLyricSidecarExts.contains(ext) else { return }
            let vals = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .fileResourceIdentifierKey])
            guard vals?.isRegularFile != false, (vals?.fileSize ?? 1) > 0 else { return }
            if let fileID = vals?.fileResourceIdentifier as? NSObject {
                guard seenFileIDs.insert(AnyHashable(fileID)).inserted else { return }
            }
            guard seenPaths.insert(canonicalLower).inserted else { return }
            let fmt = LyricParser.formatFromFilename(resolved.lastPathComponent) ?? .lrc
            let prio = MediaFolderGrouper.lyricFormatPriority(ext)
            let nameNoExt = resolved.deletingPathExtension().lastPathComponent
            let suffixTag: String
            if nameNoExt.lowercased().hasSuffix(".vi") || nameNoExt.lowercased().hasSuffix(".vie") {
                suffixTag = " (VI)"
            } else if nameNoExt.lowercased().hasSuffix(".en") || nameNoExt.lowercased().hasSuffix(".eng") {
                suffixTag = " (EN)"
            } else {
                suffixTag = ""
            }
            let opt = LyricTrackOption(
                id: "local:\(stableID(resolved))",
                label: "\(fmt.badge)\(suffixTag) · Cùng thư mục",
                formatRaw: fmt.rawValue,
                url: resolved.absoluteString,
                inlineText: nil,
                isEmbedded: false
            )
            found.append((prio, opt))
        }

        // Fast direct-name check first (including double extension like Song.m4a.lrc)
        let basePath = fileURL.deletingPathExtension().path
        for ext in ["ttml", "yrc", "krc", "qrc", "elrc", "lrcx", "lrc", "vi.lrc", "synced.lrc", "ass", "srt"] {
            let direct = URL(fileURLWithPath: basePath + "." + ext)
            if FileManager.default.fileExists(atPath: direct.path) {
                consider(direct)
            }
            let doubleExt = URL(fileURLWithPath: fileURL.path + "." + ext)
            if FileManager.default.fileExists(atPath: doubleExt.path) {
                consider(doubleExt)
            }
        }

        // Fast sibling & subfolder sweep (`./`, `./Lyrics/`, `./LRC/`) deduplicated across case-insensitive iOS APFS
        var searchDirs: [URL] = []
        var seenDirIDs = Set<AnyHashable>()
        var seenDirPaths = Set<String>()
        func appendSearchDir(_ dir: URL) {
            let resolved = dir.resolvingSymlinksInPath().standardizedFileURL
            if let dirID = (try? resolved.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier) as? NSObject {
                guard seenDirIDs.insert(AnyHashable(dirID)).inserted else { return }
            }
            let key = resolved.path.precomposedStringWithCanonicalMapping.lowercased()
            guard seenDirPaths.insert(key).inserted else { return }
            searchDirs.append(resolved)
        }
        appendSearchDir(parent)
        for sub in ["Lyrics", "lyrics", "LRC", "lrc"] {
            let subURL = parent.appendingPathComponent(sub, isDirectory: true)
            var isDir: ObjCBool = false
            if FileManager.default.fileExists(atPath: subURL.path, isDirectory: &isDir), isDir.boolValue {
                appendSearchDir(subURL)
            }
        }

        for dir in searchDirs {
            guard let siblings = try? FileManager.default.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .fileResourceIdentifierKey],
                options: [.skipsHiddenFiles]
            ) else { continue }
            for sibling in siblings {
                let sExt = sibling.pathExtension.lowercased()
                guard allLyricSidecarExts.contains(sExt) else { continue }
                let sibBaseLower = sibling.deletingPathExtension().lastPathComponent
                    .precomposedStringWithCanonicalMapping
                    .lowercased()
                let sibKeys = MediaFolderGrouper.matchKeys(for: sibling.lastPathComponent)
                let matches = sibBaseLower == exactBaseLower
                    || sibKeys.strict.contains(where: { wantedStrictSet.contains($0) })
                    || sibKeys.fuzzy.contains(where: { wantedFuzzySet.contains($0) })
                if matches {
                    consider(sibling)
                }
            }
        }

        return found
            .sorted {
                if $0.priority != $1.priority { return $0.priority > $1.priority }
                return $0.option.label < $1.option.label
            }
            .map(\.option)
    }

    private static func stripParentheticalTags(_ stem: String) -> String {
        let stripped = stem
            .replacingOccurrences(of: #"\s*[\(\[\{][^\)\]\}]*[\)\]\}]"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return stripped
    }

    private static func findSidecarText(near fileURL: URL, extensions: [String]) -> String? {
        findSidecarFile(near: fileURL, extensions: extensions)?.text
    }

    private static func findSidecarFile(near fileURL: URL, extensions: [String]) -> (url: URL, text: String?)? {
        let base = fileURL.deletingPathExtension()
        for ext in extensions {
            let candidate = URL(fileURLWithPath: base.path + "." + ext)
            if FileManager.default.fileExists(atPath: candidate.path),
               let data = try? Data(contentsOf: candidate) {
                if KRCBinaryDecoder.isBinaryKRC(data) {
                    return (candidate, KRCBinaryDecoder.decodeIfBinaryKRC(data))
                }
                if let content = TextEncodingDecoder.decode(data) {
                    return (candidate, content)
                }
            }
        }
        // Fallback: case-insensitive / normalized stem match in the same directory
        let parent = fileURL.deletingLastPathComponent()
        let wantedStem = MediaFolderGrouper.normalizedStem(fileURL.lastPathComponent)
        let allowedExts = Set(extensions.map { $0.lowercased() })
        if let siblings = try? FileManager.default.contentsOfDirectory(at: parent, includingPropertiesForKeys: nil) {
            for sibling in siblings {
                let sExt = sibling.pathExtension.lowercased()
                guard allowedExts.contains(sExt) else { continue }
                if MediaFolderGrouper.normalizedStem(sibling.lastPathComponent) == wantedStem,
                   let data = try? Data(contentsOf: sibling) {
                    if KRCBinaryDecoder.isBinaryKRC(data) {
                        return (sibling, KRCBinaryDecoder.decodeIfBinaryKRC(data))
                    }
                    if let content = TextEncodingDecoder.decode(data) {
                        return (sibling, content)
                    }
                }
            }
        }
        return nil
    }

    private static func findSiblingFile(in dir: URL, names: [String]) -> URL? {
        for name in names {
            let candidate = dir.appendingPathComponent(name)
            if FileManager.default.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        return nil
    }

    private static func stableID(_ url: URL) -> String {
        let raw = url.path
        var hash: UInt64 = 14695981039346656037
        for byte in raw.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}

/// Decodes UTF-8 (with or without BOM), UTF-16 LE/BE, UTF-32, Windows-1252, and ISO-Latin-1 text files cleanly.
enum TextEncodingDecoder {
    static func decode(_ data: Data) -> String? {
        guard !data.isEmpty else { return "" }
        let bytes = [UInt8](data.prefix(4))
        if bytes.count >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF {
            return String(data: data.dropFirst(3), encoding: .utf8)
        }
        if bytes.count >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE {
            return String(data: data, encoding: .utf16LittleEndian)
        }
        if bytes.count >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF {
            return String(data: data, encoding: .utf16BigEndian)
        }
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8
        }
        if let utf16 = String(data: data, encoding: .utf16) {
            return utf16
        }
        if let win = String(data: data, encoding: .windowsCP1252) {
            return win
        }
        return String(data: data, encoding: .isoLatin1)
    }
}

/// Universal offline document & ebook extractor supporting EPUB, DOCX, FB2, RTF, HTML/XHTML, PDF, TXT, MD, CSV, JSON, LOG.
enum DocumentTextExtractor {
    static func extractChapters(from fileURL: URL) -> [TextChapter] {
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "epub":
            return (try? EPUBTOCParser.lazyIndexChapters(at: fileURL)) ?? []
        case "docx":
            if let text = extractDOCX(from: fileURL), !text.isEmpty {
                return HeuristicChapterSplitter.split(text)
            }
            return []
        case "fb2":
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            return extractFB2(from: data)
        case "rtf":
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            let text = extractRTF(from: data)
            return text.isEmpty ? [] : HeuristicChapterSplitter.split(text)
        case "html", "htm", "xhtml":
            guard let data = try? Data(contentsOf: fileURL) else { return [] }
            let text = extractHTML(from: data)
            return text.isEmpty ? [] : HeuristicChapterSplitter.split(text)
        case "pdf":
            return extractPDFChapters(at: fileURL)
        default:
            guard let data = try? Data(contentsOf: fileURL),
                  let text = TextEncodingDecoder.decode(data) else { return [] }
            return HeuristicChapterSplitter.split(text)
        }
    }

    // MARK: - DOCX (OpenXML word/document.xml inside ZIP)

    static func extractDOCX(from fileURL: URL) -> String? {
        guard let entries = try? ZIPStreamArchive.indexEntries(at: fileURL),
              let docEntry = entries.first(where: { $0.name.lowercased() == "word/document.xml" }),
              let xmlData = try? ZIPStreamArchive.readEntry(docEntry, from: fileURL) else {
            return nil
        }
        return extractDOCXDocumentXML(xmlData)
    }

    static func extractDOCX(from data: Data) -> String? {
        guard let entries = try? ZIPStreamArchive.indexEntries(in: data),
              let docEntry = entries.first(where: { $0.name.lowercased() == "word/document.xml" }),
              let xmlData = try? ZIPStreamArchive.readEntry(docEntry, from: data) else {
            return nil
        }
        return extractDOCXDocumentXML(xmlData)
    }

    private static func extractDOCXDocumentXML(_ xmlData: Data) -> String? {
        guard let xml = TextEncodingDecoder.decode(xmlData) else { return nil }
        var normalized = xml
            .replacingOccurrences(of: #"<w:tab\b[^>]*/?>"#, with: "\t", options: .regularExpression)
            .replacingOccurrences(of: #"<w:br\b[^>]*/?>"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"</w:p>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</w:tr>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        normalized = decodeXMLEntities(normalized)
        return collapseExcessNewlines(normalized)
    }

    // MARK: - FB2 (FictionBook XML)

    static func extractFB2(from data: Data) -> [TextChapter] {
        guard let raw = TextEncodingDecoder.decode(data) else { return [] }
        // Isolate <body>...</body> if present (skip binary cover attachments)
        let bodyXML: String
        if let bodyRegex = try? NSRegularExpression(pattern: #"<body\b[^>]*>([\s\S]*?)</body>"#, options: .caseInsensitive),
           let match = bodyRegex.firstMatch(in: raw, range: NSRange(location: 0, length: (raw as NSString).length)) {
            bodyXML = (raw as NSString).substring(with: match.range(at: 1))
        } else {
            bodyXML = raw.replacingOccurrences(of: #"<binary\b[^>]*>[\s\S]*?</binary>"#, with: "", options: [.regularExpression, .caseInsensitive])
        }

        // Extract leaf <section> blocks (even inside nested Part/Volume <section> wrappers) without dropping Chapter 1
        if let secRegex = try? NSRegularExpression(
            pattern: #"<section\b[^>]*>((?:(?!</?section\b)[\s\S])*?)</section>"#,
            options: .caseInsensitive
        ) {
            let ns = bodyXML as NSString
            let matches = secRegex.matches(in: bodyXML, range: NSRange(location: 0, length: ns.length))
            var chapters: [TextChapter] = []
            for (idx, match) in matches.enumerated() {
                let inner = ns.substring(with: match.range(at: 1))
                var title = "Chương \(chapters.count + 1)"
                var bodyPart = inner
                if let titleRegex = try? NSRegularExpression(pattern: #"<title\b[^>]*>([\s\S]*?)</title>"#, options: .caseInsensitive),
                   let tMatch = titleRegex.firstMatch(in: inner, range: NSRange(location: 0, length: (inner as NSString).length)) {
                    let rawTitle = (inner as NSString).substring(with: tMatch.range(at: 1))
                    let cleanTitle = stripMarkupToPlainText(rawTitle)
                        .replacingOccurrences(of: "\n", with: " ")
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    if !cleanTitle.isEmpty { title = cleanTitle }
                    bodyPart = titleRegex.stringByReplacingMatches(
                        in: inner,
                        range: NSRange(location: 0, length: (inner as NSString).length),
                        withTemplate: ""
                    )
                }
                let text = stripMarkupToPlainText(bodyPart)
                if !text.isEmpty {
                    chapters.append(TextChapter(id: "fb2-\(idx + 1)", title: title, body: text))
                }
            }
            if !chapters.isEmpty { return chapters }
        }

        let fallback = stripMarkupToPlainText(bodyXML)
        return fallback.isEmpty ? [] : HeuristicChapterSplitter.split(fallback)
    }

    // MARK: - RTF (Unicode-aware Pure-Swift Extractor)

    static func extractRTF(from data: Data) -> String {
        guard let source = String(data: data, encoding: .ascii) ?? String(data: data, encoding: .isoLatin1) else {
            return ""
        }
        let chars = Array(source.unicodeScalars)
        let n = chars.count
        var i = 0
        var out = ""
        out.reserveCapacity(n / 2)

        struct GroupState {
            var ucSkip: Int
            var skipContent: Bool
        }
        var stack: [GroupState] = [GroupState(ucSkip: 1, skipContent: false)]
        let skipDestinations: Set<String> = [
            "fonttbl", "colortbl", "stylesheet", "info", "pict", "header", "footer",
            "headerl", "headerr", "headerf", "footerl", "footerr", "footerf",
            "footnote", "xe", "tc", "rxe", "bkmkstart", "bkmkend", "listtable",
            "listoverridetable", "revtbl", "rsidtbl", "generator", "fldinst", "object"
        ]

        var skipFallbackChars = 0

        while i < n {
            let c = chars[i]
            if c == "{" {
                let current = stack.last ?? GroupState(ucSkip: 1, skipContent: false)
                stack.append(current)
                i += 1
                continue
            }
            if c == "}" {
                if stack.count > 1 { stack.removeLast() }
                i += 1
                continue
            }
            let current = stack.last ?? GroupState(ucSkip: 1, skipContent: false)
            if c == "\r" || c == "\n" {
                i += 1
                continue
            }
            if c == "\\" {
                i += 1
                guard i < n else { break }
                let next = chars[i]
                if next == "\\" || next == "{" || next == "}" {
                    if !current.skipContent {
                        if skipFallbackChars > 0 { skipFallbackChars -= 1 } else { out.unicodeScalars.append(next) }
                    }
                    i += 1
                    continue
                }
                if next == "*" {
                    if !stack.isEmpty { stack[stack.count - 1].skipContent = true }
                    i += 1
                    continue
                }
                if next == "~" {
                    if !current.skipContent { out.append(" ") }
                    i += 1
                    continue
                }
                if next == "\n" || next == "\r" {
                    if !current.skipContent { out.append("\n") }
                    i += 1
                    continue
                }
                if next == "'" {
                    i += 1
                    if i + 1 < n {
                        let hex = String([Character(chars[i]), Character(chars[i + 1])])
                        i += 2
                        if !current.skipContent {
                            if skipFallbackChars > 0 {
                                skipFallbackChars -= 1
                            } else if let byte = UInt8(hex, radix: 16),
                                      let str = String(bytes: [byte], encoding: .windowsCP1252) {
                                out.append(str)
                            }
                        }
                    }
                    continue
                }
                // Parse ASCII control word
                var word = ""
                while i < n && ((chars[i] >= "a" && chars[i] <= "z") || (chars[i] >= "A" && chars[i] <= "Z")) {
                    word.unicodeScalars.append(chars[i])
                    i += 1
                }
                var numStr = ""
                if i < n && (chars[i] == "-" || (chars[i] >= "0" && chars[i] <= "9")) {
                    if chars[i] == "-" {
                        numStr.append("-")
                        i += 1
                    }
                    while i < n && chars[i] >= "0" && chars[i] <= "9" {
                        numStr.unicodeScalars.append(chars[i])
                        i += 1
                    }
                }
                // Optional single space delimiter after control word
                if i < n && chars[i] == " " { i += 1 }

                if skipDestinations.contains(word) {
                    if !stack.isEmpty { stack[stack.count - 1].skipContent = true }
                    continue
                }
                if word == "uc", let count = Int(numStr) {
                    if !stack.isEmpty { stack[stack.count - 1].ucSkip = max(0, count) }
                    continue
                }
                if current.skipContent { continue }

                switch word {
                case "par", "line":
                    out.append("\n")
                case "tab":
                    out.append("\t")
                case "emdash":
                    out.append("—")
                case "endash":
                    out.append("–")
                case "lquote":
                    out.append("‘")
                case "rquote":
                    out.append("’")
                case "ldblquote":
                    out.append("“")
                case "rdblquote":
                    out.append("”")
                case "u":
                    if var code = Int(numStr) {
                        if code < 0 { code += 65536 }
                        if let scalar = UnicodeScalar(code) {
                            out.unicodeScalars.append(scalar)
                        }
                        skipFallbackChars = current.ucSkip
                    }
                default:
                    break
                }
                continue
            }

            if !current.skipContent {
                if skipFallbackChars > 0 {
                    skipFallbackChars -= 1
                } else {
                    out.unicodeScalars.append(c)
                }
            }
            i += 1
        }

        return collapseExcessNewlines(out)
    }

    // MARK: - HTML / XHTML

    static func extractHTML(from data: Data) -> String {
        guard let raw = TextEncodingDecoder.decode(data) else { return "" }
        let noHead = raw
            .replacingOccurrences(of: #"<(script|style|head|noscript)\b[^>]*>[\s\S]*?</\1>"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<!--[\s\S]*?-->"#, with: "", options: .regularExpression)
        return stripMarkupToPlainText(noHead)
    }

    // MARK: - PDF (Smart Comic vs Text Book Classification + Chapter Extraction)

    static func isImageHeavyPDF(at url: URL) -> Bool {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { return true }
        let sampleCount = min(doc.pageCount, 5)
        var totalChars = 0
        for idx in 0..<sampleCount {
            if let text = doc.page(at: idx)?.string {
                let compact = text.unicodeScalars.filter { !CharacterSet.whitespacesAndNewlines.contains($0) }.count
                totalChars += compact
            }
        }
        return (totalChars / max(sampleCount, 1)) < 40
    }

    static func extractPDFChapters(at url: URL) -> [TextChapter] {
        guard let doc = PDFDocument(url: url), doc.pageCount > 0 else { return [] }
        var fullParts: [String] = []
        fullParts.reserveCapacity(doc.pageCount)
        for idx in 0..<doc.pageCount {
            if let text = doc.page(at: idx)?.string?.trimmingCharacters(in: .whitespacesAndNewlines),
               !text.isEmpty {
                fullParts.append(text)
            }
        }
        guard !fullParts.isEmpty else { return [] }
        let combined = fullParts.joined(separator: "\n\n")
        let heuristic = HeuristicChapterSplitter.split(combined)
        if heuristic.count > 1 || doc.pageCount <= 12 {
            return heuristic
        }
        // Group long text PDFs without explicit chapter headings into 10-page sections for fast reading
        let chunkSize = 10
        var pagedChapters: [TextChapter] = []
        var start = 0
        while start < fullParts.count {
            let end = min(start + chunkSize, fullParts.count)
            let body = fullParts[start..<end].joined(separator: "\n\n")
            pagedChapters.append(TextChapter(
                id: "pdf-p\(start + 1)-\(end)",
                title: "Trang \(start + 1)–\(end)",
                body: body
            ))
            start = end
        }
        return pagedChapters
    }

    // MARK: - Shared Markup Helpers

    private static func stripMarkupToPlainText(_ markup: String) -> String {
        let withBreaks = markup
            .replacingOccurrences(of: #"<br\b[^>]*/?>"#, with: "\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"</(p|div|section|article|h[1-6]|li|tr|blockquote|title|subtitle|epigraph)>"#, with: "\n\n", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"<[^>]+>"#, with: "", options: .regularExpression)
        return collapseExcessNewlines(decodeXMLEntities(withBreaks))
    }

    private static func decodeXMLEntities(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var s = text
            .replacingOccurrences(of: "&nbsp;", with: " ")
            .replacingOccurrences(of: "&lt;", with: "<")
            .replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"")
            .replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'")
            .replacingOccurrences(of: "&mdash;", with: "—")
            .replacingOccurrences(of: "&ndash;", with: "–")
            .replacingOccurrences(of: "&hellip;", with: "…")
            .replacingOccurrences(of: "&ldquo;", with: "“")
            .replacingOccurrences(of: "&rdquo;", with: "”")
            .replacingOccurrences(of: "&lsquo;", with: "‘")
            .replacingOccurrences(of: "&rsquo;", with: "’")
        // Numeric entities &#NNNN; and &#xHHHH; via NSMutableString (linear time)
        if let regex = try? NSRegularExpression(pattern: #"&#(x?[0-9A-Fa-f]+);"#) {
            let mutable = NSMutableString(string: s)
            let matches = regex.matches(in: s, range: NSRange(location: 0, length: mutable.length))
            for m in matches.reversed() {
                let rawCode = mutable.substring(with: m.range(at: 1))
                let val: UInt32? = rawCode.lowercased().hasPrefix("x")
                    ? UInt32(rawCode.dropFirst(), radix: 16)
                    : UInt32(rawCode, radix: 10)
                if let val, let scalar = UnicodeScalar(val) {
                    mutable.replaceCharacters(in: m.range, with: String(scalar))
                }
            }
            s = mutable as String
        }
        return s.replacingOccurrences(of: "&amp;", with: "&")
    }

    private static func collapseExcessNewlines(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .replacingOccurrences(of: #"[ \t]+\n"#, with: "\n", options: .regularExpression)
            .replacingOccurrences(of: #"\n{3,}"#, with: "\n\n", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

// MARK: - Managed Meine Local Folders (`Files › Trên iPhone của tôi › Meine`) & iCloud Materialization

enum LocalFolderManager {
    /// Ensures `Documents/` and a default `Thư viện Meine` folder exist so Apple's Files app immediately shows
    /// `Trên iPhone của tôi › Meine` (iOS hides an app's Documents folder until at least one item exists inside).
    @discardableResult
    static func ensureMeineDocumentsRoot() -> URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        try? FileManager.default.createDirectory(at: docs, withIntermediateDirectories: true)
        let defaultSub = docs.appendingPathComponent("Thư viện Meine", isDirectory: true)
        if !FileManager.default.fileExists(atPath: defaultSub.path) {
            try? FileManager.default.createDirectory(at: defaultSub, withIntermediateDirectories: true)
        }
        return docs
    }

    static func sanitizeFolderName(_ raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = trimmed.components(separatedBy: forbidden).joined(separator: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned.isEmpty ? "Thư viện Meine" : String(cleaned.prefix(64))
    }

    static func createManagedFolder(named rawName: String) -> (url: URL, relativeSubpath: String)? {
        let docs = ensureMeineDocumentsRoot()
        let safe = sanitizeFolderName(rawName)
        let target = docs.appendingPathComponent(safe, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            return (target, safe)
        } catch {
            return nil
        }
    }

    static func resolveManagedFolder(relativeSubpath: String) -> URL? {
        let docs = ensureMeineDocumentsRoot()
        let cleaned = relativeSubpath.trimmingCharacters(in: CharacterSet(charactersIn: "/ "))
        guard !cleaned.isEmpty, !cleaned.contains("..") else { return nil }
        let target = docs.appendingPathComponent(cleaned, isDirectory: true)
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        return target
    }

    static func existingManagedFolders() -> [(name: String, url: URL, relativeSubpath: String)] {
        let docs = ensureMeineDocumentsRoot()
        guard let items = try? FileManager.default.contentsOfDirectory(
            at: docs,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items.compactMap { url in
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
            let name = url.lastPathComponent
            return (name, url, name)
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    /// Copies user-picked media files into `Documents/<FolderName>/` (guaranteed fallback when a third-party FileProvider grays out folders).
    static func copyPickedFiles(_ urls: [URL], intoFolderNamed rawName: String) -> (url: URL, relativeSubpath: String, copiedCount: Int)? {
        guard !urls.isEmpty, let dest = createManagedFolder(named: rawName) else { return nil }
        let fm = FileManager.default
        var copied = 0
        for src in urls {
            let accessed = src.startAccessingSecurityScopedResource()
            defer { if accessed { src.stopAccessingSecurityScopedResource() } }
            let baseName = src.lastPathComponent
            guard !baseName.isEmpty else { continue }
            var target = dest.url.appendingPathComponent(baseName)
            if fm.fileExists(atPath: target.path) {
                let stem = src.deletingPathExtension().lastPathComponent
                let ext = src.pathExtension
                let suffix = UUID().uuidString.prefix(4)
                let altName = ext.isEmpty ? "\(stem)-\(suffix)" : "\(stem)-\(suffix).\(ext)"
                target = dest.url.appendingPathComponent(altName)
            }
            if (try? fm.copyItem(at: src, to: target)) != nil {
                copied += 1
            } else if let data = try? Data(contentsOf: src), (try? data.write(to: target, options: .atomic)) != nil {
                copied += 1
            }
        }
        return (dest.url, dest.relativeSubpath, copied)
    }
}

/// Ensures evicted iCloud Drive placeholder files are materialized before playback or reading.
enum LocalFileAccessHelper {
    static func ensureLocalReady(_ url: URL, timeoutSeconds: Double = 15) async -> Bool {
        guard url.isFileURL else { return true }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) {
            if let values = try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]),
               let status = values.ubiquitousItemDownloadingStatus,
               status == .notDownloaded {
                try? fm.startDownloadingUbiquitousItem(at: url)
            } else {
                return true
            }
        } else {
            let placeholder = url.deletingLastPathComponent().appendingPathComponent(".\(url.lastPathComponent).icloud")
            if fm.fileExists(atPath: placeholder.path) {
                try? fm.startDownloadingUbiquitousItem(at: url)
            } else {
                return false
            }
        }
        let deadline = Date().addingTimeInterval(timeoutSeconds)
        while Date() < deadline && !Task.isCancelled {
            if fm.fileExists(atPath: url.path) {
                let status = (try? url.resourceValues(forKeys: [.ubiquitousItemDownloadingStatusKey]).ubiquitousItemDownloadingStatus)
                if status == nil || status == .current || status == .downloaded {
                    return true
                }
            }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        return fm.fileExists(atPath: url.path)
    }
}


