import AVFoundation
import Foundation
import UIKit

/// Single-Player Pool for Vertical 9:16 Shorts (Section 8.3):
/// Strictly maintains ONE active AVPlayer instance while adjacent slots show lightweight posters
/// and stream their initial 2 MB (moov atom + initial I-Frames) from local disk cache.
final class ShortsPlayerPool {
    static let shared = ShortsPlayerPool()

    private var player: AVPlayer
    private var activeLoader: ShortsCachingResourceLoader?
    private let loaderQueue = DispatchQueue(label: "app.meine.shorts.loader")
    var count: Int { 1 }

    init() {
        player = AVPlayer()
        player.actionAtItemEnd = .pause
        player.automaticallyWaitsToMinimizeStalling = false
    }

    func currentTime() -> Double {
        let value = player.currentTime().seconds
        return value.isFinite ? max(0, value) : 0
    }

    func knownDuration() -> Double {
        let value = player.currentItem?.duration.seconds ?? 0
        return value.isFinite && value > 0 ? value : 0
    }

    func isPlaying() -> Bool {
        player.timeControlStatus == .playing
    }

    func bind(_ canvas: ShortsPlayerCanvas) {
        canvas.playerLayer.player = player
        canvas.playerLayer.videoGravity = .resizeAspectFill
        canvas.backgroundColor = .black
    }

    func attach(url: URL?, cacheKey: String? = nil) {
        guard let url else {
            player.replaceCurrentItem(with: nil)
            activeLoader?.cancelAll()
            activeLoader = nil
            return
        }

        // Only engage the 2MB disk proxy when BOTH prefix AND valid total contentLength exist!
        if !url.isFileURL,
           let cacheKey,
           let cached = ShortsPreloader.loadCachedEntry(key: cacheKey),
           cached.totalLength > 0,
           !cached.prefix.isEmpty,
           let customURL = ShortsCachingResourceLoader.customSchemeURL(from: url) {
            activeLoader?.cancelAll()
            let asset = AVURLAsset(url: customURL)
            let loader = ShortsCachingResourceLoader(
                originalURL: url,
                cachedPrefix: cached.prefix,
                totalLength: cached.totalLength
            )
            asset.resourceLoader.setDelegate(loader, queue: loaderQueue)
            activeLoader = loader
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 4
            player.replaceCurrentItem(with: item)
            return
        }

        if let asset = player.currentItem?.asset as? AVURLAsset, asset.url == url {
            return
        }
        activeLoader?.cancelAll()
        activeLoader = nil
        let item = AVPlayerItem(url: url)
        item.preferredForwardBufferDuration = 4
        player.replaceCurrentItem(with: item)
    }

    func play() { player.play() }
    func pause() { player.pause() }

    func seek(_ seconds: Double) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        player.seek(to: CMTime(seconds: safe, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    var seconds: Double { currentTime() }
}

/// Downloads and caches the first 2 MB (moov atom + initial I-Frame cluster) and its exact Content-Range total length.
enum ShortsPreloader {
    static let byteBudget = 2_000_000

    struct CachedEntry {
        var prefix: Data
        var totalLength: Int64
    }

    static func cacheKey(_ id: String) -> String {
        "shorts:\(id)"
    }

    static func cacheFileURL(for key: String) -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("MeineShorts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let safe = key.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        return folder.appendingPathComponent(safe)
    }

    static func metaFileURL(for key: String) -> URL {
        cacheFileURL(for: key).appendingPathExtension("meta")
    }

    static func loadCachedEntry(key: String) -> CachedEntry? {
        guard let prefix = try? Data(contentsOf: cacheFileURL(for: key)),
              let metaText = try? String(contentsOf: metaFileURL(for: key), encoding: .utf8),
              let total = Int64(metaText.trimmingCharacters(in: .whitespacesAndNewlines)),
              total > 0 else { return nil }
        return CachedEntry(prefix: prefix, totalLength: total)
    }

    static func preload(url: URL, key: String) async {
        guard !url.isFileURL else { return }
        let dest = cacheFileURL(for: key)
        if FileManager.default.fileExists(atPath: dest.path),
           FileManager.default.fileExists(atPath: metaFileURL(for: key).path) { return }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(byteBudget - 1)", forHTTPHeaderField: "Range")
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let clipped = data.prefix(byteBudget)
            guard !clipped.isEmpty else { return }

            var totalLength: Int64 = Int64(clipped.count)
            if let http = response as? HTTPURLResponse {
                if let rangeHeader = http.value(forHTTPHeaderField: "Content-Range"),
                   let slash = rangeHeader.split(separator: "/").last,
                   let parsedTotal = Int64(slash), parsedTotal > 0 {
                    totalLength = parsedTotal
                } else if http.statusCode == 200, http.expectedContentLength > 0 {
                    totalLength = http.expectedContentLength
                }
            }
            try clipped.write(to: dest, options: .atomic)
            try "\(totalLength)".write(to: metaFileURL(for: key), atomically: true, encoding: .utf8)
        } catch {
            return
        }
    }
}

/// Streams the first 2 MB instantly from local disk and streams remaining ranges incrementally
/// via URLSessionDataDelegate (never buffering full MP4s into RAM!).
final class ShortsCachingResourceLoader: NSObject, AVAssetResourceLoaderDelegate, URLSessionDataDelegate {
    private let originalURL: URL
    private let cachedPrefix: Data
    private var totalLength: Int64
    private var session: URLSession?
    private var activeTasks: [Int: AVAssetResourceLoadingRequest] = [:]
    private let lock = NSLock()

    init(originalURL: URL, cachedPrefix: Data, totalLength: Int64) {
        self.originalURL = originalURL
        self.cachedPrefix = cachedPrefix
        self.totalLength = totalLength
        super.init()
        let config = URLSessionConfiguration.default
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: nil)
    }

    func cancelAll() {
        lock.lock()
        let reqs = Array(activeTasks.values)
        activeTasks.removeAll()
        lock.unlock()
        for r in reqs { r.finishLoading() }
        session?.invalidateAndCancel()
        session = nil
    }

    static func customSchemeURL(from url: URL) -> URL? {
        guard var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        comps.scheme = "meine-short"
        return comps.url
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        if let infoReq = loadingRequest.contentInformationRequest {
            infoReq.isByteRangeAccessSupported = true
            infoReq.contentType = "public.mpeg-4"
            infoReq.contentLength = totalLength
        }

        guard let dataReq = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let start = Int(dataReq.requestedOffset)
        let requestedEnd = min(Int(totalLength), start + dataReq.requestedLength)
        guard requestedEnd > start else {
            loadingRequest.finishLoading()
            return true
        }

        // Serve immediately from the preloaded 2MB disk prefix!
        if start < cachedPrefix.count {
            let prefixEnd = min(cachedPrefix.count, requestedEnd)
            let slice = cachedPrefix.subdata(in: start..<prefixEnd)
            dataReq.respond(with: slice)
            if prefixEnd >= requestedEnd {
                loadingRequest.finishLoading()
                return true
            }
        }

        // Stream remaining bytes beyond the 2MB prefix incrementally in small network chunks
        let netStart = max(start, cachedPrefix.count)
        let netEnd = requestedEnd - 1
        var req = URLRequest(url: originalURL)
        req.setValue("bytes=\(netStart)-\(netEnd)", forHTTPHeaderField: "Range")
        guard let task = session?.dataTask(with: req) else {
            loadingRequest.finishLoading()
            return true
        }
        lock.lock()
        activeTasks[task.taskIdentifier] = loadingRequest
        lock.unlock()
        task.resume()
        return true
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        lock.lock()
        let matchID = activeTasks.first(where: { $0.value === loadingRequest })?.key
        if let matchID { activeTasks.removeValue(forKey: matchID) }
        lock.unlock()
        if let matchID {
            session?.getAllTasks { tasks in
                tasks.first(where: { $0.taskIdentifier == matchID })?.cancel()
            }
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let req = activeTasks[dataTask.taskIdentifier]
        lock.unlock()
        req?.dataRequest?.respond(with: data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let req = activeTasks.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        if let error {
            req?.finishLoading(with: error)
        } else {
            req?.finishLoading()
        }
    }
}

final class ShortsPlayerCanvas: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { (layer as? AVPlayerLayer) ?? AVPlayerLayer() }
}
