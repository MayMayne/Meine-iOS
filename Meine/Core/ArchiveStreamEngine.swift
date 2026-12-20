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
    var generalPurposeBitFlag: UInt16 = 0
    var externalAttributes: UInt32 = 0

    var isDirectory: Bool { name.hasSuffix("/") }
    var isEncrypted: Bool { (generalPurposeBitFlag & 0x0001) != 0 }
    var isSymlink: Bool { ((externalAttributes >> 16) & 0xF000) == 0xA000 }
    var isSystemJunk: Bool {
        let components = name.split(separator: "/")
        for comp in components {
            if comp == "__MACOSX" || comp == ".DS_Store" || comp == "Thumbs.db" || comp.hasPrefix("._") {
                return true
            }
        }
        return false
    }
    var isImage: Bool {
        let lower = name.lowercased()
        let exts = [".jpg", ".jpeg", ".png", ".webp", ".heic", ".heif", ".avif", ".gif", ".bmp", ".tiff", ".tif", ".jp2"]
        return !isDirectory && !isSystemJunk && exts.contains { lower.hasSuffix($0) }
    }
    var isPlayableMedia: Bool {
        guard !isDirectory, !isSystemJunk else { return false }
        let ext = (name as NSString).pathExtension.lowercased()
        return LocalFolderScanner.videoExts.contains(ext)
            || LocalFolderScanner.audioExts.contains(ext)
            || LocalFolderScanner.novelExts.contains(ext)
            || LocalFolderScanner.subtitleExts.contains(ext)
            || ext == "lrc" || ext == "ttml" || ext == "yrc" || ext == "elrc"
            || ext == "pdf" || ext == "cbz" || ext == "cbr" || ext == "cb7" || ext == "cbt"
    }
}

enum ZIPArchiveError: Error, Equatable, LocalizedError {
    case unreadable
    case invalidEndOfCentralDirectory
    case invalidCentralDirectory
    case unsupportedCompression(UInt16)
    case inflateFailed
    case encryptedArchive
    case zipSlipDetected(String)
    case insufficientDiskSpace(required: UInt64, available: UInt64)
    case archiveTooLarge
    case writeFailed

    var errorDescription: String? {
        switch self {
        case .unreadable:
            return "Không thể đọc tệp nén ZIP. Hãy kiểm tra tệp có bị hỏng không."
        case .invalidEndOfCentralDirectory, .invalidCentralDirectory:
            return "Tệp ZIP không hợp lệ hoặc chưa tải xong hoàn toàn."
        case .unsupportedCompression(let method):
            return "Định dạng nén ZIP (method \(method)) chưa được hỗ trợ. Hãy nén bằng ZIP chuẩn (Deflate/Store)."
        case .inflateFailed:
            return "Giải nén dữ liệu ZIP thất bại (tệp có thể bị lỗi CRC)."
        case .encryptedArchive:
            return "Tệp ZIP có đặt mật khẩu. Hiện chưa hỗ trợ giải nén ZIP mã hóa."
        case .zipSlipDetected(let path):
            return "Phát hiện đường dẫn không an toàn trong ZIP: \(path)"
        case .insufficientDiskSpace(let required, let available):
            let reqMB = max(1, Int(required / (1024 * 1024)))
            let availMB = max(0, Int(available / (1024 * 1024)))
            return "Không đủ dung lượng trống để giải nén (cần ~\(reqMB) MB, còn \(availMB) MB)."
        case .archiveTooLarge:
            return "Tệp ZIP chứa quá nhiều tệp con (vượt giới hạn 50.000 mục)."
        case .writeFailed:
            return "Không thể ghi tệp giải nén vào bộ nhớ ứng dụng."
        }
    }
}

struct ZIPExtractionProgress: Sendable {
    let completedFiles: Int
    let totalFiles: Int
    let bytesWritten: UInt64
    let totalBytes: UInt64
    let currentFileName: String

    var fraction: Double {
        if totalBytes > 0 {
            return min(1.0, max(0.0, Double(bytesWritten) / Double(totalBytes)))
        }
        guard totalFiles > 0 else { return 0 }
        return min(1.0, max(0.0, Double(completedFiles) / Double(totalFiles)))
    }
}

struct ZIPExtractionResult: Sendable {
    let extractedFileCount: Int
    let totalBytesWritten: UInt64
    let mediaFileCount: Int
    let skippedJunkCount: Int
    let unwrappedRootFolder: String?
}

struct ZIPContentSummary: Sendable {
    let hasVideoOrAudioOrNovel: Bool
    let imageCount: Int
    let totalValidFiles: Int
    let hasNestedDirectories: Bool
    let singleRootName: String?

    /// True when the ZIP should be extracted into a permanent local folder source instead of treated as a single-volume CBZ comic.
    var isFolderArchive: Bool {
        hasVideoOrAudioOrNovel || (hasNestedDirectories && totalValidFiles > 0)
    }
}

/// Zero-extraction streaming ZIP/CBZ/EPUB reader modeled on Tachimanga, plus zero-OOM ZIP64 folder extractor.
/// Indexes only the Central Directory Record from the tail of the archive (supporting standard ZIP & ZIP64 >4 GB)
/// and streams individual entries on demand via Apple Compression (raw DEFLATE) using constant ~512 KB RAM.
enum ZIPStreamArchive {
    private static let eocdSignature: UInt32 = 0x06054b50
    private static let zip64LocatorSignature: UInt32 = 0x07064b50
    private static let zip64EOCDSignature: UInt32 = 0x06064b50
    private static let centralSignature: UInt32 = 0x02014b50
    private static let localSignature: UInt32 = 0x04034b50
    private static let zip64ExtraHeaderID: UInt16 = 0x0001
    private static let maxTailScan = 65_535 + 22 + 20
    private static let streamChunkSize = 256 * 1024
    private static let maxEntryCount = 50_000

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

        var entryCount = UInt64(readUInt16(tail, at: eocdRel + 10))
        var centralSize = UInt64(readUInt32(tail, at: eocdRel + 12))
        var centralOffset = UInt64(readUInt32(tail, at: eocdRel + 16))
        let eocdAbs = scanStart + UInt64(eocdRel)

        if entryCount == 0xFFFF || centralSize == 0xFFFFFFFF || centralOffset == 0xFFFFFFFF {
            if eocdAbs >= 20 {
                let locatorAbs = eocdAbs - 20
                try handle.seek(toOffset: locatorAbs)
                if let locator = try handle.read(upToCount: 20),
                   locator.count == 20,
                   readUInt32(locator, at: 0) == zip64LocatorSignature {
                    let zip64EOCDOffset = readUInt64(locator, at: 8)
                    if zip64EOCDOffset + 56 <= fileSize {
                        try handle.seek(toOffset: zip64EOCDOffset)
                        if let z64 = try handle.read(upToCount: 56),
                           z64.count == 56,
                           readUInt32(z64, at: 0) == zip64EOCDSignature {
                            entryCount = readUInt64(z64, at: 32)
                            centralSize = readUInt64(z64, at: 40)
                            centralOffset = readUInt64(z64, at: 48)
                        }
                    }
                }
            }
        }

        guard centralOffset < fileSize,
              centralSize <= fileSize - centralOffset,
              centralSize <= 256 * 1024 * 1024 else {
            throw ZIPArchiveError.invalidCentralDirectory
        }

        try handle.seek(toOffset: centralOffset)
        let cdData = try handle.read(upToCount: Int(centralSize)) ?? Data()
        return parseCentralDirectory(cdData, expectedCount: Int(min(entryCount, UInt64(maxEntryCount))))
    }

    static func indexEntries(in data: Data) throws -> [ZIPEntry] {
        guard data.count >= 22 else { throw ZIPArchiveError.invalidEndOfCentralDirectory }
        let scanLength = min(maxTailScan, data.count)
        let scanStart = data.count - scanLength
        let tail = data.subdata(in: scanStart..<data.count)
        guard let eocdRel = findEOCD(in: tail) else {
            throw ZIPArchiveError.invalidEndOfCentralDirectory
        }
        var entryCount = UInt64(readUInt16(tail, at: eocdRel + 10))
        var centralSize = UInt64(readUInt32(tail, at: eocdRel + 12))
        var centralOffset = UInt64(readUInt32(tail, at: eocdRel + 16))
        let eocdAbs = scanStart + eocdRel

        if entryCount == 0xFFFF || centralSize == 0xFFFFFFFF || centralOffset == 0xFFFFFFFF {
            if eocdAbs >= 20, readUInt32(data, at: eocdAbs - 20) == zip64LocatorSignature {
                let zip64Off = Int(readUInt64(data, at: eocdAbs - 12))
                if zip64Off >= 0, zip64Off + 56 <= data.count, readUInt32(data, at: zip64Off) == zip64EOCDSignature {
                    entryCount = readUInt64(data, at: zip64Off + 32)
                    centralSize = readUInt64(data, at: zip64Off + 40)
                    centralOffset = readUInt64(data, at: zip64Off + 48)
                }
            }
        }

        let cdStart = Int(centralOffset)
        let cdLen = Int(centralSize)
        guard cdStart >= 0, cdLen >= 0, cdStart + cdLen <= data.count else {
            throw ZIPArchiveError.invalidCentralDirectory
        }
        let cdData = data.subdata(in: cdStart..<(cdStart + cdLen))
        return parseCentralDirectory(cdData, expectedCount: Int(min(entryCount, UInt64(maxEntryCount))))
    }

    /// Fast Central-Directory-only inspection (<5 ms) to distinguish a media folder ZIP from an image-only CBZ archive.
    static func inspectArchiveContentKind(at zipURL: URL) -> ZIPContentSummary? {
        guard let entries = try? indexEntries(at: zipURL) else { return nil }
        let validFiles = entries.filter { !$0.isDirectory && !$0.isSystemJunk && !$0.isSymlink }
        var hasMedia = false
        var imageCount = 0
        var topLevelNames: Set<String> = []
        var hasNested = false

        for entry in validFiles {
            if entry.isPlayableMedia { hasMedia = true }
            if entry.isImage { imageCount += 1 }
            let parts = entry.name.split(separator: "/", omittingEmptySubsequences: true)
            if parts.count >= 2 {
                topLevelNames.insert(String(parts[0]))
                if parts.count >= 3 { hasNested = true }
            } else if let first = parts.first {
                topLevelNames.insert(String(first))
            }
        }
        let allShareRootDir = topLevelNames.count == 1 && validFiles.allSatisfy { $0.name.contains("/") }
        return ZIPContentSummary(
            hasVideoOrAudioOrNovel: hasMedia,
            imageCount: imageCount,
            totalValidFiles: validFiles.count,
            hasNestedDirectories: hasNested || (allShareRootDir && validFiles.contains { $0.name.split(separator: "/").count >= 3 }),
            singleRootName: allShareRootDir ? topLevelNames.first : nil
        )
    }

    /// Streams all valid files from a ZIP/ZIP64 archive to `destinationDir` with constant ~512 KB memory usage.
    /// Automatically unwraps a single redundant top-level folder, skips `__MACOSX`/`.DS_Store`/symlinks,
    /// prevents Zip Slip traversal, and checks available disk capacity before writing.
    static func extractArchive(
        at zipURL: URL,
        to destinationDir: URL,
        onProgress: (@Sendable (ZIPExtractionProgress) -> Void)? = nil
    ) throws -> ZIPExtractionResult {
        let entries = try indexEntries(at: zipURL)
        guard entries.count <= maxEntryCount else {
            throw ZIPArchiveError.archiveTooLarge
        }

        let fm = FileManager.default
        try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
        let canonicalDest = destinationDir.standardizedFileURL.resolvingSymlinksInPath()
        let canonicalDestPrefix = canonicalDest.path.hasSuffix("/") ? canonicalDest.path : canonicalDest.path + "/"

        var skippedJunk = 0
        var fileEntries: [(entry: ZIPEntry, safePath: String)] = []
        fileEntries.reserveCapacity(entries.count)
        var totalUncompressed: UInt64 = 0
        var encryptedCount = 0

        let maxTotalExtractedBytes: UInt64 = 16 * 1024 * 1024 * 1024 // 16 GB hard ceiling against ZIP bombs
        for entry in entries {
            if entry.isSystemJunk || entry.isSymlink {
                skippedJunk += 1
                continue
            }
            if entry.isDirectory {
                let trimmedDir = entry.name.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
                if !trimmedDir.isEmpty && trimmedDir != "." {
                    _ = try sanitizeRelativePath(entry.name)
                }
                continue
            }
            if entry.isEncrypted {
                encryptedCount += 1
                continue
            }
            // Validate against Zip Slip BEFORE single-root folder detection so `../evil` can never be unwrapped!
            let safePath = try sanitizeRelativePath(entry.name)
            fileEntries.append((entry: entry, safePath: safePath))
            let (nextTotal, overflow) = totalUncompressed.addingReportingOverflow(entry.uncompressedSize)
            if overflow || nextTotal > maxTotalExtractedBytes {
                throw ZIPArchiveError.archiveTooLarge
            }
            totalUncompressed = nextTotal
        }

        if fileEntries.isEmpty && encryptedCount > 0 {
            throw ZIPArchiveError.encryptedArchive
        }

        // Verify disk capacity before writing large media folders.
        var maxAllowedActualBytes = maxTotalExtractedBytes
        if let values = try? destinationDir.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]),
           let availInt = values.volumeAvailableCapacityForImportantUsage,
           availInt >= 0 {
            let available = UInt64(availInt)
            let headroom: UInt64 = 32 * 1024 * 1024
            if totalUncompressed > 0 {
                let (required, reqOverflow) = totalUncompressed.addingReportingOverflow(headroom)
                if reqOverflow || available < required {
                    throw ZIPArchiveError.insufficientDiskSpace(required: totalUncompressed, available: available)
                }
            }
            if available > headroom {
                maxAllowedActualBytes = min(maxTotalExtractedBytes, available - headroom)
            } else {
                maxAllowedActualBytes = min(maxTotalExtractedBytes, available)
            }
        }

        // Detect single wrapper directory (e.g. `MyMovies/Phim A/Tap 1.mp4`) and unwrap cleanly.
        var unwrappedRoot: String?
        if !fileEntries.isEmpty {
            let topRoots = Set(fileEntries.compactMap { pair -> String? in
                let parts = pair.safePath.split(separator: "/", omittingEmptySubsequences: true)
                return parts.count >= 2 ? String(parts[0]) : nil
            })
            let allHaveSubdir = fileEntries.allSatisfy {
                $0.safePath.split(separator: "/", omittingEmptySubsequences: true).count >= 2
            }
            if allHaveSubdir, topRoots.count == 1, let onlyRoot = topRoots.first, onlyRoot != ".", onlyRoot != ".." {
                unwrappedRoot = onlyRoot
            }
        }

        let inHandle = try FileHandle(forReadingFrom: zipURL)
        defer { try? inHandle.close() }

        let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        defer {
            srcBuf.deallocate()
            dstBuf.deallocate()
        }

        var extractedCount = 0
        var mediaCount = 0
        var bytesWrittenTotal: UInt64 = 0
        var lastProgressEmit = Date.distantPast
        let totalFiles = fileEntries.count

        for pair in fileEntries {
            let entry = pair.entry
            var relativePath = pair.safePath
            if let root = unwrappedRoot {
                let prefix = root + "/"
                if relativePath.hasPrefix(prefix) {
                    relativePath = String(relativePath.dropFirst(prefix.count))
                }
            }
            let sanitizedRel = try sanitizeRelativePath(relativePath)
            let targetURL = canonicalDest.appendingPathComponent(sanitizedRel, isDirectory: false)
            let resolvedTarget = targetURL.standardizedFileURL
            guard resolvedTarget.path.hasPrefix(canonicalDestPrefix) else {
                throw ZIPArchiveError.zipSlipDetected(entry.name)
            }

            try fm.createDirectory(at: resolvedTarget.deletingLastPathComponent(), withIntermediateDirectories: true)
            if fm.fileExists(atPath: resolvedTarget.path) {
                try? fm.removeItem(at: resolvedTarget)
            }
            guard fm.createFile(atPath: resolvedTarget.path, contents: nil) else {
                throw ZIPArchiveError.writeFailed
            }

            let outHandle = try FileHandle(forWritingTo: resolvedTarget)
            defer { try? outHandle.close() }

            // Seek to local file header to find exact compressed payload start.
            try inHandle.seek(toOffset: entry.localHeaderOffset)
            guard let localHeader = try inHandle.read(upToCount: 30), localHeader.count == 30,
                  readUInt32(localHeader, at: 0) == localSignature else {
                throw ZIPArchiveError.unreadable
            }
            let nameLen = UInt64(readUInt16(localHeader, at: 26))
            let extraLen = UInt64(readUInt16(localHeader, at: 28))
            let payloadOffset = entry.localHeaderOffset + 30 + nameLen + extraLen
            try inHandle.seek(toOffset: payloadOffset)

            // Guard against deceptive ZIP headers claiming tiny uncompressedSize while inflating to gigabytes
            let remainingBudget = maxAllowedActualBytes > bytesWrittenTotal ? (maxAllowedActualBytes - bytesWrittenTotal) : 0
            let declaredAllowance: UInt64 = entry.uncompressedSize > 0
                ? max(entry.uncompressedSize.saturatingAdd(64 * 1024 * 1024), entry.uncompressedSize.saturatingMul(4))
                : remainingBudget
            let entryMaxOutput = min(remainingBudget, declaredAllowance)

            let fileWritten = try streamExtractPayload(
                from: inHandle,
                to: outHandle,
                method: entry.compressionMethod,
                compressedSize: entry.compressedSize,
                maxOutputBytes: entryMaxOutput,
                srcBuf: srcBuf,
                dstBuf: dstBuf
            ) { deltaBytes in
                bytesWrittenTotal = bytesWrittenTotal.saturatingAdd(deltaBytes)
                let now = Date()
                if let onProgress, now.timeIntervalSince(lastProgressEmit) >= 0.04 {
                    lastProgressEmit = now
                    onProgress(ZIPExtractionProgress(
                        completedFiles: extractedCount,
                        totalFiles: totalFiles,
                        bytesWritten: bytesWrittenTotal,
                        totalBytes: totalUncompressed,
                        currentFileName: resolvedTarget.lastPathComponent
                    ))
                }
            }
            if fileWritten == 0 && entry.uncompressedSize == 0 {
                // Valid 0-byte file already created
            }

            extractedCount += 1
            if entry.isPlayableMedia || entry.isImage {
                mediaCount += 1
            }

            let now = Date()
            if let onProgress, (extractedCount == totalFiles || now.timeIntervalSince(lastProgressEmit) >= 0.03) {
                lastProgressEmit = now
                onProgress(ZIPExtractionProgress(
                    completedFiles: extractedCount,
                    totalFiles: totalFiles,
                    bytesWritten: bytesWrittenTotal,
                    totalBytes: totalUncompressed,
                    currentFileName: resolvedTarget.lastPathComponent
                ))
            }
        }

        return ZIPExtractionResult(
            extractedFileCount: extractedCount,
            totalBytesWritten: bytesWrittenTotal,
            mediaFileCount: mediaCount,
            skippedJunkCount: skippedJunk,
            unwrappedRootFolder: unwrappedRoot
        )
    }

    private static func sanitizeRelativePath(_ raw: String) throws -> String {
        let normalized = raw
            .replacingOccurrences(of: "\\", with: "/")
            .precomposedStringWithCanonicalMapping
        if normalized.contains("\0") || normalized.hasPrefix("/") {
            throw ZIPArchiveError.zipSlipDetected(raw)
        }
        let components = normalized.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.isEmpty else {
            throw ZIPArchiveError.zipSlipDetected(raw)
        }
        var safeComponents: [String] = []
        safeComponents.reserveCapacity(components.count)
        for comp in components {
            let s = String(comp)
            if s == ".." {
                throw ZIPArchiveError.zipSlipDetected(raw)
            }
            if s == "." {
                continue
            }
            safeComponents.append(s)
        }
        guard !safeComponents.isEmpty else {
            throw ZIPArchiveError.zipSlipDetected(raw)
        }
        return safeComponents.joined(separator: "/")
    }

    private static func streamExtractPayload(
        from inHandle: FileHandle,
        to outHandle: FileHandle,
        method: UInt16,
        compressedSize: UInt64,
        maxOutputBytes: UInt64,
        srcBuf: UnsafeMutablePointer<UInt8>,
        dstBuf: UnsafeMutablePointer<UInt8>,
        onBytesWritten: (UInt64) -> Void
    ) throws -> UInt64 {
        guard compressedSize > 0 else { return 0 }

        switch method {
        case 0:
            // Stored (uncompressed) — copy in 256 KB chunks
            var remaining = compressedSize
            var totalOut: UInt64 = 0
            while remaining > 0 {
                let toRead = Int(min(UInt64(streamChunkSize), remaining))
                guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else {
                    break
                }
                let written = UInt64(chunk.count)
                let (nextOut, overflow) = totalOut.addingReportingOverflow(written)
                if overflow || nextOut > maxOutputBytes {
                    throw ZIPArchiveError.archiveTooLarge
                }
                try outHandle.write(contentsOf: chunk)
                remaining -= written
                totalOut = nextOut
                onBytesWritten(written)
            }
            return totalOut

        case 8:
            // Raw RFC 1951 DEFLATE via streaming Apple Compression
            let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
            defer { streamPtr.deallocate() }
            UnsafeMutableRawPointer(streamPtr).initializeMemory(
                as: UInt8.self,
                repeating: 0,
                count: MemoryLayout<compression_stream>.size
            )
            let initStatus = compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB)
            guard initStatus != COMPRESSION_STATUS_ERROR else {
                throw ZIPArchiveError.inflateFailed
            }
            defer { compression_stream_destroy(streamPtr) }

            var remaining = compressedSize
            var totalOut: UInt64 = 0
            var finished = false

            while !finished {
                if streamPtr.pointee.src_size == 0 && remaining > 0 {
                    let toRead = Int(min(UInt64(streamChunkSize), remaining))
                    guard let chunk = try inHandle.read(upToCount: toRead), !chunk.isEmpty else {
                        remaining = 0
                        break
                    }
                    chunk.copyBytes(to: srcBuf, count: chunk.count)
                    streamPtr.pointee.src_ptr = UnsafePointer(srcBuf)
                    streamPtr.pointee.src_size = chunk.count
                    remaining -= UInt64(chunk.count)
                }

                streamPtr.pointee.dst_ptr = dstBuf
                streamPtr.pointee.dst_size = streamChunkSize
                let flags: Int32 = remaining == 0 ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
                let status = compression_stream_process(streamPtr, flags)

                let produced = streamChunkSize - streamPtr.pointee.dst_size
                if produced > 0 {
                    let written = UInt64(produced)
                    let (nextOut, overflow) = totalOut.addingReportingOverflow(written)
                    if overflow || nextOut > maxOutputBytes {
                        throw ZIPArchiveError.archiveTooLarge
                    }
                    let view = Data(bytesNoCopy: UnsafeMutableRawPointer(dstBuf), count: produced, deallocator: .none)
                    try outHandle.write(contentsOf: view)
                    totalOut = nextOut
                    onBytesWritten(written)
                }

                switch status {
                case COMPRESSION_STATUS_END:
                    finished = true
                case COMPRESSION_STATUS_OK:
                    if produced == 0 && streamPtr.pointee.src_size == 0 && remaining == 0 {
                        finished = true
                    }
                default:
                    throw ZIPArchiveError.inflateFailed
                }
            }
            return totalOut

        default:
            throw ZIPArchiveError.unsupportedCompression(method)
        }
    }

    static func readEntry(_ entry: ZIPEntry, from url: URL) throws -> Data {
        if entry.isEncrypted { throw ZIPArchiveError.encryptedArchive }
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
        if entry.isEncrypted { throw ZIPArchiveError.encryptedArchive }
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
            let flags = readUInt16(data, at: cursor + 8)
            let method = readUInt16(data, at: cursor + 10)
            var compSize = UInt64(readUInt32(data, at: cursor + 20))
            var uncompSize = UInt64(readUInt32(data, at: cursor + 24))
            let nameLen = Int(readUInt16(data, at: cursor + 28))
            let extraLen = Int(readUInt16(data, at: cursor + 30))
            let commentLen = Int(readUInt16(data, at: cursor + 32))
            let externalAttrs = readUInt32(data, at: cursor + 38)
            var localOffset = UInt64(readUInt32(data, at: cursor + 42))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            let extraEnd = nameEnd + extraLen
            guard nameEnd <= data.count, extraEnd <= data.count else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let isUTF8 = (flags & 0x0800) != 0
            let decodedName: String
            if isUTF8, let s = String(data: nameData, encoding: .utf8) {
                decodedName = s
            } else if let s = String(data: nameData, encoding: .utf8) {
                decodedName = s
            } else if let s = String(data: nameData, encoding: .windowsCP1252) {
                decodedName = s
            } else {
                decodedName = String(data: nameData, encoding: .isoLatin1) ?? ""
            }
            let normalizedName = decodedName
                .replacingOccurrences(of: "\\", with: "/")
                .precomposedStringWithCanonicalMapping

            // Parse ZIP64 Extended Information Extra Field (0x0001) when 32-bit sentinel values are present
            if extraLen >= 4 && (uncompSize == 0xFFFFFFFF || compSize == 0xFFFFFFFF || localOffset == 0xFFFFFFFF) {
                var exCursor = nameEnd
                while exCursor + 4 <= extraEnd {
                    let headerID = readUInt16(data, at: exCursor)
                    let blockSize = Int(readUInt16(data, at: exCursor + 2))
                    let blockStart = exCursor + 4
                    let blockEnd = blockStart + blockSize
                    guard blockEnd <= extraEnd else { break }
                    if headerID == zip64ExtraHeaderID {
                        var fieldPos = blockStart
                        if uncompSize == 0xFFFFFFFF, fieldPos + 8 <= blockEnd {
                            uncompSize = readUInt64(data, at: fieldPos)
                            fieldPos += 8
                        }
                        if compSize == 0xFFFFFFFF, fieldPos + 8 <= blockEnd {
                            compSize = readUInt64(data, at: fieldPos)
                            fieldPos += 8
                        }
                        if localOffset == 0xFFFFFFFF, fieldPos + 8 <= blockEnd {
                            localOffset = readUInt64(data, at: fieldPos)
                        }
                        break
                    }
                    exCursor = blockEnd
                }
            }

            cursor = extraEnd + commentLen
            if !normalizedName.isEmpty {
                entries.append(
                    ZIPEntry(
                        name: normalizedName,
                        compressionMethod: method,
                        compressedSize: compSize,
                        uncompressedSize: uncompSize,
                        localHeaderOffset: localOffset,
                        generalPurposeBitFlag: flags,
                        externalAttributes: externalAttrs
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

    private static func readUInt64(_ data: Data, at offset: Int) -> UInt64 {
        guard offset >= 0, offset + 8 <= data.count else { return 0 }
        let lo = UInt64(readUInt32(data, at: offset))
        let hi = UInt64(readUInt32(data, at: offset + 4))
        return lo | (hi << 32)
    }
}

/// Pure-Swift RFC 1952 Gzip decompressor using Apple Compression (raw DEFLATE) for decoding Keiyoushi/Mihon `index.pb`.
enum GzipDecompressor {
    static func isGzip(_ data: Data) -> Bool {
        data.count >= 18 && data[data.startIndex] == 0x1F && data[data.startIndex + 1] == 0x8B
    }

    static func decompress(_ data: Data, maxOutputBytes: Int = 64 * 1024 * 1024) -> Data? {
        guard isGzip(data), data[data.startIndex + 2] == 0x08 else { return nil }
        let flags = data[data.startIndex + 3]
        var offset = 10
        let count = data.count

        // FEXTRA (0x04)
        if (flags & 0x04) != 0 {
            guard offset + 2 <= count else { return nil }
            let xlen = Int(data[data.startIndex + offset]) | (Int(data[data.startIndex + offset + 1]) << 8)
            offset += 2 + xlen
        }
        // FNAME (0x08) — NUL-terminated string
        if (flags & 0x08) != 0 {
            while offset < count && data[data.startIndex + offset] != 0 { offset += 1 }
            offset += 1
        }
        // FCOMMENT (0x10) — NUL-terminated string
        if (flags & 0x10) != 0 {
            while offset < count && data[data.startIndex + offset] != 0 { offset += 1 }
            offset += 1
        }
        // FHCRC (0x02) — 2-byte header CRC
        if (flags & 0x02) != 0 {
            offset += 2
        }

        // Trailer is 8 bytes (CRC32 + ISIZE)
        guard offset < count - 8 else { return nil }
        let deflatePayload = data.subdata(in: offset..<(count - 8))
        guard !deflatePayload.isEmpty else { return Data() }

        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        UnsafeMutableRawPointer(streamPtr).initializeMemory(
            as: UInt8.self,
            repeating: 0,
            count: MemoryLayout<compression_stream>.size
        )
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_DECODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            return nil
        }
        defer { compression_stream_destroy(streamPtr) }

        let chunkSize = 64 * 1024
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: chunkSize)
        defer { dstBuf.deallocate() }

        var output = Data()
        output.reserveCapacity(min(deflatePayload.count * 4, 4 * 1024 * 1024))

        let success: Bool = deflatePayload.withUnsafeBytes { rawSrc in
            guard let base = rawSrc.bindMemory(to: UInt8.self).baseAddress else { return false }
            streamPtr.pointee.src_ptr = base
            streamPtr.pointee.src_size = deflatePayload.count

            while true {
                streamPtr.pointee.dst_ptr = dstBuf
                streamPtr.pointee.dst_size = chunkSize
                let status = compression_stream_process(streamPtr, Int32(COMPRESSION_STREAM_FINALIZE.rawValue))
                let produced = chunkSize - streamPtr.pointee.dst_size
                if produced > 0 {
                    if output.count + produced > maxOutputBytes { return false }
                    output.append(dstBuf, count: produced)
                }
                if status == COMPRESSION_STATUS_END {
                    return true
                }
                if status == COMPRESSION_STATUS_ERROR {
                    return false
                }
                if produced == 0 && streamPtr.pointee.src_size == 0 {
                    return !output.isEmpty
                }
            }
        }
        return success ? output : nil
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
    static let comicArchiveExts: Set<String> = [
        "cbz", "zip", "pdf", "cbr", "cb7", "cbt", "rar", "7z", "tar"
    ]
    static let imageExts: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "avif", "gif", "bmp", "tiff", "tif", "jp2"
    ]
    static let novelExts: Set<String> = [
        "epub", "txt", "md", "markdown", "docx", "fb2", "rtf", "html", "htm", "xhtml",
        "mobi", "azw", "azw3", "kf8"
    ]
    static let subtitleExts: Set<String> = [
        "srt", "ass", "ssa", "vtt", "sbv", "smi", "sami", "sub", "ttml", "dfxp"
    ]

    private static let seRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"[Ss](\d{1,2})[\.\-\s_]?[Ee](\d{1,4})"#
    )
    private static let xEpisodeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?<!\d)(\d{1,2})[xX](\d{1,4})(?!\d)"#
    )
    private static let vnEpisodeRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:tập|tap|episode|ep\.?|chương|chuong|chapter|chap\.?|ch\.?|bài|bai)\s*[\.\-#:]?\s*0*(\d{1,4})(?!\d)"#
    )
    private static let standaloneERegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?:^|[\s\-_\.\[\(])[Ee]0*(\d{1,4})(?:$|[\s\-_\.\]\)])"#
    )
    private static let seasonRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:phần|phan|mùa|mua|season|ss|part)\s*[\.\-#:]?\s*0*(\d{1,2})(?!\d)"#
    )
    private static let specialRegex: NSRegularExpression? = try? NSRegularExpression(
        pattern: #"(?i)(?:ngoại\s*truyện|ngoai\s*truyen|special|extra|bonus|\bsp\b|\bova\b|\bona\b|\bmovie\b)"#
    )
    private static let yrRegex: NSRegularExpression? = try? NSRegularExpression(pattern: #"\((\d{4})\)"#)

    struct ParsedFilename: Equatable, Sendable {
        var title: String
        var year: Int?
        var season: Int?
        var episode: Int?
        var isSpecial: Bool = false
    }

    /// Parses naming conventions like "Ten Phim (2024)", "S01E05", "Tập 1", "Ngoại truyện", "Ep 08", "Chương 12".
    static func parseFilename(_ name: String) -> ParsedFilename {
        let base = (name as NSString).deletingPathExtension.precomposedStringWithCanonicalMapping
        var season: Int?
        var episode: Int?
        var year: Int?
        var isSpecial = false
        var clean = base
        let nsBase = base as NSString
        let fullRange = NSRange(location: 0, length: nsBase.length)

        if let seRegex, let m = seRegex.firstMatch(in: base, range: fullRange) {
            season = Int(nsBase.substring(with: m.range(at: 1)))
            episode = Int(nsBase.substring(with: m.range(at: 2)))
        } else if let xEpisodeRegex, let m = xEpisodeRegex.firstMatch(in: base, range: fullRange) {
            season = Int(nsBase.substring(with: m.range(at: 1)))
            episode = Int(nsBase.substring(with: m.range(at: 2)))
        }

        if season == nil, let seasonRegex, let m = seasonRegex.firstMatch(in: base, range: fullRange) {
            season = Int(nsBase.substring(with: m.range(at: 1)))
        }

        if episode == nil, let vnEpisodeRegex, let m = vnEpisodeRegex.firstMatch(in: base, range: fullRange) {
            episode = Int(nsBase.substring(with: m.range(at: 1)))
        } else if episode == nil, let standaloneERegex, let m = standaloneERegex.firstMatch(in: base, range: fullRange) {
            episode = Int(nsBase.substring(with: m.range(at: 1)))
        }

        if let specialRegex, specialRegex.firstMatch(in: base, range: fullRange) != nil {
            isSpecial = true
        }

        if let yrRegex, let m = yrRegex.firstMatch(in: base, range: fullRange) {
            year = Int(nsBase.substring(with: m.range(at: 1)))
            clean = yrRegex.stringByReplacingMatches(in: clean, range: NSRange(location: 0, length: (clean as NSString).length), withTemplate: "")
        }
        clean = clean.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespacesAndNewlines)
        return ParsedFilename(title: clean.isEmpty ? base : clean, year: year, season: season, episode: episode, isSpecial: isSpecial)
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
    /// Resolves a stable series identifier for local episodic videos (`Tap 01.mp4`, `S01E01.mkv`, etc.).
    /// Only climbs from `parent` to its parent when `parent` is a dedicated Season folder (`Season 1`, `Mùa 1`, `Phần 2`, `SS1`),
    /// preventing sibling shows inside a shared root folder from colliding!
    static func resolvedVideoSeriesName(parent: URL, rootName: String, season: Int?, episode: Int?) -> String? {
        guard season != nil || episode != nil else { return nil }
        let parentName = parent.lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !parentName.isEmpty else { return nil }
        let isSeasonDir = parentName.range(
            of: #"^(?:season|mùa|mua|phần|phan|ss|s)[\s._-]*\d+$"#,
            options: [.regularExpression, .caseInsensitive]
        ) != nil
        if isSeasonDir {
            let grandParent = parent.deletingLastPathComponent().lastPathComponent.trimmingCharacters(in: .whitespacesAndNewlines)
            if !grandParent.isEmpty {
                return grandParent
            }
        }
        return parentName
    }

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
            let seriesName = resolvedVideoSeriesName(parent: parent, rootName: rootName, season: parsed.season, episode: parsed.episode)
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

        if FB2EnhancedParser.isFB2File(fileURL) {
            let parsedFB2 = try? FB2EnhancedParser.parse(at: fileURL)
            let chapters = parsedFB2?.chapters ?? DocumentTextExtractor.extractChapters(from: fileURL)
            let resolvedTitle: String = {
                if let metaTitle = parsedFB2?.metadata.title.trimmingCharacters(in: .whitespacesAndNewlines), !metaTitle.isEmpty {
                    return metaTitle
                }
                let lowerName = fileURL.lastPathComponent.lowercased()
                if lowerName.hasSuffix(".fb2.zip") {
                    let stripped = String(fileURL.lastPathComponent.dropLast(".fb2.zip".count))
                    return stripped.isEmpty ? parsed.title : stripped
                }
                return parsed.title
            }()
            return CatalogItem(
                id: "local-nov-\(stableID(fileURL))",
                title: resolvedTitle,
                subtitle: "\(max(chapters.count, 1)) chương · FB2",
                kind: .novel,
                symbol: "text.book.closed",
                author: parsedFB2?.metadata.author,
                badge: "FB2",
                localArchivePath: fileURL.path,
                chapters: chapters
            )
        }

        if comicArchiveExts.contains(ext) {
            let isStreamingZip = (ext == "cbz" || ext == "zip")
            return CatalogItem(
                id: "local-cbz-\(stableID(fileURL))",
                title: parsed.title,
                subtitle: isStreamingZip
                    ? "Kho nén \(ext.uppercased()) · Stream không giải nén"
                    : "Kho nén \(ext.uppercased()) · Giải nén tự động",
                kind: .manga,
                symbol: "book.pages",
                badge: ext.uppercased(),
                localArchivePath: fileURL.path,
                seriesID: parent.lastPathComponent
            )
        }

        if novelExts.contains(ext) {
            if ["mobi", "azw", "azw3", "kf8"].contains(ext),
               let parsedMOBI = try? MOBIAndKF8Parser.parse(at: fileURL) {
                let metaTitle = parsedMOBI.metadata.title.trimmingCharacters(in: .whitespacesAndNewlines)
                return CatalogItem(
                    id: "local-nov-\(stableID(fileURL))",
                    title: metaTitle.isEmpty ? parsed.title : metaTitle,
                    subtitle: "\(max(parsedMOBI.chapters.count, 1)) chương · \(ext.uppercased())",
                    kind: .novel,
                    symbol: "text.book.closed",
                    author: parsedMOBI.metadata.author,
                    badge: ext.uppercased(),
                    localArchivePath: fileURL.path,
                    chapters: parsedMOBI.chapters
                )
            }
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

    static func scanFolderDetailed(
        _ folderURL: URL,
        customSourceID: SourceID? = nil,
        recursive: Bool = true
    ) -> FolderScanReport {
        let accessing = folderURL.startAccessingSecurityScopedResource()
        defer { if accessing { folderURL.stopAccessingSecurityScopedResource() } }

        let rootValues = try? folderURL.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey, .fileSizeKey])
        if rootValues?.isRegularFile == true, folderURL.pathExtension.lowercased() == "zip" {
            let fSize = Int64(rootValues?.fileSize ?? 0)
            if fSize > LazyZIPArchiveEngine.thresholdBytes,
               let mounted = try? LazyZIPArchiveEngine.mountSource(at: folderURL, customSourceID: customSourceID),
               !mounted.catalog.isEmpty {
                return FolderScanReport(
                    manifest: mounted,
                    totalFilesSeen: mounted.catalog.count,
                    unsupportedExtensions: [],
                    permissionDenied: false
                )
            }
        }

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
                    if recursive, !name.hasSuffix(".app"), !name.hasSuffix(".bundle") {
                        collectRecursively(from: entry, depth: depth + 1)
                    }
                } else {
                    recordFile(entry)
                }
            }
        }

        func enumerateDirectory(_ targetURL: URL) {
            if !recursive {
                collectRecursively(from: targetURL, depth: 0)
                return
            }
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

        // Fallback: coordinate the directory URL without triggering file-body downloads first.
        if rawFiles.isEmpty {
            var coordError: NSError?
            NSFileCoordinator(filePresenter: nil).coordinate(
                readingItemAt: folderURL,
                options: [.withoutChanges],
                error: &coordError
            ) { coordinatedURL in
                enumerateDirectory(coordinatedURL)
            }
            if let coordError { checkPermissionError(coordError) }
        }
        if rawFiles.isEmpty && !permissionDenied {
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
                let seriesName = resolvedVideoSeriesName(parent: parent, rootName: rootName, season: parsed.season, episode: parsed.episode)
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
                    let siblingCover = sidecarIndex.coverByDir[dirKey] ?? sidecarIndex.posterByDir[dirKey]
                    let coverStr = siblingCover?.absoluteString ?? LocalFileAccessBroker.archiveCoverURLString(kind: "pdf", archivePath: fileURL.path)
                    let groupSeriesID: String? = (parsed.episode != nil || parsed.season != nil)
                        ? "local-series-\(stableID(parent, relativeTo: folderURL))-\(parsed.title.lowercased())"
                        : nil
                    items.append(CatalogItem(
                        id: "local-pdf-\(stableID(fileURL, relativeTo: folderURL))",
                        title: parsed.title,
                        subtitle: pageCount > 0 ? "\(pageCount) trang · PDF truyện tranh" : "PDF truyện tranh",
                        kind: .manga,
                        symbol: "doc.richtext",
                        coverURL: coverStr,
                        badge: "PDF",
                        localArchivePath: fileURL.path,
                        seriesID: groupSeriesID,
                        seriesTitle: groupSeriesID != nil ? parsed.title : nil,
                        episode: parsed.episode
                    ))
                } else {
                    items.append(CatalogItem(
                        id: "local-pdfnov-\(stableID(fileURL, relativeTo: folderURL))",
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

            if fileURL.lastPathComponent.lowercased().hasSuffix(".fb2.zip") {
                let rawName = fileURL.lastPathComponent
                let cleanTitle = String(rawName.dropLast(".fb2.zip".count))
                items.append(CatalogItem(
                    id: "local-nov-\(stableID(fileURL, relativeTo: folderURL))",
                    title: cleanTitle.isEmpty ? parsed.title : cleanTitle,
                    subtitle: entry.isEvictedICloud ? "FB2 · iCloud" : "Sách FB2 · Nạp khi mở",
                    kind: .novel,
                    symbol: "text.book.closed",
                    badge: "FB2",
                    localArchivePath: fileURL.path
                ))
                continue
            }

            if comicArchiveExts.contains(ext) {
                if ext == "zip", !entry.isEvictedICloud {
                    let fSize = (try? fileURL.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
                    if fSize > LazyZIPArchiveEngine.thresholdBytes,
                       let mounted = try? LazyZIPArchiveEngine.mountSource(at: fileURL),
                       !mounted.catalog.isEmpty {
                        items.append(contentsOf: mounted.catalog)
                        continue
                    }
                    let hasImages = (try? ZIPStreamArchive.sortedImageEntries(at: fileURL).isEmpty == false) ?? true
                    if !hasImages {
                        if let mounted = try? LazyZIPArchiveEngine.mountSource(at: fileURL),
                           !mounted.catalog.isEmpty {
                            items.append(contentsOf: mounted.catalog)
                            continue
                        }
                        unsupportedExtCounts["zip (không chứa ảnh)", default: 0] += 1
                        continue
                    }
                }
                let isStreamingZip = (ext == "cbz" || ext == "zip")
                let siblingCover = sidecarIndex.coverByDir[dirKey] ?? sidecarIndex.posterByDir[dirKey]
                let coverStr = siblingCover?.absoluteString
                    ?? (isStreamingZip ? LocalFileAccessBroker.archiveCoverURLString(kind: "cbz", archivePath: fileURL.path) : nil)
                let groupSeriesID: String? = (parsed.episode != nil || parsed.season != nil)
                    ? "local-series-\(stableID(parent, relativeTo: folderURL))-\(parsed.title.lowercased())"
                    : nil
                items.append(CatalogItem(
                    id: "local-cbz-\(stableID(fileURL, relativeTo: folderURL))",
                    title: parsed.title,
                    subtitle: isStreamingZip
                        ? "Kho nén \(ext.uppercased()) · Stream không giải nén"
                        : "Kho nén \(ext.uppercased()) · Giải nén tự động",
                    kind: .manga,
                    symbol: "book.pages",
                    coverURL: coverStr,
                    badge: ext.uppercased(),
                    localArchivePath: fileURL.path,
                    seriesID: groupSeriesID,
                    seriesTitle: groupSeriesID != nil ? parsed.title : nil,
                    episode: parsed.episode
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
                    id: "local-nov-\(stableID(fileURL, relativeTo: folderURL))",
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

        // Group image folders (>= 1 image) into Manga entries, preferring sibling cover/poster and grouping nested chapter dirs under their series parent
        let stdRoot = folderURL.standardizedFileURL.resolvingSymlinksInPath()
        for (dir, urls) in imageBuckets where !urls.isEmpty {
            let sorted = urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            let dirKey = FolderSidecarIndex.dirKey(dir)
            let preferredCover = sidecarIndex.coverByDir[dirKey] ?? sidecarIndex.posterByDir[dirKey] ?? sorted.first
            let stdDir = dir.standardizedFileURL.resolvingSymlinksInPath()
            let parentDir = stdDir.deletingLastPathComponent().standardizedFileURL.resolvingSymlinksInPath()
            let parsedDir = parseFilename(dir.lastPathComponent)
            let isNestedChapterDir = (stdDir != stdRoot && parentDir != stdRoot)
            let seriesID: String? = isNestedChapterDir
                ? "local-imgseries-\(stableID(parentDir, relativeTo: folderURL))"
                : nil
            let seriesTitle: String? = isNestedChapterDir ? parentDir.lastPathComponent : nil
            items.append(CatalogItem(
                id: "local-imgdir-\(stableID(dir, relativeTo: folderURL))",
                title: dir.lastPathComponent,
                subtitle: sorted.count == 1 ? "1 ảnh · Thư mục ảnh" : "\(sorted.count) trang · Thư mục ảnh",
                kind: .manga,
                symbol: "book.pages",
                coverURL: preferredCover?.absoluteString,
                badge: "\(sorted.count)p",
                pageURLs: sorted.map(\.absoluteString),
                seriesID: seriesID,
                seriesTitle: seriesTitle,
                episode: parsedDir.episode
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

    private static func stableID(_ url: URL, relativeTo root: URL? = nil) -> String {
        let raw: String = {
            if let root {
                let stdURL = url.standardizedFileURL.resolvingSymlinksInPath().path
                let stdRoot = root.standardizedFileURL.resolvingSymlinksInPath().path
                let prefix = stdRoot.hasSuffix("/") ? stdRoot : stdRoot + "/"
                if stdURL == stdRoot {
                    return root.lastPathComponent
                }
                if stdURL.hasPrefix(prefix) {
                    return root.lastPathComponent + "/" + String(stdURL.dropFirst(prefix.count))
                }
            }
            return url.path
        }()
        var hash: UInt64 = 14695981039346656037
        for byte in raw.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 1099511628211
        }
        return String(format: "%016llx", hash)
    }
}

/// Decodes UTF-32, UTF-16, UTF-8, Vietnamese Windows-1258 (NFC), CJK (GB18030/Shift-JIS/EUC-KR), Windows-1252, and ISO-Latin-1 cleanly.
enum TextEncodingDecoder {
    private static let windows1258Encoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.windowsVietnamese.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    private static let gb18030Encoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    private static let shiftJISEncoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.shiftJIS.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    private static let eucKREncoding: String.Encoding = {
        let cfEnc = CFStringEncoding(CFStringEncodings.EUC_KR.rawValue)
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEnc))
    }()

    private static func isCP1258VowelByte(_ b: UInt8) -> Bool {
        switch b {
        case 0x41, 0x45, 0x49, 0x4F, 0x55, 0x59, // A, E, I, O, U, Y
             0x61, 0x65, 0x69, 0x6F, 0x75, 0x79, // a, e, i, o, u, y
             0xC2, 0xE2, // Â, â
             0xC3, 0xE3, // Ă, ă
             0xCA, 0xEA, // Ê, ê
             0xD4, 0xF4, // Ô, ô
             0xD5, 0xF5, // Ơ, ơ
             0xDD, 0xFD: // Ư, ư
            return true
        default:
            return false
        }
    }

    private static func isCP1258CombiningToneByte(_ b: UInt8) -> Bool {
        switch b {
        case 0xCC, 0xEC, 0xD2, 0xDE, 0xF2:
            return true
        default:
            return false
        }
    }

    private static func scoreWindows1258(_ data: Data) -> Int {
        let limit = min(data.count, 4096)
        guard limit > 0 else { return 0 }
        return data.withUnsafeBytes { rawBuf -> Int in
            guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return 0 }
            var score = 0
            for i in 0..<limit {
                let b = ptr[i]
                if i + 1 < limit && isCP1258VowelByte(b) && isCP1258CombiningToneByte(ptr[i + 1]) {
                    score += 1
                }
                switch b {
                case 0xD0, 0xF0, 0xA5, 0xB4, 0xAD, 0xFD:
                    score += 1
                default:
                    break
                }
            }
            return score
        }
    }

    static func decode(_ data: Data) -> String? {
        guard !data.isEmpty else { return "" }
        let head = [UInt8](data.prefix(4))

        // 1. Check 4-byte UTF-32 BOMs BEFORE 2-byte UTF-16 BOMs (FF FE 00 00 starts with FF FE!)
        if head.count >= 4 && head[0] == 0xFF && head[1] == 0xFE && head[2] == 0x00 && head[3] == 0x00 {
            if let s = String(data: data.dropFirst(4), encoding: .utf32LittleEndian) {
                return s.precomposedStringWithCanonicalMapping
            }
        }
        if head.count >= 4 && head[0] == 0x00 && head[1] == 0x00 && head[2] == 0xFE && head[3] == 0xFF {
            if let s = String(data: data.dropFirst(4), encoding: .utf32BigEndian) {
                return s.precomposedStringWithCanonicalMapping
            }
        }

        // 2. Check 2-byte UTF-16 BOMs and 3-byte UTF-8 BOM
        if head.count >= 2 && head[0] == 0xFF && head[1] == 0xFE {
            if let s = String(data: data.dropFirst(2), encoding: .utf16LittleEndian) {
                return s.precomposedStringWithCanonicalMapping
            }
        }
        if head.count >= 2 && head[0] == 0xFE && head[1] == 0xFF {
            if let s = String(data: data.dropFirst(2), encoding: .utf16BigEndian) {
                return s.precomposedStringWithCanonicalMapping
            }
        }
        if head.count >= 3 && head[0] == 0xEF && head[1] == 0xBB && head[2] == 0xBF {
            if let s = String(data: data.dropFirst(3), encoding: .utf8) {
                return s.precomposedStringWithCanonicalMapping
            }
        }

        // 3. Valid UTF-8 (normalized to Unicode NFC so decomposed combining tones render cleanly)
        if let utf8 = String(data: data, encoding: .utf8) {
            return utf8.precomposedStringWithCanonicalMapping
        }

        // 4. Strict BOM-less UTF-16LE/BE detection via alternating even/odd NUL-byte parity in first 2 KB
        let sampleLen = min(data.count, 2048)
        let pairCount = sampleLen / 2
        if pairCount >= 4 {
            let (evenZeros, oddZeros): (Int, Int) = data.withUnsafeBytes { rawBuf in
                guard let ptr = rawBuf.baseAddress?.assumingMemoryBound(to: UInt8.self) else { return (0, 0) }
                var ez = 0
                var oz = 0
                for p in 0..<pairCount {
                    if ptr[p * 2] == 0x00 { ez += 1 }
                    if ptr[p * 2 + 1] == 0x00 { oz += 1 }
                }
                return (ez, oz)
            }
            let denom = Double(pairCount)
            let evenRatio = Double(evenZeros) / denom
            let oddRatio = Double(oddZeros) / denom
            let alignedData = (data.count % 2 == 0) ? data : data.dropLast()
            if oddRatio > 0.35 && evenRatio < 0.05 {
                if let s = String(data: alignedData, encoding: .utf16LittleEndian) {
                    return s.precomposedStringWithCanonicalMapping
                }
            } else if evenRatio > 0.35 && oddRatio < 0.05 {
                if let s = String(data: alignedData, encoding: .utf16BigEndian) {
                    return s.precomposedStringWithCanonicalMapping
                }
            }
        }

        // 5. O(1) Vietnamese Windows-1258 scoring (vowel + combining tone pairs + Đ/đ/ư markers in first 4 KB)
        if scoreWindows1258(data) >= 2,
           let vn = String(data: data, encoding: windows1258Encoding) {
            return vn.precomposedStringWithCanonicalMapping
        }

        // 6. Multibyte CJK encodings (GB18030, Shift-JIS, EUC-KR)
        for cjkEnc in [gb18030Encoding, shiftJISEncoding, eucKREncoding] {
            if let s = String(data: data, encoding: cjkEnc) {
                return s.precomposedStringWithCanonicalMapping
            }
        }

        // 7. Single-byte Latin / Vietnamese fallbacks (Windows-1258 NFC -> Windows-1252 -> ISO-8859-1)
        if let vnFallback = String(data: data, encoding: windows1258Encoding) {
            return vnFallback.precomposedStringWithCanonicalMapping
        }
        if let win = String(data: data, encoding: .windowsCP1252) {
            return win.precomposedStringWithCanonicalMapping
        }
        return String(data: data, encoding: .isoLatin1)?.precomposedStringWithCanonicalMapping
    }
}

/// Universal offline document & ebook extractor supporting EPUB, MOBI, AZW3/KF8, DOCX, FB2/FB2.ZIP, RTF, HTML/XHTML, PDF, TXT, MD, CSV, JSON, LOG.
enum DocumentTextExtractor {
    static func extractChapters(from fileURL: URL) -> [TextChapter] {
        let ext = fileURL.pathExtension.lowercased()
        if FB2EnhancedParser.isFB2File(fileURL) {
            if let parsed = try? FB2EnhancedParser.parse(at: fileURL), !parsed.chapters.isEmpty {
                return parsed.chapters
            }
            if ext == "fb2", let data = try? Data(contentsOf: fileURL) {
                return extractFB2(from: data)
            }
            return []
        }
        switch ext {
        case "epub":
            return (try? EPUBTOCParser.lazyIndexChapters(at: fileURL)) ?? []
        case "mobi", "azw", "azw3", "kf8":
            return (try? MOBIAndKF8Parser.parse(at: fileURL).chapters) ?? []
        case "docx":
            if let text = extractDOCX(from: fileURL), !text.isEmpty {
                return HeuristicChapterSplitter.split(text)
            }
            return []
        case "fb2":
            if let parsed = try? FB2EnhancedParser.parse(at: fileURL), !parsed.chapters.isEmpty {
                return parsed.chapters
            }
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

    static func extractTitle(from fileURL: URL) -> String? {
        if FB2EnhancedParser.isFB2File(fileURL) {
            if let title = try? FB2EnhancedParser.parse(at: fileURL).metadata.title.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty {
                return title
            }
            return nil
        }
        let ext = fileURL.pathExtension.lowercased()
        switch ext {
        case "mobi", "azw", "azw3", "kf8":
            if let title = try? MOBIAndKF8Parser.parse(at: fileURL).metadata.title.trimmingCharacters(in: .whitespacesAndNewlines),
               !title.isEmpty {
                return title
            }
            return nil
        default:
            return nil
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
        if let parsed = try? FB2EnhancedParser.parse(data: data), !parsed.chapters.isEmpty {
            return parsed.chapters
        }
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

    static func meineSourcesRoot() -> URL {
        let docs = ensureMeineDocumentsRoot()
        let root = docs.appendingPathComponent("MeineSources", isDirectory: true)
        if !FileManager.default.fileExists(atPath: root.path) {
            try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        }
        return root
    }

    static func allocateUniqueSourceFolder(suggestedName rawName: String) -> (url: URL, relativeSubpath: String)? {
        let root = meineSourcesRoot()
        let base = sanitizeFolderName(rawName)
        let fm = FileManager.default
        var candidate = base
        var suffix = 2
        while fm.fileExists(atPath: root.appendingPathComponent(candidate, isDirectory: true).path) {
            candidate = "\(base) \(suffix)"
            suffix += 1
        }
        let target = root.appendingPathComponent(candidate, isDirectory: true)
        do {
            try fm.createDirectory(at: target, withIntermediateDirectories: true)
            return (target, "MeineSources/\(candidate)")
        } catch {
            return nil
        }
    }

    /// Returns the relative subpath inside Meine's `Documents/` container if `url` resides inside it,
    /// allowing bookmark-free permanent access that survives container UUID rotations & sideload re-signs.
    /// Returns `"."` when `url` is the `Documents/` root itself.
    static func relativeSubpathIfInsideDocuments(_ url: URL) -> String? {
        guard url.isFileURL else { return nil }
        let docs = ensureMeineDocumentsRoot().standardizedFileURL.resolvingSymlinksInPath()
        let target = url.standardizedFileURL.resolvingSymlinksInPath()
        if target.path == docs.path {
            return "."
        }
        let docsPath = docs.path.hasSuffix("/") ? docs.path : docs.path + "/"
        guard target.path.hasPrefix(docsPath) else { return nil }
        let rel = String(target.path.dropFirst(docsPath.count))
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard !rel.isEmpty, !rel.contains("..") else { return nil }
        return rel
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
        if cleaned == "." {
            return FileManager.default.fileExists(atPath: docs.path) ? docs : nil
        }
        let target = docs.appendingPathComponent(cleaned, isDirectory: true)
        guard FileManager.default.fileExists(atPath: target.path) else { return nil }
        return target
    }

    struct DiscoveredDocumentsFolder: Equatable, Sendable {
        var name: String
        var url: URL
        var relativeSubpath: String
        var recursive: Bool
    }

    private static let excludedInternalDocumentsFolders: Set<String> = [
        "Inbox",
        "MeineDownloads",
        "StudioExports"
    ]

    /// Auto-discovers folders and media dropped by the user into `Files › Trên iPhone của tôi › Meine`
    /// (`Documents/Thư viện Meine/<Subfolder>`, `Documents/MeineSources/<Subfolder>`, top-level `Documents/<Folder>`,
    /// and loose media files directly inside `Thư viện Meine/` or `Documents/`).
    static func discoverDocumentsSources() -> [DiscoveredDocumentsFolder] {
        let docs = ensureMeineDocumentsRoot()
        let fm = FileManager.default
        guard let topEntries = try? fm.contentsOfDirectory(
            at: docs,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }

        var found: [DiscoveredDocumentsFolder] = []
        var hasRootLooseMedia = false

        func folderHasAnyVisibleContent(_ dir: URL) -> Bool {
            guard let items = try? fm.contentsOfDirectory(
                at: dir,
                includingPropertiesForKeys: nil,
                options: [.skipsHiddenFiles]
            ) else { return false }
            return !items.isEmpty
        }

        func isSupportedLooseMedia(_ fileURL: URL) -> Bool {
            let ext = fileURL.pathExtension.lowercased()
            return LocalFolderScanner.videoExts.contains(ext)
                || LocalFolderScanner.audioExts.contains(ext)
                || LocalFolderScanner.comicArchiveExts.contains(ext)
                || LocalFolderScanner.novelExts.contains(ext)
                || LocalFolderScanner.imageExts.contains(ext)
        }

        for entry in topEntries {
            let name = entry.lastPathComponent
            let values = try? entry.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey])
            let isDir = values?.isDirectory == true

            if !isDir {
                if isSupportedLooseMedia(entry) {
                    hasRootLooseMedia = true
                }
                continue
            }

            if excludedInternalDocumentsFolders.contains(name) {
                continue
            }

            if name == "MeineSources" {
                if let subItems = try? fm.contentsOfDirectory(
                    at: entry,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for sub in subItems {
                        guard (try? sub.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                        if folderHasAnyVisibleContent(sub) {
                            let subName = sub.lastPathComponent
                            found.append(DiscoveredDocumentsFolder(
                                name: subName,
                                url: sub,
                                relativeSubpath: "MeineSources/\(subName)",
                                recursive: true
                            ))
                        }
                    }
                }
                continue
            }

            if name == "Thư viện Meine" {
                if let subItems = try? fm.contentsOfDirectory(
                    at: entry,
                    includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey],
                    options: [.skipsHiddenFiles]
                ) {
                    var hasDirectMedia = false
                    for sub in subItems {
                        let subIsDir = (try? sub.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true
                        if subIsDir {
                            if folderHasAnyVisibleContent(sub) {
                                let subName = sub.lastPathComponent
                                found.append(DiscoveredDocumentsFolder(
                                    name: subName,
                                    url: sub,
                                    relativeSubpath: "Thư viện Meine/\(subName)",
                                    recursive: true
                                ))
                            }
                        } else if isSupportedLooseMedia(sub) {
                            hasDirectMedia = true
                        }
                    }
                    if hasDirectMedia {
                        found.append(DiscoveredDocumentsFolder(
                            name: "Thư viện Meine",
                            url: entry,
                            relativeSubpath: "Thư viện Meine",
                            recursive: false
                        ))
                    }
                }
                continue
            }

            // Any other folder dropped directly into `Trên iPhone của tôi › Meine/`
            if folderHasAnyVisibleContent(entry) {
                found.append(DiscoveredDocumentsFolder(
                    name: name,
                    url: entry,
                    relativeSubpath: name,
                    recursive: true
                ))
            }
        }

        if hasRootLooseMedia {
            found.append(DiscoveredDocumentsFolder(
                name: "Tệp trong Meine",
                url: docs,
                relativeSubpath: ".",
                recursive: false
            ))
        }

        return found.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    static func existingManagedFolders() -> [(name: String, url: URL, relativeSubpath: String)] {
        let docs = ensureMeineDocumentsRoot()
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: docs,
            includingPropertiesForKeys: [.isDirectoryKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        var results: [(name: String, url: URL, relativeSubpath: String)] = []
        for url in items {
            guard (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
            let name = url.lastPathComponent
            if excludedInternalDocumentsFolders.contains(name) { continue }
            if name == "MeineSources" {
                if let subItems = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for sub in subItems {
                        guard (try? sub.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                        let subName = sub.lastPathComponent
                        results.append((subName, sub, "MeineSources/\(subName)"))
                    }
                }
                continue
            }
            if name == "Thư viện Meine" {
                results.append((name, url, name))
                if let subItems = try? fm.contentsOfDirectory(
                    at: url,
                    includingPropertiesForKeys: [.isDirectoryKey],
                    options: [.skipsHiddenFiles]
                ) {
                    for sub in subItems {
                        guard (try? sub.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { continue }
                        let subName = sub.lastPathComponent
                        results.append((subName, sub, "Thư viện Meine/\(subName)"))
                    }
                }
                continue
            }
            results.append((name, url, name))
        }
        return results.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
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

/// Thread-safe broker managing active security-scoped folder roots, iOS sandbox container UUID relocation,
/// and `NSFileCoordinator` reads for local manga covers, image folders, CBZ/ZIP archives, and PDFs.
final class LocalFileAccessBroker: @unchecked Sendable {
    static let shared = LocalFileAccessBroker()
    static let bookmarksDidChangeNotification = Notification.Name("Meine.LocalFileAccessBroker.bookmarksDidChange")

    private let lock = NSLock()
    private var scopedRootsBySourceID: [String: URL] = [:]

    func registerRoot(_ url: URL, forSourceID sourceID: String) {
        let normalized = url.standardizedFileURL
        lock.lock()
        scopedRootsBySourceID[sourceID] = normalized
        lock.unlock()
    }

    func unregisterRoot(forSourceID sourceID: String) {
        lock.lock()
        scopedRootsBySourceID.removeValue(forKey: sourceID)
        lock.unlock()
    }

    func hasActiveScopeCovering(_ url: URL) -> Bool {
        let targetPath = url.standardizedFileURL.path
        lock.lock()
        let roots = Array(scopedRootsBySourceID.values)
        lock.unlock()
        for root in roots {
            let prefix = root.path.hasSuffix("/") ? root.path : root.path + "/"
            if targetPath == root.path || targetPath.hasPrefix(prefix) {
                return true
            }
        }
        return false
    }

    func notifyBookmarksReady() {
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                LocalBookmarkSignal.shared.bump()
            }
            NotificationCenter.default.post(name: Self.bookmarksDidChangeNotification, object: nil)
        }
    }

    /// Relocates persisted `file://` URLs whose iOS sandbox container UUID rotated across app updates/reinstalls
    /// (`/var/mobile/Containers/Data/Application/<OLD-UUID>/Documents/...` -> current Documents/AppSupport/Caches).
    static func relocateSandboxPathIfNeeded(_ url: URL) -> URL {
        guard url.isFileURL else { return url }
        let fm = FileManager.default
        if fm.fileExists(atPath: url.path) { return url }
        let rawPath = url.path

        let mappings: [(marker: String, directory: FileManager.SearchPathDirectory)] = [
            ("/Documents/", .documentDirectory),
            ("/Library/Application Support/", .applicationSupportDirectory),
            ("/Library/Caches/", .cachesDirectory)
        ]
        for (marker, searchDir) in mappings {
            if let range = rawPath.range(of: marker),
               let currentBase = fm.urls(for: searchDir, in: .userDomainMask).first {
                let suffix = String(rawPath[range.upperBound...])
                guard !suffix.isEmpty else { continue }
                let relocated = currentBase.appendingPathComponent(suffix)
                if fm.fileExists(atPath: relocated.path) {
                    return relocated
                }
            }
        }
        return url
    }

    static func relocateSandboxPathString(_ path: String) -> String {
        guard !path.isEmpty else { return path }
        return relocateSandboxPathIfNeeded(URL(fileURLWithPath: path)).path
    }

    /// Performs a coordinated read on a local file (handles FileProvider / iCloud dataless files without `.mappedIfSafe`).
    func withCoordinatedRead<T>(at rawURL: URL, _ body: (URL) throws -> T) -> T? {
        let resolved = Self.relocateSandboxPathIfNeeded(rawURL)
        guard resolved.isFileURL else { return nil }
        let needsLocalScope = !hasActiveScopeCovering(resolved)
        let accessed = needsLocalScope ? resolved.startAccessingSecurityScopedResource() : false
        defer { if accessed { resolved.stopAccessingSecurityScopedResource() } }

        var coordError: NSError?
        var output: T?
        let coordinator = NSFileCoordinator(filePresenter: nil)
        coordinator.coordinate(readingItemAt: resolved, options: [], error: &coordError) { coordinatedURL in
            output = try? body(coordinatedURL)
        }
        if let output { return output }
        return try? body(resolved)
    }

    func readDataCoordinated(at rawURL: URL) -> Data? {
        withCoordinatedRead(at: rawURL) { coordinatedURL in
            try Data(contentsOf: coordinatedURL)
        }
    }

    /// Builds a lazy cover locator (`meine-cover://cbz?...` or `meine-cover://pdf?...`) for local archives without sidecar covers.
    static func archiveCoverURLString(kind: String, archivePath: String) -> String {
        var comps = URLComponents()
        comps.scheme = "meine-cover"
        comps.host = kind
        comps.queryItems = [URLQueryItem(name: "path", value: archivePath)]
        return comps.string ?? "meine-cover://\(kind)"
    }

    static func parseArchiveCoverURL(_ url: URL) -> (kind: String, archiveURL: URL)? {
        guard url.scheme?.lowercased() == "meine-cover",
              let kind = url.host?.lowercased(),
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let rawPath = comps.queryItems?.first(where: { $0.name == "path" })?.value,
              !rawPath.isEmpty else { return nil }
        return (kind, relocateSandboxPathIfNeeded(URL(fileURLWithPath: rawPath)))
    }
}

/// Ensures evicted iCloud Drive placeholder files are materialized before playback or reading.
enum LocalFileAccessHelper {
    static func ensureLocalReady(_ rawURL: URL, timeoutSeconds: Double = 15) async -> Bool {
        guard rawURL.isFileURL else { return true }
        let url = LocalFileAccessBroker.relocateSandboxPathIfNeeded(rawURL)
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

private extension UInt64 {
    func saturatingAdd(_ rhs: UInt64) -> UInt64 {
        let (sum, overflow) = addingReportingOverflow(rhs)
        return overflow ? UInt64.max : sum
    }

    func saturatingMul(_ rhs: UInt64) -> UInt64 {
        let (prod, overflow) = multipliedReportingOverflow(by: rhs)
        return overflow ? UInt64.max : prod
    }
}

/// Zero-extraction virtual mounting for giant archives (>128 MB, up to multi-GB libraries).
/// Indexes ONLY the ZIP Central Directory in milliseconds (`meine-zip://entry?...`), then materializes individual entries on demand.
enum LazyZIPArchiveEngine {
    static let scheme = "meine-zip"
    static let thresholdBytes: Int64 = 128 * 1024 * 1024

    static func isLazyZIPURL(_ urlString: String?) -> Bool {
        guard let urlString else { return false }
        return urlString.lowercased().hasPrefix("\(scheme)://")
    }

    static func buildURL(archivePath: String, entryName: String) -> String {
        var comps = URLComponents()
        comps.scheme = scheme
        comps.host = "entry"
        comps.queryItems = [
            URLQueryItem(name: "archive", value: archivePath),
            URLQueryItem(name: "entry", value: entryName)
        ]
        return comps.string ?? "\(scheme)://entry"
    }

    static func parseURL(_ urlString: String) -> (archiveURL: URL, entryName: String)? {
        guard let comps = URLComponents(string: urlString),
              comps.scheme?.lowercased() == scheme,
              let items = comps.queryItems,
              let archive = items.first(where: { $0.name == "archive" })?.value,
              let entry = items.first(where: { $0.name == "entry" })?.value,
              !archive.isEmpty,
              !entry.isEmpty else {
            return nil
        }
        let parts = entry.split(separator: "/")
        guard !parts.contains("..") else { return nil }
        let rawURL = URL(fileURLWithPath: archive)
        let resolvedURL: URL = {
            if FileManager.default.fileExists(atPath: rawURL.path) {
                return rawURL
            }
            if let range = archive.range(of: "/Documents/"),
               let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first {
                let rel = String(archive[range.upperBound...])
                let candidate = docs.appendingPathComponent(rel)
                if FileManager.default.fileExists(atPath: candidate.path) {
                    return candidate
                }
            }
            return rawURL
        }()
        return (resolvedURL, entry)
    }

    static func mountSource(
        at zipURL: URL,
        customSourceID: SourceID? = nil,
        displayName: String? = nil
    ) throws -> SourceManifest {
        let accessed = zipURL.startAccessingSecurityScopedResource()
        defer { if accessed { zipURL.stopAccessingSecurityScopedResource() } }

        let allEntries = try ZIPStreamArchive.indexEntries(at: zipURL)
        let valid = allEntries.filter { !$0.isDirectory && !$0.isSystemJunk && !$0.isSymlink && !$0.isEncrypted }

        let archivePath = zipURL.path
        let rootBaseName = displayName?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? displayName!.trimmingCharacters(in: .whitespacesAndNewlines)
            : zipURL.deletingPathExtension().lastPathComponent

        var items: [CatalogItem] = []
        items.reserveCapacity(min(20_000, max(16, valid.count)))
        var imageBuckets: [String: [ZIPEntry]] = [:]

        for entry in valid {
            let fileName = (entry.name as NSString).lastPathComponent
            let ext = (fileName as NSString).pathExtension.lowercased()
            let stem = (fileName as NSString).deletingPathExtension
            let parentDir = (entry.name as NSString).deletingLastPathComponent
            let parentName = (parentDir as NSString).lastPathComponent
            let parsed = LocalFolderScanner.parseFilename(fileName)
            let vURL = buildURL(archivePath: archivePath, entryName: entry.name)
            let idHash = String(StableHash.sha256Hex(of: "\(archivePath)::\(entry.name)").prefix(12))

            if LocalFolderScanner.imageExts.contains(ext) {
                let lower = stem.lowercased()
                if lower != "poster" && lower != "cover" && lower != "folder" && lower != "artwork" {
                    imageBuckets[parentDir, default: []].append(entry)
                }
                continue
            }

            if LocalFolderScanner.videoExts.contains(ext) {
                let series = (parsed.season != nil || parsed.episode != nil) && !parentName.isEmpty ? parentName : nil
                let sub = parsed.year.map { "\($0) · ZIP trực tiếp" }
                    ?? (parsed.season.map { "Mùa \($0) · Tập \(parsed.episode ?? 1)" } ?? "Video ZIP · Stream nhanh")
                items.append(CatalogItem(
                    id: "lazy-vid-\(idHash)",
                    title: parsed.title,
                    subtitle: sub,
                    kind: .cinema,
                    symbol: "film",
                    streamURL: vURL,
                    badge: ext.uppercased(),
                    tags: ["LazyZIP"],
                    seriesID: series,
                    episode: parsed.episode
                ))
                continue
            }

            if LocalFolderScanner.audioExts.contains(ext) {
                let split = MediaFolderGrouper.splitArtistAndTitle(parsed.title)
                let album = parentName.isEmpty ? nil : parentName
                items.append(CatalogItem(
                    id: "lazy-aud-\(idHash)",
                    title: split.title,
                    subtitle: split.artist ?? album ?? "Nhạc ZIP",
                    kind: .music,
                    symbol: "music.note",
                    streamURL: vURL,
                    badge: ext.uppercased(),
                    tags: [MediaKind.music.accessibilityName, "LazyZIP"],
                    artist: split.artist,
                    album: album,
                    seriesID: "lazy-album-\(String(StableHash.sha256Hex(of: parentDir).prefix(10)))"
                ))
                continue
            }

            if LocalFolderScanner.comicArchiveExts.contains(ext) && ext != "zip" {
                items.append(CatalogItem(
                    id: "lazy-com-\(idHash)",
                    title: parsed.title,
                    subtitle: "Truyện \(ext.uppercased()) · ZIP trực tiếp",
                    kind: .manga,
                    symbol: "book.pages",
                    streamURL: vURL,
                    badge: ext.uppercased(),
                    tags: ["LazyZIP"],
                    seriesID: parentName.isEmpty ? nil : parentName
                ))
                continue
            }

            if fileName.lowercased().hasSuffix(".fb2.zip") || LocalFolderScanner.novelExts.contains(ext) {
                let isFB2Zip = fileName.lowercased().hasSuffix(".fb2.zip")
                let badgeLabel = isFB2Zip ? "FB2" : ext.uppercased()
                let titleText = isFB2Zip ? String(fileName.dropLast(".fb2.zip".count)) : parsed.title
                items.append(CatalogItem(
                    id: "lazy-nov-\(idHash)",
                    title: titleText.isEmpty ? parsed.title : titleText,
                    subtitle: "Sách \(badgeLabel) · ZIP trực tiếp",
                    kind: .novel,
                    symbol: "text.book.closed",
                    streamURL: vURL,
                    badge: badgeLabel,
                    tags: ["LazyZIP"]
                ))
                continue
            }
        }

        for (dir, entriesInDir) in imageBuckets where !entriesInDir.isEmpty {
            let sorted = entriesInDir.sorted {
                ($0.name as NSString).lastPathComponent.localizedStandardCompare(($1.name as NSString).lastPathComponent) == .orderedAscending
            }
            let folderTitle = (dir as NSString).lastPathComponent
            let title = folderTitle.isEmpty ? rootBaseName : folderTitle
            let dirHash = String(StableHash.sha256Hex(of: "\(archivePath)::\(dir)").prefix(12))
            let pages = sorted.map { buildURL(archivePath: archivePath, entryName: $0.name) }
            items.append(CatalogItem(
                id: "lazy-img-\(dirHash)",
                title: title,
                subtitle: "\(sorted.count) trang · ZIP trực tiếp",
                kind: .manga,
                symbol: "book.pages",
                badge: "\(sorted.count)p",
                tags: ["LazyZIP"],
                pageURLs: pages
            ))
        }

        items.sort { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        let sid = customSourceID ?? SourceID(rawValue: "local.lazyzip.\(StableHash.sha256Hex(of: zipURL.standardizedFileURL.path.lowercased()).prefix(12))")
        return SourceManifest(
            id: sid,
            name: rootBaseName.isEmpty ? "Kho ZIP lớn" : rootBaseName,
            version: "lazyzip-5.7",
            updateURL: nil,
            passwordProtected: false,
            upstreams: [UpstreamDescriptor(
                id: "lazy-zip",
                kind: .local,
                config: .object(["path": .string(archivePath), "lazyZIP": .bool(true)]),
                name: rootBaseName
            )],
            mirrors: [],
            home: nil,
            catalog: items
        )
    }

    private static let cacheDirectory: URL = {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let dir = caches.appendingPathComponent("MeineLazyZIP", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()

    static func registerExternalBookmark(_ data: Data, forArchivePath path: String) {
        LazyZIPBookmarkRegistry.shared.set(data, forPath: path)
    }

    static func resolveEntryIfNeeded(urlString: String) async throws -> URL? {
        guard isLazyZIPURL(urlString) else { return nil }
        guard let (archiveURL, entryName) = parseURL(urlString) else {
            throw MeineError.invalidSource
        }
        let ext = (entryName as NSString).pathExtension
        let safeExt: String
        if entryName.lowercased().hasSuffix(".fb2.zip") {
            safeExt = "fb2.zip"
        } else {
            let cleaned = ext.replacingOccurrences(of: #"[^A-Za-z0-9]"#, with: "", options: .regularExpression)
            safeExt = cleaned.isEmpty ? "bin" : cleaned
        }
        let hash = String(StableHash.sha256Hex(of: "\(archiveURL.path)::\(entryName)").prefix(24))
        let destURL = cacheDirectory.appendingPathComponent("\(hash).\(safeExt)")

        return try await LazyZIPCacheCoordinator.shared.resolve(
            archiveURL: archiveURL,
            entryName: entryName,
            cacheDirectory: cacheDirectory,
            destURL: destURL
        )
    }
}

private final class LazyZIPBookmarkRegistry: @unchecked Sendable {
    static let shared = LazyZIPBookmarkRegistry()
    private let lock = NSLock()
    private var bookmarks: [String: Data] = [:]

    func set(_ data: Data, forPath path: String) {
        guard !data.isEmpty else { return }
        lock.lock()
        bookmarks[path] = data
        bookmarks[(path as NSString).standardizingPath] = data
        lock.unlock()
    }

    func get(forPath path: String) -> Data? {
        lock.lock()
        defer { lock.unlock() }
        return bookmarks[path] ?? bookmarks[(path as NSString).standardizingPath]
    }
}

private actor LazyZIPCacheCoordinator {
    static let shared = LazyZIPCacheCoordinator()

    private var directoryCache: [String: [ZIPEntry]] = [:]
    private var directoryOrder: [String] = []
    private var inFlight: [String: Task<URL, Error>] = [:]

    func resolve(
        archiveURL: URL,
        entryName: String,
        cacheDirectory: URL,
        destURL: URL
    ) async throws -> URL {
        let fm = FileManager.default
        if fm.fileExists(atPath: destURL.path),
           let sz = (try? destURL.resourceValues(forKeys: [.fileSizeKey]).fileSize), sz > 0 {
            return destURL
        }

        let key = destURL.path
        if let existing = inFlight[key] {
            return try await existing.value
        }

        let vals = try? archiveURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        let dirKey = "\(archiveURL.path)|\(vals?.fileSize ?? 0)|\(Int64(vals?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
        let cachedEntries = directoryCache[dirKey]

        let task = Task<URL, Error> {
            let result = try await Task.detached(priority: .userInitiated) { () -> (url: URL, entries: [ZIPEntry], newDirKey: String?) in
                var targetURL = archiveURL
                var accessed = targetURL.startAccessingSecurityScopedResource()
                var stale = false
                if !accessed && !FileManager.default.isReadableFile(atPath: targetURL.path),
                   let bm = LazyZIPBookmarkRegistry.shared.get(forPath: targetURL.path),
                   let resolved = try? URL(resolvingBookmarkData: bm, options: [], relativeTo: nil, bookmarkDataIsStale: &stale) {
                    targetURL = resolved
                    accessed = resolved.startAccessingSecurityScopedResource()
                }
                defer {
                    if accessed { targetURL.stopAccessingSecurityScopedResource() }
                }

                let vals2 = try? targetURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
                let key2 = "\(targetURL.path)|\(vals2?.fileSize ?? 0)|\(Int64(vals2?.contentModificationDate?.timeIntervalSince1970 ?? 0))"
                let entries: [ZIPEntry]
                let newKey: String?
                if let cachedEntries {
                    entries = cachedEntries
                    newKey = nil
                } else {
                    entries = try ZIPStreamArchive.indexEntries(at: targetURL)
                    newKey = key2
                }
                guard let targetEntry = entries.first(where: { $0.name == entryName }) else {
                    throw MeineError.invalidSource
                }
                let data = try ZIPStreamArchive.readEntry(targetEntry, from: targetURL)
                try data.write(to: destURL, options: .atomic)
                return (destURL, entries, newKey)
            }.value

            if let newKey = result.newDirKey {
                self.storeDirectory(result.entries, forKey: newKey)
            }
            Self.trimCacheDirectory(cacheDirectory, maxBytes: 512 * 1024 * 1024)
            return result.url
        }

        inFlight[key] = task
        defer { inFlight.removeValue(forKey: key) }
        return try await task.value
    }

    private func storeDirectory(_ entries: [ZIPEntry], forKey key: String) {
        if directoryCache[key] == nil {
            directoryOrder.append(key)
        }
        directoryCache[key] = entries
        while directoryOrder.count > 8 {
            let oldest = directoryOrder.removeFirst()
            directoryCache.removeValue(forKey: oldest)
        }
    }

    private static func trimCacheDirectory(_ cacheDirectory: URL, maxBytes: Int) {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: cacheDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey],
            options: [.skipsHiddenFiles]
        ) else { return }
        var total = 0
        var records: [(url: URL, size: Int, date: Date)] = []
        for u in urls {
            let v = try? u.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let sz = v?.fileSize ?? 0
            total += sz
            records.append((u, sz, v?.contentModificationDate ?? .distantPast))
        }
        guard total > maxBytes else { return }
        for item in records.sorted(by: { $0.date < $1.date }) {
            guard total > maxBytes else { break }
            try? fm.removeItem(at: item.url)
            total -= item.size
        }
    }
}



