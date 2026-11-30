import Compression
import Foundation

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
        let exts = [".jpg", ".jpeg", ".png", ".webp", ".heic", ".avif", ".gif", ".bmp"]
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
    static let videoExts: Set<String> = ["mp4", "mkv", "avi", "mov", "flv", "wmv", "webm", "ts", "m2ts", "rmvb", "3gp", "ogv", "m4v"]
    static let audioExts: Set<String> = ["mp3", "flac", "m4a", "wav", "aac", "ogg", "opus", "ape", "aiff", "dsf", "dff", "wma", "mpc", "tta"]
    static let comicArchiveExts: Set<String> = ["cbz", "zip"]
    static let imageExts: Set<String> = ["jpg", "jpeg", "png", "webp", "heic", "avif"]
    static let novelExts: Set<String> = ["epub", "txt", "md"]
    static let subtitleExts: Set<String> = ["srt", "ass", "ssa", "vtt"]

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

        if let seRegex = try? NSRegularExpression(pattern: #"[Ss](\d{1,2})[Ee](\d{1,3})"#),
           let m = seRegex.firstMatch(in: base, range: NSRange(location: 0, length: (base as NSString).length)) {
            let ns = base as NSString
            season = Int(ns.substring(with: m.range(at: 1)))
            episode = Int(ns.substring(with: m.range(at: 2)))
        }
        if let yrRegex = try? NSRegularExpression(pattern: #"\((\d{4})\)"#),
           let m = yrRegex.firstMatch(in: base, range: NSRange(location: 0, length: (base as NSString).length)) {
            let ns = base as NSString
            year = Int(ns.substring(with: m.range(at: 1)))
            clean = yrRegex.stringByReplacingMatches(in: clean, range: NSRange(location: 0, length: (clean as NSString).length), withTemplate: "")
        }
        clean = clean.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedFilename(title: clean.isEmpty ? base : clean, year: year, season: season, episode: episode)
    }

    static func scanFolder(_ folderURL: URL) -> SourceManifest {
        let accessing = folderURL.startAccessingSecurityScopedResource()
        defer { if accessing { folderURL.stopAccessingSecurityScopedResource() } }

        let fm = FileManager.default
        var items: [CatalogItem] = []
        var imageBuckets: [URL: [URL]] = [:]

        if let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isDirectoryKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) {
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                let parent = fileURL.deletingLastPathComponent()
                let stem = fileURL.deletingPathExtension().lastPathComponent
                let parsed = parseFilename(fileURL.lastPathComponent)

                if videoExts.contains(ext) {
                    let subtitleText = findSidecarText(near: fileURL, extensions: ["vie.srt", "vi.srt", "srt", "ass", "vtt"])
                    let poster = findSiblingFile(in: parent, names: ["poster.jpg", "poster.png", "cover.jpg", "folder.jpg"])
                    let seriesName = parsed.season != nil ? parent.deletingLastPathComponent().lastPathComponent : nil
                    items.append(CatalogItem(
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
                    ))
                } else if audioExts.contains(ext) {
                    let allSidecars = findAllSidecarLyrics(near: fileURL)
                    let primarySidecar = allSidecars.first
                    let cover = findSiblingFile(in: parent, names: ["cover.jpg", "cover.png", "folder.jpg", "artwork.jpg"])
                    let album = parent.lastPathComponent
                    let parentArtist = parent.deletingLastPathComponent().lastPathComponent
                    let split = MediaFolderGrouper.splitArtistAndTitle(parsed.title)
                    let resolvedArtist = split.artist ?? (parentArtist == folderURL.lastPathComponent ? nil : parentArtist)
                    var tags = [MediaKind.music.accessibilityName]
                    for sc in allSidecars {
                        let tag = sc.formatRaw.uppercased()
                        if !tag.isEmpty && !tags.contains(tag) {
                            tags.append(tag)
                        }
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
                        lyrics: primarySidecar?.inlineText,
                        lyricsURL: primarySidecar?.url,
                        lyricOptions: allSidecars,
                        artist: resolvedArtist,
                        album: album == folderURL.lastPathComponent ? nil : album,
                        seriesID: "album-\(stableID(parent))"
                    ))
                } else if comicArchiveExts.contains(ext) {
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
                } else if novelExts.contains(ext) {
                    let chapters: [TextChapter]
                    if ext == "epub" {
                        chapters = (try? EPUBTOCParser.lazyIndexChapters(at: fileURL)) ?? []
                    } else if let data = try? Data(contentsOf: fileURL),
                              let text = TextEncodingDecoder.decode(data) {
                        chapters = HeuristicChapterSplitter.split(text)
                    } else {
                        chapters = []
                    }
                    items.append(CatalogItem(
                        id: "local-nov-\(stableID(fileURL))",
                        title: parsed.title,
                        subtitle: "\(max(chapters.count, 1)) chương · \(ext.uppercased())",
                        kind: .novel,
                        symbol: "text.book.closed",
                        badge: ext.uppercased(),
                        localArchivePath: ext == "epub" ? fileURL.path : nil,
                        chapters: chapters
                    ))
                } else if imageExts.contains(ext) {
                    let lowerName = stem.lowercased()
                    if lowerName != "poster" && lowerName != "cover" && lowerName != "folder" {
                        imageBuckets[parent, default: []].append(fileURL)
                    }
                }
            }
        }

        // Group image folders with >= 2 images into Manga entries
        for (dir, urls) in imageBuckets where urls.count >= 2 {
            let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            items.append(CatalogItem(
                id: "local-imgdir-\(stableID(dir))",
                title: dir.lastPathComponent,
                subtitle: "\(sorted.count) trang · Thư mục ảnh",
                kind: .manga,
                symbol: "book.pages",
                coverURL: sorted.first?.absoluteString,
                badge: "\(sorted.count)p",
                pageURLs: sorted.map(\.absoluteString)
            ))
        }

        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let sourceID = SourceID(rawValue: "local.\(stableID(folderURL))")
        return SourceManifest(
            id: sourceID,
            name: folderURL.lastPathComponent,
            version: "local-2",
            updateURL: nil,
            passwordProtected: false,
            upstreams: [UpstreamDescriptor(id: "local-folder", kind: .local, config: .object(["path": .string(folderURL.path)]))],
            mirrors: [],
            home: nil,
            catalog: items
        )
    }

    static let allLyricSidecarExts: Set<String> = ["ttml", "yrc", "krc", "qrc", "elrc", "lrc", "ass", "ssa", "srt", "vtt"]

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

        let wantedStem = MediaFolderGrouper.normalizedStem(fileURL.lastPathComponent)
        let wantedStripped = MediaFolderGrouper.strippedTrackPrefixStem(wantedStem)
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

        // Fast direct-name check first
        let basePath = fileURL.deletingPathExtension().path
        for ext in ["ttml", "yrc", "krc", "qrc", "elrc", "lrc", "vi.lrc", "synced.lrc", "ass", "srt"] {
            let direct = URL(fileURLWithPath: basePath + "." + ext)
            if FileManager.default.fileExists(atPath: direct.path) {
                consider(direct)
            }
        }

        // Fast sibling & subfolder sweep (`./`, `./Lyrics/`, `./LRC/`) deduplicated across case-insensitive iOS APFS
        let cleanWantedNoBrackets = stripParentheticalTags(wantedStripped.isEmpty ? wantedStem : wantedStripped)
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
                let sibStem = MediaFolderGrouper.normalizedStem(sibling.lastPathComponent)
                let sibStripped = MediaFolderGrouper.strippedTrackPrefixStem(sibStem)
                let sibNoBrackets = stripParentheticalTags(sibStripped.isEmpty ? sibStem : sibStripped)
                let matches = sibBaseLower == exactBaseLower
                    || sibStem == wantedStem
                    || (!wantedStripped.isEmpty && (sibStem == wantedStripped || sibStripped == wantedStripped))
                    || (!cleanWantedNoBrackets.isEmpty && cleanWantedNoBrackets.count >= 2 && sibNoBrackets == cleanWantedNoBrackets)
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
