import CryptoKit
import Foundation
import Observation
import SwiftUI

struct DownloadedMediaRecord: Codable, Hashable, Identifiable, Sendable {
    var id: String { key }
    var key: String
    var sourceID: SourceID
    var itemID: String
    var title: String
    var subtitle: String
    var artist: String?
    var kind: MediaKind
    var symbol: String
    var badge: String?
    var localMediaFile: String
    var localLyricFile: String?
    var localLyricExt: String?
    var localCoverFile: String?
    var localSubtitleFileName: String?
    var fileSizeBytes: Int64
    var downloadedAt: Date
    var linkedProfileID: String?
    var linkedRemotePath: String?
    var linkedSyncStateRaw: String?
    var linkedSyncError: String?

    var linkedSyncState: LinkedSyncState {
        LinkedSyncState(rawValue: linkedSyncStateRaw ?? "") ?? .none
    }

    init(
        key: String,
        sourceID: SourceID,
        itemID: String,
        title: String,
        subtitle: String,
        artist: String? = nil,
        kind: MediaKind,
        symbol: String,
        badge: String? = nil,
        localMediaFile: String,
        localLyricFile: String? = nil,
        localLyricExt: String? = nil,
        localCoverFile: String? = nil,
        localSubtitleFileName: String? = nil,
        fileSizeBytes: Int64,
        downloadedAt: Date,
        linkedProfileID: String? = nil,
        linkedRemotePath: String? = nil,
        linkedSyncStateRaw: String? = nil,
        linkedSyncError: String? = nil
    ) {
        self.key = key
        self.sourceID = sourceID
        self.itemID = itemID
        self.title = title
        self.subtitle = subtitle
        self.artist = artist
        self.kind = kind
        self.symbol = symbol
        self.badge = badge
        self.localMediaFile = localMediaFile
        self.localLyricFile = localLyricFile
        self.localLyricExt = localLyricExt
        self.localCoverFile = localCoverFile
        self.localSubtitleFileName = localSubtitleFileName
        self.fileSizeBytes = fileSizeBytes
        self.downloadedAt = downloadedAt
        self.linkedProfileID = linkedProfileID
        self.linkedRemotePath = linkedRemotePath
        self.linkedSyncStateRaw = linkedSyncStateRaw
        self.linkedSyncError = linkedSyncError
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        key = try c.decode(String.self, forKey: .key)
        sourceID = try c.decode(SourceID.self, forKey: .sourceID)
        itemID = try c.decode(String.self, forKey: .itemID)
        title = try c.decode(String.self, forKey: .title)
        subtitle = try c.decode(String.self, forKey: .subtitle)
        artist = try c.decodeIfPresent(String.self, forKey: .artist)
        kind = try c.decode(MediaKind.self, forKey: .kind)
        symbol = try c.decode(String.self, forKey: .symbol)
        badge = try c.decodeIfPresent(String.self, forKey: .badge)
        localMediaFile = try c.decode(String.self, forKey: .localMediaFile)
        localLyricFile = try c.decodeIfPresent(String.self, forKey: .localLyricFile)
        localLyricExt = try c.decodeIfPresent(String.self, forKey: .localLyricExt)
        localCoverFile = try c.decodeIfPresent(String.self, forKey: .localCoverFile)
        localSubtitleFileName = try c.decodeIfPresent(String.self, forKey: .localSubtitleFileName)
        fileSizeBytes = try c.decode(Int64.self, forKey: .fileSizeBytes)
        downloadedAt = try c.decode(Date.self, forKey: .downloadedAt)
        linkedProfileID = try c.decodeIfPresent(String.self, forKey: .linkedProfileID)
        linkedRemotePath = try c.decodeIfPresent(String.self, forKey: .linkedRemotePath)
        linkedSyncStateRaw = try c.decodeIfPresent(String.self, forKey: .linkedSyncStateRaw)
        linkedSyncError = try c.decodeIfPresent(String.self, forKey: .linkedSyncError)
    }
}

enum DownloadItemStatus: Equatable {
    case idle
    case downloading(Double)
    case completed
    case failed(String)

    var isDownloading: Bool {
        if case .downloading = self { return true }
        return false
    }

    var progress: Double? {
        if case .downloading(let p) = self { return p }
        return nil
    }
}

struct ActiveDownloadJob: Identifiable, Equatable {
    var id: String { key }
    var key: String
    var sourceID: SourceID
    var itemID: String
    var title: String
    var artist: String?
    var kind: MediaKind
    var progress: Double
}

private struct QueuedDownloadRequest {
    var key: String
    var sourceID: SourceID
    var item: CatalogItem
    var source: SourceManifest? = nil
    var onNotice: ((String) -> Void)?
}

/// Thread-safe, leak-free URLSessionDownloadDelegate sharing ONE tuned URLSession (`urlCache = nil` + safe redirects).
private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.httpMaximumConnectionsPerHost = 6
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: config, delegate: SafeRedirectDelegate.shared, delegateQueue: nil)
    }()

    private let lock = NSLock()
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var onProgress: (@Sendable (Double) -> Void)?
    private var lastReported: Double = -1
    private var cancelled = false
    private var activeTask: URLSessionDownloadTask?

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func perform(request: URLRequest, useSignedInDriveSession: Bool = false) async throws -> (URL, URLResponse) {
        let targetSession = (useSignedInDriveSession && GoogleDriveAuthSession.shared.hasSignedInSession)
            ? GoogleDriveAuthSession.shared.dataSession
            : Self.sharedSession
        let task = targetSession.downloadTask(with: request)
        task.delegate = self

        lock.withLock {
            self.activeTask = task
        }

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                if cancelled {
                    lock.unlock()
                    task.cancel()
                    cont.resume(throwing: CancellationError())
                    return
                }
                self.continuation = cont
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            lock.lock()
            self.cancelled = true
            let cont = self.continuation
            self.continuation = nil
            self.onProgress = nil
            let t = self.activeTask
            self.activeTask = nil
            lock.unlock()

            t?.cancel()
            cont?.resume(throwing: CancellationError())
        }
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        SafeRedirectDelegate.shared.urlSession(
            session,
            task: task,
            willPerformHTTPRedirection: response,
            newRequest: request,
            completionHandler: completionHandler
        )
    }

    func urlSession(
        _ session: URLSession,
        downloadTask: URLSessionDownloadTask,
        didWriteData bytesWritten: Int64,
        totalBytesWritten: Int64,
        totalBytesExpectedToWrite: Int64
    ) {
        let ratio: Double
        if totalBytesExpectedToWrite > 0 {
            ratio = min(max(Double(totalBytesWritten) / Double(totalBytesExpectedToWrite), 0.02), 0.99)
        } else {
            ratio = min(0.85, Double(totalBytesWritten) / 8_000_000.0)
        }
        lock.lock()
        let shouldReport = !cancelled && abs(ratio - lastReported) >= 0.025
        if shouldReport { lastReported = ratio }
        let cb = onProgress
        lock.unlock()
        if shouldReport { cb?(ratio) }
    }

    func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask, didFinishDownloadingTo location: URL) {
        let stableTmp = FileManager.default.temporaryDirectory
            .appendingPathComponent("meine-dl-\(UUID().uuidString)")
        do {
            try FileManager.default.moveItem(at: location, to: stableTmp)
            let resp = downloadTask.response ?? URLResponse()
            resumeOnce(.success((stableTmp, resp)))
        } catch {
            resumeOnce(.failure(error))
        }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        // Always ensure continuation resolves even if `didFinishDownloadingTo` was never invoked.
        resumeOnce(.failure(error ?? URLError(.unknown)))
    }

    private func resumeOnce(_ result: Result<(URL, URLResponse), Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        onProgress = nil
        activeTask = nil
        lock.unlock()
        if let cont {
            cont.resume(with: result)
        } else if case .success(let pair) = result {
            // Clean up moved temp file if cancellation already won the race.
            try? FileManager.default.removeItem(at: pair.0)
        }
    }
}

@MainActor
@Observable
final class OfflineDownloadManager {
    private(set) var records: [DownloadedMediaRecord] = [] {
        didSet {
            var map: [String: DownloadedMediaRecord] = [:]
            map.reserveCapacity(records.count)
            for rec in records { map[rec.key] = rec }
            recordByKey = map
        }
    }
    @ObservationIgnored private var recordByKey: [String: DownloadedMediaRecord] = [:]
    private(set) var activeJobs: [String: ActiveDownloadJob] = [:]
    private(set) var failedMessages: [String: String] = [:]
    private(set) var linkedSyncProgress: [String: Double] = [:]

    /// Optional hooks populated by `AppModel` for automatic Linked Storage export.
    @ObservationIgnored var activeLinkedProfileProvider: (() -> LinkedStorageProfile?)?
    @ObservationIgnored var linkedProfileLookup: ((String) -> LinkedStorageProfile?)?
    @ObservationIgnored var sourceNameLookup: ((SourceID) -> String)?
    @ObservationIgnored var sourceLookup: ((SourceID) -> SourceManifest?)?

    @ObservationIgnored private var activeTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeTokens: [String: UUID] = [:]
    @ObservationIgnored private var syncTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var queuedRequests: [QueuedDownloadRequest] = []
    @ObservationIgnored private let maxConcurrentDownloads = 3
    @ObservationIgnored private let baseDirectory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
            try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
            Self.excludeFromiCloudBackup(self.baseDirectory)
            Self.excludeFromiCloudBackup(filesDirectory)
            loadIndex()
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.baseDirectory = support.appendingPathComponent("Meine/Downloads", isDirectory: true)
            loadIndexAsync()
        }
    }

    private nonisolated static func excludeFromiCloudBackup(_ url: URL) {
        var mutable = url
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? mutable.setResourceValues(values)
    }

    private func loadIndexAsync() {
        let baseDir = baseDirectory
        let dir = filesDirectory
        let idxURL = indexURL
        Task.detached(priority: .userInitiated) { [weak self] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            Self.excludeFromiCloudBackup(baseDir)
            Self.excludeFromiCloudBackup(dir)
            guard let data = try? Data(contentsOf: idxURL),
                  let decoded = try? JSONDecoder().decode([DownloadedMediaRecord].self, from: data) else {
                return
            }
            let valid = decoded.filter { rec in
                (!rec.localMediaFile.isEmpty && FileManager.default.fileExists(atPath: dir.appendingPathComponent(rec.localMediaFile).path))
                    || (rec.linkedSyncState == .synced && !(rec.linkedRemotePath ?? "").isEmpty)
            }
            let needsPrune = valid.count != decoded.count
            await MainActor.run { [weak self] in
                guard let self else { return }
                if self.records.isEmpty {
                    self.records = valid
                } else {
                    var merged = self.records
                    let existingKeys = Set(merged.map(\.key))
                    for rec in valid where !existingKeys.contains(rec.key) {
                        merged.append(rec)
                    }
                    self.records = merged
                }
                if needsPrune { self.persistIndex() }
            }
        }
    }

    private var filesDirectory: URL {
        baseDirectory.appendingPathComponent("files", isDirectory: true)
    }

    private var indexURL: URL {
        baseDirectory.appendingPathComponent("index.json")
    }

    static func makeKey(sourceID: SourceID, itemID: String) -> String {
        "\(sourceID.rawValue)|\(itemID)"
    }

    private static func safeHash(_ key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.prefix(16).map { String(format: "%02x", $0) }.joined()
    }

    var activeList: [ActiveDownloadJob] {
        activeJobs.values.sorted { $0.title < $1.title }
    }

    var activeCount: Int { activeJobs.count }

    var totalBytes: Int64 {
        records.reduce(0) { $0 + max(0, $1.fileSizeBytes) }
    }

    var formattedTotalSize: String {
        Self.formatBytes(totalBytes)
    }

    nonisolated static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    func status(sourceID: SourceID, itemID: String) -> DownloadItemStatus {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        if let job = activeJobs[key] {
            return .downloading(job.progress)
        }
        if let rec = recordByKey[key] {
            if !rec.localMediaFile.isEmpty || (rec.linkedSyncState == .synced && !(rec.linkedRemotePath ?? "").isEmpty) {
                return .completed
            }
        }
        if let err = failedMessages[key] {
            return .failed(err)
        }
        return .idle
    }

    func isDownloaded(sourceID: SourceID, itemID: String) -> Bool {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key] else { return false }
        return !rec.localMediaFile.isEmpty || (rec.linkedSyncState == .synced && !(rec.linkedRemotePath ?? "").isEmpty)
    }

    func record(forKey key: String) -> DownloadedMediaRecord? {
        _ = records
        return recordByKey[key]
    }

    func localMediaURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], !rec.localMediaFile.isEmpty else { return nil }
        return filesDirectory.appendingPathComponent(rec.localMediaFile)
    }

    /// Returns a deferred `meine-cloud://linked?...` URL when an item was synced in `.linkedOnly` mode (local file reclaimed).
    func linkedPlaybackDeferredURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key],
              rec.localMediaFile.isEmpty,
              rec.linkedSyncState == .synced,
              let profileID = rec.linkedProfileID, !profileID.isEmpty,
              let remotePath = rec.linkedRemotePath, !remotePath.isEmpty else {
            return nil
        }
        return URL(string: CloudStorageRouter.deferredLinkedURL(profileID: profileID, remotePath: remotePath, name: rec.title))
    }

    func localSubtitleURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localSubtitleFileName, !file.isEmpty else { return nil }
        return filesDirectory.appendingPathComponent(file)
    }

    func localLyricURL(sourceID: SourceID, itemID: String) -> (url: URL, ext: String)? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localLyricFile, !file.isEmpty else { return nil }
        return (filesDirectory.appendingPathComponent(file), rec.localLyricExt ?? "lrc")
    }

    func localLyricData(sourceID: SourceID, itemID: String) -> (data: Data, ext: String)? {
        guard let loc = localLyricURL(sourceID: sourceID, itemID: itemID) else { return nil }
        guard let data = try? Data(contentsOf: loc.url), !data.isEmpty else { return nil }
        return (data, loc.ext)
    }

    func localCoverURL(sourceID: SourceID, itemID: String) -> URL? {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localCoverFile, !file.isEmpty else { return nil }
        return filesDirectory.appendingPathComponent(file)
    }

    func isDownloadable(_ item: CatalogItem) -> Bool {
        switch item.kind {
        case .manga:
            if let localPath = item.localArchivePath, !localPath.isEmpty { return false }
            if let d = item.detailURL, !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
            if !item.pageURLs.isEmpty {
                return item.pageURLs.contains { raw in
                    let lower = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
                    return lower.hasPrefix("http://") || lower.hasPrefix("https://")
                }
            }
            if let raw = item.streamURL, let url = MediaLocator.url(for: raw), !url.isFileURL { return true }
            return false
        case .novel:
            if let localPath = item.localArchivePath, !localPath.isEmpty { return false }
            if !item.chapters.isEmpty { return true }
            if let raw = item.streamURL, let url = MediaLocator.url(for: raw), !url.isFileURL { return true }
            return false
        default:
            if MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) { return true }
            guard let raw = item.streamURL, let url = MediaLocator.url(for: raw), !url.isFileURL else { return false }
            return url.pathExtension.lowercased() != "m3u8"
        }
    }

    func download(sourceID: SourceID, item: CatalogItem, source: SourceManifest? = nil, onNotice: ((String) -> Void)? = nil) {
        let key = Self.makeKey(sourceID: sourceID, itemID: item.id)
        if activeJobs[key] != nil { return }
        if isDownloaded(sourceID: sourceID, itemID: item.id) {
            onNotice?("Đã tải sẵn trên máy")
            return
        }
        guard isDownloadable(item) else {
            if let raw = item.streamURL, let url = MediaLocator.url(for: raw), url.pathExtension.lowercased() == "m3u8" {
                onNotice?("Luồng HLS trực tiếp chưa hỗ trợ lưu tệp đơn")
            } else {
                onNotice?("Mục này chưa có tệp để tải")
            }
            return
        }

        failedMessages.removeValue(forKey: key)
        activeJobs[key] = ActiveDownloadJob(
            key: key,
            sourceID: sourceID,
            itemID: item.id,
            title: item.title,
            artist: item.artist,
            kind: item.kind,
            progress: 0.02
        )

        if activeTasks.count >= maxConcurrentDownloads {
            queuedRequests.removeAll { $0.key == key }
            queuedRequests.append(QueuedDownloadRequest(key: key, sourceID: sourceID, item: item, source: source, onNotice: onNotice))
            return
        }

        startDownloadWorker(key: key, sourceID: sourceID, item: item, source: source, onNotice: onNotice)
    }

    private func pumpQueue() {
        while activeTasks.count < maxConcurrentDownloads, !queuedRequests.isEmpty {
            let next = queuedRequests.removeFirst()
            guard activeJobs[next.key] != nil, isDownloadable(next.item) else {
                activeJobs.removeValue(forKey: next.key)
                continue
            }
            startDownloadWorker(key: next.key, sourceID: next.sourceID, item: next.item, source: next.source, onNotice: next.onNotice)
        }
    }

    private func startDownloadWorker(
        key: String,
        sourceID: SourceID,
        item: CatalogItem,
        source: SourceManifest?,
        onNotice: ((String) -> Void)?
    ) {
        let jobToken = UUID()
        activeTokens[key] = jobToken

        let effectiveSource = source ?? sourceLookup?(sourceID)
        let hash = Self.safeHash(key)
        let filesDir = filesDirectory
        let primaryURL = item.streamURL.flatMap { MediaLocator.url(for: $0) }

        let isDirectArchive = primaryURL.map { ["cbz", "zip"].contains($0.pathExtension.lowercased()) } ?? false
        let isMangaPagesMode = item.kind == .manga && !isDirectArchive
        let isInlineNovelMode = item.kind == .novel && primaryURL == nil && !item.chapters.isEmpty

        let preferredExt: String = {
            if isMangaPagesMode { return "cbz" }
            if isInlineNovelMode { return "txt" }
            if let primaryURL {
                if item.kind == .music {
                    return AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: primaryURL)
                }
                let pathExt = primaryURL.pathExtension.lowercased()
                if !pathExt.isEmpty && pathExt.count <= 5 { return pathExt }
            }
            let titleExt = (item.title as NSString).pathExtension.lowercased()
            if !titleExt.isEmpty && titleExt.count <= 5 {
                let allowedExts: Set<String> = ["mp4", "mkv", "mov", "m4v", "webm", "avi", "ts", "flv", "mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "cbz", "zip", "epub", "txt"]
                if allowedExts.contains(titleExt) { return titleExt }
            }
            switch item.kind {
            case .cinema, .shortFilm, .shorts: return "mp4"
            case .manga: return "cbz"
            case .novel: return "txt"
            case .music: return "mp3"
            }
        }()

        let lyricURLString = item.lyricOptions.first(where: { $0.url != nil })?.url ?? item.lyricsURL
        let lyricFormatExt = item.lyricOptions.first(where: { $0.url != nil })?.formatRaw
            ?? lyricURLString.flatMap(LyricParser.formatFromFilename)?.rawValue
            ?? "lrc"
        let coverURLString = item.coverURL
        let subtitleURLString = item.subtitleURL
        let inlineSubtitles = item.subtitles

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                if self.activeTokens[key] == jobToken {
                    self.activeTokens.removeValue(forKey: key)
                    self.activeJobs.removeValue(forKey: key)
                    self.activeTasks.removeValue(forKey: key)
                }
                self.pumpQueue()
            }

            let mediaFileName = "\(hash).\(preferredExt)"
            let mediaDest = filesDir.appendingPathComponent(mediaFileName)
            var downloadedBytes: Int64 = 0
            var succeeded = false

            if isMangaPagesMode {
                // Manga Chapter -> resolve pages -> 4-way concurrent fetch + DRM unscramble -> pack standard .cbz
                let resolvedPages = item.pageURLs.isEmpty
                    ? await MangaChapterPageResolver.resolvePages(for: item, source: effectiveSource)
                    : item.pageURLs
                let rawPages = resolvedPages.filter {
                    MediaLocator.url(for: CuuTruyenDRMDescrambler.splitURLAndDRM($0).0) != nil
                }
                guard !rawPages.isEmpty else {
                    self.failedMessages[key] = "Không tìm thấy trang truyện để tải"
                    onNotice?("Không lấy được danh sách trang của \(item.title)")
                    return
                }

                let packResult: Int64? = await Self.downloadMangaPagesToCBZ(
                    rawPages: rawPages,
                    destination: mediaDest
                ) { [weak self] ratio in
                    Task { @MainActor [weak self] in
                        guard let self, self.activeTokens[key] == jobToken else { return }
                        self.activeJobs[key]?.progress = ratio
                    }
                }
                if let bytes = packResult, bytes > 0 {
                    downloadedBytes = bytes
                    succeeded = true
                }
            } else if isInlineNovelMode {
                // Inline Novel Chapters -> UTF-8 .txt archive
                let chapters = item.chapters
                let wroteBytes: Int64? = await Task.detached(priority: .utility) {
                    var lines: [String] = []
                    lines.reserveCapacity(chapters.count * 3)
                    for (idx, ch) in chapters.enumerated() {
                        lines.append("# \(ch.title.isEmpty ? "Chương \(idx + 1)" : ch.title)")
                        lines.append("")
                        lines.append(ch.body)
                        lines.append("")
                    }
                    guard let data = lines.joined(separator: "\n").data(using: .utf8), !data.isEmpty else {
                        return nil
                    }
                    try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                    do {
                        try data.write(to: mediaDest, options: .atomic)
                        return Int64(data.count)
                    } catch {
                        return nil
                    }
                }.value
                if let wroteBytes, wroteBytes > 0 {
                    downloadedBytes = wroteBytes
                    succeeded = true
                }
            } else if let primaryURL {
                let candidates: [URL] = {
                    var list: [URL] = [primaryURL]
                    for mirror in item.mirrors {
                        if let mURL = MediaLocator.url(for: mirror), !list.contains(mURL) {
                            list.append(mURL)
                        }
                    }
                    if let fileID = DrivePublicResolver.extractFileID(from: primaryURL) {
                        if let alt1 = DrivePublicResolver.directDownload(fileID: fileID), !list.contains(alt1) {
                            list.append(alt1)
                        }
                        if let alt2 = DrivePublicResolver.legacyFallbackDownload(fileID: fileID), !list.contains(alt2) {
                            list.append(alt2)
                        }
                    }
                    return list
                }()

                if primaryURL.isFileURL {
                    let copied: Int64? = await Task.detached(priority: .userInitiated) {
                        let accessed = primaryURL.startAccessingSecurityScopedResource()
                        defer { if accessed { primaryURL.stopAccessingSecurityScopedResource() } }
                        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                        try? FileManager.default.removeItem(at: mediaDest)
                        do {
                            try FileManager.default.copyItem(at: primaryURL, to: mediaDest)
                            let attrs = try? FileManager.default.attributesOfItem(atPath: mediaDest.path)
                            let size = (attrs?[.size] as? Int64) ?? 0
                            if size <= 0 {
                                try? FileManager.default.removeItem(at: mediaDest)
                                return nil
                            }
                            return size
                        } catch {
                            try? FileManager.default.removeItem(at: mediaDest)
                            return nil
                        }
                    }.value
                    if let copied, copied > 0 {
                        downloadedBytes = copied
                        succeeded = true
                    }
                } else {
                    for candidate in candidates {
                        guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                        var effectiveCandidate = candidate
                        if MeineMusicUpstreamEngine.isTrackScheme(effectiveCandidate.absoluteString) {
                            let quality = MeineMusicQuality(rawValue: UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? "") ?? .high320
                            let ups = source?.upstreams ?? []
                            guard let resolvedMusic = await MeineMusicUpstreamEngine.resolveTrackStream(
                                trackURL: effectiveCandidate.absoluteString,
                                preferredQuality: quality,
                                installedUpstreams: ups,
                                forceRefresh: true
                            ), let directURL = MediaLocator.url(for: resolvedMusic.streamURL) else {
                                self.failedMessages[key] = "Không lấy được đường dẫn tải cho bài hát này."
                                continue
                            }
                            if HLSAdCleaner.isHLSURL(directURL) {
                                self.failedMessages[key] = "Nguồn này phát qua luồng HLS (.m3u8) chưa hỗ trợ tải tệp đơn."
                                continue
                            }
                            if !resolvedMusic.headers.isEmpty {
                                if let h = directURL.host {
                                    CloudHTTPAuthRegistry.shared.register(
                                        host: h,
                                        headers: resolvedMusic.headers,
                                        allowHTTP: directURL.scheme?.lowercased() == "http",
                                        sourceID: sourceID.rawValue
                                    )
                                }
                                CloudHTTPAuthRegistry.shared.register(
                                    urlPrefix: resolvedMusic.streamURL,
                                    headers: resolvedMusic.headers,
                                    sourceID: sourceID.rawValue
                                )
                            }
                            effectiveCandidate = directURL
                        }
                        if CloudDriveResolver.isDeferredCloudURL(effectiveCandidate) {
                            let resolvedDeferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(
                                effectiveCandidate,
                                sourceIDKey: sourceID.rawValue
                            )
                            guard resolvedDeferred.errorMessage == nil else {
                                self.failedMessages[key] = resolvedDeferred.errorMessage
                                continue
                            }
                            effectiveCandidate = resolvedDeferred.url
                        }
                        if DrivePublicResolver.isGoogleDriveDownloadURL(effectiveCandidate) {
                            let resolvedDrive = await DrivePublicResolver.resolveDirectPlayableURL(
                                for: effectiveCandidate,
                                filenameHint: item.title,
                                badgeHint: item.badge
                            )
                            guard resolvedDrive.errorMessage == nil else {
                                self.failedMessages[key] = resolvedDrive.errorMessage
                                continue
                            }
                            effectiveCandidate = resolvedDrive.url
                        }
                        guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                        var req = URLRequest(url: effectiveCandidate)
                        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                        CloudHTTPAuthRegistry.shared.apply(to: &req)
                        let delegate = DownloadProgressDelegate { [weak self] progress in
                            Task { @MainActor [weak self] in
                                guard let self, self.activeTokens[key] == jobToken else { return }
                                self.activeJobs[key]?.progress = progress
                            }
                        }
                        let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: effectiveCandidate)
                        do {
                            let (tmpURL, resp) = try await delegate.perform(request: req, useSignedInDriveSession: useSignedInDrive)
                            if useSignedInDrive {
                                GoogleDriveAuthSession.shared.persistCurrentCookiesDebounced()
                            }
                            guard !Task.isCancelled, self.activeTokens[key] == jobToken else {
                                try? FileManager.default.removeItem(at: tmpURL)
                                return
                            }
                            if let http = resp as? HTTPURLResponse {
                                guard (200..<300).contains(http.statusCode) else {
                                    try? FileManager.default.removeItem(at: tmpURL)
                                    continue
                                }
                                if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(), ct.contains("text/html") {
                                    try? FileManager.default.removeItem(at: tmpURL)
                                    continue
                                }
                            }
                            let moveResult: (ok: Bool, bytes: Int64) = await Task.detached(priority: .utility) {
                                defer { try? FileManager.default.removeItem(at: tmpURL) }
                                if Self.looksLikeHTMLFile(at: tmpURL) { return (false, 0) }
                                let tmpAttrs = try? FileManager.default.attributesOfItem(atPath: tmpURL.path)
                                let tmpSize = (tmpAttrs?[.size] as? Int64) ?? 0
                                guard tmpSize > 512 else { return (false, 0) }
                                try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                                try? FileManager.default.removeItem(at: mediaDest)
                                do {
                                    try FileManager.default.moveItem(at: tmpURL, to: mediaDest)
                                    return (true, tmpSize)
                                } catch {
                                    return (false, 0)
                                }
                            }.value
                            guard moveResult.ok else { continue }
                            downloadedBytes = moveResult.bytes
                            succeeded = true
                            break
                        } catch {
                            continue
                        }
                    }
                }
            }

            guard !Task.isCancelled, self.activeTokens[key] == jobToken else {
                await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: mediaDest) }.value
                return
            }
            guard succeeded else {
                self.failedMessages[key] = "Không tải được tệp"
                onNotice?("Không tải được \(item.title)")
                return
            }

            // Companion synced lyric, subtitle sidecar & cover writes performed completely off MainActor
            var savedLyricFile: String?
            var savedLyricExt: String?
            if let inline = item.lyrics, !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let lName = "\(hash).\(lyricFormatExt)"
                let lDest = filesDir.appendingPathComponent(lName)
                let wrote = await Task.detached(priority: .utility) { () -> Bool in
                    guard let data = inline.data(using: .utf8) else { return false }
                    return (try? data.write(to: lDest, options: .atomic)) != nil
                }.value
                if wrote {
                    savedLyricFile = lName
                    savedLyricExt = lyricFormatExt
                }
            } else if let lyricURLString, let lURL = MediaLocator.url(for: lyricURLString) {
                if let data = await Self.fetchAuxiliaryData(from: lURL, sourceIDKey: sourceID.rawValue), !data.isEmpty {
                    guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                    let lName = "\(hash).\(lyricFormatExt)"
                    let lDest = filesDir.appendingPathComponent(lName)
                    let wrote = await Task.detached(priority: .utility) {
                        (try? data.write(to: lDest, options: .atomic)) != nil
                    }.value
                    if wrote {
                        savedLyricFile = lName
                        savedLyricExt = lyricFormatExt
                    }
                }
            }

            // Companion Cinema subtitle sidecar (.srt / .vtt / .ass)
            var savedSubtitleFile: String?
            if let inlineSubtitles, !inlineSubtitles.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let sName = "\(hash).srt"
                let sDest = filesDir.appendingPathComponent(sName)
                let wrote = await Task.detached(priority: .utility) { () -> Bool in
                    guard let data = inlineSubtitles.data(using: .utf8) else { return false }
                    return (try? data.write(to: sDest, options: .atomic)) != nil
                }.value
                if wrote { savedSubtitleFile = sName }
            } else if let subtitleURLString, let sURL = MediaLocator.url(for: subtitleURLString) {
                if let data = await Self.fetchAuxiliaryData(from: sURL, sourceIDKey: sourceID.rawValue), !data.isEmpty {
                    guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                    let rawExt = sURL.pathExtension.lowercased()
                    let subExt = ["srt", "vtt", "ass", "ssa"].contains(rawExt) ? rawExt : "srt"
                    let sName = "\(hash).\(subExt)"
                    let sDest = filesDir.appendingPathComponent(sName)
                    let wrote = await Task.detached(priority: .utility) {
                        (try? data.write(to: sDest, options: .atomic)) != nil
                    }.value
                    if wrote { savedSubtitleFile = sName }
                }
            }

            var savedCoverFile: String?
            if let coverURLString, let cURL = MediaLocator.url(for: coverURLString) {
                if let data = await Self.fetchAuxiliaryData(from: cURL, sourceIDKey: sourceID.rawValue), !data.isEmpty {
                    guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                    let cName = "\(hash)_cover.jpg"
                    let cDest = filesDir.appendingPathComponent(cName)
                    let wrote = await Task.detached(priority: .utility) {
                        (try? data.write(to: cDest, options: .atomic)) != nil
                    }.value
                    if wrote { savedCoverFile = cName }
                }
            }

            let mediaStillExists = await Task.detached(priority: .utility) {
                FileManager.default.fileExists(atPath: mediaDest.path)
            }.value

            guard !Task.isCancelled,
                  self.activeTokens[key] == jobToken,
                  mediaStillExists else {
                let lyricToClean = savedLyricFile
                let coverToClean = savedCoverFile
                let subToClean = savedSubtitleFile
                await Task.detached(priority: .utility) {
                    if let lyricToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(lyricToClean)) }
                    if let coverToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(coverToClean)) }
                    if let subToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(subToClean)) }
                }.value
                return
            }

            let activeLinked = self.activeLinkedProfileProvider?()
            let shouldAutoSync = activeLinked?.autoUploadOnDownload == true

            let record = DownloadedMediaRecord(
                key: key,
                sourceID: sourceID,
                itemID: item.id,
                title: item.title,
                subtitle: item.subtitle,
                artist: item.artist,
                kind: item.kind,
                symbol: item.symbol,
                badge: item.badge,
                localMediaFile: mediaFileName,
                localLyricFile: savedLyricFile,
                localLyricExt: savedLyricExt,
                localCoverFile: savedCoverFile,
                localSubtitleFileName: savedSubtitleFile,
                fileSizeBytes: downloadedBytes,
                downloadedAt: Date(),
                linkedProfileID: shouldAutoSync ? activeLinked?.id : nil,
                linkedRemotePath: nil,
                linkedSyncStateRaw: shouldAutoSync ? LinkedSyncState.uploading.rawValue : LinkedSyncState.none.rawValue,
                linkedSyncError: nil
            )
            self.records.removeAll { $0.key == key }
            self.records.insert(record, at: 0)
            self.persistIndex()
            onNotice?(shouldAutoSync ? "Đã tải \(item.title) · Đang đồng bộ kho" : "Đã tải \(item.title)")

            if let profile = activeLinked, profile.autoUploadOnDownload {
                self.scheduleLinkedSync(
                    key: key,
                    profile: profile,
                    workTitle: item.seriesTitle ?? item.album,
                    onNotice: onNotice
                )
            }
        }

        activeTasks[key] = task
    }

    /// Manually triggers or retries uploading a downloaded item to the active (or recorded) Linked Storage Vault.
    func retryLinkedSync(key: String, onNotice: ((String) -> Void)? = nil) {
        guard let rec = recordByKey[key] else { return }
        let profile = activeLinkedProfileProvider?()
            ?? rec.linkedProfileID.flatMap { linkedProfileLookup?($0) }
        guard let profile else {
            onNotice?("Chưa liên kết kho lưu trữ trong Cài đặt → Bộ nhớ đệm")
            return
        }
        guard !rec.localMediaFile.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            onNotice?("Không còn tệp cục bộ trên máy để đẩy lại")
            return
        }
        let localURL = filesDirectory.appendingPathComponent(rec.localMediaFile)
        guard FileManager.default.fileExists(atPath: localURL.path) else {
            onNotice?("Không còn tệp cục bộ trên máy để đẩy lại")
            return
        }
        updateRecord(key: key) { r in
            r.linkedProfileID = profile.id
            r.linkedSyncStateRaw = LinkedSyncState.uploading.rawValue
            r.linkedSyncError = nil
        }
        scheduleLinkedSync(key: key, profile: profile, workTitle: rec.artist, onNotice: onNotice)
    }

    private func scheduleLinkedSync(
        key: String,
        profile: LinkedStorageProfile,
        workTitle: String?,
        onNotice: ((String) -> Void)?
    ) {
        syncTasks[key]?.cancel()
        guard let rec = recordByKey[key], !rec.localMediaFile.isEmpty else { return }
        let localMediaURL = filesDirectory.appendingPathComponent(rec.localMediaFile)
        let localSubURL = rec.localSubtitleFileName.flatMap { $0.isEmpty ? nil : filesDirectory.appendingPathComponent($0) }
        let ext = localMediaURL.pathExtension.isEmpty ? "bin" : localMediaURL.pathExtension
        let sourceName = sourceNameLookup?(rec.sourceID) ?? "Meine"
        let relPath = LinkedStoragePathBuilder.relativePath(
            sourceName: sourceName,
            workTitle: workTitle,
            itemTitle: rec.title,
            ext: ext
        )
        let secret = LinkedStorageVault.load(for: profile.id)
        linkedSyncProgress[key] = 0.02

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.syncTasks.removeValue(forKey: key)
                self.linkedSyncProgress.removeValue(forKey: key)
            }

            var lastError: Error?
            var uploadedPath: String?
            let backoffNanos: [UInt64] = [0, 1_000_000_000, 3_000_000_000]

            for attempt in 0..<backoffNanos.count {
                guard !Task.isCancelled else { return }
                if backoffNanos[attempt] > 0 {
                    try? await Task.sleep(nanoseconds: backoffNanos[attempt])
                }
                guard !Task.isCancelled else { return }
                do {
                    let remote = try await LinkedStorageExporter.shared.upload(
                        localFileURL: localMediaURL,
                        relativePath: relPath,
                        profile: profile,
                        secret: secret,
                        onProgress: { [weak self] ratio in
                            Task { @MainActor [weak self] in
                                self?.linkedSyncProgress[key] = ratio
                            }
                        }
                    )
                    if let localSubURL, FileManager.default.fileExists(atPath: localSubURL.path) {
                        let subExt = localSubURL.pathExtension.isEmpty ? "srt" : localSubURL.pathExtension
                        let subRelPath = LinkedStoragePathBuilder.relativePath(
                            sourceName: sourceName,
                            workTitle: workTitle,
                            itemTitle: rec.title,
                            ext: subExt
                        )
                        _ = try? await LinkedStorageExporter.shared.upload(
                            localFileURL: localSubURL,
                            relativePath: subRelPath,
                            profile: profile,
                            secret: secret
                        )
                    }
                    uploadedPath = remote
                    break
                } catch {
                    lastError = error
                }
            }

            guard !Task.isCancelled else { return }
            if let uploadedPath {
                let cleanedLocal = profile.policy == .linkedOnly
                if cleanedLocal {
                    let subToRemove = localSubURL
                    let lyricToRemove = rec.localLyricFile.flatMap { $0.isEmpty ? nil : self.filesDirectory.appendingPathComponent($0) }
                    await Task.detached(priority: .utility) {
                        try? FileManager.default.removeItem(at: localMediaURL)
                        if let subToRemove { try? FileManager.default.removeItem(at: subToRemove) }
                        if let lyricToRemove { try? FileManager.default.removeItem(at: lyricToRemove) }
                    }.value
                }
                self.updateRecord(key: key) { r in
                    r.linkedProfileID = profile.id
                    r.linkedRemotePath = uploadedPath
                    r.linkedSyncStateRaw = LinkedSyncState.synced.rawValue
                    r.linkedSyncError = nil
                    if cleanedLocal {
                        r.localMediaFile = ""
                        r.fileSizeBytes = 0
                        r.localSubtitleFileName = nil
                        r.localLyricFile = nil
                    }
                }
                onNotice?("Đã đồng bộ \(rec.title) lên \(profile.name)")
            } else {
                let errMsg = lastError?.localizedDescription ?? "Đồng bộ thất bại"
                self.updateRecord(key: key) { r in
                    r.linkedProfileID = profile.id
                    r.linkedSyncStateRaw = LinkedSyncState.failed.rawValue
                    r.linkedSyncError = errMsg
                }
            }
        }
        syncTasks[key] = task
    }

    private func updateRecord(key: String, mutate: (inout DownloadedMediaRecord) -> Void) {
        guard let idx = records.firstIndex(where: { $0.key == key }) else { return }
        var copy = records[idx]
        mutate(&copy)
        records[idx] = copy
        persistIndex()
    }

    private nonisolated static func downloadMangaPagesToCBZ(
        rawPages: [String],
        destination: URL,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Int64? {
        let total = rawPages.count
        guard total > 0 else { return nil }

        let downloadedPages: [(Int, String, Data)] = await withTaskGroup(of: (Int, String, Data)?.self) { group in
            var results: [(Int, String, Data)] = []
            results.reserveCapacity(total)
            var nextIdx = 0
            let maxParallel = min(4, total)

            func enqueue(_ idx: Int, into group: inout TaskGroup<(Int, String, Data)?>) {
                let rawPage = rawPages[idx]
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    let (cleanURLString, drmToken) = CuuTruyenDRMDescrambler.splitURLAndDRM(rawPage)
                    guard let url = MediaLocator.url(for: cleanURLString) else { return nil }

                    let extRaw = url.pathExtension.lowercased()
                    let baseExt = ["jpg", "jpeg", "png", "webp", "heic", "avif"].contains(extRaw) ? extRaw : "jpg"

                    func maybeUnscramble(_ data: Data) -> (data: Data, ext: String)? {
                        guard let drmToken, !drmToken.isEmpty else {
                            return (data, baseExt)
                        }
                        return autoreleasepool {
                            let cfData = data as CFData
                            let srcOpts: [CFString: Any] = [kCGImageSourceShouldCache: false]
                            let imgOpts: [CFString: Any] = [
                                kCGImageSourceShouldCache: false,
                                kCGImageSourceShouldCacheImmediately: false
                            ]
                            guard let src = CGImageSourceCreateWithData(cfData, srcOpts as CFDictionary),
                                  let cg = CGImageSourceCreateImageAtIndex(src, 0, imgOpts as CFDictionary),
                                  let unscrambled = CuuTruyenDRMDescrambler.unscramble(
                                      image: cg,
                                      drmDataBase64: drmToken,
                                      maxPixelWidth: cg.width
                                  ) else {
                                return nil
                            }
                            let uti = (CGImageSourceGetType(src) as String?)?.lowercased() ?? ""
                            let isPNGHeader = data.count >= 4
                                && data[0] == 0x89 && data[1] == 0x50 && data[2] == 0x4E && data[3] == 0x47
                            let isMonochrome = (cg.colorSpace?.model == .monochrome)
                                || (cg.bitsPerPixel <= 16 && cg.alphaInfo == .none)
                            let preferLosslessPNG = isPNGHeader || uti.contains("png") || isMonochrome || baseExt == "png"
                            let ui = UIImage(cgImage: unscrambled)
                            if preferLosslessPNG, let png = ui.pngData() {
                                return (png, "png")
                            }
                            if let jpg = ui.jpegData(compressionQuality: 0.96) {
                                return (jpg, "jpg")
                            }
                            return nil
                        }
                    }

                    if url.isFileURL {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        guard let data = try? Data(contentsOf: url), !data.isEmpty,
                              let resolved = maybeUnscramble(data) else { return nil }
                        let entryName = String(format: "%04d.%@", idx + 1, resolved.ext)
                        return (idx, entryName, resolved.data)
                    }
                    if let cached = MangaPageDiskCache.read(for: cleanURLString),
                       MangaPageDiskCache.isValidImageData(cached),
                       let resolved = maybeUnscramble(cached) {
                        let entryName = String(format: "%04d.%@", idx + 1, resolved.ext)
                        return (idx, entryName, resolved.data)
                    }

                    let inferredReferer = LiveMangaSourceEngine.inferredCDNReferer(for: url)
                    let upgraded = MangaImageURLUpgrader.upgrade(url.absoluteString, referer: inferredReferer)
                    let primaryURL = URL(string: upgraded.primaryURL) ?? url

                    func fetchRawImage(_ targetURL: URL) async -> Data? {
                        var req = URLRequest(url: targetURL)
                        req.timeoutInterval = 20
                        CloudHTTPAuthRegistry.shared.apply(to: &req)
                        if req.value(forHTTPHeaderField: "User-Agent") == nil {
                            req.setValue(LiveMangaSourceEngine.userAgent(for: targetURL), forHTTPHeaderField: "User-Agent")
                        }
                        if req.value(forHTTPHeaderField: "Referer") == nil {
                            if let inferredReferer, !inferredReferer.isEmpty {
                                req.setValue(inferredReferer, forHTTPHeaderField: "Referer")
                            } else if let host = targetURL.host?.lowercased(), !host.contains("mangadex") {
                                req.setValue("https://\(host)/", forHTTPHeaderField: "Referer")
                            }
                        }
                        if req.value(forHTTPHeaderField: "Accept") == nil {
                            req.setValue("image/avif,image/webp,image/apng,image/*,*/*;q=0.8", forHTTPHeaderField: "Accept")
                        }
                        guard let (data, resp) = try? await MeineNetwork.mangaPageSession.data(for: req),
                              let http = resp as? HTTPURLResponse,
                              (200..<300).contains(http.statusCode),
                              MangaPageDiskCache.isValidImageData(data, contentType: http.value(forHTTPHeaderField: "Content-Type")) else {
                            return nil
                        }
                        return data
                    }

                    var fetchedData = await fetchRawImage(primaryURL)
                    if fetchedData == nil,
                       let fallbackStr = upgraded.fallbackOriginalURL,
                       let fallbackURL = URL(string: fallbackStr) {
                        fetchedData = await fetchRawImage(fallbackURL)
                    }
                    guard let data = fetchedData,
                          let resolved = maybeUnscramble(data) else {
                        return nil
                    }
                    MangaPageDiskCache.write(data, for: cleanURLString)
                    let entryName = String(format: "%04d.%@", idx + 1, resolved.ext)
                    return (idx, entryName, resolved.data)
                }
            }

            while nextIdx < maxParallel {
                enqueue(nextIdx, into: &group)
                nextIdx += 1
            }

            var completed = 0
            for await item in group {
                completed += 1
                onProgress(0.05 + (Double(completed) / Double(total)) * 0.85)
                if let item {
                    results.append(item)
                }
                if nextIdx < total && !Task.isCancelled {
                    enqueue(nextIdx, into: &group)
                    nextIdx += 1
                }
            }
            return results
        }

        guard !Task.isCancelled, !downloadedPages.isEmpty else { return nil }
        let ordered = downloadedPages
            .sorted { $0.0 < $1.0 }
            .map { (name: $0.1, data: $0.2) }

        return await Task.detached(priority: .utility) { () -> Int64? in
            do {
                try ZIPStoreWriter.writeArchive(entries: ordered, to: destination)
                let attrs = try? FileManager.default.attributesOfItem(atPath: destination.path)
                let size = (attrs?[.size] as? Int64) ?? 0
                guard size > 0 else {
                    try? FileManager.default.removeItem(at: destination)
                    return nil
                }
                onProgress(0.98)
                return size
            } catch {
                try? FileManager.default.removeItem(at: destination)
                return nil
            }
        }.value
    }

    func downloadPlaylist(entries: [(sourceID: SourceID, item: CatalogItem)], onNotice: ((String) -> Void)? = nil) {
        let eligible = entries.filter { entry in
            let key = Self.makeKey(sourceID: entry.sourceID, itemID: entry.item.id)
            return isDownloadable(entry.item)
                && !isDownloaded(sourceID: entry.sourceID, itemID: entry.item.id)
                && activeJobs[key] == nil
        }
        guard !eligible.isEmpty else {
            let anyDownloading = entries.contains { activeJobs[Self.makeKey(sourceID: $0.sourceID, itemID: $0.item.id)] != nil }
            onNotice?(anyDownloading ? "Danh sách đang được tải về" : "Tất cả mục hỗ trợ đã có trên máy")
            return
        }
        onNotice?("Đang tải \(eligible.count) mục về máy")
        for entry in eligible {
            download(sourceID: entry.sourceID, item: entry.item)
        }
    }

    func cancel(key: String) {
        queuedRequests.removeAll { $0.key == key }
        activeTokens.removeValue(forKey: key)
        activeTasks[key]?.cancel()
        activeTasks.removeValue(forKey: key)
        syncTasks[key]?.cancel()
        syncTasks.removeValue(forKey: key)
        activeJobs.removeValue(forKey: key)
        pumpQueue()
    }

    func delete(key: String) {
        cancel(key: key)
        if let rec = records.first(where: { $0.key == key }) {
            let files = [rec.localMediaFile, rec.localLyricFile, rec.localCoverFile, rec.localSubtitleFileName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") }
            for f in files {
                try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(f))
            }
        }
        records.removeAll { $0.key == key }
        failedMessages.removeValue(forKey: key)
        linkedSyncProgress.removeValue(forKey: key)
        persistIndex()
    }

    func deleteAll() {
        queuedRequests.removeAll()
        activeTokens.removeAll()
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        for task in syncTasks.values { task.cancel() }
        syncTasks.removeAll()
        activeJobs.removeAll()
        failedMessages.removeAll()
        linkedSyncProgress.removeAll()
        let dir = filesDirectory
        Self.indexIOQueue.async {
            if let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
                for f in files { try? FileManager.default.removeItem(at: f) }
            }
        }
        records.removeAll()
        persistIndex()
    }

    private nonisolated static let indexIOQueue = DispatchQueue(label: "meine.downloads.index.io", qos: .utility)

    /// Test helper & offline record insertion for deterministic unit tests.
    func registerDownloadedRecord(_ record: DownloadedMediaRecord) {
        records.removeAll { $0.key == record.key }
        records.insert(record, at: 0)
        persistIndex(synchronous: true)
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DownloadedMediaRecord].self, from: data) else {
            records = []
            return
        }
        let valid = decoded.filter { rec in
            (!rec.localMediaFile.isEmpty && FileManager.default.fileExists(atPath: filesDirectory.appendingPathComponent(rec.localMediaFile).path))
                || (rec.linkedSyncState == .synced && !(rec.linkedRemotePath ?? "").isEmpty)
        }
        records = valid
        if valid.count != decoded.count {
            persistIndex()
        }
    }

    private func persistIndex(synchronous: Bool = false) {
        let snapshot = records
        let dir = filesDirectory
        let targetURL = indexURL
        let work: @Sendable () -> Void = {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            if let data = try? JSONEncoder().encode(snapshot) {
                try? data.write(to: targetURL, options: .atomic)
            }
        }
        if synchronous {
            Self.indexIOQueue.sync(execute: work)
        } else {
            Self.indexIOQueue.async(execute: work)
        }
    }

    private nonisolated static func looksLikeHTMLFile(at url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let head = (try? fh.read(upToCount: 96)) ?? Data()
        guard let text = String(data: head, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() else {
            return false
        }
        return text.hasPrefix("<!doctype html") || text.hasPrefix("<html")
    }

    private nonisolated static func fetchAuxiliaryData(from url: URL, sourceIDKey: String? = nil) async -> Data? {
        if url.isFileURL {
            return await Task.detached(priority: .utility) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }.value
        }
        let isDeferredCloud = CloudDriveResolver.isDeferredCloudURL(url)
        var effectiveURL = url
        if isDeferredCloud {
            let resolved = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, sourceIDKey: sourceIDKey)
            guard resolved.errorMessage == nil else { return nil }
            effectiveURL = resolved.url
        }
        var urls: [URL] = [effectiveURL]
        if let id = DrivePublicResolver.extractFileID(from: effectiveURL) {
            if let a = DrivePublicResolver.directDownload(fileID: id), !urls.contains(a) { urls.append(a) }
            if let b = DrivePublicResolver.legacyFallbackDownload(fileID: id), !urls.contains(b) { urls.append(b) }
        }
        for candidate in urls {
            guard !Task.isCancelled else { return nil }
            let useSignedInDrive = await DrivePublicResolver.shouldUseSignedInSession(for: candidate)
            let activeSession = useSignedInDrive ? GoogleDriveAuthSession.shared.dataSession : MeineNetwork.apiSession
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 15
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if var (data, resp) = try? await activeSession.data(for: req),
               var http = resp as? HTTPURLResponse {
                if isDeferredCloud && (http.statusCode == 401 || http.statusCode == 403 || http.statusCode == 410) {
                    let refreshed = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(url, sourceIDKey: sourceIDKey, forceRefresh: true)
                    if refreshed.errorMessage == nil {
                        var retryReq = URLRequest(url: refreshed.url)
                        retryReq.timeoutInterval = 15
                        retryReq.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                        CloudHTTPAuthRegistry.shared.apply(to: &retryReq)
                        if let (retryData, retryResp) = try? await MeineNetwork.apiSession.data(for: retryReq),
                           let retryHTTP = retryResp as? HTTPURLResponse {
                            data = retryData
                            http = retryHTTP
                        }
                    }
                }
                if (200..<300).contains(http.statusCode),
                   !data.isEmpty,
                   !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
                    return data
                }
            }
        }
        return nil
    }
}

/// Crisp determinate circular ring for download progress (replaces iOS indeterminate `.circular` spinner).
struct DownloadProgressRing: View {
    var progress: Double
    var tint: Color
    var size: CGFloat = 22
    var lineWidth: CGFloat = 2.5

    var body: some View {
        ZStack {
            Circle()
                .stroke(tint.opacity(0.22), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: min(max(progress, 0.05), 1.0))
                .stroke(tint, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .frame(width: size, height: size)
    }
}

// MARK: - Clean, Uncluttered Offline Downloads Panel (Used inside VaultView)

struct DownloadsManagerSectionView: View {
    @Environment(AppModel.self) private var app
    var filterKind: MediaKind? = nil
    @State private var confirmClearAll = false

    var body: some View {
        let active = app.downloads.activeList.filter { filterKind == nil || $0.kind == filterKind }
        let recs = app.downloads.records.filter { filterKind == nil || $0.kind == filterKind }
        let totalFormatted = app.downloads.formattedTotalSize

        VStack(alignment: .leading, spacing: 14) {
            // Active Linked Storage Vault status banner
            if let linked = app.activeLinkedStorageProfile {
                HStack(spacing: 10) {
                    Image(systemName: linked.kind.symbol)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                        .frame(width: 34, height: 34)
                        .background(app.theme.filledAccentColor.opacity(0.14), in: Circle())
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 6) {
                            Text("Kho liên kết: \(linked.name)")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(app.theme.inkColor)
                                .lineLimit(1)
                            Text(linked.policy == .linkedOnly ? "Chỉ kho" : "Lưu kép")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(app.theme.filledAccentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(app.theme.filledAccentColor.opacity(0.14), in: Capsule())
                        }
                        Text(linked.summarySubtitle)
                            .font(.caption2)
                            .foregroundStyle(app.theme.secondaryInkColor)
                            .lineLimit(1)
                    }
                    Spacer(minLength: 4)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 10)
                .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.filledAccentColor.opacity(0.28))
            }

            // Clean storage header bar
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.circle.fill")
                    .font(.title3)
                    .foregroundStyle(app.theme.filledAccentColor)
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(app.downloads.records.count) tệp đã lưu offline")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Dung lượng: \(totalFormatted)")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                }
                Spacer()
                if !app.downloads.records.isEmpty {
                    Button {
                        HapticTap.light()
                        confirmClearAll = true
                    } label: {
                        Text("Xoá hết")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.red)
                            .padding(.horizontal, 14)
                            .frame(minWidth: 44, minHeight: 44)
                            .background(Color.red.opacity(0.12), in: app.theme.pillShape())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .meineSurface(.scrollCard, cornerRadius: 20, border: app.theme.hairlineBorderColor)

            // Active progress rows
            if !active.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Đang tải (\(active.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)

                    ForEach(active) { job in
                        HStack(spacing: 12) {
                            DownloadProgressRing(progress: job.progress, tint: app.theme.filledAccentColor)
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text(job.title)
                                        .font(.subheadline.weight(.semibold))
                                        .foregroundStyle(app.theme.inkColor)
                                        .lineLimit(1)
                                    Spacer()
                                    Text("\(Int((job.progress * 100).rounded()))%")
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(app.theme.secondaryInkColor)
                                }
                                ProgressView(value: job.progress)
                                    .tint(app.theme.filledAccentColor)
                            }
                            Button {
                                HapticTap.light()
                                app.downloads.cancel(key: job.key)
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .frame(width: 44, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Hủy tải \(job.title)")
                        }
                        .padding(.leading, 14)
                        .padding(.trailing, 4)
                        .padding(.vertical, 8)
                        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
                    }
                }
            }

            // Completed offline items
            if recs.isEmpty && active.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "arrow.down.circle")
                        .font(.system(size: 38, weight: .ultraLight))
                        .foregroundStyle(app.theme.secondaryInkColor)
                    Text("Chưa có mục tải về")
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(app.theme.inkColor)
                    Text("Tải phim, nhạc, truyện tranh (.cbz) hoặc truyện chữ để xem offline hoặc đẩy lên kho lưu trữ liên kết.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else if !recs.isEmpty {
                LazyVStack(spacing: 9) {
                    ForEach(recs) { rec in
                        HStack(spacing: 10) {
                            NavigationLink(value: Route.item(rec.sourceID.rawValue, rec.itemID)) {
                                HStack(spacing: 12) {
                                    let coverURL = app.downloads.localCoverURL(sourceID: rec.sourceID, itemID: rec.itemID)?.absoluteString
                                        ?? app.item(sourceID: rec.sourceID, itemID: rec.itemID)?.coverURL
                                    ZStack {
                                        app.theme.controlShape()
                                            .fill(app.theme.filledAccentColor.opacity(0.20))
                                        CachedCoverImage(urlString: coverURL, fallbackSymbol: rec.symbol, maxPixelSize: 144)
                                            .clipShape(app.theme.controlShape())
                                    }
                                    .frame(width: 46, height: 46)

                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(rec.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.inkColor)
                                            .lineLimit(1)
                                        HStack(spacing: 6) {
                                            Text("\(rec.artist ?? rec.kind.accessibilityName) · \(OfflineDownloadManager.formatBytes(rec.fileSizeBytes))")
                                                .font(.caption)
                                                .foregroundStyle(app.theme.secondaryInkColor)
                                                .lineLimit(1)
                                            linkedSyncBadge(for: rec)
                                        }
                                    }
                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(TactileCardButtonStyle())

                            if app.activeLinkedStorageProfile != nil,
                               rec.linkedSyncState == .failed || rec.linkedSyncState == .none {
                                Button {
                                    HapticTap.light()
                                    app.downloads.retryLinkedSync(key: rec.key) { msg in
                                        app.showHUD(msg)
                                    }
                                } label: {
                                    Image(systemName: rec.linkedSyncState == .failed ? "arrow.clockwise.icloud.fill" : "icloud.and.arrow.up")
                                        .font(.subheadline)
                                        .foregroundStyle(rec.linkedSyncState == .failed ? .orange : app.theme.filledAccentColor)
                                        .frame(width: 38, height: 44)
                                        .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Đẩy \(rec.title) lên kho lưu trữ")
                            }

                            Button {
                                HapticTap.light()
                                app.downloads.delete(key: rec.key)
                                app.showHUD("Đã xoá tệp tải về")
                            } label: {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .frame(width: 40, height: 44)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Xoá bản tải về \(rec.title)")
                        }
                        .padding(.leading, 12)
                        .padding(.trailing, 4)
                        .padding(.vertical, 8)
                        .meineSurface(.scrollCard, cornerRadius: 18, border: app.theme.hairlineBorderColor)
                    }
                }
            }
        }
        .alert("Xoá toàn bộ mục tải về?", isPresented: $confirmClearAll) {
            Button("Xoá tất cả", role: .destructive) {
                app.downloads.deleteAll()
                app.showHUD("Đã giải phóng bộ nhớ tải về")
            }
            Button("Huỷ", role: .cancel) {}
        } message: {
            Text("Giải phóng \(totalFormatted) dữ liệu lưu ngoại tuyến trên thiết bị.")
        }
    }

    @ViewBuilder
    private func linkedSyncBadge(for rec: DownloadedMediaRecord) -> some View {
        switch rec.linkedSyncState {
        case .synced:
            Label("Đã đồng bộ", systemImage: "checkmark.icloud.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.green)
                .lineLimit(1)
        case .uploading:
            let pct = app.downloads.linkedSyncProgress[rec.key].map { " \(Int(($0 * 100).rounded()))%" } ?? "…"
            Label("Đang đẩy\(pct)", systemImage: "icloud.and.arrow.up")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(app.theme.filledAccentColor)
                .lineLimit(1)
        case .failed:
            Label("Lỗi đẩy", systemImage: "exclamationmark.icloud.fill")
                .font(.caption2.weight(.semibold))
                .foregroundStyle(.orange)
                .lineLimit(1)
        case .none:
            EmptyView()
        }
    }
}
