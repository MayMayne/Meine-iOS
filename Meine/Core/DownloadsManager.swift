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
    var fileSizeBytes: Int64
    var downloadedAt: Date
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
    var onNotice: ((String) -> Void)?
}

/// Thread-safe, leak-free URLSessionDownloadDelegate sharing ONE tuned URLSession via iOS 15+ per-task delegates.
private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private static let sharedSession: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        config.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: config)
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

    func perform(request: URLRequest) async throws -> (URL, URLResponse) {
        let task = Self.sharedSession.downloadTask(with: request)
        task.delegate = self

        lock.lock()
        self.activeTask = task
        lock.unlock()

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

    @ObservationIgnored private var activeTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var activeTokens: [String: UUID] = [:]
    @ObservationIgnored private var queuedRequests: [QueuedDownloadRequest] = []
    @ObservationIgnored private let maxConcurrentDownloads = 3
    @ObservationIgnored private let baseDirectory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
            try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
            loadIndex()
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.baseDirectory = support.appendingPathComponent("Meine/Downloads", isDirectory: true)
            loadIndexAsync()
        }
    }

    private func loadIndexAsync() {
        let dir = filesDirectory
        let idxURL = indexURL
        Task.detached(priority: .userInitiated) { [weak self] in
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            guard let data = try? Data(contentsOf: idxURL),
                  let decoded = try? JSONDecoder().decode([DownloadedMediaRecord].self, from: data) else {
                return
            }
            let valid = decoded.filter {
                FileManager.default.fileExists(atPath: dir.appendingPathComponent($0.localMediaFile).path)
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

    static func formatBytes(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    func status(sourceID: SourceID, itemID: String) -> DownloadItemStatus {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        if let job = activeJobs[key] {
            return .downloading(job.progress)
        }
        if recordByKey[key] != nil {
            return .completed
        }
        if let err = failedMessages[key] {
            return .failed(err)
        }
        return .idle
    }

    func isDownloaded(sourceID: SourceID, itemID: String) -> Bool {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        return recordByKey[key] != nil
    }

    func record(forKey key: String) -> DownloadedMediaRecord? {
        _ = records
        return recordByKey[key]
    }

    func localMediaURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key] else { return nil }
        let url = filesDirectory.appendingPathComponent(rec.localMediaFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func localLyricData(sourceID: SourceID, itemID: String) -> (data: Data, ext: String)? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localLyricFile else { return nil }
        let url = filesDirectory.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return (data, rec.localLyricExt ?? "lrc")
    }

    func localCoverURL(sourceID: SourceID, itemID: String) -> URL? {
        _ = records
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = recordByKey[key], let file = rec.localCoverFile else { return nil }
        return filesDirectory.appendingPathComponent(file)
    }

    func isDownloadable(_ item: CatalogItem) -> Bool {
        guard let raw = item.streamURL, let url = MediaLocator.url(for: raw) else { return false }
        return url.pathExtension.lowercased() != "m3u8"
    }

    func download(sourceID: SourceID, item: CatalogItem, onNotice: ((String) -> Void)? = nil) {
        let key = Self.makeKey(sourceID: sourceID, itemID: item.id)
        if activeJobs[key] != nil { return }
        if isDownloaded(sourceID: sourceID, itemID: item.id) {
            onNotice?("Đã tải sẵn trên máy")
            return
        }
        guard let rawStream = item.streamURL, let primaryURL = MediaLocator.url(for: rawStream) else {
            onNotice?("Mục này chưa có tệp để tải")
            return
        }
        if primaryURL.pathExtension.lowercased() == "m3u8" {
            onNotice?("Luồng HLS trực tiếp chưa hỗ trợ lưu tệp đơn")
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
            queuedRequests.append(QueuedDownloadRequest(key: key, sourceID: sourceID, item: item, onNotice: onNotice))
            return
        }

        startDownloadWorker(key: key, sourceID: sourceID, item: item, primaryURL: primaryURL, onNotice: onNotice)
    }

    private func pumpQueue() {
        while activeTasks.count < maxConcurrentDownloads, !queuedRequests.isEmpty {
            let next = queuedRequests.removeFirst()
            guard activeJobs[next.key] != nil,
                  let rawStream = next.item.streamURL,
                  let primaryURL = MediaLocator.url(for: rawStream) else {
                activeJobs.removeValue(forKey: next.key)
                continue
            }
            startDownloadWorker(key: next.key, sourceID: next.sourceID, item: next.item, primaryURL: primaryURL, onNotice: next.onNotice)
        }
    }

    private func startDownloadWorker(
        key: String,
        sourceID: SourceID,
        item: CatalogItem,
        primaryURL: URL,
        onNotice: ((String) -> Void)?
    ) {
        let jobToken = UUID()
        activeTokens[key] = jobToken

        let hash = Self.safeHash(key)
        let filesDir = filesDirectory
        let preferredExt: String = {
            if item.kind == .music {
                return AudioFormatSupport.preferredFileExtension(forBadge: item.badge, url: primaryURL)
            }
            let pathExt = primaryURL.pathExtension.lowercased()
            if !pathExt.isEmpty && pathExt.count <= 5 { return pathExt }
            return (item.kind == .cinema || item.kind == .shortFilm || item.kind == .shorts) ? "mp4" : "bin"
        }()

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

        let lyricURLString = item.lyricOptions.first(where: { $0.url != nil })?.url ?? item.lyricsURL
        let lyricFormatExt = item.lyricOptions.first(where: { $0.url != nil })?.formatRaw
            ?? lyricURLString.flatMap(LyricParser.formatFromFilename)?.rawValue
            ?? "lrc"
        let coverURLString = item.coverURL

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

            if primaryURL.isFileURL {
                let copied: Int64? = await Task.detached(priority: .userInitiated) {
                    let accessed = primaryURL.startAccessingSecurityScopedResource()
                    defer { if accessed { primaryURL.stopAccessingSecurityScopedResource() } }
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
                    var req = URLRequest(url: candidate)
                    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                    CloudHTTPAuthRegistry.shared.apply(to: &req)
                    let delegate = DownloadProgressDelegate { [weak self] progress in
                        Task { @MainActor [weak self] in
                            guard let self, self.activeTokens[key] == jobToken else { return }
                            self.activeJobs[key]?.progress = progress
                        }
                    }
                    do {
                        let (tmpURL, resp) = try await delegate.perform(request: req)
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

            guard !Task.isCancelled, self.activeTokens[key] == jobToken else {
                await Task.detached(priority: .utility) { try? FileManager.default.removeItem(at: mediaDest) }.value
                return
            }
            guard succeeded else {
                self.failedMessages[key] = "Không tải được tệp"
                onNotice?("Không tải được \(item.title)")
                return
            }

            // Companion synced lyric & cover writes performed completely off MainActor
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
                if let data = await Self.fetchAuxiliaryData(from: lURL), !data.isEmpty {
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

            var savedCoverFile: String?
            if let coverURLString, let cURL = MediaLocator.url(for: coverURLString) {
                if let data = await Self.fetchAuxiliaryData(from: cURL), !data.isEmpty {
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

            // Final atomic guard: prevent ghost records if cancelled or `deleteAll()` ran during auxiliary fetches!
            guard !Task.isCancelled,
                  self.activeTokens[key] == jobToken,
                  mediaStillExists else {
                let lyricToClean = savedLyricFile
                let coverToClean = savedCoverFile
                await Task.detached(priority: .utility) {
                    if let lyricToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(lyricToClean)) }
                    if let coverToClean { try? FileManager.default.removeItem(at: filesDir.appendingPathComponent(coverToClean)) }
                }.value
                return
            }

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
                fileSizeBytes: downloadedBytes,
                downloadedAt: Date()
            )
            self.records.removeAll { $0.key == key }
            self.records.insert(record, at: 0)
            self.persistIndex()
            onNotice?("Đã tải \(item.title)")
        }

        activeTasks[key] = task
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
            onNotice?(anyDownloading ? "Playlist đang được tải về" : "Tất cả mục hỗ trợ đã có trên máy")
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
        activeJobs.removeValue(forKey: key)
        pumpQueue()
    }

    func delete(key: String) {
        cancel(key: key)
        if let rec = records.first(where: { $0.key == key }) {
            let dir = filesDirectory
            let files = [rec.localMediaFile, rec.localLyricFile, rec.localCoverFile].compactMap { $0 }
            Self.indexIOQueue.async {
                for f in files { try? FileManager.default.removeItem(at: dir.appendingPathComponent(f)) }
            }
        }
        records.removeAll { $0.key == key }
        failedMessages.removeValue(forKey: key)
        persistIndex()
    }

    func deleteAll() {
        queuedRequests.removeAll()
        activeTokens.removeAll()
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        activeJobs.removeAll()
        failedMessages.removeAll()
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
        let valid = decoded.filter {
            FileManager.default.fileExists(atPath: filesDirectory.appendingPathComponent($0.localMediaFile).path)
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

    private nonisolated static func fetchAuxiliaryData(from url: URL) async -> Data? {
        if url.isFileURL {
            return await Task.detached(priority: .utility) {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try? Data(contentsOf: url)
            }.value
        }
        var urls: [URL] = [url]
        if let id = DrivePublicResolver.extractFileID(from: url) {
            if let a = DrivePublicResolver.directDownload(fileID: id), !urls.contains(a) { urls.append(a) }
            if let b = DrivePublicResolver.legacyFallbackDownload(fileID: id), !urls.contains(b) { urls.append(b) }
        }
        for candidate in urls {
            guard !Task.isCancelled else { return nil }
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 15
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            CloudHTTPAuthRegistry.shared.apply(to: &req)
            if let (data, resp) = try? await MeineNetwork.apiSession.data(for: req),
               let http = resp as? HTTPURLResponse,
               (200..<300).contains(http.statusCode),
               !data.isEmpty,
               !(http.value(forHTTPHeaderField: "Content-Type")?.lowercased().contains("text/html") ?? false) {
                return data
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
                    Text("Tải từng bài, video hoặc cả Playlist để phát ngay không cần mạng.")
                        .font(.caption)
                        .foregroundStyle(app.theme.secondaryInkColor)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
            } else if !recs.isEmpty {
                LazyVStack(spacing: 9) {
                    ForEach(recs) { rec in
                        HStack(spacing: 12) {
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

                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(rec.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(app.theme.inkColor)
                                            .lineLimit(1)
                                        Text("\(rec.artist ?? rec.kind.accessibilityName) · \(OfflineDownloadManager.formatBytes(rec.fileSizeBytes))")
                                            .font(.caption)
                                            .foregroundStyle(app.theme.secondaryInkColor)
                                            .lineLimit(1)
                                    }
                                    Spacer(minLength: 4)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(TactileCardButtonStyle())

                            Button {
                                HapticTap.light()
                                app.downloads.delete(key: rec.key)
                                app.showHUD("Đã xoá tệp tải về")
                            } label: {
                                Image(systemName: "trash")
                                    .font(.subheadline)
                                    .foregroundStyle(app.theme.secondaryInkColor)
                                    .frame(width: 44, height: 44)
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
}
