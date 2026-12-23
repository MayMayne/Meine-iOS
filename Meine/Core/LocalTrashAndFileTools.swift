import Compression
import CryptoKit
import Foundation
import Combine
import SwiftUI
import UIKit
import UniformTypeIdentifiers

// MARK: - 30-Day Local Trash Models & Manager

struct TrashEntry: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: UUID
    var originalPath: String
    var displayName: String
    var sizeBytes: Int64
    var isDirectory: Bool
    var deletedAt: Date
    var expiresAt: Date

    init(
        id: UUID = UUID(),
        originalPath: String,
        displayName: String,
        sizeBytes: Int64,
        isDirectory: Bool,
        deletedAt: Date = Date(),
        expiresAt: Date? = nil
    ) {
        self.id = id
        self.originalPath = originalPath
        self.displayName = displayName
        self.sizeBytes = max(0, sizeBytes)
        self.isDirectory = isDirectory
        self.deletedAt = deletedAt
        self.expiresAt = expiresAt ?? deletedAt.addingTimeInterval(TimeInterval(LocalTrashManager.retentionDays) * 86_400)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        originalPath = try c.decodeIfPresent(String.self, forKey: .originalPath) ?? ""
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? "Tệp không tên"
        sizeBytes = max(0, try c.decodeIfPresent(Int64.self, forKey: .sizeBytes) ?? 0)
        isDirectory = try c.decodeIfPresent(Bool.self, forKey: .isDirectory) ?? false
        let del = try c.decodeIfPresent(Date.self, forKey: .deletedAt) ?? Date()
        deletedAt = del
        expiresAt = try c.decodeIfPresent(Date.self, forKey: .expiresAt)
            ?? del.addingTimeInterval(TimeInterval(LocalTrashManager.retentionDays) * 86_400)
    }

    var remainingDays: Int {
        let remaining = expiresAt.timeIntervalSinceNow
        guard remaining > 0 else { return 0 }
        return max(1, Int(ceil(remaining / 86_400)))
    }

    var isExpired: Bool {
        Date() >= expiresAt
    }

    var formattedSize: String {
        OfflineDownloadManager.formatBytes(sizeBytes)
    }

    var originalParentDisplay: String {
        let parent = (originalPath as NSString).deletingLastPathComponent
        if let range = parent.range(of: "/Documents") {
            let suffix = String(parent[range.lowerBound...])
            return suffix.hasPrefix("/") ? String(suffix.dropFirst()) : suffix
        }
        if let range = parent.range(of: "/Meine/") {
            return String(parent[range.upperBound...])
        }
        return (parent as NSString).lastPathComponent
    }
}

enum LocalTrashError: LocalizedError {
    case itemNotFound(String)
    case cannotTrashTrashRoot
    case payloadMissing
    case invalidDestination(String)
    case transferFailed(String)

    var errorDescription: String? {
        switch self {
        case .itemNotFound(let name):
            return "Không tìm thấy mục \"\(name)\" trên thiết bị."
        case .cannotTrashTrashRoot:
            return "Không thể chuyển thư mục Thùng rác vào chính nó."
        case .payloadMissing:
            return "Dữ liệu trong Thùng rác không còn tồn tại để khôi phục."
        case .invalidDestination(let msg):
            return "Đường dẫn khôi phục không hợp lệ: \(msg)"
        case .transferFailed(let msg):
            return "Không thể di chuyển tệp: \(msg)"
        }
    }
}

@MainActor
final class LocalTrashManager: ObservableObject {
    static let shared = LocalTrashManager()
    nonisolated static let retentionDays: Int = 30

    @Published private(set) var entries: [TrashEntry] = []

    private let trashRootURL: URL
    private let itemsRootURL: URL
    private let manifestURL: URL

    var totalTrashBytes: Int64 {
        entries.reduce(0) { $0 + max(0, $1.sizeBytes) }
    }

    var itemCount: Int {
        entries.count
    }

    var formattedTotalSize: String {
        OfflineDownloadManager.formatBytes(totalTrashBytes)
    }

    init(baseDirectory: URL? = nil) {
        let root: URL
        if let baseDirectory {
            root = baseDirectory
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            root = appSupport.appendingPathComponent("Meine/Trash", isDirectory: true)
        }
        self.trashRootURL = root
        self.itemsRootURL = root.appendingPathComponent("items", isDirectory: true)
        self.manifestURL = root.appendingPathComponent("manifest.json", isDirectory: false)

        ensureDirectories()
        loadManifest()
        purgeExpiredItems()
    }

    func reload() {
        ensureDirectories()
        loadManifest()
        purgeExpiredItems()
    }

    /// Moves a local file or folder safely into the 30-day Trash bin (`Application Support/Meine/Trash/items/<uuid>/`).
    /// Falls back to copy + remove when moving across different volumes.
    @discardableResult
    func moveToTrash(at url: URL) throws -> TrashEntry {
        ensureDirectories()
        let fm = FileManager.default
        let standardized = url.standardizedFileURL
        guard fm.fileExists(atPath: standardized.path) else {
            throw LocalTrashError.itemNotFound(standardized.lastPathComponent)
        }

        let trashCanonical = trashRootURL.standardizedFileURL.resolvingSymlinksInPath().path
        let sourceCanonical = standardized.resolvingSymlinksInPath().path
        if sourceCanonical == trashCanonical || sourceCanonical.hasPrefix(trashCanonical + "/") || trashCanonical.hasPrefix(sourceCanonical + "/") {
            throw LocalTrashError.cannotTrashTrashRoot
        }

        var isDirObj: ObjCBool = false
        fm.fileExists(atPath: standardized.path, isDirectory: &isDirObj)
        let isDir = isDirObj.boolValue
        let sizeBytes = Self.computeItemSize(at: standardized)
        let displayName = standardized.lastPathComponent.isEmpty ? "Tệp" : standardized.lastPathComponent

        let entryID = UUID()
        let itemContainer = itemsRootURL.appendingPathComponent(entryID.uuidString, isDirectory: true)
        try fm.createDirectory(at: itemContainer, withIntermediateDirectories: true)

        let storedURL = itemContainer.appendingPathComponent(displayName, isDirectory: isDir)
        do {
            try Self.safeMoveItem(from: standardized, to: storedURL)
        } catch {
            try? fm.removeItem(at: itemContainer)
            throw LocalTrashError.transferFailed(error.localizedDescription)
        }

        let now = Date()
        let entry = TrashEntry(
            id: entryID,
            originalPath: standardized.path,
            displayName: displayName,
            sizeBytes: sizeBytes,
            isDirectory: isDir,
            deletedAt: now,
            expiresAt: now.addingTimeInterval(TimeInterval(Self.retentionDays) * 86_400)
        )
        entries.insert(entry, at: 0)
        saveManifest()
        return entry
    }

    /// Restores a trashed file or folder back to its original path, recreating parent directories if needed
    /// and appending ` (Khôi phục)` to prevent overwriting an existing item.
    @discardableResult
    func restore(_ entry: TrashEntry) throws -> URL {
        let fm = FileManager.default
        let itemContainer = itemsRootURL.appendingPathComponent(entry.id.uuidString, isDirectory: true)
        let primaryStored = itemContainer.appendingPathComponent(entry.displayName, isDirectory: entry.isDirectory)

        let storedURL: URL
        if fm.fileExists(atPath: primaryStored.path) {
            storedURL = primaryStored
        } else if let fallback = (try? fm.contentsOfDirectory(at: itemContainer, includingPropertiesForKeys: nil))?.first {
            storedURL = fallback
        } else {
            entries.removeAll { $0.id == entry.id }
            try? fm.removeItem(at: itemContainer)
            saveManifest()
            throw LocalTrashError.payloadMissing
        }

        let desiredURL: URL
        if !entry.originalPath.isEmpty {
            desiredURL = URL(fileURLWithPath: entry.originalPath, isDirectory: entry.isDirectory)
        } else {
            let docs = fm.urls(for: .documentDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
            desiredURL = docs.appendingPathComponent(entry.displayName, isDirectory: entry.isDirectory)
        }

        let parentDir = desiredURL.deletingLastPathComponent()
        guard !parentDir.path.isEmpty else {
            throw LocalTrashError.invalidDestination(entry.originalPath)
        }
        try fm.createDirectory(at: parentDir, withIntermediateDirectories: true)

        let finalDestination = Self.uniqueRestoreURL(for: desiredURL, isDirectory: entry.isDirectory)
        do {
            try Self.safeMoveItem(from: storedURL, to: finalDestination)
        } catch {
            throw LocalTrashError.transferFailed(error.localizedDescription)
        }

        try? fm.removeItem(at: itemContainer)
        entries.removeAll { $0.id == entry.id }
        saveManifest()
        return finalDestination
    }

    func deletePermanently(_ entry: TrashEntry) {
        let itemContainer = itemsRootURL.appendingPathComponent(entry.id.uuidString, isDirectory: true)
        try? FileManager.default.removeItem(at: itemContainer)
        entries.removeAll { $0.id == entry.id }
        saveManifest()
    }

    func emptyTrash() {
        let fm = FileManager.default
        if let children = try? fm.contentsOfDirectory(at: itemsRootURL, includingPropertiesForKeys: nil) {
            for child in children {
                try? fm.removeItem(at: child)
            }
        }
        entries.removeAll()
        saveManifest()
    }

    /// Removes any trashed items whose 30-day retention window has expired, plus orphaned storage folders.
    func purgeExpiredItems() {
        let fm = FileManager.default
        let now = Date()
        var kept: [TrashEntry] = []
        var changed = false

        for entry in entries {
            let container = itemsRootURL.appendingPathComponent(entry.id.uuidString, isDirectory: true)
            if now >= entry.expiresAt || !fm.fileExists(atPath: container.path) {
                try? fm.removeItem(at: container)
                changed = true
            } else {
                kept.append(entry)
            }
        }

        // Sweep orphan folders inside `items/` not referenced by manifest.json
        let validIDs = Set(kept.map { $0.id.uuidString })
        if let folders = try? fm.contentsOfDirectory(at: itemsRootURL, includingPropertiesForKeys: nil) {
            for folder in folders where !validIDs.contains(folder.lastPathComponent) {
                try? fm.removeItem(at: folder)
            }
        }

        if changed {
            entries = kept
            saveManifest()
        }
    }

    // MARK: - Persistence & Filesystem Helpers

    private func ensureDirectories() {
        let fm = FileManager.default
        try? fm.createDirectory(at: itemsRootURL, withIntermediateDirectories: true)
        var mutableRoot = trashRootURL
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutableRoot.setResourceValues(values)
    }

    private func loadManifest() {
        guard let data = try? Data(contentsOf: manifestURL) else {
            entries = []
            return
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let decoded = try? decoder.decode([TrashEntry].self, from: data) {
            entries = decoded.sorted { $0.deletedAt > $1.deletedAt }
            return
        }
        // Fallback for default Date strategy if written earlier
        if let fallback = try? JSONDecoder().decode([TrashEntry].self, from: data) {
            entries = fallback.sorted { $0.deletedAt > $1.deletedAt }
        } else {
            entries = []
        }
    }

    private func saveManifest() {
        ensureDirectories()
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        if let data = try? encoder.encode(entries) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private nonisolated static func safeMoveItem(from source: URL, to destination: URL) throws {
        let fm = FileManager.default
        do {
            try fm.moveItem(at: source, to: destination)
        } catch {
            // Cross-volume or EXDEV fallback: copy first, verify, then delete source
            if fm.fileExists(atPath: destination.path) {
                try? fm.removeItem(at: destination)
            }
            do {
                try fm.copyItem(at: source, to: destination)
                try fm.removeItem(at: source)
            } catch {
                try? fm.removeItem(at: destination)
                throw error
            }
        }
    }

    private nonisolated static func uniqueRestoreURL(for desired: URL, isDirectory: Bool) -> URL {
        let fm = FileManager.default
        if !fm.fileExists(atPath: desired.path) {
            return desired
        }
        let parent = desired.deletingLastPathComponent()
        let ext = isDirectory ? "" : desired.pathExtension
        let stem = isDirectory ? desired.lastPathComponent : desired.deletingPathExtension().lastPathComponent

        let firstName = ext.isEmpty ? "\(stem) (Khôi phục)" : "\(stem) (Khôi phục).\(ext)"
        let firstCandidate = parent.appendingPathComponent(firstName, isDirectory: isDirectory)
        if !fm.fileExists(atPath: firstCandidate.path) {
            return firstCandidate
        }

        for idx in 2...999 {
            let name = ext.isEmpty ? "\(stem) (Khôi phục \(idx))" : "\(stem) (Khôi phục \(idx)).\(ext)"
            let candidate = parent.appendingPathComponent(name, isDirectory: isDirectory)
            if !fm.fileExists(atPath: candidate.path) {
                return candidate
            }
        }
        let unique = ext.isEmpty
            ? "\(stem) (Khôi phục \(UUID().uuidString.prefix(6)))"
            : "\(stem) (Khôi phục \(UUID().uuidString.prefix(6))).\(ext)"
        return parent.appendingPathComponent(unique, isDirectory: isDirectory)
    }

    nonisolated static func computeItemSize(at url: URL) -> Int64 {
        let fm = FileManager.default
        var isDirObj: ObjCBool = false
        guard fm.fileExists(atPath: url.path, isDirectory: &isDirObj) else { return 0 }
        if !isDirObj.boolValue {
            let values = try? url.resourceValues(forKeys: [.fileSizeKey])
            if let size = values?.fileSize {
                return Int64(size)
            }
            let attrs = try? fm.attributesOfItem(atPath: url.path)
            return (attrs?[.size] as? NSNumber)?.int64Value ?? 0
        }

        var total: Int64 = 0
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey],
            options: []
        ) else {
            return 0
        }
        for case let fileURL as URL in enumerator {
            guard let vals = try? fileURL.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey, .isSymbolicLinkKey]),
                  vals.isSymbolicLink != true,
                  vals.isRegularFile == true else {
                continue
            }
            total += Int64(vals.fileSize ?? 0)
        }
        return total
    }
}

// MARK: - Streaming 256 KB Multi-Hash Checksum Engine (MD5 / SHA-1 / SHA-256 / SHA-512 / CRC32)

struct FileChecksumResult: Equatable, Hashable, Sendable {
    var fileName: String
    var fileSizeBytes: Int64
    var md5: String
    var sha1: String
    var sha256: String
    var sha512: String
    var crc32: String
    var elapsedSeconds: Double

    /// Compares a user-supplied expected hash string against all 5 computed digests.
    /// Returns the matched algorithm label (`"MD5"`, `"SHA-1"`, `"SHA-256"`, `"SHA-512"`, `"CRC32"`) or `nil`.
    func matchingAlgorithm(for expectedRaw: String) -> String? {
        var normalized = expectedRaw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
            .replacingOccurrences(of: " ", with: "")
            .replacingOccurrences(of: "-", with: "")
        guard !normalized.isEmpty else { return nil }
        if normalized.hasPrefix("0x") {
            normalized = String(normalized.dropFirst(2))
        }
        if normalized == md5 { return "MD5" }
        if normalized == sha1 { return "SHA-1" }
        if normalized == sha256 { return "SHA-256" }
        if normalized == sha512 { return "SHA-512" }
        if normalized == crc32 { return "CRC32" }
        return nil
    }
}

enum FileChecksumError: LocalizedError {
    case unreadableFile
    case isDirectory
    case cancelled

    var errorDescription: String? {
        switch self {
        case .unreadableFile: return "Không thể mở tệp để tính mã băm."
        case .isDirectory: return "Không thể tính mã băm trực tiếp cho thư mục."
        case .cancelled: return "Đã huỷ tính mã kiểm tra."
        }
    }
}

enum FileChecksumCalculator {
    static let chunkSize: Int = 256 * 1024

    /// Precomputed IEEE 802.3 CRC-32 lookup table (`0xEDB88320` reflected polynomial).
    private static let crc32Table: [UInt32] = {
        (0..<256).map { index -> UInt32 in
            var c = UInt32(index)
            for _ in 0..<8 {
                c = (c & 1) != 0 ? (0xEDB8_8320 ^ (c >> 1)) : (c >> 1)
            }
            return c
        }
    }()

    static func updateCRC32(_ crc: UInt32, with data: Data) -> UInt32 {
        var value = crc
        let table = crc32Table
        data.withUnsafeBytes { raw in
            for byte in raw {
                let idx = Int((value ^ UInt32(byte)) & 0xFF)
                value = table[idx] ^ (value >> 8)
            }
        }
        return value
    }

    /// Streams any file in constant 256 KB chunks to compute MD5, SHA-1, SHA-256, SHA-512, and IEEE CRC32 in one pass.
    static func compute(
        fileURL: URL,
        onProgress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> FileChecksumResult {
        try await Task.detached(priority: .userInitiated) {
            var isDir: ObjCBool = false
            guard FileManager.default.fileExists(atPath: fileURL.path, isDirectory: &isDir) else {
                throw FileChecksumError.unreadableFile
            }
            guard !isDir.boolValue else {
                throw FileChecksumError.isDirectory
            }

            let handle: FileHandle
            do {
                handle = try FileHandle(forReadingFrom: fileURL)
            } catch {
                throw FileChecksumError.unreadableFile
            }
            defer { try? handle.close() }

            let attrs = try? FileManager.default.attributesOfItem(atPath: fileURL.path)
            let totalBytes = (attrs?[.size] as? NSNumber)?.int64Value ?? 0
            let started = Date()

            var md5Hasher = Insecure.MD5()
            var sha1Hasher = Insecure.SHA1()
            var sha256Hasher = SHA256()
            var sha512Hasher = SHA512()
            var crcState: UInt32 = 0xFFFF_FFFF

            var processedBytes: Int64 = 0
            var lastReportedProgress: Double = -1

            while true {
                if Task.isCancelled {
                    throw FileChecksumError.cancelled
                }
                let chunk: Data = try autoreleasepool {
                    try handle.read(upToCount: chunkSize) ?? Data()
                }
                if chunk.isEmpty { break }

                md5Hasher.update(data: chunk)
                sha1Hasher.update(data: chunk)
                sha256Hasher.update(data: chunk)
                sha512Hasher.update(data: chunk)
                crcState = updateCRC32(crcState, with: chunk)

                processedBytes += Int64(chunk.count)
                if let onProgress, totalBytes > 0 {
                    let frac = min(0.99, Double(processedBytes) / Double(totalBytes))
                    if frac - lastReportedProgress >= 0.02 {
                        lastReportedProgress = frac
                        onProgress(frac)
                    }
                }
            }

            let finalCRC = crcState ^ 0xFFFF_FFFF
            onProgress?(1.0)

            return FileChecksumResult(
                fileName: fileURL.lastPathComponent,
                fileSizeBytes: max(totalBytes, processedBytes),
                md5: hexString(md5Hasher.finalize()),
                sha1: hexString(sha1Hasher.finalize()),
                sha256: hexString(sha256Hasher.finalize()),
                sha512: hexString(sha512Hasher.finalize()),
                crc32: String(format: "%08x", finalCRC),
                elapsedSeconds: max(0.001, Date().timeIntervalSince(started))
            )
        }.value
    }

    private static func hexString<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Self-Contained Streaming Archive Toolkit (ZIP, Split-Volume .zip.001, USTAR TAR + External Hook)

enum LocalArchiveFormat: String, CaseIterable, Identifiable, Sendable {
    case zip
    case splitZip
    case tar

    var id: String { rawValue }

    var title: String {
        switch self {
        case .zip: return "Nén ZIP (.zip)"
        case .splitZip: return "Nén ZIP chia tập (.zip.001)"
        case .tar: return "Nén TAR (.tar)"
        }
    }

    var symbol: String {
        switch self {
        case .zip: return "doc.zipper"
        case .splitZip: return "square.stack.3d.down.right"
        case .tar: return "archivebox"
        }
    }
}

enum LocalArchiveError: LocalizedError {
    case emptyInput
    case invalidArchive(String)
    case unsupportedFormat(String)
    case writeFailed(String)
    case zipSlipDetected(String)
    case splitPartsMissing(String)

    var errorDescription: String? {
        switch self {
        case .emptyInput:
            return "Thư mục trống, không có tệp để nén."
        case .invalidArchive(let detail):
            return "Tệp nén không hợp lệ: \(detail)"
        case .unsupportedFormat(let ext):
            return "Định dạng .\(ext) cần mô-đun giải nén mở rộng (7z/RAR)."
        case .writeFailed(let msg):
            return "Lỗi ghi tệp nén: \(msg)"
        case .zipSlipDetected(let path):
            return "Phát hiện đường dẫn không an toàn trong tệp nén: \(path)"
        case .splitPartsMissing(let msg):
            return "Thiếu phần tệp chia nhỏ: \(msg)"
        }
    }
}

/// Optional archive extractor bridge that Wave 2 can wire to `ExtendedFormatsEngine` for `.7z`/`.rar`/encrypted archives.
typealias ExternalArchiveExtractHook = @Sendable (_ archiveURL: URL, _ destinationDir: URL, _ onProgress: @escaping @Sendable (Double, String) -> Void) async throws -> Int

enum LocalFileArchiveToolkit {
    private static let defaultExternalExtractHandler: ExternalArchiveExtractHook = { archiveURL, destinationDir, onProgress in
        let fileName = archiveURL.lastPathComponent
        if fileName.lowercased().hasSuffix(".001") {
            let extracted = try await ExtendedArchiveCreator.joinAndExtractSplitVolumes(
                firstVolumeURL: archiveURL,
                to: destinationDir
            ) { fraction in
                onProgress(fraction, fileName)
            }
            return extracted.count
        }
        let extracted = try await ExtendedComicArchiveEngine.extractArchive(
            at: archiveURL,
            to: destinationDir
        ) { fraction in
            onProgress(fraction, fileName)
        }
        return extracted.count
    }

    private static let hookLock = NSLock()
    private static var _externalExtractHandler: ExternalArchiveExtractHook? = defaultExternalExtractHandler

    static var externalExtractHandler: ExternalArchiveExtractHook? {
        get { hookLock.withLock { _externalExtractHandler } }
        set { hookLock.withLock { _externalExtractHandler = newValue } }
    }

    private static let streamChunkSize = 256 * 1024

    // MARK: - Streaming ZIP Creator (Constant ~512 KB RAM, Supports Files & Folders)

    static func createZIP(
        from sourceURL: URL,
        to destinationURL: URL,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let entries = try collectSourceFiles(from: sourceURL)
            guard !entries.isEmpty else { throw LocalArchiveError.emptyInput }

            let totalBytes = max(1, entries.reduce(Int64(0)) { $0 + $1.size })
            let fm = FileManager.default
            let parent = destinationURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)

            let tempURL = parent.appendingPathComponent(".meine-zip-\(UUID().uuidString).tmp")
            guard fm.createFile(atPath: tempURL.path, contents: nil) else {
                throw LocalArchiveError.writeFailed("Không thể tạo tệp tạm ZIP")
            }

            let outHandle = try FileHandle(forWritingTo: tempURL)
            var currentOffset: UInt64 = 0
            var processedTotal: Int64 = 0

            struct CDRecord {
                var nameData: Data
                var crc: UInt32
                var method: UInt16
                var compressedSize: UInt64
                var uncompressedSize: UInt64
                var localHeaderOffset: UInt64
                var modTime: UInt16
                var modDate: UInt16
            }
            var centralRecords: [CDRecord] = []
            centralRecords.reserveCapacity(entries.count)

            let alreadyCompressedExts: Set<String> = [
                "mp4", "mkv", "mov", "m4v", "webm", "avi", "mp3", "m4a", "aac", "ogg", "opus", "flac",
                "jpg", "jpeg", "png", "webp", "heic", "avif", "gif", "zip", "cbz", "gz", "7z", "rar", "xz", "bz2", "zst"
            ]

            do {
                for item in entries {
                    try Task.checkCancellation()
                    let nameData = Data(item.archivePath.utf8)
                    guard nameData.count <= Int(UInt16.max) else { continue }

                    let ext = item.url.pathExtension.lowercased()
                    let shouldDeflate = !item.isDirectory && item.size > 256 && !alreadyCompressedExts.contains(ext)
                    let method: UInt16 = shouldDeflate ? 8 : 0
                    let (dosTime, dosDate) = dosDateTime(from: item.modifiedAt ?? Date())
                    let localOffset = currentOffset

                    // Write placeholder local file header (30 bytes + name)
                    var localHeader = Data(capacity: 30 + nameData.count)
                    localHeader.appendLE32(0x0403_4B50)
                    localHeader.appendLE16(20)
                    localHeader.appendLE16(0x0800) // UTF-8
                    localHeader.appendLE16(method)
                    localHeader.appendLE16(dosTime)
                    localHeader.appendLE16(dosDate)
                    localHeader.appendLE32(0) // CRC placeholder
                    localHeader.appendLE32(0) // Comp size placeholder
                    localHeader.appendLE32(0) // Uncomp size placeholder
                    localHeader.appendLE16(UInt16(nameData.count))
                    localHeader.appendLE16(0) // Extra len
                    localHeader.append(nameData)

                    try outHandle.write(contentsOf: localHeader)
                    currentOffset += UInt64(localHeader.count)

                    var crcState: UInt32 = 0xFFFF_FFFF
                    var uncompSize: UInt64 = 0
                    var compSize: UInt64 = 0

                    if !item.isDirectory {
                        let inHandle = try FileHandle(forReadingFrom: item.url)
                        defer { try? inHandle.close() }

                        if shouldDeflate {
                            let (cSize, uSize, crc) = try streamDeflateToHandle(
                                from: inHandle,
                                to: outHandle,
                                onReadBytes: { readCount in
                                    processedTotal += Int64(readCount)
                                    let frac = min(0.96, Double(processedTotal) / Double(totalBytes))
                                    onProgress?(frac, item.url.lastPathComponent)
                                }
                            )
                            compSize = cSize
                            uncompSize = uSize
                            crcState = crc
                        } else {
                            while true {
                                try Task.checkCancellation()
                                let chunk: Data = try autoreleasepool {
                                    try inHandle.read(upToCount: streamChunkSize) ?? Data()
                                }
                                if chunk.isEmpty { break }
                                crcState = FileChecksumCalculator.updateCRC32(crcState, with: chunk)
                                try outHandle.write(contentsOf: chunk)
                                uncompSize += UInt64(chunk.count)
                                compSize += UInt64(chunk.count)
                                processedTotal += Int64(chunk.count)
                                let frac = min(0.96, Double(processedTotal) / Double(totalBytes))
                                onProgress?(frac, item.url.lastPathComponent)
                            }
                        }
                    }

                    let finalCRC = crcState ^ 0xFFFF_FFFF
                    currentOffset += compSize

                    // Seek back and patch CRC + sizes in local header
                    guard uncompSize <= UInt64(UInt32.max), compSize <= UInt64(UInt32.max), localOffset <= UInt64(UInt32.max) else {
                        throw LocalArchiveError.writeFailed("Tệp vượt quá giới hạn ZIP 4 GB tiêu chuẩn; hãy dùng định dạng TAR.")
                    }
                    var patch = Data(capacity: 12)
                    patch.appendLE32(finalCRC)
                    patch.appendLE32(UInt32(compSize))
                    patch.appendLE32(UInt32(uncompSize))
                    try outHandle.seek(toOffset: localOffset + 14)
                    try outHandle.write(contentsOf: patch)
                    try outHandle.seek(toOffset: currentOffset)

                    centralRecords.append(
                        CDRecord(
                            nameData: nameData,
                            crc: finalCRC,
                            method: method,
                            compressedSize: compSize,
                            uncompressedSize: uncompSize,
                            localHeaderOffset: localOffset,
                            modTime: dosTime,
                            modDate: dosDate
                        )
                    )
                }

                guard currentOffset <= UInt64(UInt32.max), centralRecords.count <= Int(UInt16.max) else {
                    throw LocalArchiveError.writeFailed("Số lượng tệp hoặc tổng dung lượng vượt giới hạn ZIP 32-bit.")
                }

                let cdOffset = UInt32(currentOffset)
                var cdSize: UInt64 = 0
                for rec in centralRecords {
                    var cd = Data(capacity: 46 + rec.nameData.count)
                    cd.appendLE32(0x0201_4B50)
                    cd.appendLE16(20)
                    cd.appendLE16(20)
                    cd.appendLE16(0x0800)
                    cd.appendLE16(rec.method)
                    cd.appendLE16(rec.modTime)
                    cd.appendLE16(rec.modDate)
                    cd.appendLE32(rec.crc)
                    cd.appendLE32(UInt32(rec.compressedSize))
                    cd.appendLE32(UInt32(rec.uncompressedSize))
                    cd.appendLE16(UInt16(rec.nameData.count))
                    cd.appendLE16(0)
                    cd.appendLE16(0)
                    cd.appendLE16(0)
                    cd.appendLE16(0)
                    cd.appendLE32(0)
                    cd.appendLE32(UInt32(rec.localHeaderOffset))
                    cd.append(rec.nameData)
                    try outHandle.write(contentsOf: cd)
                    cdSize += UInt64(cd.count)
                }

                var eocd = Data(capacity: 22)
                eocd.appendLE32(0x0605_4B50)
                eocd.appendLE16(0)
                eocd.appendLE16(0)
                eocd.appendLE16(UInt16(centralRecords.count))
                eocd.appendLE16(UInt16(centralRecords.count))
                eocd.appendLE32(UInt32(cdSize))
                eocd.appendLE32(cdOffset)
                eocd.appendLE16(0)
                try outHandle.write(contentsOf: eocd)
                try outHandle.close()

                if fm.fileExists(atPath: destinationURL.path) {
                    try? fm.removeItem(at: destinationURL)
                }
                try fm.moveItem(at: tempURL, to: destinationURL)
                onProgress?(1.0, destinationURL.lastPathComponent)
                return destinationURL
            } catch {
                try? outHandle.close()
                try? fm.removeItem(at: tempURL)
                throw error
            }
        }.value
    }

    // MARK: - Split-Volume `.zip.001` Creator

    static func createSplitVolumeZIP(
        from sourceURL: URL,
        in directoryURL: URL,
        baseName: String,
        volumeSizeBytes: Int64,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> [URL] {
        let clampedVolume = max(1 * 1024 * 1024, volumeSizeBytes)
        let tempZip = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-split-\(UUID().uuidString).zip")
        defer { try? FileManager.default.removeItem(at: tempZip) }

        _ = try await createZIP(from: sourceURL, to: tempZip) { frac, name in
            onProgress?(frac * 0.72, name)
        }

        return try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            let attrs = try fm.attributesOfItem(atPath: tempZip.path)
            let totalSize = max(Int64(1), (attrs[.size] as? NSNumber)?.int64Value ?? 1)
            let inHandle = try FileHandle(forReadingFrom: tempZip)
            defer { try? inHandle.close() }

            var createdParts: [URL] = []
            var partIndex = 1
            var copiedTotal: Int64 = 0

            while true {
                try Task.checkCancellation()
                var remainingInPart = clampedVolume
                let firstChunk: Data = try autoreleasepool {
                    try inHandle.read(upToCount: Int(min(Int64(streamChunkSize), remainingInPart))) ?? Data()
                }
                if firstChunk.isEmpty { break }

                let partName = String(format: "%@.zip.%03d", baseName, partIndex)
                let partURL = directoryURL.appendingPathComponent(partName, isDirectory: false)
                if fm.fileExists(atPath: partURL.path) {
                    try? fm.removeItem(at: partURL)
                }
                guard fm.createFile(atPath: partURL.path, contents: nil) else {
                    throw LocalArchiveError.writeFailed("Không thể tạo phần \(partName)")
                }
                let outHandle = try FileHandle(forWritingTo: partURL)
                defer { try? outHandle.close() }

                try outHandle.write(contentsOf: firstChunk)
                remainingInPart -= Int64(firstChunk.count)
                copiedTotal += Int64(firstChunk.count)

                while remainingInPart > 0 {
                    try Task.checkCancellation()
                    let chunk: Data = try autoreleasepool {
                        try inHandle.read(upToCount: Int(min(Int64(streamChunkSize), remainingInPart))) ?? Data()
                    }
                    if chunk.isEmpty { break }
                    try outHandle.write(contentsOf: chunk)
                    remainingInPart -= Int64(chunk.count)
                    copiedTotal += Int64(chunk.count)
                }

                createdParts.append(partURL)
                let frac = 0.72 + 0.28 * min(1.0, Double(copiedTotal) / Double(totalSize))
                onProgress?(frac, partName)
                partIndex += 1
            }

            return createdParts
        }.value
    }

    // MARK: - Streaming POSIX USTAR `.tar` Creator & Extractor

    static func createTAR(
        from sourceURL: URL,
        to destinationURL: URL,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> URL {
        try await Task.detached(priority: .userInitiated) {
            let entries = try collectSourceFiles(from: sourceURL)
            guard !entries.isEmpty else { throw LocalArchiveError.emptyInput }

            let totalBytes = max(1, entries.reduce(Int64(0)) { $0 + $1.size })
            let fm = FileManager.default
            let parent = destinationURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)

            let tempURL = parent.appendingPathComponent(".meine-tar-\(UUID().uuidString).tmp")
            guard fm.createFile(atPath: tempURL.path, contents: nil) else {
                throw LocalArchiveError.writeFailed("Không thể tạo tệp tạm TAR")
            }
            let outHandle = try FileHandle(forWritingTo: tempURL)
            var processedTotal: Int64 = 0

            do {
                for item in entries {
                    try Task.checkCancellation()
                    let header = makeUSTARHeader(
                        path: item.archivePath,
                        size: item.isDirectory ? 0 : UInt64(max(0, item.size)),
                        isDirectory: item.isDirectory,
                        mtime: item.modifiedAt ?? Date()
                    )
                    try outHandle.write(contentsOf: header)

                    if !item.isDirectory && item.size > 0 {
                        let inHandle = try FileHandle(forReadingFrom: item.url)
                        defer { try? inHandle.close() }
                        var writtenForFile: Int64 = 0
                        while true {
                            try Task.checkCancellation()
                            let chunk: Data = try autoreleasepool {
                                try inHandle.read(upToCount: streamChunkSize) ?? Data()
                            }
                            if chunk.isEmpty { break }
                            try outHandle.write(contentsOf: chunk)
                            writtenForFile += Int64(chunk.count)
                            processedTotal += Int64(chunk.count)
                            onProgress?(min(0.98, Double(processedTotal) / Double(totalBytes)), item.url.lastPathComponent)
                        }
                        let rem = Int(writtenForFile % 512)
                        if rem != 0 {
                            try outHandle.write(contentsOf: Data(count: 512 - rem))
                        }
                    }
                }
                // Two 512-byte zero blocks terminate a POSIX TAR archive
                try outHandle.write(contentsOf: Data(count: 1024))
                try outHandle.close()

                if fm.fileExists(atPath: destinationURL.path) {
                    try? fm.removeItem(at: destinationURL)
                }
                try fm.moveItem(at: tempURL, to: destinationURL)
                onProgress?(1.0, destinationURL.lastPathComponent)
                return destinationURL
            } catch {
                try? outHandle.close()
                try? fm.removeItem(at: tempURL)
                throw error
            }
        }.value
    }

    static func extractTAR(
        at tarURL: URL,
        to destinationDir: URL,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> Int {
        try await Task.detached(priority: .userInitiated) {
            let fm = FileManager.default
            try fm.createDirectory(at: destinationDir, withIntermediateDirectories: true)
            let canonicalDest = destinationDir.standardizedFileURL.resolvingSymlinksInPath()
            let canonicalPrefix = canonicalDest.path.hasSuffix("/") ? canonicalDest.path : canonicalDest.path + "/"

            let attrs = try fm.attributesOfItem(atPath: tarURL.path)
            let totalSize = max(UInt64(1), (attrs[.size] as? NSNumber)?.uint64Value ?? 1)
            let inHandle = try FileHandle(forReadingFrom: tarURL)
            defer { try? inHandle.close() }

            var extractedCount = 0
            var bytesRead: UInt64 = 0
            var nextLongName: String?

            while true {
                try Task.checkCancellation()
                guard let header = try inHandle.read(upToCount: 512), header.count == 512 else {
                    break
                }
                bytesRead += 512
                if header.allSatisfy({ $0 == 0 }) {
                    break
                }

                let namePart = readCString(header, offset: 0, maxLen: 100)
                let prefixPart = readCString(header, offset: 345, maxLen: 155)
                let rawSize = parseTAROctal(header, offset: 124, length: 12)
                let typeFlag = header[156]

                let combinedName: String
                if let longName = nextLongName {
                    combinedName = longName
                    nextLongName = nil
                } else if !prefixPart.isEmpty {
                    combinedName = "\(prefixPart)/\(namePart)"
                } else {
                    combinedName = namePart
                }

                // GNU LongLink ('L') stores full pathname in payload
                if typeFlag == UInt8(ascii: "L") {
                    let payload = try readExactTARPayload(handle: inHandle, size: rawSize)
                    bytesRead += padded512(rawSize)
                    nextLongName = String(data: payload, encoding: .utf8)?.trimmingCharacters(in: CharacterSet(charactersIn: "\0\r\n"))
                    continue
                }

                // Skip PAX extended headers ('x'/'g') cleanly
                if typeFlag == UInt8(ascii: "x") || typeFlag == UInt8(ascii: "g") {
                    try skipTARPayload(handle: inHandle, size: rawSize)
                    bytesRead += padded512(rawSize)
                    continue
                }

                let safeRel = try sanitizeArchiveRelativePath(combinedName)
                guard !safeRel.isEmpty else {
                    try skipTARPayload(handle: inHandle, size: rawSize)
                    bytesRead += padded512(rawSize)
                    continue
                }

                let targetURL = canonicalDest.appendingPathComponent(safeRel, isDirectory: typeFlag == UInt8(ascii: "5"))
                let resolved = targetURL.standardizedFileURL
                guard resolved.path.hasPrefix(canonicalPrefix) else {
                    throw LocalArchiveError.zipSlipDetected(combinedName)
                }

                if typeFlag == UInt8(ascii: "5") {
                    try fm.createDirectory(at: resolved, withIntermediateDirectories: true)
                    try skipTARPayload(handle: inHandle, size: rawSize)
                    bytesRead += padded512(rawSize)
                } else if typeFlag == 0 || typeFlag == UInt8(ascii: "0") {
                    try fm.createDirectory(at: resolved.deletingLastPathComponent(), withIntermediateDirectories: true)
                    if fm.fileExists(atPath: resolved.path) {
                        try? fm.removeItem(at: resolved)
                    }
                    guard fm.createFile(atPath: resolved.path, contents: nil) else {
                        throw LocalArchiveError.writeFailed("Không thể tạo \(resolved.lastPathComponent)")
                    }
                    let outHandle = try FileHandle(forWritingTo: resolved)
                    defer { try? outHandle.close() }

                    var remaining = rawSize
                    while remaining > 0 {
                        let toRead = Int(min(UInt64(streamChunkSize), remaining))
                        guard let chunk: Data = try autoreleasepool(invoking: { try inHandle.read(upToCount: toRead) }),
                              !chunk.isEmpty else {
                            break
                        }
                        try outHandle.write(contentsOf: chunk)
                        remaining -= UInt64(chunk.count)
                        bytesRead += UInt64(chunk.count)
                    }
                    let pad = Int((512 - (rawSize % 512)) % 512)
                    if pad > 0 {
                        _ = try inHandle.read(upToCount: pad)
                        bytesRead += UInt64(pad)
                    }
                    extractedCount += 1
                    onProgress?(min(0.99, Double(bytesRead) / Double(totalSize)), resolved.lastPathComponent)
                } else {
                    // Symlinks / device nodes skipped safely
                    try skipTARPayload(handle: inHandle, size: rawSize)
                    bytesRead += padded512(rawSize)
                }
            }

            onProgress?(1.0, destinationDir.lastPathComponent)
            return extractedCount
        }.value
    }

    // MARK: - Unified Archive Extraction (ZIP / CBZ / TAR / Split .001 / External Hook for 7z & RAR)

    static func isExtractableArchive(_ url: URL) -> Bool {
        let lower = url.lastPathComponent.lowercased()
        let ext = url.pathExtension.lowercased()
        if ["zip", "cbz", "tar", "cbt", "7z", "cb7", "rar", "cbr"].contains(ext) {
            return true
        }
        return lower.hasSuffix(".001")
    }

    static func extractAnyArchive(
        at archiveURL: URL,
        to destinationDir: URL,
        customHook: ExternalArchiveExtractHook? = nil,
        onProgress: (@Sendable (Double, String) -> Void)? = nil
    ) async throws -> Int {
        let ext = archiveURL.pathExtension.lowercased()
        let activeHook = customHook ?? externalExtractHandler

        // Split-volume `.001` (e.g. `Movie.zip.001` or `Backup.7z.001` or `Data.tar.001`)
        if ext == "001" {
            if customHook == nil, let activeHook {
                let progressBridge: @Sendable (Double, String) -> Void = { p, label in
                    onProgress?(p, label)
                }
                return try await activeHook(archiveURL, destinationDir, progressBridge)
            }
            return try await extractSplitVolumeArchive(
                firstPartURL: archiveURL,
                to: destinationDir,
                customHook: activeHook,
                onProgress: onProgress
            )
        }

        if ext == "zip" || ext == "cbz" {
            return try await Task.detached(priority: .userInitiated) {
                let result = try ZIPStreamArchive.extractArchive(at: archiveURL, to: destinationDir) { prog in
                    onProgress?(prog.fraction, prog.currentFileName)
                }
                return result.extractedFileCount
            }.value
        }

        if ext == "tar" || ext == "cbt" {
            if customHook == nil, let activeHook {
                let progressBridge: @Sendable (Double, String) -> Void = { p, label in
                    onProgress?(p, label)
                }
                return try await activeHook(archiveURL, destinationDir, progressBridge)
            }
            return try await extractTAR(at: archiveURL, to: destinationDir, onProgress: onProgress)
        }

        // Delegate `.7z`, `.cb7`, `.rar`, `.cbr`, etc. to registered extended archive engine hook
        if let activeHook {
            let progressBridge: @Sendable (Double, String) -> Void = { p, label in
                onProgress?(p, label)
            }
            return try await activeHook(archiveURL, destinationDir, progressBridge)
        }

        throw LocalArchiveError.unsupportedFormat(ext)
    }

    private static func extractSplitVolumeArchive(
        firstPartURL: URL,
        to destinationDir: URL,
        customHook: ExternalArchiveExtractHook?,
        onProgress: (@Sendable (Double, String) -> Void)?
    ) async throws -> Int {
        let dir = firstPartURL.deletingLastPathComponent()
        let fileName = firstPartURL.lastPathComponent
        guard fileName.lowercased().hasSuffix(".001") else {
            throw LocalArchiveError.splitPartsMissing("Cần chọn phần đầu tiên (.001).")
        }
        let stemWithoutNumber = String(fileName.dropLast(4)) // e.g. `Archive.zip`
        let fm = FileManager.default

        var partURLs: [URL] = []
        for idx in 1...999 {
            let candidate = dir.appendingPathComponent(String(format: "%@.%03d", stemWithoutNumber, idx))
            if fm.fileExists(atPath: candidate.path) {
                partURLs.append(candidate)
            } else {
                break
            }
        }
        guard !partURLs.isEmpty else {
            throw LocalArchiveError.splitPartsMissing("Không tìm thấy các phần tệp đi kèm.")
        }

        let innerExt = (stemWithoutNumber as NSString).pathExtension.lowercased()
        let tempExt = innerExt.isEmpty ? "zip" : innerExt
        let combinedTemp = fm.temporaryDirectory.appendingPathComponent("meine-join-\(UUID().uuidString).\(tempExt)")
        defer { try? fm.removeItem(at: combinedTemp) }

        try await Task.detached(priority: .userInitiated) {
            guard fm.createFile(atPath: combinedTemp.path, contents: nil) else {
                throw LocalArchiveError.writeFailed("Không thể tạo tệp ghép tạm.")
            }
            let outHandle = try FileHandle(forWritingTo: combinedTemp)
            defer { try? outHandle.close() }

            let totalParts = max(1, partURLs.count)
            for (idx, partURL) in partURLs.enumerated() {
                try Task.checkCancellation()
                let inHandle = try FileHandle(forReadingFrom: partURL)
                defer { try? inHandle.close() }
                while true {
                    let chunk: Data = try autoreleasepool {
                        try inHandle.read(upToCount: streamChunkSize) ?? Data()
                    }
                    if chunk.isEmpty { break }
                    try outHandle.write(contentsOf: chunk)
                }
                let frac = 0.45 * Double(idx + 1) / Double(totalParts)
                onProgress?(frac, "Ghép \(partURL.lastPathComponent)")
            }
        }.value

        return try await extractAnyArchive(
            at: combinedTemp,
            to: destinationDir,
            customHook: customHook
        ) { frac, name in
            onProgress?(0.45 + 0.55 * frac, name)
        }
    }

    // MARK: - Private Archive Helpers

    private struct SourceFileEntry {
        var url: URL
        var archivePath: String
        var isDirectory: Bool
        var size: Int64
        var modifiedAt: Date?
    }

    private static func collectSourceFiles(from sourceURL: URL) throws -> [SourceFileEntry] {
        let fm = FileManager.default
        var isDirObj: ObjCBool = false
        guard fm.fileExists(atPath: sourceURL.path, isDirectory: &isDirObj) else {
            throw LocalArchiveError.emptyInput
        }
        let rootName = sourceURL.lastPathComponent
        if !isDirObj.boolValue {
            let vals = try? sourceURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            return [
                SourceFileEntry(
                    url: sourceURL,
                    archivePath: rootName,
                    isDirectory: false,
                    size: Int64(vals?.fileSize ?? 0),
                    modifiedAt: vals?.contentModificationDate
                )
            ]
        }

        let canonicalRoot = sourceURL.standardizedFileURL.resolvingSymlinksInPath().path
        let prefix = canonicalRoot.hasSuffix("/") ? canonicalRoot : canonicalRoot + "/"
        var collected: [SourceFileEntry] = []

        if let enumerator = fm.enumerator(
            at: sourceURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey],
            options: []
        ) {
            for case let fileURL as URL in enumerator {
                guard let vals = try? fileURL.resourceValues(forKeys: [.isDirectoryKey, .isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey, .contentModificationDateKey]),
                      vals.isSymbolicLink != true else {
                    continue
                }
                let resolvedPath = fileURL.standardizedFileURL.resolvingSymlinksInPath().path
                guard resolvedPath.hasPrefix(prefix) else { continue }
                let rel = String(resolvedPath.dropFirst(prefix.count))
                guard !rel.isEmpty else { continue }

                if vals.isDirectory == true {
                    collected.append(
                        SourceFileEntry(
                            url: fileURL,
                            archivePath: "\(rootName)/\(rel)/",
                            isDirectory: true,
                            size: 0,
                            modifiedAt: vals.contentModificationDate
                        )
                    )
                } else if vals.isRegularFile == true {
                    collected.append(
                        SourceFileEntry(
                            url: fileURL,
                            archivePath: "\(rootName)/\(rel)",
                            isDirectory: false,
                            size: Int64(vals.fileSize ?? 0),
                            modifiedAt: vals.contentModificationDate
                        )
                    )
                }
            }
        }
        return collected
    }

    private static func streamDeflateToHandle(
        from inHandle: FileHandle,
        to outHandle: FileHandle,
        onReadBytes: (Int) -> Void
    ) throws -> (compressedSize: UInt64, uncompressedSize: UInt64, crcState: UInt32) {
        let streamPtr = UnsafeMutablePointer<compression_stream>.allocate(capacity: 1)
        defer { streamPtr.deallocate() }
        UnsafeMutableRawPointer(streamPtr).initializeMemory(
            as: UInt8.self,
            repeating: 0,
            count: MemoryLayout<compression_stream>.size
        )
        guard compression_stream_init(streamPtr, COMPRESSION_STREAM_ENCODE, COMPRESSION_ZLIB) != COMPRESSION_STATUS_ERROR else {
            throw LocalArchiveError.writeFailed("Không khởi tạo được bộ nén DEFLATE")
        }
        defer { compression_stream_destroy(streamPtr) }

        let srcBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        let dstBuf = UnsafeMutablePointer<UInt8>.allocate(capacity: streamChunkSize)
        defer {
            srcBuf.deallocate()
            dstBuf.deallocate()
        }

        var crcState: UInt32 = 0xFFFF_FFFF
        var totalIn: UInt64 = 0
        var totalOut: UInt64 = 0
        var reachedEOF = false
        var finished = false

        while !finished {
            try Task.checkCancellation()
            if streamPtr.pointee.src_size == 0 && !reachedEOF {
                let chunk: Data = try autoreleasepool {
                    try inHandle.read(upToCount: streamChunkSize) ?? Data()
                }
                if chunk.isEmpty {
                    reachedEOF = true
                } else {
                    crcState = FileChecksumCalculator.updateCRC32(crcState, with: chunk)
                    chunk.copyBytes(to: srcBuf, count: chunk.count)
                    streamPtr.pointee.src_ptr = UnsafePointer(srcBuf)
                    streamPtr.pointee.src_size = chunk.count
                    totalIn += UInt64(chunk.count)
                    onReadBytes(chunk.count)
                }
            }

            streamPtr.pointee.dst_ptr = dstBuf
            streamPtr.pointee.dst_size = streamChunkSize
            let flags: Int32 = reachedEOF ? Int32(COMPRESSION_STREAM_FINALIZE.rawValue) : 0
            let status = compression_stream_process(streamPtr, flags)
            let produced = streamChunkSize - streamPtr.pointee.dst_size
            if produced > 0 {
                let view = Data(bytesNoCopy: UnsafeMutableRawPointer(dstBuf), count: produced, deallocator: .none)
                try outHandle.write(contentsOf: view)
                totalOut += UInt64(produced)
            }
            switch status {
            case COMPRESSION_STATUS_END:
                finished = true
            case COMPRESSION_STATUS_OK:
                if produced == 0 && reachedEOF && streamPtr.pointee.src_size == 0 {
                    finished = true
                }
            default:
                throw LocalArchiveError.writeFailed("Nén DEFLATE thất bại")
            }
        }
        return (totalOut, totalIn, crcState)
    }

    private static func dosDateTime(from date: Date) -> (UInt16, UInt16) {
        let comps = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year = max(1980, min(2107, comps.year ?? 2025)) - 1980
        let month = max(1, min(12, comps.month ?? 1))
        let day = max(1, min(31, comps.day ?? 1))
        let hour = max(0, min(23, comps.hour ?? 0))
        let minute = max(0, min(59, comps.minute ?? 0))
        let second = max(0, min(59, comps.second ?? 0)) / 2
        let dosTime = UInt16((hour << 11) | (minute << 5) | second)
        let dosDate = UInt16((year << 9) | (month << 5) | day)
        return (dosTime, dosDate)
    }

    private static func makeUSTARHeader(path: String, size: UInt64, isDirectory: Bool, mtime: Date) -> Data {
        var block = Data(count: 512)
        var cleanPath = path.replacingOccurrences(of: "\\", with: "/")
        if isDirectory && !cleanPath.hasSuffix("/") { cleanPath += "/" }

        // Split long path into USTAR prefix (155B) + name (100B) if needed
        let pathBytes = Array(cleanPath.utf8)
        if pathBytes.count <= 100 {
            writeBytes(pathBytes, into: &block, offset: 0, maxLen: 100)
        } else {
            let comps = cleanPath.split(separator: "/")
            var prefix = ""
            var name = cleanPath
            for idx in stride(from: comps.count - 1, through: 1, by: -1) {
                let p = comps[0..<idx].joined(separator: "/")
                let n = comps[idx..<comps.count].joined(separator: "/") + (isDirectory ? "/" : "")
                if p.utf8.count <= 155 && n.utf8.count <= 100 {
                    prefix = p
                    name = n
                    break
                }
            }
            writeBytes(Array(name.utf8), into: &block, offset: 0, maxLen: 100)
            writeBytes(Array(prefix.utf8), into: &block, offset: 345, maxLen: 155)
        }

        writeOctal(isDirectory ? 0o755 : 0o644, into: &block, offset: 100, width: 8)
        writeOctal(0, into: &block, offset: 108, width: 8)
        writeOctal(0, into: &block, offset: 116, width: 8)
        writeOctal(size, into: &block, offset: 124, width: 12)
        writeOctal(UInt64(max(0, Int(mtime.timeIntervalSince1970))), into: &block, offset: 136, width: 12)

        // Checksum field filled with spaces during computation
        for i in 148..<156 { block[i] = 0x20 }
        block[156] = isDirectory ? UInt8(ascii: "5") : UInt8(ascii: "0")
        writeBytes(Array("ustar".utf8), into: &block, offset: 257, maxLen: 6)
        block[263] = UInt8(ascii: "0")
        block[264] = UInt8(ascii: "0")

        var checksum: UInt64 = 0
        for byte in block { checksum += UInt64(byte) }
        writeOctal(checksum, into: &block, offset: 148, width: 7)
        block[155] = 0x20
        return block
    }

    private static func writeBytes(_ bytes: [UInt8], into data: inout Data, offset: Int, maxLen: Int) {
        let count = min(bytes.count, maxLen)
        for i in 0..<count {
            data[offset + i] = bytes[i]
        }
    }

    private static func writeOctal(_ value: UInt64, into data: inout Data, offset: Int, width: Int) {
        let digits = width - 1
        let octal = String(value, radix: 8)
        let padded = String(repeating: "0", count: max(0, digits - octal.count)) + octal
        let truncated = String(padded.suffix(digits))
        let bytes = Array(truncated.utf8)
        for i in 0..<min(bytes.count, digits) {
            data[offset + i] = bytes[i]
        }
        data[offset + digits] = 0
    }

    private static func readCString(_ data: Data, offset: Int, maxLen: Int) -> String {
        guard offset >= 0, offset < data.count else { return "" }
        let end = min(data.count, offset + maxLen)
        var bytes: [UInt8] = []
        bytes.reserveCapacity(end - offset)
        for idx in offset..<end {
            let b = data[data.startIndex + idx]
            if b == 0 { break }
            bytes.append(b)
        }
        return String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1) ?? ""
    }

    private static func parseTAROctal(_ data: Data, offset: Int, length: Int) -> UInt64 {
        guard offset >= 0, offset + length <= data.count else { return 0 }
        // Support GNU base-256 binary size encoding when high bit is set
        if (data[data.startIndex + offset] & 0x80) != 0 {
            var val: UInt64 = 0
            for i in 1..<length {
                val = (val << 8) | UInt64(data[data.startIndex + offset + i])
            }
            return val
        }
        let s = readCString(data, offset: offset, maxLen: length).trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
        return UInt64(s, radix: 8) ?? 0
    }

    private static func padded512(_ size: UInt64) -> UInt64 {
        let rem = size % 512
        return rem == 0 ? size : size + (512 - rem)
    }

    private static func readExactTARPayload(handle: FileHandle, size: UInt64) throws -> Data {
        let clamped = Int(min(size, 1024 * 1024))
        let payload = try handle.read(upToCount: clamped) ?? Data()
        let pad = Int((512 - (size % 512)) % 512)
        if pad > 0 { _ = try handle.read(upToCount: pad) }
        return payload
    }

    private static func skipTARPayload(handle: FileHandle, size: UInt64) throws {
        var remaining = padded512(size)
        while remaining > 0 {
            let step = Int(min(UInt64(streamChunkSize), remaining))
            guard let chunk = try handle.read(upToCount: step), !chunk.isEmpty else { break }
            remaining -= UInt64(chunk.count)
        }
    }

    private static func sanitizeArchiveRelativePath(_ raw: String) throws -> String {
        let normalized = raw.replacingOccurrences(of: "\\", with: "/")
        if normalized.contains("\0") {
            throw LocalArchiveError.zipSlipDetected(raw)
        }
        let parts = normalized.split(separator: "/", omittingEmptySubsequences: true)
        var safe: [String] = []
        for part in parts {
            let s = String(part)
            if s == ".." {
                throw LocalArchiveError.zipSlipDetected(raw)
            }
            if s == "." { continue }
            safe.append(s)
        }
        return safe.joined(separator: "/")
    }
}

private extension Data {
    mutating func appendLE16(_ value: UInt16) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }

    mutating func appendLE32(_ value: UInt32) {
        var le = value.littleEndian
        Swift.withUnsafeBytes(of: &le) { append(contentsOf: $0) }
    }
}

// MARK: - TrashBinView (30-Day Soft-Delete Recovery UI)

struct TrashBinView: View {
    @EnvironmentObject private var app: AppModel
    @ObservedObject private var trash = LocalTrashManager.shared
    @State private var showEmptyConfirm = false
    @State private var pendingPermanentDelete: TrashEntry?
    @State private var statusBanner: String?
    @State private var errorBanner: String?

    var body: some View {
        List {
            summaryHeaderSection

            if let statusBanner {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(app.theme.successColor)
                        Text(statusBanner)
                            .font(.caption)
                            .foregroundStyle(app.theme.inkColor)
                        Spacer()
                        Button {
                            self.statusBanner = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(app.theme.secondaryInkColor)
                        }
                        .buttonStyle(.plain)
                    }
                    .listRowBackground(app.theme.surfaceCardFill)
                }
            }

            if let errorBanner {
                Section {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(app.theme.destructiveColor)
                        Text(errorBanner)
                            .font(.caption)
                            .foregroundStyle(app.theme.inkColor)
                        Spacer()
                    }
                    .listRowBackground(app.theme.surfaceCardFill)
                }
            }

            if trash.entries.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Image(systemName: "trash.slash")
                            .font(.system(size: 38, weight: .ultraLight))
                            .foregroundStyle(app.theme.secondaryInkColor)
                        Text("Thùng rác trống")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(app.theme.inkColor)
                        Text("Tệp và thư mục đã xoá sẽ được giữ an toàn trong 30 ngày trước khi tự động dọn vĩnh viễn.")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 28)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section("Đã xoá gần đây (\(trash.itemCount))") {
                    ForEach(trash.entries) { entry in
                        trashEntryRow(entry)
                            .swipeActions(edge: .leading, allowsFullSwipe: true) {
                                Button {
                                    restoreEntry(entry)
                                } label: {
                                    Label("Khôi phục", systemImage: "arrow.uturn.backward")
                                }
                                .tint(.green)
                            }
                            .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                                Button(role: .destructive) {
                                    pendingPermanentDelete = entry
                                } label: {
                                    Label("Xoá hẳn", systemImage: "trash.fill")
                                }
                            }
                            .contextMenu {
                                Button {
                                    restoreEntry(entry)
                                } label: {
                                    Label("Khôi phục về vị trí cũ", systemImage: "arrow.uturn.backward")
                                }
                                Button(role: .destructive) {
                                    pendingPermanentDelete = entry
                                } label: {
                                    Label("Xoá vĩnh viễn", systemImage: "trash")
                                }
                            }
                    }
                }
            }
        }
        .listStyle(.insetGrouped)
        .compatScrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Thùng rác")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button(role: .destructive) {
                    HapticTap.warning()
                    showEmptyConfirm = true
                } label: {
                    Text("Làm trống")
                        .font(.subheadline.weight(.semibold))
                }
                .disabled(trash.entries.isEmpty)
            }
        }
        .onAppear {
            trash.purgeExpiredItems()
        }
        .confirmationDialog(
            "Làm trống thùng rác?",
            isPresented: $showEmptyConfirm,
            titleVisibility: .visible
        ) {
            Button("Làm trống thùng rác (\(trash.formattedTotalSize))", role: .destructive) {
                HapticTap.warning()
                trash.emptyTrash()
                statusBanner = "Đã làm trống toàn bộ Thùng rác."
                errorBanner = nil
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Tất cả \(trash.itemCount) mục sẽ bị xoá vĩnh viễn và không thể khôi phục.")
        }
        .alert(
            "Xoá vĩnh viễn?",
            isPresented: Binding(
                get: { pendingPermanentDelete != nil },
                set: { if !$0 { pendingPermanentDelete = nil } }
            )
        ) {
            Button("Xoá vĩnh viễn", role: .destructive) {
                if let entry = pendingPermanentDelete {
                    HapticTap.warning()
                    trash.deletePermanently(entry)
                    statusBanner = "Đã xoá vĩnh viễn \"\(entry.displayName)\"."
                }
                pendingPermanentDelete = nil
            }
            Button("Huỷ", role: .cancel) {
                pendingPermanentDelete = nil
            }
        } message: {
            Text("Mục \"\(pendingPermanentDelete?.displayName ?? "")\" sẽ bị xoá hoàn toàn khỏi bộ nhớ máy.")
        }
    }

    private var summaryHeaderSection: some View {
        Section {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    MeineIconBadge(
                        systemName: "trash.circle.fill",
                        tint: trash.entries.isEmpty ? app.theme.secondaryInkColor : app.theme.destructiveColor,
                        size: 42,
                        cornerRadius: 12
                    )
                    VStack(alignment: .leading, spacing: 3) {
                        Text("\(trash.itemCount) mục · \(trash.formattedTotalSize)")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(app.theme.inkColor)
                            .monospacedDigit()
                        Text("Tự động xoá vĩnh viễn sau \(LocalTrashManager.retentionDays) ngày")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    Spacer()
                }

                if !trash.entries.isEmpty {
                    Button(role: .destructive) {
                        HapticTap.warning()
                        showEmptyConfirm = true
                    } label: {
                        Label("Làm trống thùng rác", systemImage: "trash.fill")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.white)
                            .frame(maxWidth: .infinity, minHeight: 38)
                            .background(app.theme.destructiveColor, in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
            .listRowBackground(app.theme.surfaceCardFill)
        }
    }

    private func trashEntryRow(_ entry: TrashEntry) -> some View {
        let days = entry.remainingDays
        let urgent = days <= 5
        return HStack(spacing: 12) {
            MeineIconBadge(
                systemName: entry.isDirectory ? "folder.fill" : LocalFileManagerView.symbolForFilename(entry.displayName),
                tint: entry.isDirectory ? app.theme.filledAccentColor : app.theme.secondaryInkColor,
                size: 38,
                cornerRadius: 10
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(entry.displayName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(2)
                HStack(spacing: 6) {
                    Text(entry.formattedSize)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text("·")
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text("Còn \(days) ngày")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(urgent ? app.theme.destructiveColor : app.theme.warningColor)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 1)
                        .background((urgent ? app.theme.destructiveColor : app.theme.warningColor).opacity(0.14), in: Capsule())
                }
                if !entry.originalParentDisplay.isEmpty {
                    Text(entry.originalParentDisplay)
                        .font(.caption2)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            Menu {
                Button {
                    restoreEntry(entry)
                } label: {
                    Label("Khôi phục", systemImage: "arrow.uturn.backward")
                }
                Button(role: .destructive) {
                    pendingPermanentDelete = entry
                } label: {
                    Label("Xoá vĩnh viễn", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.body)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .frame(width: 34, height: 34)
            }
            .buttonStyle(.plain)
        }
        .padding(.vertical, 2)
        .listRowBackground(app.theme.surfaceCardFill)
    }

    private func restoreEntry(_ entry: TrashEntry) {
        do {
            let restored = try trash.restore(entry)
            HapticTap.success()
            errorBanner = nil
            statusBanner = "Đã khôi phục \"\(restored.lastPathComponent)\"."
        } catch {
            HapticTap.warning()
            errorBanner = error.localizedDescription
        }
    }
}

// MARK: - FileChecksumSheet (Streaming MD5 / SHA-1 / SHA-256 / SHA-512 / CRC32 + Verify Badge)

struct FileChecksumSheet: View {
    @EnvironmentObject private var app: AppModel
    @Environment(\.dismiss) private var dismiss

    let fileURL: URL

    @State private var progress: Double = 0
    @State private var result: FileChecksumResult?
    @State private var errorMessage: String?
    @State private var expectedHashInput: String = ""
    @State private var copiedAlgorithm: String?

    var body: some View {
        CompatNavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    fileInfoHeader

                    if let errorMessage {
                        errorCard(errorMessage)
                    } else if let result {
                        verificationCard(for: result)
                        digestRow(label: "MD5", value: result.md5)
                        digestRow(label: "SHA-1", value: result.sha1)
                        digestRow(label: "SHA-256", value: result.sha256)
                        digestRow(label: "SHA-512", value: result.sha512)
                        digestRow(label: "CRC32 (IEEE 802.3)", value: result.crc32)

                        Text(String(format: "Hoàn tất trong %.2f giây (đọc phân đoạn 256 KB).", result.elapsedSeconds))
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .padding(.horizontal, 4)
                    } else {
                        computingCard
                    }
                }
                .padding(16)
            }
            .compatScrollContentBackground(.hidden)
            .navigationTitle("Mã kiểm tra (Checksum)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Xong") { dismiss() }
                        .compatFontWeight(.semibold)
                }
            }
        }
        .task(id: fileURL) {
            await startCalculation()
        }
    }

    private var fileInfoHeader: some View {
        HStack(spacing: 12) {
            MeineIconBadge(
                systemName: "checkmark.shield.fill",
                tint: app.theme.filledAccentColor,
                size: 42,
                cornerRadius: 12
            )
            VStack(alignment: .leading, spacing: 3) {
                Text(fileURL.lastPathComponent)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(app.theme.inkColor)
                    .lineLimit(2)
                Text(OfflineDownloadManager.formatBytes(LocalTrashManager.computeItemSize(at: fileURL)))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(app.theme.secondaryInkColor)
            }
            Spacer()
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private var computingCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                ProgressView().controlSize(.small)
                Text("Đang tính MD5, SHA-1, SHA-256, SHA-512, CRC32…")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                Text("\(Int((progress * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
            }
            ProgressView(value: progress)
                .tint(app.theme.filledAccentColor)
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func errorCard(_ message: String) -> some View {
        VStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.title2)
                .foregroundStyle(app.theme.destructiveColor)
            Text(message)
                .font(.caption)
                .foregroundStyle(app.theme.secondaryInkColor)
                .multilineTextAlignment(.center)
            Button("Thử lại") {
                Task { await startCalculation() }
            }
            .font(.caption.weight(.semibold))
            .foregroundStyle(app.theme.filledAccentInkColor)
            .padding(.horizontal, 16)
            .frame(minHeight: 36)
            .background(app.theme.filledAccentColor, in: app.theme.pillShape())
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
        .padding(20)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func verificationCard(for result: FileChecksumResult) -> some View {
        let trimmed = expectedHashInput.trimmingCharacters(in: .whitespacesAndNewlines)
        let matchedAlgo = result.matchingAlgorithm(for: trimmed)

        return VStack(alignment: .leading, spacing: 10) {
            Text("Đối chiếu mã băm kỳ vọng")
                .font(.caption.weight(.bold))
                .foregroundStyle(app.theme.secondaryInkColor)

            HStack(spacing: 8) {
                TextField("Dán MD5 / SHA-1 / SHA-256 / SHA-512 / CRC32…", text: $expectedHashInput)
                    .font(.system(.caption, design: .monospaced))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .padding(.horizontal, 12)
                    .frame(minHeight: 40)
                    .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))

                Button {
                    HapticTap.light()
                    if let clip = UIPasteboard.general.string {
                        expectedHashInput = clip.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                } label: {
                    Image(systemName: "doc.on.clipboard")
                        .font(.subheadline)
                        .foregroundStyle(app.theme.inkColor)
                        .frame(width: 40, height: 40)
                        .background(app.theme.elevatedSurfaceColor, in: app.theme.controlShape())
                        .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dán mã băm")
            }

            if !trimmed.isEmpty {
                HStack(spacing: 8) {
                    Image(systemName: matchedAlgo != nil ? "checkmark.seal.fill" : "xmark.octagon.fill")
                        .foregroundStyle(matchedAlgo != nil ? app.theme.successColor : app.theme.destructiveColor)
                    Text(matchedAlgo != nil
                         ? "Khớp chính xác với \(matchedAlgo ?? "") — Tệp toàn vẹn!"
                         : "Không khớp với bất kỳ mã băm nào của tệp này.")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(matchedAlgo != nil ? app.theme.successColor : app.theme.destructiveColor)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(
                    (matchedAlgo != nil ? app.theme.successColor : app.theme.destructiveColor).opacity(0.12),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)
                )
            }
        }
        .padding(14)
        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
    }

    private func digestRow(label: String, value: String) -> some View {
        let isCopied = copiedAlgorithm == label
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(label)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Spacer()
                Button {
                    UIPasteboard.general.string = value
                    HapticTap.success()
                    copiedAlgorithm = label
                    Task {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        if copiedAlgorithm == label { copiedAlgorithm = nil }
                    }
                } label: {
                    Label(isCopied ? "Đã chép" : "Sao chép", systemImage: isCopied ? "checkmark" : "doc.on.doc")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isCopied ? app.theme.successColor : app.theme.inkColor)
                        .padding(.horizontal, 10)
                        .frame(minHeight: 28)
                        .background(app.theme.elevatedSurfaceColor, in: Capsule())
                }
                .buttonStyle(.plain)
            }
            Text(value)
                .font(.system(.caption2, design: .monospaced))
                .foregroundStyle(app.theme.inkColor)
                .textSelection(.enabled)
                .lineLimit(nil)
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.hairlineBorderColor)
    }

    private func startCalculation() async {
        progress = 0
        errorMessage = nil
        result = nil
        do {
            let computed = try await FileChecksumCalculator.compute(fileURL: fileURL) { frac in
                Task { @MainActor in
                    self.progress = frac
                }
            }
            result = computed
            progress = 1.0
        } catch is CancellationError {
            // Sheet dismissed
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}

// MARK: - LocalFileManagerView (Full Local File Browser + Trash + Checksum + Archive Tools)

enum LocalFileSortOrder: String, CaseIterable, Identifiable, Sendable {
    case nameAsc
    case nameDesc
    case dateNewest
    case sizeLargest
    case type

    var id: String { rawValue }

    var title: String {
        switch self {
        case .nameAsc: return "Tên A → Z"
        case .nameDesc: return "Tên Z → A"
        case .dateNewest: return "Mới sửa đổi"
        case .sizeLargest: return "Dung lượng lớn"
        case .type: return "Theo loại tệp"
        }
    }
}

struct LocalFileEntry: Identifiable, Hashable, Sendable {
    var id: String { url.path }
    var url: URL
    var name: String
    var isDirectory: Bool
    var isHidden: Bool
    var sizeBytes: Int64
    var modifiedAt: Date?

    var pathExtension: String {
        isDirectory ? "" : url.pathExtension.lowercased()
    }
}

struct LocalFileManagerView: View {
    @EnvironmentObject private var app: AppModel
    @AppStorage("meine.files.showHidden") private var showHiddenFiles: Bool = false

    let initialDirectory: URL?
    let externalExtractHandler: ExternalArchiveExtractHook?

    @ObservedObject private var trash = LocalTrashManager.shared
    @State private var activeRootKind: QuickRootKind = .documents
    @State private var currentRootURL: URL = Self.documentsRootURL()
    @State private var currentDirectory: URL = Self.documentsRootURL()
    @State private var entries: [LocalFileEntry] = []

    @State private var searchText: String = ""
    @State private var sortOrder: LocalFileSortOrder = .nameAsc
    @State private var isLoading = false

    // Modals & Alerts
    @State private var showNewFolderAlert = false
    @State private var newFolderName = ""
    @State private var renameTarget: LocalFileEntry?
    @State private var renameDraft = ""
    @State private var checksumTargetURL: URL?
    @State private var compressTarget: LocalFileEntry?
    @State private var selectedCompressFormat: LocalArchiveFormat = .zip
    @State private var splitVolumeMB: Int = 50
    @State private var showTrashDestination = false
    @State private var crossServerCopyTarget: LocalFileEntry?

    // Live Archive Operation HUD
    @State private var operationTitle: String?
    @State private var operationProgress: Double = 0
    @State private var operationDetail: String = ""
    @State private var activeArchiveTask: Task<Void, Never>?

    @State private var bannerMessage: String?
    @State private var errorMessage: String?

    enum QuickRootKind: String, CaseIterable, Identifiable {
        case documents
        case downloads
        case studioExports

        var id: String { rawValue }

        var title: String {
            switch self {
            case .documents: return "Documents"
            case .downloads: return "Downloads"
            case .studioExports: return "StudioExports"
            }
        }

        var symbol: String {
            switch self {
            case .documents: return "folder.fill"
            case .downloads: return "arrow.down.circle.fill"
            case .studioExports: return "waveform.badge.plus"
            }
        }
    }

    init(initialDirectory: URL? = nil, externalExtractHandler: ExternalArchiveExtractHook? = nil) {
        self.initialDirectory = initialDirectory
        self.externalExtractHandler = externalExtractHandler
    }

    private var filteredEntries: [LocalFileEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let base = q.isEmpty ? entries : entries.filter { $0.name.lowercased().contains(q) }
        return base.sorted { lhs, rhs in
            if lhs.isDirectory != rhs.isDirectory {
                return lhs.isDirectory
            }
            switch sortOrder {
            case .nameAsc:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .nameDesc:
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedDescending
            case .dateNewest:
                return (lhs.modifiedAt ?? .distantPast) > (rhs.modifiedAt ?? .distantPast)
            case .sizeLargest:
                if lhs.sizeBytes != rhs.sizeBytes { return lhs.sizeBytes > rhs.sizeBytes }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            case .type:
                if lhs.pathExtension != rhs.pathExtension { return lhs.pathExtension < rhs.pathExtension }
                return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
            }
        }
    }

    private var breadcrumbSegments: [(title: String, url: URL)] {
        let rootStd = currentRootURL.standardizedFileURL
        let curStd = currentDirectory.standardizedFileURL
        var out: [(String, URL)] = [(activeRootKind.title, rootStd)]
        let rootPath = rootStd.path.hasSuffix("/") ? rootStd.path : rootStd.path + "/"
        if curStd.path.hasPrefix(rootPath) {
            let rel = String(curStd.path.dropFirst(rootPath.count))
            var cursor = rootStd
            for part in rel.split(separator: "/").map(String.init) where !part.isEmpty {
                cursor = cursor.appendingPathComponent(part, isDirectory: true)
                out.append((part, cursor))
            }
        }
        return out
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                quickRootPillsBar
                searchAndControlsBar
                breadcrumbBar

                if let operationTitle {
                    archiveProgressCard(title: operationTitle)
                }

                if let bannerMessage {
                    statusBannerCard(message: bannerMessage, isError: false)
                }

                if let errorMessage {
                    statusBannerCard(message: errorMessage, isError: true)
                }

                fileListContent
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
        }
        .compatScrollContentBackground(.hidden)
        .background(Color.clear)
        .meineTransparentNavigation()
        .navigationTitle("Quản lý Tệp")
        .navigationBarTitleDisplayMode(.inline)
        .hidesMeineTabBar()
        .compatNavigationDestination(isPresented: $showTrashDestination) {
            TrashBinView()
        }
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    HapticTap.light()
                    showHiddenFiles.toggle()
                    reloadDirectory()
                } label: {
                    Image(systemName: showHiddenFiles ? "eye.fill" : "eye.slash")
                }
                .accessibilityLabel(showHiddenFiles ? "Ẩn tệp ẩn" : "Hiện tệp ẩn")

                Menu {
                    Picker("Sắp xếp", selection: $sortOrder) {
                        ForEach(LocalFileSortOrder.allCases) { order in
                            Text(order.title).tag(order)
                        }
                    }
                    Divider()
                    Button {
                        showNewFolderAlert = true
                    } label: {
                        Label("Tạo thư mục mới", systemImage: "folder.badge.plus")
                    }
                    Button {
                        showHiddenFiles.toggle()
                        reloadDirectory()
                    } label: {
                        Label(showHiddenFiles ? "Ẩn tệp bắt đầu bằng dấu chấm" : "Hiện tệp ẩn (.dotfile)", systemImage: showHiddenFiles ? "eye.slash" : "eye")
                    }
                    Button {
                        showTrashDestination = true
                    } label: {
                        Label("Mở Thùng rác (\(trash.itemCount))", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
            }
        }
        .onAppear {
            if let initial = initialDirectory, currentDirectory == Self.documentsRootURL() {
                currentRootURL = initial
                currentDirectory = initial
            }
            trash.purgeExpiredItems()
            reloadDirectory()
        }
        .compatOnChange(of: showHiddenFiles) { _, _ in
            reloadDirectory()
        }
        .alert("Tạo thư mục mới", isPresented: $showNewFolderAlert) {
            TextField("Tên thư mục", text: $newFolderName)
            Button("Tạo") {
                createFolder(named: newFolderName)
                newFolderName = ""
            }
            Button("Huỷ", role: .cancel) { newFolderName = "" }
        }
        .alert(
            "Đổi tên",
            isPresented: Binding(
                get: { renameTarget != nil },
                set: { if !$0 { renameTarget = nil } }
            )
        ) {
            TextField("Tên mới", text: $renameDraft)
            Button("Lưu") {
                if let target = renameTarget {
                    renameEntry(target, to: renameDraft)
                }
                renameTarget = nil
            }
            Button("Huỷ", role: .cancel) { renameTarget = nil }
        }
        .sheet(
            isPresented: Binding(
                get: { checksumTargetURL != nil },
                set: { if !$0 { checksumTargetURL = nil } }
            )
        ) {
            if let url = checksumTargetURL {
                FileChecksumSheet(fileURL: url)
                    .injectMeineEnvironment(app)
            }
        }
        .sheet(item: $compressTarget) { target in
            compressOptionsSheet(for: target)
        }
        .sheet(item: $crossServerCopyTarget) { target in
            CrossServerCopySheet(
                sourceEndpoint: .localFolder(id: "local-current", name: activeRootKind.title, url: target.url.deletingLastPathComponent()),
                sourcePath: target.url.path,
                sourceExtraID: nil,
                fileName: target.name,
                fileSize: target.sizeBytes
            )
            .injectMeineEnvironment(app)
        }
    }

    // MARK: - Subviews

    private var quickRootPillsBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(QuickRootKind.allCases) { kind in
                    let isSelected = activeRootKind == kind
                    Button {
                        HapticTap.light()
                        switchToRoot(kind)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: kind.symbol)
                                .font(.caption.weight(.semibold))
                            Text(kind.title)
                                .font(.caption.weight(.semibold))
                        }
                        .foregroundStyle(isSelected ? app.theme.filledAccentInkColor : app.theme.inkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 36)
                        .background(
                            isSelected ? AnyShapeStyle(app.theme.filledAccentColor) : AnyShapeStyle(app.theme.surfaceCardFill),
                            in: app.theme.pillShape()
                        )
                        .overlay(
                            app.theme.pillShape()
                                .strokeBorder(isSelected ? Color.clear : app.theme.hairlineBorderColor, lineWidth: 0.75)
                        )
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticTap.light()
                    showTrashDestination = true
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: "trash.fill")
                            .font(.caption.weight(.semibold))
                        Text("Thùng rác")
                            .font(.caption.weight(.semibold))
                        if trash.itemCount > 0 {
                            Text("\(trash.itemCount)")
                                .font(.caption2.weight(.bold).monospacedDigit())
                                .foregroundStyle(.white)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 1)
                                .background(app.theme.destructiveColor, in: Capsule())
                        }
                    }
                    .foregroundStyle(app.theme.inkColor)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 36)
                    .background(app.theme.surfaceCardFill, in: app.theme.pillShape())
                    .overlay(app.theme.pillShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var searchAndControlsBar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
                TextField("Tìm tệp hoặc thư mục…", text: $searchText)
                    .font(.caption)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                if !searchText.isEmpty {
                    Button {
                        searchText = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 10)
            .frame(minHeight: 38)
            .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
            .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))

            Button {
                HapticTap.light()
                showNewFolderAlert = true
            } label: {
                Image(systemName: "folder.badge.plus")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.inkColor)
                    .frame(width: 38, height: 38)
                    .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Tạo thư mục mới")

            Button {
                HapticTap.light()
                reloadDirectory()
            } label: {
                Image(systemName: "arrow.clockwise")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.inkColor)
                    .frame(width: 38, height: 38)
                    .background(app.theme.surfaceCardFill, in: app.theme.controlShape())
                    .overlay(app.theme.controlShape().strokeBorder(app.theme.hairlineBorderColor, lineWidth: 0.75))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Làm mới")
        }
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                let crumbs = breadcrumbSegments
                ForEach(Array(crumbs.enumerated()), id: \.offset) { idx, crumb in
                    if idx > 0 {
                        Image(systemName: "chevron.right")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                    Button {
                        HapticTap.light()
                        currentDirectory = crumb.url
                        reloadDirectory()
                    } label: {
                        Text(crumb.title)
                            .font(.caption.weight(idx == crumbs.count - 1 ? .bold : .medium))
                            .foregroundStyle(idx == crumbs.count - 1 ? app.theme.filledAccentColor : app.theme.secondaryInkColor)
                            .padding(.horizontal, 6)
                            .frame(minHeight: 30)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func archiveProgressCard(title: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                ProgressView().controlSize(.small)
                Text(title)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(app.theme.inkColor)
                Spacer()
                Text("\(Int((operationProgress * 100).rounded()))%")
                    .font(.caption.monospacedDigit().weight(.bold))
                    .foregroundStyle(app.theme.filledAccentColor)
                Button("Huỷ") {
                    activeArchiveTask?.cancel()
                    activeArchiveTask = nil
                    operationTitle = nil
                }
                .font(.caption2.weight(.semibold))
                .foregroundStyle(app.theme.destructiveColor)
            }
            ProgressView(value: operationProgress)
                .tint(app.theme.filledAccentColor)
            if !operationDetail.isEmpty {
                Text(operationDetail)
                    .font(.caption2)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .lineLimit(1)
            }
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.filledAccentColor.opacity(0.35))
    }

    private func statusBannerCard(message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? app.theme.destructiveColor : app.theme.successColor)
            Text(message)
                .font(.caption)
                .foregroundStyle(app.theme.inkColor)
            Spacer()
            Button {
                if isError { errorMessage = nil } else { bannerMessage = nil }
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(app.theme.secondaryInkColor)
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .meineSurface(.scrollCard, cornerRadius: 14, border: (isError ? app.theme.destructiveColor : app.theme.successColor).opacity(0.35))
    }

    @ViewBuilder
    private var fileListContent: some View {
        if isLoading && entries.isEmpty {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small)
                Text("Đang quét thư mục…")
                    .font(.caption)
                    .foregroundStyle(app.theme.secondaryInkColor)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 32)
        } else if filteredEntries.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "folder")
                    .font(.system(size: 34, weight: .ultraLight))
                    .foregroundStyle(app.theme.secondaryInkColor)
                Text(searchText.isEmpty ? "Thư mục trống" : "Không có tệp khớp từ khoá")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(app.theme.inkColor)
                if !showHiddenFiles && searchText.isEmpty {
                    Text("Bật biểu tượng mắt ở góc trên để hiện tệp ẩn (.dotfile).")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 36)
        } else {
            LazyVStack(spacing: 8) {
                ForEach(filteredEntries) { entry in
                    fileEntryRow(entry)
                }
            }
        }
    }

    private func fileEntryRow(_ entry: LocalFileEntry) -> some View {
        HStack(spacing: 12) {
            Button {
                HapticTap.light()
                if entry.isDirectory {
                    currentDirectory = entry.url
                    reloadDirectory()
                } else if LocalFileArchiveToolkit.isExtractableArchive(entry.url) {
                    extractEntry(entry)
                } else {
                    checksumTargetURL = entry.url
                }
            } label: {
                HStack(spacing: 12) {
                    MeineIconBadge(
                        systemName: entry.isDirectory ? "folder.fill" : Self.symbolForFilename(entry.name),
                        tint: entry.isDirectory ? app.theme.filledAccentColor : app.theme.inkColor,
                        size: 40,
                        cornerRadius: 11
                    )
                    .opacity(entry.isHidden ? 0.62 : 1.0)

                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 5) {
                            Text(entry.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(entry.isHidden ? app.theme.secondaryInkColor : app.theme.inkColor)
                                .lineLimit(2)
                            if entry.isHidden {
                                Text("ẨN")
                                    .font(.system(size: 9, weight: .bold))
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 1)
                                    .background(app.theme.elevatedSurfaceColor, in: Capsule())
                            }
                        }
                        HStack(spacing: 6) {
                            Text(entry.isDirectory ? "Thư mục" : OfflineDownloadManager.formatBytes(entry.sizeBytes))
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(app.theme.secondaryInkColor)
                            if let mod = entry.modifiedAt {
                                Text("·")
                                    .font(.caption2)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                Text(mod.formatted(date: .abbreviated, time: .shortened))
                                    .font(.caption2)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                            }
                        }
                    }
                    Spacer(minLength: 4)
                    if entry.isDirectory {
                        Image(systemName: "chevron.right")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(app.theme.secondaryInkColor)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Menu {
                if !entry.isDirectory {
                    Button {
                        checksumTargetURL = entry.url
                    } label: {
                        Label("Mã kiểm tra (MD5 / SHA / CRC32)", systemImage: "checkmark.shield")
                    }

                    if LocalFileArchiveToolkit.isExtractableArchive(entry.url) {
                        Button {
                            extractEntry(entry)
                        } label: {
                            Label("Giải nén tại đây", systemImage: "arrow.up.bin")
                        }
                    }

                    Button {
                        crossServerCopyTarget = entry
                    } label: {
                        Label("Sao chép / Di chuyển lên Server", systemImage: "arrow.left.arrow.right.circle")
                    }

                    CompatShareLink(item: entry.url) {
                        Label("Chia sẻ tệp", systemImage: "square.and.arrow.up")
                    }
                }

                Button {
                    selectedCompressFormat = .zip
                    compressTarget = entry
                } label: {
                    Label("Nén thành .zip / .zip.001 / .tar", systemImage: "doc.zipper")
                }

                Button {
                    renameDraft = entry.name
                    renameTarget = entry
                } label: {
                    Label("Đổi tên", systemImage: "pencil")
                }

                Divider()

                Button(role: .destructive) {
                    moveEntryToTrash(entry)
                } label: {
                    Label("Chuyển vào Thùng rác (30 ngày)", systemImage: "trash")
                }
            } label: {
                Image(systemName: "ellipsis")
                    .font(.subheadline)
                    .foregroundStyle(app.theme.secondaryInkColor)
                    .frame(width: 34, height: 40)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .meineSurface(.scrollCard, cornerRadius: 16, border: app.theme.hairlineBorderColor)
    }

    private func compressOptionsSheet(for target: LocalFileEntry) -> some View {
        CompatNavigationStack {
            Form {
                Section("Mục cần nén") {
                    HStack(spacing: 10) {
                        Image(systemName: target.isDirectory ? "folder.fill" : "doc.fill")
                            .foregroundStyle(app.theme.filledAccentColor)
                        Text(target.name)
                            .font(.subheadline.weight(.semibold))
                    }
                }

                Section("Định dạng nén") {
                    Picker("Định dạng", selection: $selectedCompressFormat) {
                        ForEach(LocalArchiveFormat.allCases) { fmt in
                            Label(fmt.title, systemImage: fmt.symbol).tag(fmt)
                        }
                    }
                    .pickerStyle(.inline)
                }

                if selectedCompressFormat == .splitZip {
                    Section("Dung lượng mỗi phần (.001, .002…)") {
                        Picker("Kích thước tập", selection: $splitVolumeMB) {
                            Text("10 MB").tag(10)
                            Text("50 MB").tag(50)
                            Text("100 MB").tag(100)
                            Text("250 MB").tag(250)
                            Text("500 MB").tag(500)
                        }
                        .pickerStyle(.segmented)
                    }
                }
            }
            .navigationTitle("Nén tệp / thư mục")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Huỷ") { compressTarget = nil }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Bắt đầu nén") {
                        let chosenFormat = selectedCompressFormat
                        let chosenMB = splitVolumeMB
                        compressTarget = nil
                        startCompression(target: target, format: chosenFormat, splitMB: chosenMB)
                    }
                    .compatFontWeight(.semibold)
                }
            }
        }
        .compatPresentationDetents([.medium])
    }

    // MARK: - Actions

    private func switchToRoot(_ kind: QuickRootKind) {
        activeRootKind = kind
        let target: URL
        switch kind {
        case .documents:
            target = Self.documentsRootURL()
        case .downloads:
            target = Self.downloadsRootURL()
        case .studioExports:
            target = AudioStudioEngine.studioExportsDirectory()
        }
        try? FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
        currentRootURL = target
        currentDirectory = target
        reloadDirectory()
    }

    private func reloadDirectory() {
        isLoading = true
        let dir = currentDirectory
        let includeHidden = showHiddenFiles
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.isDirectoryKey, .fileSizeKey, .contentModificationDateKey, .isHiddenKey]
        let options: FileManager.DirectoryEnumerationOptions = includeHidden ? [] : [.skipsHiddenFiles]

        do {
            let urls = try fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: options)
            entries = urls.map { url in
                let vals = try? url.resourceValues(forKeys: Set(keys))
                let name = url.lastPathComponent
                let isHidden = vals?.isHidden == true || name.hasPrefix(".")
                return LocalFileEntry(
                    url: url,
                    name: name,
                    isDirectory: vals?.isDirectory == true,
                    isHidden: isHidden,
                    sizeBytes: Int64(vals?.fileSize ?? 0),
                    modifiedAt: vals?.contentModificationDate
                )
            }
            errorMessage = nil
        } catch {
            entries = []
            errorMessage = "Không thể đọc thư mục: \(error.localizedDescription)"
        }
        isLoading = false
    }

    private func createFolder(named raw: String) {
        let clean = LinkedStoragePathBuilder.sanitizeSegment(raw, fallback: "")
        guard !clean.isEmpty else { return }
        let target = currentDirectory.appendingPathComponent(clean, isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: false)
            HapticTap.success()
            bannerMessage = "Đã tạo thư mục \"\(clean)\"."
            errorMessage = nil
            reloadDirectory()
        } catch {
            HapticTap.warning()
            errorMessage = "Không tạo được thư mục: \(error.localizedDescription)"
        }
    }

    private func renameEntry(_ entry: LocalFileEntry, to raw: String) {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty,
              !trimmed.contains("/"),
              !trimmed.contains("\\"),
              trimmed != ".",
              trimmed != ".." else {
            errorMessage = "Tên mới không hợp lệ."
            return
        }
        let dest = entry.url.deletingLastPathComponent().appendingPathComponent(trimmed, isDirectory: entry.isDirectory)
        guard dest != entry.url else { return }
        do {
            try FileManager.default.moveItem(at: entry.url, to: dest)
            HapticTap.success()
            bannerMessage = "Đã đổi tên thành \"\(trimmed)\"."
            errorMessage = nil
            reloadDirectory()
        } catch {
            HapticTap.warning()
            errorMessage = "Không đổi tên được: \(error.localizedDescription)"
        }
    }

    private func moveEntryToTrash(_ entry: LocalFileEntry) {
        do {
            _ = try trash.moveToTrash(at: entry.url)
            HapticTap.medium()
            bannerMessage = "Đã chuyển \"\(entry.name)\" vào Thùng rác (giữ 30 ngày)."
            errorMessage = nil
            reloadDirectory()
        } catch {
            HapticTap.warning()
            errorMessage = error.localizedDescription
        }
    }

    private func startCompression(target: LocalFileEntry, format: LocalArchiveFormat, splitMB: Int) {
        activeArchiveTask?.cancel()
        let baseName = target.isDirectory ? target.name : target.url.deletingPathExtension().lastPathComponent
        let dir = currentDirectory
        operationTitle = "Đang nén \(target.name)…"
        operationProgress = 0
        operationDetail = ""
        errorMessage = nil

        activeArchiveTask = Task {
            do {
                switch format {
                case .zip:
                    let dest = uniqueFileURL(in: dir, preferredName: "\(baseName).zip")
                    let out = try await LocalFileArchiveToolkit.createZIP(from: target.url, to: dest) { frac, detail in
                        Task { @MainActor in
                            self.operationProgress = frac
                            self.operationDetail = detail
                        }
                    }
                    await MainActor.run {
                        HapticTap.success()
                        bannerMessage = "Đã tạo tệp nén \(out.lastPathComponent)."
                    }
                case .splitZip:
                    let parts = try await LocalFileArchiveToolkit.createSplitVolumeZIP(
                        from: target.url,
                        in: dir,
                        baseName: baseName,
                        volumeSizeBytes: Int64(splitMB) * 1024 * 1024
                    ) { frac, detail in
                        Task { @MainActor in
                            self.operationProgress = frac
                            self.operationDetail = detail
                        }
                    }
                    await MainActor.run {
                        HapticTap.success()
                        bannerMessage = "Đã tạo \(parts.count) phần chia nhỏ (\(baseName).zip.001…)."
                    }
                case .tar:
                    let dest = uniqueFileURL(in: dir, preferredName: "\(baseName).tar")
                    let out = try await LocalFileArchiveToolkit.createTAR(from: target.url, to: dest) { frac, detail in
                        Task { @MainActor in
                            self.operationProgress = frac
                            self.operationDetail = detail
                        }
                    }
                    await MainActor.run {
                        HapticTap.success()
                        bannerMessage = "Đã tạo tệp nén \(out.lastPathComponent)."
                    }
                }
            } catch is CancellationError {
                await MainActor.run { bannerMessage = "Đã huỷ tác vụ nén." }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    errorMessage = error.localizedDescription
                }
            }
            await MainActor.run {
                operationTitle = nil
                activeArchiveTask = nil
                reloadDirectory()
            }
        }
    }

    private func extractEntry(_ entry: LocalFileEntry) {
        activeArchiveTask?.cancel()
        let stem: String
        if entry.name.lowercased().hasSuffix(".zip.001") {
            stem = String(entry.name.dropLast(8))
        } else if entry.name.lowercased().hasSuffix(".001") {
            stem = String(entry.name.dropLast(4))
        } else {
            stem = entry.url.deletingPathExtension().lastPathComponent
        }
        let folderName = stem.isEmpty ? "Extracted" : stem
        let destDir = uniqueDirectoryURL(in: currentDirectory, preferredName: folderName)
        let hook = externalExtractHandler

        operationTitle = "Đang giải nén \(entry.name)…"
        operationProgress = 0
        operationDetail = ""
        errorMessage = nil

        activeArchiveTask = Task {
            do {
                let count = try await LocalFileArchiveToolkit.extractAnyArchive(
                    at: entry.url,
                    to: destDir,
                    customHook: hook
                ) { frac, detail in
                    Task { @MainActor in
                        self.operationProgress = frac
                        self.operationDetail = detail
                    }
                }
                await MainActor.run {
                    HapticTap.success()
                    bannerMessage = "Đã giải nén \(count) tệp vào thư mục \"\(destDir.lastPathComponent)\"."
                }
            } catch is CancellationError {
                await MainActor.run { bannerMessage = "Đã huỷ giải nén." }
            } catch {
                await MainActor.run {
                    HapticTap.warning()
                    errorMessage = error.localizedDescription
                }
            }
            await MainActor.run {
                operationTitle = nil
                activeArchiveTask = nil
                reloadDirectory()
            }
        }
    }

    private func uniqueFileURL(in dir: URL, preferredName: String) -> URL {
        let fm = FileManager.default
        let first = dir.appendingPathComponent(preferredName, isDirectory: false)
        if !fm.fileExists(atPath: first.path) { return first }
        let ext = first.pathExtension
        let stem = first.deletingPathExtension().lastPathComponent
        for idx in 2...999 {
            let candidate = dir.appendingPathComponent(ext.isEmpty ? "\(stem) \(idx)" : "\(stem) \(idx).\(ext)", isDirectory: false)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return dir.appendingPathComponent("\(stem)-\(UUID().uuidString.prefix(5)).\(ext)", isDirectory: false)
    }

    private func uniqueDirectoryURL(in dir: URL, preferredName: String) -> URL {
        let fm = FileManager.default
        let first = dir.appendingPathComponent(preferredName, isDirectory: true)
        if !fm.fileExists(atPath: first.path) { return first }
        for idx in 2...999 {
            let candidate = dir.appendingPathComponent("\(preferredName) \(idx)", isDirectory: true)
            if !fm.fileExists(atPath: candidate.path) { return candidate }
        }
        return dir.appendingPathComponent("\(preferredName)-\(UUID().uuidString.prefix(5))", isDirectory: true)
    }

    nonisolated static func documentsRootURL() -> URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory(), isDirectory: true)
    }

    nonisolated static func downloadsRootURL() -> URL {
        let dir = documentsRootURL().appendingPathComponent("MeineDownloads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    nonisolated static func symbolForFilename(_ name: String) -> String {
        let ext = (name as NSString).pathExtension.lowercased()
        switch ext {
        case "mp4", "mkv", "mov", "m4v", "webm", "avi", "ts", "flv", "wmv":
            return "film.fill"
        case "mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "aiff":
            return "music.note"
        case "jpg", "jpeg", "png", "webp", "heic", "avif", "gif", "bmp":
            return "photo.fill"
        case "zip", "cbz", "tar", "7z", "rar", "cbr", "gz", "001":
            return "doc.zipper"
        case "pdf", "epub", "txt", "md", "srt", "ass", "vtt", "lrc", "json":
            return "doc.text.fill"
        default:
            return "doc.fill"
        }
    }
}
