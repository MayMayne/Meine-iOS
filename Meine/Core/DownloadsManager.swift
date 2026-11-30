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

private final class DownloadProgressDelegate: NSObject, URLSessionDownloadDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<(URL, URLResponse), Error>?
    private var onProgress: (@Sendable (Double) -> Void)?
    private var lastReported: Double = -1

    init(onProgress: @escaping @Sendable (Double) -> Void) {
        self.onProgress = onProgress
    }

    func perform(request: URLRequest) async throws -> (URL, URLResponse) {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 30
        config.timeoutIntervalForResource = 600
        let session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
        let task = session.downloadTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { cont in
                lock.lock()
                self.continuation = cont
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
            session.invalidateAndCancel()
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
        let shouldReport = abs(ratio - lastReported) >= 0.025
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
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        if let error {
            resumeOnce(.failure(error))
            session.invalidateAndCancel()
        }
    }

    private func resumeOnce(_ result: Result<(URL, URLResponse), Error>) {
        lock.lock()
        let cont = continuation
        continuation = nil
        onProgress = nil
        lock.unlock()
        cont?.resume(with: result)
    }
}

@MainActor
@Observable
final class OfflineDownloadManager {
    private(set) var records: [DownloadedMediaRecord] = []
    private(set) var activeJobs: [String: ActiveDownloadJob] = [:]
    private(set) var failedMessages: [String: String] = [:]

    private var activeTasks: [String: Task<Void, Never>] = [:]
    private let baseDirectory: URL

    init(directory: URL? = nil) {
        if let directory {
            self.baseDirectory = directory
        } else {
            let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.baseDirectory = support.appendingPathComponent("Meine/Downloads", isDirectory: true)
        }
        try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        loadIndex()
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
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        if let job = activeJobs[key] {
            return .downloading(job.progress)
        }
        if record(forKey: key) != nil {
            return .completed
        }
        if let err = failedMessages[key] {
            return .failed(err)
        }
        return .idle
    }

    func isDownloaded(sourceID: SourceID, itemID: String) -> Bool {
        localMediaURL(sourceID: sourceID, itemID: itemID) != nil
    }

    func record(forKey key: String) -> DownloadedMediaRecord? {
        records.first { $0.key == key }
    }

    func localMediaURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = record(forKey: key) else { return nil }
        let url = filesDirectory.appendingPathComponent(rec.localMediaFile)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func localLyricData(sourceID: SourceID, itemID: String) -> (data: Data, ext: String)? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = record(forKey: key), let file = rec.localLyricFile else { return nil }
        let url = filesDirectory.appendingPathComponent(file)
        guard let data = try? Data(contentsOf: url), !data.isEmpty else { return nil }
        return (data, rec.localLyricExt ?? "lrc")
    }

    func localCoverURL(sourceID: SourceID, itemID: String) -> URL? {
        let key = Self.makeKey(sourceID: sourceID, itemID: itemID)
        guard let rec = record(forKey: key), let file = rec.localCoverFile else { return nil }
        let url = filesDirectory.appendingPathComponent(file)
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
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

        var candidates: [URL] = [primaryURL]
        for mirror in item.mirrors {
            if let mURL = MediaLocator.url(for: mirror), !candidates.contains(mURL) {
                candidates.append(mURL)
            }
        }
        if let fileID = DrivePublicResolver.extractFileID(from: primaryURL) {
            if let alt1 = DrivePublicResolver.directDownload(fileID: fileID), !candidates.contains(alt1) {
                candidates.append(alt1)
            }
            if let alt2 = DrivePublicResolver.legacyFallbackDownload(fileID: fileID), !candidates.contains(alt2) {
                candidates.append(alt2)
            }
        }

        let lyricURLString = item.lyricOptions.first(where: { $0.url != nil })?.url ?? item.lyricsURL
        let lyricFormatExt = item.lyricOptions.first(where: { $0.url != nil })?.formatRaw
            ?? lyricURLString.flatMap(LyricParser.formatFromFilename)?.rawValue
            ?? "lrc"
        let coverURLString = item.coverURL

        let task = Task { [weak self] in
            guard let self else { return }
            defer {
                self.activeJobs.removeValue(forKey: key)
                self.activeTasks.removeValue(forKey: key)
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
                for candidate in candidates {
                    guard !Task.isCancelled else { return }
                    var req = URLRequest(url: candidate)
                    req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
                    let delegate = DownloadProgressDelegate { [weak self] progress in
                        Task { @MainActor [weak self] in
                            self?.activeJobs[key]?.progress = progress
                        }
                    }
                    do {
                        let (tmpURL, resp) = try await delegate.perform(request: req)
                        defer { try? FileManager.default.removeItem(at: tmpURL) }
                        guard !Task.isCancelled else { return }
                        if let http = resp as? HTTPURLResponse {
                            guard (200..<300).contains(http.statusCode) else { continue }
                            if let ct = http.value(forHTTPHeaderField: "Content-Type")?.lowercased(), ct.contains("text/html") {
                                continue
                            }
                        }
                        if Self.looksLikeHTMLFile(at: tmpURL) { continue }
                        try? FileManager.default.removeItem(at: mediaDest)
                        try FileManager.default.moveItem(at: tmpURL, to: mediaDest)
                        let attrs = try? FileManager.default.attributesOfItem(atPath: mediaDest.path)
                        downloadedBytes = (attrs?[.size] as? Int64) ?? 0
                        if downloadedBytes > 512 {
                            succeeded = true
                            break
                        }
                    } catch {
                        continue
                    }
                }
            }

            guard !Task.isCancelled else { return }
            guard succeeded else {
                self.failedMessages[key] = "Không tải được tệp"
                onNotice?("Không tải được \(item.title)")
                return
            }

            // Companion synced lyric file (optional, best-effort so offline playback keeps exact lyrics!)
            var savedLyricFile: String?
            var savedLyricExt: String?
            if let inline = item.lyrics, !inline.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let lName = "\(hash).\(lyricFormatExt)"
                let lDest = filesDir.appendingPathComponent(lName)
                if let data = inline.data(using: .utf8), (try? data.write(to: lDest, options: .atomic)) != nil {
                    savedLyricFile = lName
                    savedLyricExt = lyricFormatExt
                }
            } else if let lyricURLString, let lURL = MediaLocator.url(for: lyricURLString) {
                if let data = await Self.fetchAuxiliaryData(from: lURL), !data.isEmpty {
                    let lName = "\(hash).\(lyricFormatExt)"
                    let lDest = filesDir.appendingPathComponent(lName)
                    if (try? data.write(to: lDest, options: .atomic)) != nil {
                        savedLyricFile = lName
                        savedLyricExt = lyricFormatExt
                    }
                }
            }

            // Companion cover artwork (optional, best-effort)
            var savedCoverFile: String?
            if let coverURLString, let cURL = MediaLocator.url(for: coverURLString) {
                if let data = await Self.fetchAuxiliaryData(from: cURL), !data.isEmpty {
                    let cName = "\(hash)_cover.jpg"
                    let cDest = filesDir.appendingPathComponent(cName)
                    if (try? data.write(to: cDest, options: .atomic)) != nil {
                        savedCoverFile = cName
                    }
                }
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
        let pending = entries.filter { !isDownloaded(sourceID: $0.sourceID, itemID: $0.item.id) }
        guard !pending.isEmpty else {
            onNotice?("Tất cả bài hát đã có trên máy")
            return
        }
        onNotice?("Đang tải \(pending.count) bài về máy")
        for entry in pending {
            download(sourceID: entry.sourceID, item: entry.item)
        }
    }

    func cancel(key: String) {
        activeTasks[key]?.cancel()
        activeTasks.removeValue(forKey: key)
        activeJobs.removeValue(forKey: key)
    }

    func delete(key: String) {
        cancel(key: key)
        if let rec = records.first(where: { $0.key == key }) {
            try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(rec.localMediaFile))
            if let lf = rec.localLyricFile {
                try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(lf))
            }
            if let cf = rec.localCoverFile {
                try? FileManager.default.removeItem(at: filesDirectory.appendingPathComponent(cf))
            }
        }
        records.removeAll { $0.key == key }
        failedMessages.removeValue(forKey: key)
        persistIndex()
    }

    func deleteAll() {
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        activeJobs.removeAll()
        failedMessages.removeAll()
        if let files = try? FileManager.default.contentsOfDirectory(at: filesDirectory, includingPropertiesForKeys: nil) {
            for f in files { try? FileManager.default.removeItem(at: f) }
        }
        records.removeAll()
        persistIndex()
    }

    /// Test helper & offline record insertion for deterministic unit tests.
    func registerDownloadedRecord(_ record: DownloadedMediaRecord) {
        records.removeAll { $0.key == record.key }
        records.insert(record, at: 0)
        persistIndex()
    }

    private func loadIndex() {
        guard let data = try? Data(contentsOf: indexURL),
              let decoded = try? JSONDecoder().decode([DownloadedMediaRecord].self, from: data) else {
            records = []
            return
        }
        // Prune stale entries whose underlying file is missing
        let valid = decoded.filter {
            FileManager.default.fileExists(atPath: filesDirectory.appendingPathComponent($0.localMediaFile).path)
        }
        records = valid
        if valid.count != decoded.count {
            persistIndex()
        }
    }

    private func persistIndex() {
        try? FileManager.default.createDirectory(at: filesDirectory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: indexURL, options: .atomic)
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
            var req = URLRequest(url: candidate)
            req.timeoutInterval = 15
            req.setValue("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15", forHTTPHeaderField: "User-Agent")
            if let (data, resp) = try? await URLSession.shared.data(for: req),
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

// MARK: - Clean, Uncluttered Offline Downloads Panel (Used inside VaultView)

struct DownloadsManagerSectionView: View {
    @Environment(AppModel.self) private var app
    var filterKind: MediaKind? = nil
    @State private var confirmClearAll = false

    private var filteredActive: [ActiveDownloadJob] {
        app.downloads.activeList.filter { filterKind == nil || $0.kind == filterKind }
    }

    private var filteredRecords: [DownloadedMediaRecord] {
        app.downloads.records.filter { filterKind == nil || $0.kind == filterKind }
    }

    var body: some View {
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
                    Text("Dung lượng: \(app.downloads.formattedTotalSize)")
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
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(Color.red.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(14)
            .liquidGlassCard(cornerRadius: 20, border: app.theme.hairlineBorderColor)

            // Active progress rows
            if !filteredActive.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Đang tải (\(filteredActive.count))")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(app.theme.secondaryInkColor)

                    ForEach(filteredActive) { job in
                        HStack(spacing: 12) {
                            ProgressView(value: job.progress)
                                .progressViewStyle(.circular)
                                .controlSize(.small)
                                .tint(app.theme.filledAccentColor)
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
                        .liquidGlassCard(cornerRadius: 18, border: app.theme.hairlineBorderColor)
                    }
                }
            }

            // Completed offline items
            if filteredRecords.isEmpty && filteredActive.isEmpty {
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
            } else if !filteredRecords.isEmpty {
                LazyVStack(spacing: 9) {
                    ForEach(filteredRecords) { rec in
                        HStack(spacing: 12) {
                            NavigationLink(value: Route.item(rec.sourceID.rawValue, rec.itemID)) {
                                HStack(spacing: 12) {
                                    let coverURL = app.downloads.localCoverURL(sourceID: rec.sourceID, itemID: rec.itemID)?.absoluteString
                                        ?? app.item(sourceID: rec.sourceID, itemID: rec.itemID)?.coverURL
                                    ZStack {
                                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                                            .fill(app.theme.filledAccentColor.opacity(0.20))
                                        CachedCoverImage(urlString: coverURL, fallbackSymbol: rec.symbol)
                                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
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
                        .liquidGlassCard(cornerRadius: 18, border: app.theme.hairlineBorderColor)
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
            Text("Giải phóng \(app.downloads.formattedTotalSize) dữ liệu lưu ngoại tuyến trên thiết bị.")
        }
    }
}
