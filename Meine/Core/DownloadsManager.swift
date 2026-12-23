import CommonCrypto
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
    var localHLSPlaylistFile: String?
    var companionFiles: [String]?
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
        localHLSPlaylistFile: String? = nil,
        companionFiles: [String]? = nil,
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
        self.localHLSPlaylistFile = localHLSPlaylistFile
        self.companionFiles = companionFiles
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
        localHLSPlaylistFile = try c.decodeIfPresent(String.self, forKey: .localHLSPlaylistFile)
        companionFiles = try c.decodeIfPresent([String].self, forKey: .companionFiles)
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
    @ObservationIgnored var allMusicUpstreamsProvider: (() -> [UpstreamDescriptor])?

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

    func localHLSPlaylistURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localHLSPlaylistFile, !file.isEmpty else { return nil }
        let url = filesDirectory.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    /// Synthesizes a playable/readable `CatalogItem` directly from a persisted `DownloadedMediaRecord`,
    /// guaranteeing 100% offline launch from `Thư viện → Tải về` even after cold restart or source removal.
    func synthesizeCatalogItem(from record: DownloadedMediaRecord) -> CatalogItem {
        let localMedia = localMediaURL(sourceID: record.sourceID, itemID: record.itemID)
        let localCover = localCoverURL(sourceID: record.sourceID, itemID: record.itemID)
        let localSub = localSubtitleURL(sourceID: record.sourceID, itemID: record.itemID)
        let localLyric = localLyricURL(sourceID: record.sourceID, itemID: record.itemID)
        let linkedDeferred = linkedPlaybackDeferredURL(sourceID: record.sourceID, itemID: record.itemID)

        let archivePath: String? = (record.kind == .manga || record.kind == .novel) ? localMedia?.path : nil
        let streamURLStr: String? = (record.kind == .manga || record.kind == .novel)
            ? linkedDeferred?.absoluteString
            : (localMedia?.absoluteString ?? linkedDeferred?.absoluteString)

        return CatalogItem(
            id: record.itemID,
            title: record.title,
            subtitle: record.subtitle,
            kind: record.kind,
            symbol: record.symbol,
            streamURL: streamURLStr,
            coverURL: localCover?.absoluteString,
            badge: record.badge,
            localArchivePath: archivePath,
            lyricsURL: localLyric?.url.absoluteString,
            subtitleURL: localSub?.absoluteString,
            artist: record.artist
        )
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

    private nonisolated static func hasResolvableRemoteURL(_ raw: String?) -> Bool {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("file://") { return false }
        if lower.hasPrefix("vax://") || lower.hasPrefix("meine://")
            || lower.hasPrefix("vbook://") || lower.hasPrefix("hentaipark://")
            || lower.hasPrefix("meine-music://") || lower.hasPrefix("meine-cloud://")
            || lower.hasPrefix("meine-hls-inline://") || lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            return true
        }
        if let url = MediaLocator.url(for: trimmed), !url.isFileURL { return true }
        return false
    }

    func isDownloadable(_ item: CatalogItem) -> Bool {
        if item.isLiveChannel { return false }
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
            return Self.hasResolvableRemoteURL(item.streamURL)
        case .novel:
            if let localPath = item.localArchivePath, !localPath.isEmpty { return false }
            if !item.chapters.isEmpty { return true }
            if let d = item.detailURL, !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
            return Self.hasResolvableRemoteURL(item.streamURL)
        default:
            if MeineMusicUpstreamEngine.isTrackScheme(item.streamURL) || MeineMusicUpstreamEngine.isTrackScheme(item.detailURL) {
                return true
            }
            if Self.hasResolvableRemoteURL(item.streamURL) { return true }
            if Self.hasResolvableRemoteURL(item.detailURL) { return true }
            return false
        }
    }

    func isDownloadableWork(_ work: CatalogWork) -> Bool {
        if work.primaryItem.isLiveChannel { return false }
        if isDownloadable(work.primaryItem) { return true }
        if let d = work.detailURL, !d.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return true }
        return work.episodes.contains { isDownloadable($0) }
    }

    func download(sourceID: SourceID, item: CatalogItem, source: SourceManifest? = nil, onNotice: ((String) -> Void)? = nil) {
        let key = Self.makeKey(sourceID: sourceID, itemID: item.id)
        if activeJobs[key] != nil { return }
        if isDownloaded(sourceID: sourceID, itemID: item.id) {
            onNotice?("Đã tải sẵn trên máy")
            return
        }
        guard isDownloadable(item) else {
            if item.isLiveChannel {
                onNotice?("Kênh truyền hình trực tiếp không hỗ trợ tải offline")
            } else {
                onNotice?("Mục này chưa có tệp từ nguồn để tải")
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

    private struct ResolvedDownloadCandidate: Sendable {
        var url: URL
        var headers: [String: String] = [:]
    }

    private struct HLSDownloadOutcome: Sendable {
        var mediaFileName: String
        var playlistFileName: String
        var companionFiles: [String]
        var totalBytes: Int64
    }

    private nonisolated static func isWorkLevelDetailScheme(_ raw: String?) -> Bool {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return false }
        return VaxUpstreamEngine.isDetailScheme(trimmed)
            || trimmed.hasPrefix("vbook://detail|")
            || trimmed.hasPrefix("hentaipark://detail|")
    }

    private nonisolated static func isNovelScheme(_ raw: String?) -> Bool {
        guard let trimmed = raw?.trimmingCharacters(in: .whitespacesAndNewlines), !trimmed.isEmpty else { return false }
        return trimmed.hasPrefix("vbook://chap|")
            || trimmed.hasPrefix("vax://novel|")
            || trimmed.hasPrefix("meine://novel|")
            || trimmed.hasPrefix("hentaipark://novel|")
    }

    private nonisolated static func registerResolvedHeaders(_ headers: [String: String], for url: URL, sourceIDRaw: String) {
        guard !headers.isEmpty else { return }
        if let h = url.host, !h.isEmpty {
            CloudHTTPAuthRegistry.shared.register(
                host: h,
                headers: headers,
                allowHTTP: url.scheme?.lowercased() == "http",
                sourceID: sourceIDRaw
            )
        }
        CloudHTTPAuthRegistry.shared.register(
            urlPrefix: url.absoluteString,
            headers: headers,
            sourceID: sourceIDRaw
        )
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
        let allMusicUpstreams = allMusicUpstreamsProvider?() ?? effectiveSource?.upstreams ?? []
        let preferredMusicQuality = MeineMusicQuality(
            rawValue: UserDefaults.standard.string(forKey: "meine.audio.preferredQuality.v1") ?? ""
        ) ?? .high320
        let hash = Self.safeHash(key)
        let filesDir = filesDirectory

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

            func reportProgress(_ ratio: Double) {
                Task { @MainActor [weak self] in
                    guard let self, self.activeTokens[key] == jobToken else { return }
                    self.activeJobs[key]?.progress = min(max(ratio, 0.02), 0.99)
                }
            }

            // Step 0: If caller passed an un-hydrated work-level detail scheme (e.g. from a Home/Search card),
            // hydrate once to obtain the concrete episode/chapter to download.
            var workingItem = item
            if Self.isWorkLevelDetailScheme(workingItem.detailURL),
               workingItem.streamURL == nil,
               workingItem.pageURLs.isEmpty,
               workingItem.chapters.isEmpty,
               let src = effectiveSource {
                reportProgress(0.04)
                let tempWork = CatalogWorkGrouper.buildWork(from: [workingItem], sourceID: sourceID)
                if let hydrated = await UpstreamRunner.fetchWorkDetail(source: src, work: tempWork),
                   let firstEp = hydrated.episodes.first {
                    workingItem = firstEp
                }
            }
            guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }

            let primaryURL = workingItem.streamURL.flatMap { MediaLocator.url(for: $0) }
            let isDirectArchive = primaryURL.map { ["cbz", "zip"].contains($0.pathExtension.lowercased()) } ?? false
            let isMangaPagesMode = workingItem.kind == .manga && !isDirectArchive
            let isNovelMode = workingItem.kind == .novel

            let preferredExt: String = {
                if isMangaPagesMode { return "cbz" }
                if isNovelMode {
                    if let primaryURL {
                        let pe = primaryURL.pathExtension.lowercased()
                        if ["epub", "txt", "pdf", "fb2"].contains(pe) { return pe }
                    }
                    return "txt"
                }
                if let primaryURL {
                    if workingItem.kind == .music {
                        return AudioFormatSupport.preferredFileExtension(forBadge: workingItem.badge, url: primaryURL)
                    }
                    let pathExt = primaryURL.pathExtension.lowercased()
                    if !pathExt.isEmpty && pathExt.count <= 5 && pathExt != "m3u8" && pathExt != "m3u" { return pathExt }
                }
                let titleExt = (workingItem.title as NSString).pathExtension.lowercased()
                if !titleExt.isEmpty && titleExt.count <= 5 {
                    let allowedExts: Set<String> = ["mp4", "mkv", "mov", "m4v", "webm", "avi", "ts", "flv", "mp3", "m4a", "flac", "wav", "ogg", "opus", "aac", "cbz", "zip", "epub", "txt"]
                    if allowedExts.contains(titleExt) { return titleExt }
                }
                switch workingItem.kind {
                case .cinema, .shortFilm, .shorts: return "mp4"
                case .manga: return "cbz"
                case .novel: return "txt"
                case .music: return "mp3"
                }
            }()

            var mediaFileName = "\(hash).\(preferredExt)"
            var mediaDest = filesDir.appendingPathComponent(mediaFileName)
            var savedHLSPlaylistFile: String? = nil
            var savedCompanionFiles: [String] = []
            var discoveredSubtitleURL: String? = nil
            var discoveredInlineSubtitle: String? = nil
            var downloadedBytes: Int64 = 0
            var succeeded = false

            let lyricURLString = workingItem.lyricOptions.first(where: { $0.url != nil })?.url ?? workingItem.lyricsURL ?? item.lyricsURL
            let lyricFormatExt = workingItem.lyricOptions.first(where: { $0.url != nil })?.formatRaw
                ?? lyricURLString.flatMap(LyricParser.formatFromFilename)?.rawValue
                ?? "lrc"
            let coverURLString = workingItem.coverURL ?? item.coverURL
            let initialSubtitleURLString = workingItem.subtitleURL ?? item.subtitleURL
            let initialInlineSubtitles = workingItem.subtitles ?? item.subtitles

            if isMangaPagesMode {
                // Manga Chapter -> resolve pages -> 4-way concurrent fetch + DRM unscramble -> pack standard .cbz
                let resolvedPages = workingItem.pageURLs.isEmpty
                    ? await MangaChapterPageResolver.resolvePages(for: workingItem, source: effectiveSource)
                    : workingItem.pageURLs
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
                ) { ratio in
                    reportProgress(ratio)
                }
                if let bytes = packResult, bytes > 0 {
                    downloadedBytes = bytes
                    succeeded = true
                }
            } else if isNovelMode {
                // Novel: inline chapters, vBook/Vax/HentaiPark schemes, CSS web scraper, or RemoteNovelTextLoader (TXT/EPUB)
                if !workingItem.chapters.isEmpty && primaryURL == nil {
                    let chapters = workingItem.chapters
                    let wroteBytes: Int64? = await Task.detached(priority: .utility) {
                        Self.writeTextChapters(chapters, to: mediaDest, filesDir: filesDir)
                    }.value
                    if let wroteBytes, wroteBytes > 0 {
                        downloadedBytes = wroteBytes
                        succeeded = true
                    }
                } else {
                    let novelDetail = workingItem.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                    var resolvedNovelTitle: String? = nil
                    var resolvedNovelBody: String? = nil
                    var resolvedChapters: [TextChapter] = []

                    reportProgress(0.15)
                    if let novelDetail, novelDetail.hasPrefix("vbook://chap|") {
                        let res = await VBookUpstreamEngine.resolveNovelChapterDetailed(detailSchemeURL: novelDetail)
                        resolvedNovelTitle = res.title
                        resolvedNovelBody = res.body
                        if let err = res.error, (res.body ?? "").isEmpty {
                            self.failedMessages[key] = err
                        }
                    } else if let novelDetail, (novelDetail.hasPrefix("vax://novel|") || novelDetail.hasPrefix("meine://novel|")) {
                        resolvedNovelBody = await VaxUpstreamEngine.fetchNovelText(novelSchemeURL: novelDetail)
                    } else if let novelDetail, novelDetail.hasPrefix("hentaipark://novel|") {
                        resolvedNovelBody = await HentaiParkUpstreamEngine.fetchNovelText(novelSchemeURL: novelDetail)
                    } else if let remoteStr = (workingItem.streamURL ?? novelDetail),
                              let remoteURL = MediaLocator.url(for: remoteStr),
                              !remoteURL.isFileURL {
                        if let cfg = effectiveSource?.upstreams.first(where: { $0.kind == .scraper })?.config,
                           let scraped = await CSSWebScraperEngine.fetchWebChapterText(url: remoteURL, config: cfg),
                           !scraped.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                            resolvedNovelBody = scraped
                        } else {
                            let loaded = await RemoteNovelTextLoader.load(from: remoteURL, fallbackTitle: workingItem.title)
                            if let epubPath = loaded.cachedEPUBPath, !epubPath.isEmpty {
                                mediaFileName = "\(hash).epub"
                                mediaDest = filesDir.appendingPathComponent(mediaFileName)
                                let copied: Int64? = await Task.detached(priority: .utility) {
                                    let srcURL = URL(fileURLWithPath: epubPath)
                                    try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                                    try? FileManager.default.removeItem(at: mediaDest)
                                    do {
                                        try FileManager.default.copyItem(at: srcURL, to: mediaDest)
                                        let attrs = try? FileManager.default.attributesOfItem(atPath: mediaDest.path)
                                        return (attrs?[.size] as? Int64) ?? 0
                                    } catch {
                                        return nil
                                    }
                                }.value
                                if let copied, copied > 0 {
                                    downloadedBytes = copied
                                    succeeded = true
                                }
                            } else {
                                resolvedChapters = loaded.chapters
                            }
                        }
                    }

                    if !succeeded {
                        if let body = resolvedNovelBody?.trimmingCharacters(in: .whitespacesAndNewlines), !body.isEmpty {
                            let ch = TextChapter(
                                id: workingItem.id,
                                title: (resolvedNovelTitle?.isEmpty == false ? resolvedNovelTitle! : workingItem.title),
                                body: body
                            )
                            resolvedChapters = [ch]
                        }
                        if !resolvedChapters.isEmpty {
                            reportProgress(0.85)
                            let chapsCopy = resolvedChapters
                            let wroteBytes: Int64? = await Task.detached(priority: .utility) {
                                Self.writeTextChapters(chapsCopy, to: mediaDest, filesDir: filesDir)
                            }.value
                            if let wroteBytes, wroteBytes > 0 {
                                downloadedBytes = wroteBytes
                                succeeded = true
                            }
                        }
                    }
                }
            } else {
                // Cinema / Anime / Short / 18+ / Music / Audio:
                // 1) Resolve all plugin & track schemes into concrete playable URL candidates + headers
                var resolvedCandidates: [ResolvedDownloadCandidate] = []
                func appendCandidate(_ raw: String, headers: [String: String] = [:]) {
                    guard let u = MediaLocator.url(for: raw) else { return }
                    if !headers.isEmpty {
                        Self.registerResolvedHeaders(headers, for: u, sourceIDRaw: sourceID.rawValue)
                    }
                    if !resolvedCandidates.contains(where: { $0.url == u }) {
                        resolvedCandidates.append(ResolvedDownloadCandidate(url: u, headers: headers))
                    }
                }

                let itemHeaders = workingItem.httpHeaders ?? [:]
                let rawMusicScheme: String? = MeineMusicUpstreamEngine.isTrackScheme(workingItem.streamURL)
                    ? workingItem.streamURL
                    : (MeineMusicUpstreamEngine.isTrackScheme(workingItem.detailURL) ? workingItem.detailURL : nil)
                let rawDetail = workingItem.detailURL?.trimmingCharacters(in: .whitespacesAndNewlines)
                let rawStream = workingItem.streamURL?.trimmingCharacters(in: .whitespacesAndNewlines)

                reportProgress(0.05)
                if let musicScheme = rawMusicScheme {
                    if let resolvedMusic = await MeineMusicUpstreamEngine.resolveTrackStream(
                        trackURL: musicScheme,
                        preferredQuality: preferredMusicQuality,
                        installedUpstreams: allMusicUpstreams,
                        forceRefresh: true
                    ) {
                        appendCandidate(resolvedMusic.streamURL, headers: resolvedMusic.headers)
                    } else {
                        self.failedMessages[key] = "Không lấy được đường dẫn tải cho bài hát này."
                    }
                } else if let hpAudio = (rawStream?.hasPrefix("hentaipark://audio|") == true ? rawStream : (rawDetail?.hasPrefix("hentaipark://audio|") == true ? rawDetail : nil)) {
                    if let resolvedAudio = await HentaiParkUpstreamEngine.resolveAudioStream(audioSchemeURL: hpAudio) {
                        appendCandidate(resolvedAudio.streamURL, headers: resolvedAudio.headers)
                    }
                } else if let hpVideo = (rawDetail?.hasPrefix("hentaipark://video|") == true ? rawDetail : (rawStream?.hasPrefix("hentaipark://video|") == true ? rawStream : nil)) {
                    if let resolvedHP = await HentaiParkUpstreamEngine.resolveVideoStreamDetailed(videoSchemeURL: hpVideo) {
                        if let s = resolvedHP.streamURL, !s.isEmpty {
                            appendCandidate(s, headers: resolvedHP.headers)
                        }
                        for m in resolvedHP.mirrors {
                            appendCandidate(m, headers: resolvedHP.headers)
                        }
                    }
                } else if let vbookRaw = (rawDetail?.hasPrefix("vbook://chap|") == true || VBookUpstreamEngine.isTrackScheme(rawDetail ?? "") ? rawDetail : (rawStream?.hasPrefix("vbook://chap|") == true || VBookUpstreamEngine.isTrackScheme(rawStream ?? "") ? rawStream : nil)) {
                    VaxUpstreamEngine.clearResolveDiagnostic()
                    if let resolvedVB = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: vbookRaw) {
                        if let s = resolvedVB.streamURL, !s.isEmpty {
                            appendCandidate(s, headers: resolvedVB.headers)
                        }
                        for m in resolvedVB.mirrors {
                            if m.hasPrefix("vbook://") {
                                if let mirrorResolved = await VBookUpstreamEngine.resolvePlayableTrackDetailed(detailSchemeURL: m),
                                   let ms = mirrorResolved.streamURL, !ms.isEmpty {
                                    appendCandidate(ms, headers: mirrorResolved.headers)
                                }
                            } else {
                                appendCandidate(m, headers: resolvedVB.mirrorHeaders[m] ?? resolvedVB.headers)
                            }
                        }
                        if resolvedCandidates.isEmpty && !resolvedVB.webCandidates.isEmpty {
                            for wc in resolvedVB.webCandidates.prefix(2) {
                                guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                                guard let wcStr = wc.url?.trimmingCharacters(in: .whitespacesAndNewlines),
                                      let wcURL = URL(string: wcStr),
                                      wcURL.scheme?.lowercased() == "http" || wcURL.scheme?.lowercased() == "https" else { continue }
                                if let sniffed = await VaxUpstreamEngine.sniffPlayableMedia(
                                    embedURL: wcURL,
                                    headers: wc.headers,
                                    timeoutSeconds: 6.5
                                ), !sniffed.streamURL.isEmpty {
                                    let hdrs = sniffed.headers.isEmpty ? wc.headers : sniffed.headers
                                    appendCandidate(sniffed.streamURL, headers: hdrs)
                                    break
                                }
                            }
                            if resolvedCandidates.isEmpty {
                                self.failedMessages[key] = VaxUpstreamEngine.takeLastResolveDiagnostic()
                                    ?? "Nguồn chỉ phát qua trình phát web (chưa hỗ trợ tải trực tiếp)"
                            }
                        }
                        if discoveredSubtitleURL == nil, let firstSub = resolvedVB.subtitles.first?.url, !firstSub.isEmpty {
                            discoveredSubtitleURL = firstSub
                        }
                    } else if let diag = VaxUpstreamEngine.takeLastResolveDiagnostic(), !diag.isEmpty {
                        self.failedMessages[key] = diag
                    }
                } else if let vaxVideo = (VaxUpstreamEngine.isVideoScheme(rawDetail) ? rawDetail : (VaxUpstreamEngine.isVideoScheme(rawStream) ? rawStream : nil)) {
                    VaxUpstreamEngine.clearResolveDiagnostic()
                    if let resolvedVax = await VaxUpstreamEngine.resolveVideoStreamWithSubtitles(
                        videoSchemeURL: vaxVideo,
                        mirrors: workingItem.mirrors,
                        allowWebViewSniff: true
                    ) {
                        if !resolvedVax.streamURL.isEmpty && !resolvedVax.prefersWebView {
                            appendCandidate(resolvedVax.streamURL, headers: resolvedVax.headers)
                        } else if resolvedVax.prefersWebView {
                            self.failedMessages[key] = "Nguồn chỉ phát qua trình phát web (chưa hỗ trợ tải trực tiếp)"
                        }
                        if discoveredSubtitleURL == nil && discoveredInlineSubtitle == nil,
                           let firstSub = resolvedVax.subtitles.first {
                            if let inline = firstSub.inlineContent, !inline.isEmpty {
                                discoveredInlineSubtitle = inline
                            } else if !firstSub.url.isEmpty {
                                discoveredSubtitleURL = firstSub.url
                            }
                        }
                    } else if let diag = VaxUpstreamEngine.takeLastResolveDiagnostic(), !diag.isEmpty {
                        self.failedMessages[key] = diag
                    }
                }

                // Always include direct streamURL, mirrors, and Google Drive fallbacks
                if let primaryURL, !MeineMusicUpstreamEngine.isTrackScheme(primaryURL.absoluteString),
                   !(primaryURL.scheme?.lowercased() == "vbook"),
                   !(primaryURL.scheme?.lowercased() == "vax"),
                   !(primaryURL.scheme?.lowercased() == "meine"),
                   !(primaryURL.scheme?.lowercased() == "hentaipark") {
                    appendCandidate(primaryURL.absoluteString, headers: itemHeaders)
                    if let fileID = DrivePublicResolver.extractFileID(from: primaryURL) {
                        if let alt1 = DrivePublicResolver.directDownload(fileID: fileID) {
                            appendCandidate(alt1.absoluteString, headers: itemHeaders)
                        }
                        if let alt2 = DrivePublicResolver.legacyFallbackDownload(fileID: fileID) {
                            appendCandidate(alt2.absoluteString, headers: itemHeaders)
                        }
                    }
                }
                for mirror in workingItem.mirrors {
                    if !mirror.hasPrefix("vbook://") && !mirror.hasPrefix("vax://") && !mirror.hasPrefix("meine://") && !mirror.hasPrefix("hentaipark://") {
                        appendCandidate(mirror, headers: itemHeaders)
                    }
                }

                // 2) Try each resolved candidate (local file copy, HLS VOD download, or direct HTTP file download)
                for cand in resolvedCandidates {
                    guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }
                    var effectiveCandidate = cand.url
                    let candHeaders = cand.headers

                    if effectiveCandidate.isFileURL {
                        let copied: Int64? = await Task.detached(priority: .userInitiated) {
                            let accessed = effectiveCandidate.startAccessingSecurityScopedResource()
                            defer { if accessed { effectiveCandidate.stopAccessingSecurityScopedResource() } }
                            try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
                            try? FileManager.default.removeItem(at: mediaDest)
                            do {
                                try FileManager.default.copyItem(at: effectiveCandidate, to: mediaDest)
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
                            break
                        }
                        continue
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
                            filenameHint: workingItem.title,
                            badgeHint: workingItem.badge
                        )
                        guard resolvedDrive.errorMessage == nil else {
                            self.failedMessages[key] = resolvedDrive.errorMessage
                            continue
                        }
                        effectiveCandidate = resolvedDrive.url
                    }
                    guard !Task.isCancelled, self.activeTokens[key] == jobToken else { return }

                    let schemeLow = effectiveCandidate.scheme?.lowercased() ?? ""
                    if AbyssHydraxStreamEngine.isAbyssScheme(effectiveCandidate) {
                        if preferredExt != "mp4" && workingItem.kind != .music {
                            mediaFileName = "\(hash).mp4"
                            mediaDest = filesDir.appendingPathComponent(mediaFileName)
                        }
                        if let abyssBytes = await AbyssHydraxStreamEngine.shared.downloadToFile(
                            url: effectiveCandidate,
                            destination: mediaDest,
                            onProgress: { progress in reportProgress(progress) }
                        ), abyssBytes > 0 {
                            downloadedBytes = abyssBytes
                            succeeded = true
                            break
                        }
                        self.failedMessages[key] = "Không tải được luồng video AbyssPlayer từ nguồn"
                        continue
                    }
                    let isInlineHLS = (schemeLow == "meine-hls-inline" || schemeLow == "meine-hls-inline-scrub")
                    if isInlineHLS || HLSAdCleaner.isHLSURL(effectiveCandidate) {
                        let hlsResult = await Self.downloadHLSVODToLocal(
                            playlistURL: effectiveCandidate,
                            preloadedPlaylistText: nil,
                            hash: hash,
                            filesDir: filesDir,
                            extraHeaders: candHeaders
                        ) { progress in
                            reportProgress(progress)
                        }
                        switch hlsResult {
                        case .success(let outcome):
                            mediaFileName = outcome.mediaFileName
                            mediaDest = filesDir.appendingPathComponent(mediaFileName)
                            savedHLSPlaylistFile = outcome.playlistFileName
                            savedCompanionFiles = outcome.companionFiles
                            downloadedBytes = outcome.totalBytes
                            succeeded = true
                        case .failure(let err):
                            self.failedMessages[key] = err.localizedDescription
                        }
                        if succeeded { break }
                        continue
                    }

                    // Direct HTTP/HTTPS download (with automatic promotion to HLS VOD if response turns out to be extensionless #EXTM3U!)
                    guard schemeLow == "http" || schemeLow == "https" else {
                        self.failedMessages[key] = "Định dạng liên kết (\(schemeLow.isEmpty ? "không rõ" : schemeLow)) chưa hỗ trợ tải trực tiếp"
                        continue
                    }
                    var req = URLRequest(url: effectiveCandidate)
                    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                    for (hk, hv) in candHeaders where !hv.isEmpty {
                        req.setValue(hv, forHTTPHeaderField: hk)
                    }
                    CloudHTTPAuthRegistry.shared.apply(to: &req)
                    let delegate = DownloadProgressDelegate { progress in
                        reportProgress(progress)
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
                        var respCT = ""
                        var finalRespURL = effectiveCandidate
                        if let http = resp as? HTTPURLResponse {
                            finalRespURL = http.url ?? effectiveCandidate
                            respCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                            guard (200..<300).contains(http.statusCode) else {
                                self.failedMessages[key] = "Máy chủ trả về lỗi HTTP \(http.statusCode)"
                                try? FileManager.default.removeItem(at: tmpURL)
                                continue
                            }
                            if respCT.contains("text/html") {
                                self.failedMessages[key] = "Nguồn trả về trang web thay vì tệp media"
                                try? FileManager.default.removeItem(at: tmpURL)
                                continue
                            }
                        }

                        // Detect extensionless HLS playlists (e.g. Youku / FreeReels / 2048AI returning #EXTM3U from /play or /proxy)
                        let sniffedM3U8: String? = await Task.detached(priority: .utility) {
                            let attrs = try? FileManager.default.attributesOfItem(atPath: tmpURL.path)
                            let size = (attrs?[.size] as? Int64) ?? 0
                            guard size > 0 && size < 2_500_000 else { return nil }
                            if respCT.contains("mpegurl") || Self.looksLikeM3U8File(at: tmpURL) {
                                return try? String(contentsOf: tmpURL, encoding: .utf8)
                            }
                            return nil
                        }.value

                        if let m3u8Text = sniffedM3U8 {
                            try? FileManager.default.removeItem(at: tmpURL)
                            let hlsResult = await Self.downloadHLSVODToLocal(
                                playlistURL: finalRespURL,
                                preloadedPlaylistText: m3u8Text,
                                hash: hash,
                                filesDir: filesDir,
                                extraHeaders: candHeaders
                            ) { progress in
                                reportProgress(progress)
                            }
                            switch hlsResult {
                            case .success(let outcome):
                                mediaFileName = outcome.mediaFileName
                                mediaDest = filesDir.appendingPathComponent(mediaFileName)
                                savedHLSPlaylistFile = outcome.playlistFileName
                                savedCompanionFiles = outcome.companionFiles
                                downloadedBytes = outcome.totalBytes
                                succeeded = true
                            case .failure(let err):
                                self.failedMessages[key] = err.localizedDescription
                            }
                            if succeeded { break }
                            continue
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
                        guard moveResult.ok else {
                            self.failedMessages[key] = "Tệp tải về không hợp lệ hoặc bị rỗng"
                            continue
                        }
                        downloadedBytes = moveResult.bytes
                        succeeded = true
                        break
                    } catch {
                        self.failedMessages[key] = error.localizedDescription
                        continue
                    }
                }
            }

            guard !Task.isCancelled, self.activeTokens[key] == jobToken else {
                let cleanupList = [mediaFileName] + (savedHLSPlaylistFile.map { [$0] } ?? []) + savedCompanionFiles
                await Task.detached(priority: .utility) {
                    for f in cleanupList { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(f)) }
                }.value
                return
            }
            guard succeeded else {
                let errMsg = self.failedMessages[key] ?? "Không tải được tệp từ nguồn"
                self.failedMessages[key] = errMsg
                let trimmedTitle = item.title.trimmingCharacters(in: .whitespacesAndNewlines)
                let isNumericOnly = !trimmedTitle.isEmpty && trimmedTitle.allSatisfy(\.isNumber)
                let displayLabel = isNumericOnly ? "Tập \(trimmedTitle)" : (trimmedTitle.isEmpty ? "mục này" : trimmedTitle)
                onNotice?("Không tải được \(displayLabel): \(errMsg)")
                return
            }

            // Companion synced lyric, subtitle sidecar & cover writes performed completely off MainActor
            var savedLyricFile: String?
            var savedLyricExt: String?
            if let inline = (workingItem.lyrics ?? item.lyrics), !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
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
            let finalInlineSub = initialInlineSubtitles ?? discoveredInlineSubtitle
            let finalSubtitleURL = initialSubtitleURLString ?? discoveredSubtitleURL
            if let finalInlineSub, !finalInlineSub.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let sName = "\(hash).srt"
                let sDest = filesDir.appendingPathComponent(sName)
                let wrote = await Task.detached(priority: .utility) { () -> Bool in
                    guard let data = finalInlineSub.data(using: .utf8) else { return false }
                    return (try? data.write(to: sDest, options: .atomic)) != nil
                }.value
                if wrote { savedSubtitleFile = sName }
            } else if let finalSubtitleURL, let sURL = MediaLocator.url(for: finalSubtitleURL) {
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
                let extraToClean = (savedHLSPlaylistFile.map { [$0] } ?? []) + savedCompanionFiles
                await Task.detached(priority: .utility) {
                    if let lyricToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(lyricToClean)) }
                    if let coverToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(coverToClean)) }
                    if let subToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(subToClean)) }
                    for f in extraToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(f)) }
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
                localHLSPlaylistFile: savedHLSPlaylistFile,
                companionFiles: savedCompanionFiles.isEmpty ? nil : savedCompanionFiles,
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
                    let hlsToRemove = rec.localHLSPlaylistFile.flatMap { $0.isEmpty ? nil : self.filesDirectory.appendingPathComponent($0) }
                    let compToRemove = (rec.companionFiles ?? []).filter { !$0.isEmpty }.map { self.filesDirectory.appendingPathComponent($0) }
                    await Task.detached(priority: .utility) {
                        try? FileManager.default.removeItem(at: localMediaURL)
                        if let subToRemove { try? FileManager.default.removeItem(at: subToRemove) }
                        if let lyricToRemove { try? FileManager.default.removeItem(at: lyricToRemove) }
                        if let hlsToRemove { try? FileManager.default.removeItem(at: hlsToRemove) }
                        for u in compToRemove { try? FileManager.default.removeItem(at: u) }
                    }.value
                }
                self.updateRecord(key: key) { r in
                    r.linkedProfileID = profile.id
                    r.linkedRemotePath = uploadedPath
                    r.linkedSyncStateRaw = LinkedSyncState.synced.rawValue
                    r.linkedSyncError = nil
                    if cleanedLocal {
                        r.localMediaFile = ""
                        r.localHLSPlaylistFile = nil
                        r.companionFiles = nil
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
            let hasLazyPages = rawPages.contains(where: { HentaiParkUpstreamEngine.isLazyComicPageURL($0) })
            let maxParallel = min(hasLazyPages ? 2 : 4, total)

            func enqueue(_ idx: Int, into group: inout TaskGroup<(Int, String, Data)?>) {
                let rawPage = rawPages[idx]
                group.addTask {
                    guard !Task.isCancelled else { return nil }
                    let resolvedRawPage: String
                    if HentaiParkUpstreamEngine.isLazyComicPageURL(rawPage) {
                        let lazySegs = HentaiParkUpstreamEngine.parseLazyComicPageURL(rawPage)?.jmSegments ?? 0
                        if lazySegs <= 1,
                           let cached = MangaPageDiskCache.read(for: rawPage),
                           MangaPageDiskCache.isValidImageData(cached) {
                            let entryName = String(format: "%04d.jpg", idx + 1)
                            return (idx, entryName, cached)
                        }
                        var resolved = await HentaiParkUpstreamEngine.resolveLazyComicPageURL(rawPage, retry: 0)
                        if resolved == nil {
                            resolved = await HentaiParkUpstreamEngine.resolveLazyComicPageURL(rawPage, retry: 1)
                        }
                        guard let resolved else {
                            return nil
                        }
                        resolvedRawPage = resolved
                    } else {
                        resolvedRawPage = rawPage
                    }
                    let (cleanURLString, drmToken) = CuuTruyenDRMDescrambler.splitURLAndDRM(resolvedRawPage)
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
            var rawFiles: [String?] = [
                rec.localMediaFile,
                rec.localHLSPlaylistFile,
                rec.localLyricFile,
                rec.localCoverFile,
                rec.localSubtitleFileName
            ]
            if let companions = rec.companionFiles {
                rawFiles.append(contentsOf: companions.map(Optional.some))
            }
            var seen = Set<String>()
            let files = rawFiles
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && $0 != "." && $0 != ".." && !$0.contains("/") }
                .filter { seen.insert($0).inserted }
            let fm = FileManager.default
            for f in files {
                let targetURL = filesDirectory.appendingPathComponent(f)
                guard fm.fileExists(atPath: targetURL.path) else { continue }
                do {
                    _ = try LocalTrashManager.shared.moveToTrash(at: targetURL)
                } catch {
                    try? fm.removeItem(at: targetURL)
                }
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
        let fm = FileManager.default
        if let files = try? fm.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) {
            for f in files {
                do {
                    _ = try LocalTrashManager.shared.moveToTrash(at: f)
                } catch {
                    try? fm.removeItem(at: f)
                }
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

    private nonisolated static func writeTextChapters(_ chapters: [TextChapter], to mediaDest: URL, filesDir: URL) -> Int64? {
        var lines: [String] = []
        lines.reserveCapacity(chapters.count * 4)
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

    private nonisolated static func looksLikeM3U8File(at url: URL) -> Bool {
        guard let fh = try? FileHandle(forReadingFrom: url) else { return false }
        defer { try? fh.close() }
        let head = (try? fh.read(upToCount: 64)) ?? Data()
        let bomTrim = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}"))
        guard let text = String(data: head, encoding: .utf8)?.trimmingCharacters(in: bomTrim) else {
            return false
        }
        return text.hasPrefix("#EXTM3U")
    }

    // MARK: - Offline HLS VOD Downloader (AES-128, fMP4, MPEG-TS, Demuxed Audio+Video, Ad-Cleaned Byte-Range)

    private struct HLSDownloadError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    struct OfflineHLSSegmentRecord: Sendable {
        var duration: Double
        var offset: Int64
        var length: Int64
        var discontinuity: Bool
    }

    /// Decrypts AES-128-CBC (PKCS7 padded) HLS segment payloads using CommonCrypto.
    nonisolated static func decryptAES128CBC(data: Data, key: Data, iv: Data) -> Data? {
        guard key.count == kCCKeySizeAES128, iv.count == kCCBlockSizeAES128, !data.isEmpty else { return nil }
        var outBytes = Data(count: data.count + kCCBlockSizeAES128)
        var numBytesDecrypted: size_t = 0
        let outCount = outBytes.count
        let status: CCCryptorStatus = outBytes.withUnsafeMutableBytes { outBuf in
            data.withUnsafeBytes { inBuf in
                key.withUnsafeBytes { keyBuf in
                    iv.withUnsafeBytes { ivBuf in
                        CCCrypt(
                            CCOperation(kCCDecrypt),
                            CCAlgorithm(kCCAlgorithmAES),
                            CCOptions(kCCOptionPKCS7Padding),
                            keyBuf.baseAddress, kCCKeySizeAES128,
                            ivBuf.baseAddress,
                            inBuf.baseAddress, data.count,
                            outBuf.baseAddress, outCount,
                            &numBytesDecrypted
                        )
                    }
                }
            }
        }
        guard status == kCCSuccess else { return nil }
        outBytes.count = numBytesDecrypted
        return outBytes
    }

    /// Synthesizes a clean offline `#EXT-X-BYTERANGE` VOD playlist referencing a single local `.ts` or `.mp4` container file.
    nonisolated static func synthesizeOfflineByteRangePlaylist(
        mediaFileName: String,
        targetDuration: Int,
        initMapLength: Int64?,
        segments: [OfflineHLSSegmentRecord]
    ) -> String {
        let isFMP4 = (initMapLength ?? 0) > 0
        let version = isFMP4 ? 7 : 4
        var out: [String] = [
            "#EXTM3U",
            "#EXT-X-VERSION:\(version)",
            "#EXT-X-TARGETDURATION:\(max(1, targetDuration))",
            "#EXT-X-MEDIA-SEQUENCE:0",
            "#EXT-X-PLAYLIST-TYPE:VOD"
        ]
        if let initLen = initMapLength, initLen > 0 {
            out.append("#EXT-X-MAP:URI=\"\(mediaFileName)\",BYTERANGE=\"\(initLen)@0\"")
        }
        for seg in segments {
            if seg.discontinuity {
                out.append("#EXT-X-DISCONTINUITY")
            }
            out.append(String(format: "#EXTINF:%.3f,", max(0.1, seg.duration)))
            out.append("#EXT-X-BYTERANGE:\(seg.length)@\(seg.offset)")
            out.append(mediaFileName)
        }
        out.append("#EXT-X-ENDLIST")
        return out.joined(separator: "\n") + "\n"
    }

    private nonisolated static func parseHLSAttributes(_ raw: String) -> [String: String] {
        var result: [String: String] = [:]
        var i = raw.startIndex
        while i < raw.endIndex {
            while i < raw.endIndex && (raw[i] == " " || raw[i] == ",") { i = raw.index(after: i) }
            guard i < raw.endIndex else { break }
            let keyStart = i
            while i < raw.endIndex && raw[i] != "=" && raw[i] != "," { i = raw.index(after: i) }
            guard i < raw.endIndex, raw[i] == "=" else { break }
            let key = String(raw[keyStart..<i]).trimmingCharacters(in: .whitespaces).uppercased()
            i = raw.index(after: i)
            guard i < raw.endIndex else { break }
            let val: String
            if raw[i] == "\"" {
                i = raw.index(after: i)
                let valStart = i
                while i < raw.endIndex && raw[i] != "\"" { i = raw.index(after: i) }
                val = String(raw[valStart..<i])
                if i < raw.endIndex { i = raw.index(after: i) }
            } else {
                let valStart = i
                while i < raw.endIndex && raw[i] != "," { i = raw.index(after: i) }
                val = String(raw[valStart..<i]).trimmingCharacters(in: .whitespaces)
            }
            if !key.isEmpty { result[key] = val }
        }
        return result
    }

    private nonisolated static func parseHexIV(_ raw: String) -> Data? {
        var hex = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if hex.lowercased().hasPrefix("0x") { hex = String(hex.dropFirst(2)) }
        if hex.count < 32 {
            hex = String(repeating: "0", count: 32 - hex.count) + hex
        }
        guard hex.count == 32 else { return nil }
        var bytes = Data(capacity: 16)
        var idx = hex.startIndex
        for _ in 0..<16 {
            let next = hex.index(idx, offsetBy: 2)
            guard let b = UInt8(hex[idx..<next], radix: 16) else { return nil }
            bytes.append(b)
            idx = next
        }
        return bytes
    }

    private nonisolated static func sequenceIV(_ sequence: UInt64) -> Data {
        var data = Data(count: 16)
        var be = sequence.bigEndian
        withUnsafeBytes(of: &be) { raw in
            data.replaceSubrange(8..<16, with: raw)
        }
        return data
    }

    private nonisolated static func resolveHLSReference(_ ref: String, baseURL: URL) -> URL? {
        let trimmed = ref.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if trimmed.hasPrefix("meine-hls-inline://") || trimmed.hasPrefix("meine-hls-inline-scrub://") {
            return URL(string: trimmed)
        }
        if let abs = URL(string: trimmed), let sc = abs.scheme?.lowercased(), sc == "http" || sc == "https" {
            return abs
        }
        return URL(string: trimmed, relativeTo: baseURL)?.absoluteURL
    }

    private nonisolated static func fetchHLSPayload(
        url: URL,
        headers: [String: String],
        byteRange: (offset: Int64, length: Int64)? = nil,
        timeout: TimeInterval = 30
    ) async -> (data: Data, finalURL: URL)? {
        let fetchURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        let isLoopback = (fetchURL.host == "127.0.0.1" || fetchURL.host?.lowercased() == "localhost")
        var req = URLRequest(url: fetchURL)
        req.timeoutInterval = isLoopback ? max(timeout, 40) : timeout
        req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
        for (hk, hv) in headers where !hv.isEmpty {
            let lk = hk.lowercased()
            if lk == "custom-js" || lk == "sniffer" || lk == "host" || lk == "content-length" { continue }
            req.setValue(hv, forHTTPHeaderField: hk)
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        if let byteRange, byteRange.length > 0 {
            let endInclusive = byteRange.offset + byteRange.length - 1
            req.setValue("bytes=\(byteRange.offset)-\(endInclusive)", forHTTPHeaderField: "Range")
        }
        for attempt in 0..<2 {
            guard !Task.isCancelled else { return nil }
            do {
                let (data, resp) = try await MeineNetwork.apiSession.data(for: req)
                if let http = resp as? HTTPURLResponse {
                    guard (200..<300).contains(http.statusCode), !data.isEmpty else {
                        if attempt == 0 && (http.statusCode >= 500 || http.statusCode == 429) {
                            try? await Task.sleep(nanoseconds: 250_000_000)
                            continue
                        }
                        return nil
                    }
                    return (data, http.url ?? fetchURL)
                }
                if !data.isEmpty { return (data, fetchURL) }
            } catch {
                if attempt == 0 && !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 250_000_000)
                    continue
                }
            }
        }
        return nil
    }

    private nonisolated static func loadHLSPlaylistText(
        url: URL,
        preloadedText: String?,
        extraHeaders: [String: String]
    ) async -> (text: String, baseURL: URL, headers: [String: String])? {
        if let preloadedText, !preloadedText.isEmpty {
            let resolvedBase = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
            return (preloadedText, resolvedBase, extraHeaders)
        }
        let schemeLow = url.scheme?.lowercased() ?? ""
        if schemeLow == "meine-hls-inline" || schemeLow == "meine-hls-inline-scrub" {
            guard let entry = MeineHLSResourceLoader.shared.rawInlinePlaylistEntry(for: url) else { return nil }
            var merged = entry.headers
            for (k, v) in extraHeaders { merged[k] = v }
            return (entry.body, entry.baseURL ?? url, merged)
        }
        let decodedURL = MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        guard let fetched = await fetchHLSPayload(url: decodedURL, headers: extraHeaders),
              let text = String(data: fetched.data, encoding: .utf8) ?? String(data: fetched.data, encoding: .isoLatin1),
              text.contains("#EXTM3U") else {
            return nil
        }
        return (text, fetched.finalURL, extraHeaders)
    }

    private nonisolated static func downloadHLSVODToLocal(
        playlistURL: URL,
        preloadedPlaylistText: String?,
        hash: String,
        filesDir: URL,
        extraHeaders: [String: String],
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Result<HLSDownloadOutcome, Error> {
        guard let loaded = await loadHLSPlaylistText(url: playlistURL, preloadedText: preloadedPlaylistText, extraHeaders: extraHeaders) else {
            return .failure(HLSDownloadError(message: "Không đọc được danh sách phát HLS (.m3u8)"))
        }
        let activeHeaders = loaded.headers
        var videoPlaylistURL = loaded.baseURL
        var videoPreloadedText: String? = loaded.text
        var audioPlaylistURL: URL? = nil

        if HLSAdCleaner.isMasterPlaylist(loaded.text) {
            let lines = loaded.text
                .replacingOccurrences(of: "\r\n", with: "\n")
                .replacingOccurrences(of: "\r", with: "\n")
                .split(separator: "\n", omittingEmptySubsequences: false)
                .map { String($0).trimmingCharacters(in: .whitespaces) }

            // Collect external audio groups
            var audioURIByGroup: [String: (url: URL, isDefault: Bool)] = [:]
            struct VariantChoice {
                var url: URL
                var bandwidth: Int
                var height: Int
                var audioGroup: String?
                var isAudioOnly: Bool
            }
            var variants: [VariantChoice] = []

            var idx = 0
            while idx < lines.count {
                let line = lines[idx]
                if line.hasPrefix("#EXT-X-MEDIA:") {
                    let attrs = parseHLSAttributes(String(line.dropFirst("#EXT-X-MEDIA:".count)))
                    if attrs["TYPE"]?.uppercased() == "AUDIO",
                       let group = attrs["GROUP-ID"], !group.isEmpty,
                       let uri = attrs["URI"], !uri.isEmpty,
                       let resolved = resolveHLSReference(uri, baseURL: loaded.baseURL) {
                        let isDef = (attrs["DEFAULT"]?.uppercased() == "YES")
                        if audioURIByGroup[group] == nil || isDef {
                            audioURIByGroup[group] = (resolved, isDef)
                        }
                    }
                } else if line.hasPrefix("#EXT-X-STREAM-INF:") {
                    let attrs = parseHLSAttributes(String(line.dropFirst("#EXT-X-STREAM-INF:".count)))
                    let bw = Int(attrs["BANDWIDTH"] ?? "") ?? 0
                    let height: Int = {
                        guard let res = attrs["RESOLUTION"] else { return 0 }
                        let parts = res.lowercased().split(separator: "x")
                        return parts.count == 2 ? (Int(parts[1]) ?? 0) : 0
                    }()
                    let codecs = (attrs["CODECS"] ?? "").lowercased()
                    let isAudioOnly = !codecs.isEmpty && !codecs.contains("avc") && !codecs.contains("hvc") && !codecs.contains("hev") && !codecs.contains("vp0") && !codecs.contains("av0") && height == 0
                    var nextIdx = idx + 1
                    while nextIdx < lines.count && (lines[nextIdx].isEmpty || lines[nextIdx].hasPrefix("#")) {
                        nextIdx += 1
                    }
                    if nextIdx < lines.count,
                       let varURL = resolveHLSReference(lines[nextIdx], baseURL: loaded.baseURL) {
                        variants.append(VariantChoice(
                            url: varURL,
                            bandwidth: bw,
                            height: height,
                            audioGroup: attrs["AUDIO"],
                            isAudioOnly: isAudioOnly
                        ))
                        idx = nextIdx
                    }
                }
                idx += 1
            }

            let videoVariants = variants.filter { !$0.isAudioOnly }
            let pool = videoVariants.isEmpty ? variants : videoVariants
            let capped = pool.filter { $0.height == 0 || $0.height <= 1080 }
            let preferredPool = capped.isEmpty ? pool : capped
            guard let chosen = preferredPool.max(by: { lhs, rhs in
                if lhs.height != rhs.height && lhs.height > 0 && rhs.height > 0 { return lhs.height < rhs.height }
                return lhs.bandwidth < rhs.bandwidth
            }) else {
                return .failure(HLSDownloadError(message: "Không tìm thấy luồng video khả dụng trong HLS"))
            }
            videoPlaylistURL = chosen.url
            videoPreloadedText = nil
            if let grp = chosen.audioGroup, let aud = audioURIByGroup[grp] {
                audioPlaylistURL = aud.url
            }
        }

        if let audioURL = audioPlaylistURL {
            // Demuxed audio + video HLS (e.g., Youku / FreeReels)
            let vidMediaBase = "\(hash)"
            let vidPlName = "\(hash)_vid.m3u8"
            let audMediaBase = "\(hash)_aud"
            let audPlName = "\(hash)_aud.m3u8"
            let masterPlName = "\(hash).m3u8"

            let vidTrack = await downloadSingleHLSTrack(
                playlistURL: videoPlaylistURL,
                preloadedText: videoPreloadedText,
                mediaBaseName: vidMediaBase,
                playlistFileName: vidPlName,
                filesDir: filesDir,
                headers: activeHeaders,
                progressStart: 0.06,
                progressSpan: 0.72,
                onProgress: onProgress
            )
            let vidInfo: (mediaFileName: String, bytes: Int64)
            switch vidTrack {
            case .success(let ok): vidInfo = ok
            case .failure(let err): return .failure(err)
            }

            let audTrack = await downloadSingleHLSTrack(
                playlistURL: audioURL,
                preloadedText: nil,
                mediaBaseName: audMediaBase,
                playlistFileName: audPlName,
                filesDir: filesDir,
                headers: activeHeaders,
                progressStart: 0.78,
                progressSpan: 0.18,
                onProgress: onProgress
            )
            let audInfo: (mediaFileName: String, bytes: Int64)
            switch audTrack {
            case .success(let ok): audInfo = ok
            case .failure(let err):
                try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(vidInfo.mediaFileName))
                try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(vidPlName))
                return .failure(err)
            }

            let masterText = """
            #EXTM3U
            #EXT-X-VERSION:7
            #EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="aud",NAME="Default",DEFAULT=YES,AUTOSELECT=YES,URI="\(audPlName)"
            #EXT-X-STREAM-INF:BANDWIDTH=3500000,AUDIO="aud"
            \(vidPlName)
            """
            let masterDest = filesDir.appendingPathComponent(masterPlName)
            do {
                try Data(masterText.utf8).write(to: masterDest, options: .atomic)
            } catch {
                return .failure(error)
            }
            onProgress(0.98)
            return .success(HLSDownloadOutcome(
                mediaFileName: vidInfo.mediaFileName,
                playlistFileName: masterPlName,
                companionFiles: [audInfo.mediaFileName, vidPlName, audPlName],
                totalBytes: vidInfo.bytes + audInfo.bytes
            ))
        } else {
            let track = await downloadSingleHLSTrack(
                playlistURL: videoPlaylistURL,
                preloadedText: videoPreloadedText,
                mediaBaseName: hash,
                playlistFileName: "\(hash).m3u8",
                filesDir: filesDir,
                headers: activeHeaders,
                progressStart: 0.06,
                progressSpan: 0.90,
                onProgress: onProgress
            )
            switch track {
            case .success(let ok):
                return .success(HLSDownloadOutcome(
                    mediaFileName: ok.mediaFileName,
                    playlistFileName: "\(hash).m3u8",
                    companionFiles: [],
                    totalBytes: ok.bytes
                ))
            case .failure(let err):
                return .failure(err)
            }
        }
    }

    private nonisolated static func downloadSingleHLSTrack(
        playlistURL: URL,
        preloadedText: String?,
        mediaBaseName: String,
        playlistFileName: String,
        filesDir: URL,
        headers: [String: String],
        progressStart: Double,
        progressSpan: Double,
        onProgress: @escaping @Sendable (Double) -> Void
    ) async -> Result<(mediaFileName: String, bytes: Int64), Error> {
        guard let loaded = await loadHLSPlaylistText(url: playlistURL, preloadedText: preloadedText, extraHeaders: headers) else {
            return .failure(HLSDownloadError(message: "Không tải được danh sách phân đoạn HLS"))
        }
        let cleaned = HLSAdCleaner.cleanMediaPlaylist(loaded.text, baseURL: loaded.baseURL).cleanedPlaylist
        let lines = cleaned
            .replacingOccurrences(of: "\r\n", with: "\n")
            .replacingOccurrences(of: "\r", with: "\n")
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { String($0).trimmingCharacters(in: .whitespaces) }

        struct KeySpec: Sendable {
            var method: String
            var uri: URL?
            var iv: Data?
        }
        struct SegmentSpec: Sendable {
            var index: Int
            var rawMediaSequence: UInt64
            var url: URL
            var duration: Double
            var byteRange: (offset: Int64, length: Int64)?
            var key: KeySpec?
            var discontinuity: Bool
        }

        var rawSeqQueues = HLSPlaylistSegmentTableParser.mapRawMediaSequences(in: loaded.text, baseURL: loaded.baseURL)
        var targetDuration = 6
        var mediaSequence: UInt64 = 0
        var activeKey: KeySpec? = nil
        var initMap: (url: URL, byteRange: (offset: Int64, length: Int64)?)? = nil
        var rollingOffset: Int64 = 0
        var pendingByteRange: (offset: Int64, length: Int64)? = nil
        var pendingDuration: Double = 6.0
        var pendingDiscontinuity = false
        var segments: [SegmentSpec] = []

        for line in lines {
            if line.isEmpty { continue }
            if line.hasPrefix("#EXT-X-TARGETDURATION:") {
                if let d = Double(line.dropFirst("#EXT-X-TARGETDURATION:".count).trimmingCharacters(in: .whitespaces)), d > 0 {
                    targetDuration = Int(ceil(d))
                }
            } else if line.hasPrefix("#EXT-X-MEDIA-SEQUENCE:") {
                if let seq = UInt64(line.dropFirst("#EXT-X-MEDIA-SEQUENCE:".count).trimmingCharacters(in: .whitespaces)) {
                    mediaSequence = seq
                }
            } else if line.hasPrefix("#EXT-X-KEY:") {
                let attrs = parseHLSAttributes(String(line.dropFirst("#EXT-X-KEY:".count)))
                let method = (attrs["METHOD"] ?? "NONE").uppercased()
                if method == "NONE" {
                    activeKey = nil
                } else if method == "AES-128" {
                    let keyURL = attrs["URI"].flatMap { resolveHLSReference($0, baseURL: loaded.baseURL) }
                    let ivData = attrs["IV"].flatMap { parseHexIV($0) }
                    activeKey = KeySpec(method: method, uri: keyURL, iv: ivData)
                } else {
                    return .failure(HLSDownloadError(message: "Luồng HLS này có mã hoá DRM (\(method)) không hỗ trợ tải offline."))
                }
            } else if line.hasPrefix("#EXT-X-MAP:") {
                let attrs = parseHLSAttributes(String(line.dropFirst("#EXT-X-MAP:".count)))
                if let uri = attrs["URI"], let mapURL = resolveHLSReference(uri, baseURL: loaded.baseURL) {
                    var mapRolling: Int64 = 0
                    let mapRange = attrs["BYTERANGE"].flatMap { HLSPlaylistSegmentTableParser.parseByteRangeSpec($0, rollingNextOffset: &mapRolling) }
                    initMap = (mapURL, mapRange)
                }
            } else if line.hasPrefix("#EXT-X-BYTERANGE:") {
                let spec = String(line.dropFirst("#EXT-X-BYTERANGE:".count)).trimmingCharacters(in: .whitespaces)
                pendingByteRange = HLSPlaylistSegmentTableParser.parseByteRangeSpec(spec, rollingNextOffset: &rollingOffset)
            } else if line == "#EXT-X-DISCONTINUITY" {
                pendingDiscontinuity = true
            } else if line.hasPrefix("#EXTINF:") {
                let rest = line.dropFirst("#EXTINF:".count)
                let numStr = rest.split(separator: ",", maxSplits: 1).first.map(String.init) ?? ""
                if let d = Double(numStr.trimmingCharacters(in: .whitespaces)), d > 0 {
                    pendingDuration = d
                }
            } else if !line.hasPrefix("#") {
                if let segURL = resolveHLSReference(line, baseURL: loaded.baseURL) {
                    let rawSeq: UInt64
                    if var q = rawSeqQueues[segURL.absoluteString], !q.isEmpty {
                        rawSeq = q.removeFirst()
                        rawSeqQueues[segURL.absoluteString] = q
                    } else {
                        rawSeq = mediaSequence + UInt64(segments.count)
                    }
                    segments.append(SegmentSpec(
                        index: segments.count,
                        rawMediaSequence: rawSeq,
                        url: segURL,
                        duration: pendingDuration,
                        byteRange: pendingByteRange,
                        key: activeKey,
                        discontinuity: pendingDiscontinuity
                    ))
                    pendingByteRange = nil
                    pendingDiscontinuity = false
                }
            }
        }

        guard !segments.isEmpty else {
            return .failure(HLSDownloadError(message: "Danh sách HLS không có phân đoạn video để tải"))
        }

        // Pre-fetch unique AES-128 keys once
        var keyCache: [URL: Data] = [:]
        let uniqueKeyURLs = Set(segments.compactMap { $0.key?.uri })
        for keyURL in uniqueKeyURLs {
            guard !Task.isCancelled else { return .failure(CancellationError()) }
            guard let fetched = await fetchHLSPayload(url: keyURL, headers: loaded.headers), fetched.data.count == 16 else {
                return .failure(HLSDownloadError(message: "Không lấy được khoá giải mã AES-128 của nguồn"))
            }
            keyCache[keyURL] = fetched.data
        }

        let isFMP4 = initMap != nil
        let mediaExt = isFMP4 ? "mp4" : "ts"
        let mediaFileName = "\(mediaBaseName).\(mediaExt)"
        let mediaDest = filesDir.appendingPathComponent(mediaFileName)
        let playlistDest = filesDir.appendingPathComponent(playlistFileName)

        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: mediaDest)
        try? FileManager.default.removeItem(at: playlistDest)
        FileManager.default.createFile(atPath: mediaDest.path, contents: nil)

        guard let fh = try? FileHandle(forWritingTo: mediaDest) else {
            return .failure(HLSDownloadError(message: "Không tạo được tệp lưu trữ ngoại tuyến"))
        }
        var closedFH = false
        func cleanupOnFailure() {
            if !closedFH {
                try? fh.close()
                closedFH = true
            }
            try? FileManager.default.removeItem(at: mediaDest)
            try? FileManager.default.removeItem(at: playlistDest)
        }

        var currentOffset: Int64 = 0
        var initLen: Int64? = nil

        if let initMap {
            guard !Task.isCancelled else { cleanupOnFailure(); return .failure(CancellationError()) }
            guard let initFetched = await fetchHLSPayload(url: initMap.url, headers: loaded.headers, byteRange: initMap.byteRange),
                  !initFetched.data.isEmpty else {
                cleanupOnFailure()
                return .failure(HLSDownloadError(message: "Không tải được phân đoạn khởi tạo fMP4"))
            }
            do {
                try fh.write(contentsOf: initFetched.data)
                initLen = Int64(initFetched.data.count)
                currentOffset = Int64(initFetched.data.count)
            } catch {
                cleanupOnFailure()
                return .failure(error)
            }
        }

        var writtenRecords: [OfflineHLSSegmentRecord] = []
        writtenRecords.reserveCapacity(segments.count)
        let batchSize = 8
        let totalCount = segments.count
        var processedCount = 0
        let keySnapshot = keyCache
        let reqHeaders = loaded.headers

        for batchStart in stride(from: 0, to: totalCount, by: batchSize) {
            guard !Task.isCancelled else { cleanupOnFailure(); return .failure(CancellationError()) }
            let batchEnd = min(batchStart + batchSize, totalCount)
            let batch = Array(segments[batchStart..<batchEnd])

            let batchResults: [Int: Data] = await withTaskGroup(of: (Int, Data?).self) { group in
                var out: [Int: Data] = [:]
                var nextIdx = 0
                let concurrency = min(4, batch.count)

                func enqueue(_ localIdx: Int, into group: inout TaskGroup<(Int, Data?)>) {
                    let seg = batch[localIdx]
                    group.addTask {
                        guard !Task.isCancelled else { return (seg.index, nil) }
                        guard let fetched = await fetchHLSPayload(url: seg.url, headers: reqHeaders, byteRange: seg.byteRange) else {
                            return (seg.index, nil)
                        }
                        var payload = fetched.data
                        if let k = seg.key, k.method == "AES-128", let kURL = k.uri, let kData = keySnapshot[kURL] {
                            let iv = k.iv ?? sequenceIV(seg.rawMediaSequence)
                            guard let decrypted = decryptAES128CBC(data: payload, key: kData, iv: iv), !decrypted.isEmpty else {
                                return (seg.index, nil)
                            }
                            payload = decrypted
                        }
                        if !isFMP4, let slice = LocalMediaHeaderProxy.detectDisguisedMPEGTSSlice(in: payload) {
                            if slice.offset > 0 && slice.offset < payload.count {
                                payload = payload.subdata(in: slice.offset..<payload.count)
                            }
                            if let exactLen = slice.length, exactLen > 0 && payload.count > exactLen {
                                payload = payload.prefix(exactLen)
                            }
                        }
                        guard !payload.isEmpty else { return (seg.index, nil) }
                        return (seg.index, payload)
                    }
                }

                while nextIdx < concurrency {
                    enqueue(nextIdx, into: &group)
                    nextIdx += 1
                }
                for await (segIdx, segData) in group {
                    if let segData { out[segIdx] = segData }
                    if nextIdx < batch.count && !Task.isCancelled {
                        enqueue(nextIdx, into: &group)
                        nextIdx += 1
                    }
                }
                return out
            }

            guard !Task.isCancelled else { cleanupOnFailure(); return .failure(CancellationError()) }

            for seg in batch {
                processedCount += 1
                guard let segData = batchResults[seg.index], !segData.isEmpty else { continue }
                do {
                    try fh.write(contentsOf: segData)
                    let segLen = Int64(segData.count)
                    writtenRecords.append(OfflineHLSSegmentRecord(
                        duration: seg.duration,
                        offset: currentOffset,
                        length: segLen,
                        discontinuity: seg.discontinuity
                    ))
                    currentOffset += segLen
                } catch {
                    cleanupOnFailure()
                    return .failure(error)
                }
            }
            let ratio = progressStart + (Double(processedCount) / Double(totalCount)) * progressSpan
            onProgress(ratio)
        }

        try? fh.close()
        closedFH = true

        let minRequired = max(1, Int(Double(totalCount) * 0.85))
        guard writtenRecords.count >= minRequired, currentOffset > 0 else {
            cleanupOnFailure()
            return .failure(HLSDownloadError(message: "Một số phân đoạn video từ nguồn không phản hồi (\(writtenRecords.count)/\(totalCount))"))
        }

        let manifest = synthesizeOfflineByteRangePlaylist(
            mediaFileName: mediaFileName,
            targetDuration: targetDuration,
            initMapLength: initLen,
            segments: writtenRecords
        )
        do {
            try Data(manifest.utf8).write(to: playlistDest, options: .atomic)
        } catch {
            cleanupOnFailure()
            return .failure(error)
        }
        return .success((mediaFileName, currentOffset))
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

// MARK: - Universal Long-Press "Tải từ nguồn về" Context Menu & Multi-Episode Picker Sheet

struct WorkDownloadPickerTarget: Identifiable {
    let id = UUID()
    let sourceID: SourceID
    let source: SourceManifest?
    let work: CatalogWork
}

/// Reusable `.contextMenu` action group offering status-aware `"Tải từ nguồn về"` on any card, track, episode, chapter, or short.
struct SourceDownloadContextMenuItems: View {
    @Environment(AppModel.self) private var app
    var sourceID: SourceID
    var item: CatalogItem
    var work: CatalogWork?

    init(sourceID: SourceID, item: CatalogItem, work: CatalogWork? = nil) {
        self.sourceID = sourceID
        self.item = item
        self.work = work
    }

    init(sourceID: SourceID, work: CatalogWork) {
        self.sourceID = sourceID
        self.item = work.primaryItem
        self.work = work
    }

    var body: some View {
        let targetItem = work?.primaryItem ?? item
        if !targetItem.isLiveChannel {
            let isMultiEpisode = (work?.episodes.count ?? 0) > 1
            if isMultiEpisode, let work {
                Button {
                    HapticTap.light()
                    app.triggerSourceDownload(sourceID: sourceID, work: work)
                } label: {
                    Label("Tải từ nguồn về…", systemImage: "arrow.down.circle")
                }
                Button {
                    HapticTap.light()
                    app.downloadAllEpisodesFromWork(sourceID: sourceID, work: work)
                } label: {
                    Label("Tải tất cả (\(work.episodes.count))", systemImage: "arrow.down.circle.fill")
                }
            } else {
                let dlStatus = app.downloads.status(sourceID: sourceID, itemID: targetItem.id)
                let dlKey = OfflineDownloadManager.makeKey(sourceID: sourceID, itemID: targetItem.id)
                switch dlStatus {
                case .downloading(let progress):
                    let pct = Int((progress * 100).rounded())
                    Button(role: .destructive) {
                        HapticTap.light()
                        app.downloads.cancel(key: dlKey)
                        app.showHUD("Đã huỷ tải \(targetItem.title)")
                    } label: {
                        Label("Huỷ tải (\(pct)%)", systemImage: "xmark.circle")
                    }
                case .completed:
                    Button {
                        HapticTap.light()
                        app.showHUD("Đã lưu trong Thư viện › Tải về")
                    } label: {
                        Label("Đã tải offline", systemImage: "checkmark.circle.fill")
                    }
                    Button(role: .destructive) {
                        HapticTap.light()
                        app.downloads.delete(key: dlKey)
                        app.showHUD("Đã xoá bản tải về")
                    } label: {
                        Label("Xoá bản tải về", systemImage: "trash")
                    }
                case .idle, .failed:
                    let canDownload = app.downloads.isDownloadable(targetItem)
                        || (work.map { app.downloads.isDownloadableWork($0) } ?? false)
                    if canDownload {
                        Button {
                            HapticTap.light()
                            if let work {
                                app.triggerSourceDownload(sourceID: sourceID, work: work)
                            } else {
                                app.triggerSourceDownload(sourceID: sourceID, item: targetItem)
                            }
                        } label: {
                            Label("Tải từ nguồn về", systemImage: "arrow.down.circle")
                        }
                    }
                }
            }
        }
    }
}

/// Native sheet presented when long-pressing a multi-episode/multi-chapter work to pick episodes/chapters to download from the source.
struct WorkDownloadPickerSheet: View {
    @Environment(AppModel.self) private var app
    @Environment(\.dismiss) private var dismiss

    let target: WorkDownloadPickerTarget
    @State private var selectedIDs: Set<String> = []
    @State private var searchQuery: String = ""

    private var allEpisodes: [CatalogItem] {
        target.work.episodes.isEmpty ? [target.work.primaryItem] : target.work.episodes
    }

    private var filteredEpisodes: [CatalogItem] {
        let q = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return allEpisodes }
        return allEpisodes.filter { ep in
            ep.title.lowercased().contains(q)
                || ep.subtitle.lowercased().contains(q)
                || (ep.edition?.lowercased().contains(q) ?? false)
        }
    }

    private var unitLabel: String {
        switch target.work.kind {
        case .manga, .novel: return "chương"
        case .music: return "bài"
        default: return "tập"
        }
    }

    private var downloadedCount: Int {
        allEpisodes.filter { app.downloads.isDownloaded(sourceID: target.sourceID, itemID: $0.id) }.count
    }

    private var undownloadedEligible: [CatalogItem] {
        allEpisodes.filter { ep in
            app.downloads.isDownloadable(ep)
                && !app.downloads.isDownloaded(sourceID: target.sourceID, itemID: ep.id)
                && !app.downloads.status(sourceID: target.sourceID, itemID: ep.id).isDownloading
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    headerCard
                    quickActionChips
                }
                .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 8, trailing: 16))

                Section("Danh sách \(unitLabel) (\(filteredEpisodes.count))") {
                    ForEach(filteredEpisodes) { ep in
                        episodePickerRow(ep)
                    }
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("Tải từ nguồn về")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Đóng") { dismiss() }
                }
            }
            .safeAreaInset(edge: .bottom) {
                bottomActionBar
            }
            .modifier(ConditionalSearchableModifier(enabled: allEpisodes.count >= 12, text: $searchQuery, prompt: "Tìm \(unitLabel)…"))
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if selectedIDs.isEmpty {
                for ep in undownloadedEligible.prefix(1) {
                    selectedIDs.insert(ep.id)
                }
            }
        }
    }

    private var headerCard: some View {
        HStack(spacing: 12) {
            CachedCoverImage(urlString: target.work.coverURL, fallbackSymbol: target.work.primaryItem.symbol, maxPixelSize: 160)
                .frame(width: 52, height: 68)
                .background(app.theme.filledAccentColor.opacity(0.16))
                .meineMediaFrame(cornerRadius: 10)
            VStack(alignment: .leading, spacing: 4) {
                Text(target.work.title)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .lineLimit(2)
                Text("\(allEpisodes.count) \(unitLabel) · Đã tải \(downloadedCount)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
            Spacer(minLength: 0)
        }
    }

    private var quickActionChips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                Button {
                    HapticTap.medium()
                    enqueueItems(undownloadedEligible)
                } label: {
                    Label("Tải tất cả chưa tải (\(undownloadedEligible.count))", systemImage: "arrow.down.circle.fill")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentInkColor)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(app.theme.filledAccentColor, in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(undownloadedEligible.isEmpty)

                if undownloadedEligible.count > 10 {
                    Button {
                        HapticTap.selection()
                        selectedIDs = Set(undownloadedEligible.prefix(10).map(\.id))
                    } label: {
                        Text("10 \(unitLabel) đầu")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 38)
                            .background(Color.secondary.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    HapticTap.selection()
                    if selectedIDs.count == undownloadedEligible.count {
                        selectedIDs.removeAll()
                    } else {
                        selectedIDs = Set(undownloadedEligible.map(\.id))
                    }
                } label: {
                    Text(selectedIDs.count == undownloadedEligible.count && !undownloadedEligible.isEmpty ? "Bỏ chọn" : "Chọn hết")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 38)
                        .background(Color.secondary.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(undownloadedEligible.isEmpty)
            }
            .padding(.vertical, 2)
        }
    }

    @ViewBuilder
    private func episodePickerRow(_ ep: CatalogItem) -> some View {
        let status = app.downloads.status(sourceID: target.sourceID, itemID: ep.id)
        let isSelected = selectedIDs.contains(ep.id)
        Button {
            switch status {
            case .completed:
                HapticTap.light()
                app.showHUD("\(ep.title) đã có sẵn offline")
            case .downloading:
                HapticTap.light()
                app.downloads.cancel(key: OfflineDownloadManager.makeKey(sourceID: target.sourceID, itemID: ep.id))
                app.showHUD("Đã huỷ tải \(ep.title)")
            case .idle, .failed:
                HapticTap.selection()
                if isSelected {
                    selectedIDs.remove(ep.id)
                } else {
                    selectedIDs.insert(ep.id)
                }
            }
        } label: {
            HStack(spacing: 12) {
                switch status {
                case .completed:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                case .downloading(let p):
                    DownloadProgressRing(progress: p, tint: app.theme.filledAccentColor, size: 22, lineWidth: 2.2)
                case .idle, .failed:
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.title3)
                        .foregroundStyle(isSelected ? app.theme.filledAccentColor : .secondary)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text(ep.title)
                        .font(.subheadline.weight(.medium))
                        .foregroundStyle(.primary)
                        .lineLimit(1)
                    if let ed = ep.edition, !ed.isEmpty {
                        Text(ed)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    } else if !ep.subtitle.isEmpty && ep.subtitle != ep.title {
                        Text(ep.subtitle)
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                }

                Spacer(minLength: 4)

                switch status {
                case .completed:
                    Text("Đã tải")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                case .downloading(let p):
                    Text("\(Int((p * 100).rounded()))%")
                        .font(.caption2.monospacedDigit().weight(.semibold))
                        .foregroundStyle(app.theme.filledAccentColor)
                case .failed:
                    Text("Thử lại")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.orange)
                case .idle:
                    EmptyView()
                }
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var bottomActionBar: some View {
        let chosen = allEpisodes.filter { selectedIDs.contains($0.id) }
        return VStack(spacing: 0) {
            Divider()
            Button {
                HapticTap.medium()
                enqueueItems(chosen)
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "arrow.down.circle.fill")
                    Text(chosen.isEmpty ? "Chọn \(unitLabel) để tải" : "Tải \(chosen.count) \(unitLabel) từ nguồn về")
                }
            }
            .buttonStyle(MeineButtonStyle(.primary, fullWidth: true))
            .disabled(chosen.isEmpty)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .background(.ultraThinMaterial)
        }
    }

    private func enqueueItems(_ items: [CatalogItem]) {
        let eligible = items.filter { ep in
            app.downloads.isDownloadable(ep)
                && !app.downloads.isDownloaded(sourceID: target.sourceID, itemID: ep.id)
                && !app.downloads.status(sourceID: target.sourceID, itemID: ep.id).isDownloading
        }
        guard !eligible.isEmpty else {
            app.showHUD("Các mục chọn đã có sẵn trên máy")
            return
        }
        for ep in eligible {
            app.downloads.download(sourceID: target.sourceID, item: ep, source: target.source) { msg in
                if eligible.count == 1 { app.showHUD(msg) }
            }
        }
        if eligible.count > 1 {
            app.showHUD("Đang tải \(eligible.count) \(unitLabel) từ nguồn về")
        }
        dismiss()
    }
}

private struct ConditionalSearchableModifier: ViewModifier {
    var enabled: Bool
    @Binding var text: String
    var prompt: String

    func body(content: Content) -> some View {
        if enabled {
            content.searchable(text: $text, placement: .navigationBarDrawer(displayMode: .always), prompt: prompt)
        } else {
            content
        }
    }
}

