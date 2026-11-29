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
            activeLoader = nil
            return
        }

        // If we have a preloaded 2MB disk prefix for this remote URL, attach via our local caching loader for 0ms startup!
        if !url.isFileURL,
           let cacheKey,
           let cachedPrefix = ShortsPreloader.loadCachedPrefix(key: cacheKey),
           !cachedPrefix.isEmpty,
           let customURL = ShortsCachingResourceLoader.customSchemeURL(from: url) {
            let asset = AVURLAsset(url: customURL)
            let loader = ShortsCachingResourceLoader(originalURL: url, cachedPrefix: cachedPrefix)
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

/// Downloads and caches the first 2 MB (moov atom + first I-Frame cluster) of upcoming shorts to disk.
enum ShortsPreloader {
    static let byteBudget = 2_000_000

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

    static func loadCachedPrefix(key: String) -> Data? {
        let url = cacheFileURL(for: key)
        return try? Data(contentsOf: url)
    }

    static func preload(url: URL, key: String) async {
        guard !url.isFileURL else { return }
        let dest = cacheFileURL(for: key)
        if FileManager.default.fileExists(atPath: dest.path) { return }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(byteBudget - 1)", forHTTPHeaderField: "Range")
        request.timeoutInterval = 20
        do {
            let (data, _) = try await URLSession.shared.data(for: request)
            let clipped = data.prefix(byteBudget)
            guard !clipped.isEmpty else { return }
            try clipped.write(to: dest, options: .atomic)
        } catch {
            return
        }
    }
}

/// Serves preloaded initial 2 MB immediately from local disk and proxies remaining byte ranges via HTTPS.
final class ShortsCachingResourceLoader: NSObject, AVAssetResourceLoaderDelegate {
    private let originalURL: URL
    private let cachedPrefix: Data
    private var totalLength: Int64 = 0

    init(originalURL: URL, cachedPrefix: Data) {
        self.originalURL = originalURL
        self.cachedPrefix = cachedPrefix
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
            if totalLength > 0 {
                infoReq.contentLength = totalLength
            }
        }

        guard let dataReq = loadingRequest.dataRequest else {
            loadingRequest.finishLoading()
            return true
        }

        let start = Int(dataReq.requestedOffset)
        let length = dataReq.requestedLength

        // Serve immediately from the 2MB local prefix if covered!
        if start < cachedPrefix.count {
            let availableEnd = min(cachedPrefix.count, start + length)
            let slice = cachedPrefix.subdata(in: start..<availableEnd)
            dataReq.respond(with: slice)
            if availableEnd >= start + length {
                loadingRequest.finishLoading()
                return true
            }
        }

        // Stream remaining bytes beyond 2MB over HTTPS
        let netStart = max(start, cachedPrefix.count)
        let netEnd = start + length - 1
        var req = URLRequest(url: originalURL)
        req.setValue("bytes=\(netStart)-\(netEnd)", forHTTPHeaderField: "Range")
        URLSession.shared.dataTask(with: req) { [weak self] data, response, error in
            if let http = response as? HTTPURLResponse,
               let contentRange = http.value(forHTTPHeaderField: "Content-Range"),
               let totalStr = contentRange.split(separator: "/").last,
               let total = Int64(totalStr) {
                self?.totalLength = total
                loadingRequest.contentInformationRequest?.contentLength = total
            }
            if let data, !data.isEmpty {
                dataReq.respond(with: data)
                loadingRequest.finishLoading()
            } else {
                loadingRequest.finishLoading(with: error)
            }
        }.resume()
        return true
    }
}

final class ShortsPlayerCanvas: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        (layer as? AVPlayerLayer) ?? AVPlayerLayer()
    }
}
