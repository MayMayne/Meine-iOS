import AVFoundation
import AVKit
import Foundation
import Observation
import SwiftUI
import UIKit

private final class ShortsPiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate {
    weak var pool: ShortsPlayerPool?

    init(pool: ShortsPlayerPool) {
        self.pool = pool
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.pool?.handlePiPWillStart()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        Task { @MainActor [weak self] in
            self?.pool?.handlePiPDidStop()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        Task { @MainActor [weak self] in
            self?.pool?.handlePiPFailedToStart()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            if let pool {
                pool.handlePiPRestoreUI(completion: completionHandler)
            } else {
                completionHandler(false)
            }
        }
    }
}

/// Single-Player Pool for Vertical 9:16 Shorts (Section 8.3):
/// Strictly maintains ONE active AVPlayer + reparentable AVPlayerLayer with full System PiP support
/// while adjacent slots show lightweight posters and stream their initial 2 MB from local disk cache.
@MainActor
@Observable
final class ShortsPlayerPool {
    static let shared = ShortsPlayerPool()

    @ObservationIgnored private var player: AVPlayer
    @ObservationIgnored let playerLayer: AVPlayerLayer
    @ObservationIgnored let pipAnchorView: UIView = {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 9, height: 16))
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.alpha = 0.015
        return v
    }()

    var isPiPActive: Bool = false
    var isPiPPossible: Bool = false
    var pendingPiPStart: Bool = false
    var isFullscreenRestorePresented: Bool = false
    var activeSourceID: SourceID? = nil
    var activeFeedItems: [CatalogItem] = []
    var activeItemID: String? = nil
    var activeLockedSeriesTitle: String? = nil

    @ObservationIgnored var activeNavigationToken: UUID? = nil
    @ObservationIgnored private var activeLoader: ShortsCachingResourceLoader?
    @ObservationIgnored private let loaderQueue = DispatchQueue(label: "app.meine.shorts.loader")
    @ObservationIgnored private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var pipDelegateProxy: ShortsPiPDelegateProxy?
    @ObservationIgnored private var pipPossibleObs: NSKeyValueObservation?
    @ObservationIgnored private var pipActiveObs: NSKeyValueObservation?
    @ObservationIgnored private var pendingPiPStartDeadline: Date?
    @ObservationIgnored private var pendingPiPRestoreCompletion: ((Bool) -> Void)?
    @ObservationIgnored private var preferredRate: Float = 1.0
    @ObservationIgnored private var attachGeneration: UInt64 = 0
    @ObservationIgnored private weak var boundCanvas: ShortsPlayerCanvas?
    @ObservationIgnored private var preferredGravity: AVLayerVideoGravity = .resizeAspectFill
    @ObservationIgnored private var aspectTask: Task<Void, Never>?
    @ObservationIgnored var autoLoop: Bool = true
    @ObservationIgnored var onPlayToEnd: (() -> Void)?
    var count: Int { 1 }

    init() {
        let av = AVPlayer()
        av.actionAtItemEnd = .none
        av.automaticallyWaitsToMinimizeStalling = true
        player = av
        let layer = AVPlayerLayer(player: av)
        layer.videoGravity = .resizeAspectFill
        layer.backgroundColor = UIColor.black.cgColor
        playerLayer = layer

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let finishedItem = note.object as? AVPlayerItem
            Task { @MainActor [weak self] in
                guard let self,
                      let finishedItem,
                      finishedItem === self.player.currentItem else { return }
                if self.autoLoop || self.isPiPActive {
                    self.player.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                    self.player.play()
                    if abs(self.preferredRate - 1.0) > 0.01 {
                        self.player.rate = self.preferredRate
                    }
                } else {
                    self.onPlayToEnd?()
                }
            }
        }

        policyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let owner = note.userInfo?["owner"] as? String
            let token = note.userInfo?["policy"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                if owner != "shorts" && (token == "videoExclusive" || token == "music" || token == "ttsSolo") {
                    self.stopPiPIfActive()
                    self.pause()
                }
            }
        }
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let policyObserver {
            NotificationCenter.default.removeObserver(policyObserver)
        }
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

    func isBuffering() -> Bool {
        player.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    func hasLoadedItem() -> Bool {
        player.currentItem != nil
    }

    func recordFeedContext(
        sourceID: SourceID,
        items: [CatalogItem],
        activeID: String?,
        lockedSeriesTitle: String?
    ) {
        activeSourceID = sourceID
        activeFeedItems = items
        activeItemID = activeID
        activeLockedSeriesTitle = lockedSeriesTitle
    }

    func bind(_ canvas: ShortsPlayerCanvas, videoGravity: AVLayerVideoGravity = .resizeAspectFill) {
        boundCanvas = canvas
        preferredGravity = videoGravity
        canvas.pool = self
        canvas.videoGravity = videoGravity
        canvas.backgroundColor = .black
        if playerLayer.player !== player {
            playerLayer.player = player
        }
        if playerLayer.superlayer !== canvas.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.removeFromSuperlayer()
            playerLayer.frame = canvas.bounds
            canvas.layer.addSublayer(playerLayer)
            CATransaction.commit()
        }
        if playerLayer.videoGravity != videoGravity {
            playerLayer.videoGravity = videoGravity
        }
        if canvas.window != nil {
            configurePiPIfNeeded(autoStartFromInline: isPlaying())
            completePendingPiPRestoreIfNeeded()
        }
    }

    func reparentPlayerLayerToAnchorIfNeeded() {
        guard pipAnchorView.window != nil else { return }
        if playerLayer.superlayer !== pipAnchorView.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.removeFromSuperlayer()
            playerLayer.frame = pipAnchorView.bounds
            pipAnchorView.layer.addSublayer(playerLayer)
            CATransaction.commit()
        }
    }

    func configurePiPIfNeeded(autoStartFromInline: Bool) {
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        if playerLayer.superlayer == nil && pipAnchorView.window != nil {
            reparentPlayerLayerToAnchorIfNeeded()
        }
        guard playerLayer.superlayer != nil else { return }

        if pipController == nil {
            guard let pip = AVPictureInPictureController(playerLayer: playerLayer) else { return }
            pip.canStartPictureInPictureAutomaticallyFromInline = autoStartFromInline && isPlaying()
            let proxy = ShortsPiPDelegateProxy(pool: self)
            pip.delegate = proxy
            pipDelegateProxy = proxy
            pipController = pip
            isPiPPossible = pip.isPictureInPicturePossible
            isPiPActive = pip.isPictureInPictureActive

            pipPossibleObs = pip.observe(\.isPictureInPicturePossible, options: [.initial, .new]) { [weak self] _, change in
                let possible = change.newValue ?? false
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.isPiPPossible = possible
                    if possible && self.pendingPiPStart {
                        if let deadline = self.pendingPiPStartDeadline, Date() <= deadline {
                            self.pendingPiPStart = false
                            self.pendingPiPStartDeadline = nil
                            if let p = self.pipController, !p.isPictureInPictureActive, p.isPictureInPicturePossible {
                                p.startPictureInPicture()
                            }
                        } else {
                            self.pendingPiPStart = false
                            self.pendingPiPStartDeadline = nil
                        }
                    }
                }
            }
            pipActiveObs = pip.observe(\.isPictureInPictureActive, options: [.initial, .new]) { [weak self] _, change in
                let active = change.newValue ?? false
                Task { @MainActor [weak self] in
                    self?.isPiPActive = active
                }
            }
        } else {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = autoStartFromInline && (player.currentItem != nil) && (isPlaying() || player.rate > 0)
        }
    }

    @discardableResult
    func togglePiP() -> Bool {
        guard AVPictureInPictureController.isPictureInPictureSupported(), player.currentItem != nil else {
            return false
        }
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
        configurePiPIfNeeded(autoStartFromInline: true)
        guard let pip = pipController else {
            pendingPiPStart = true
            pendingPiPStartDeadline = Date().addingTimeInterval(4.0)
            return false
        }
        if pip.isPictureInPictureActive {
            pendingPiPStart = false
            pendingPiPStartDeadline = nil
            pip.stopPictureInPicture()
            return false
        } else if pip.isPictureInPicturePossible {
            pendingPiPStart = false
            pendingPiPStartDeadline = nil
            pip.startPictureInPicture()
            return true
        } else {
            pendingPiPStart = true
            pendingPiPStartDeadline = Date().addingTimeInterval(4.0)
            return false
        }
    }

    func stopPiPIfActive() {
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if let pip = pipController, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        isPiPActive = false
    }

    func setInlineAutoPiPEnabled(_ enabled: Bool) {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = enabled && (player.currentItem != nil)
    }

    fileprivate func handlePiPWillStart() {
        isPiPActive = true
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
    }

    fileprivate func handlePiPDidStop() {
        isPiPActive = false
    }

    fileprivate func handlePiPFailedToStart() {
        isPiPActive = false
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
    }

    fileprivate func handlePiPRestoreUI(completion: @escaping (Bool) -> Void) {
        guard activeSourceID != nil, !activeFeedItems.isEmpty else {
            completion(false)
            return
        }
        if activeNavigationToken != nil || isFullscreenRestorePresented {
            completion(true)
            return
        }
        if let stale = pendingPiPRestoreCompletion {
            pendingPiPRestoreCompletion = nil
            stale(false)
        }
        pendingPiPRestoreCompletion = completion
        isFullscreenRestorePresented = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.55) { [weak self] in
            MainActor.assumeIsolated {
                self?.completePendingPiPRestoreIfNeeded()
            }
        }
    }

    func completePendingPiPRestoreIfNeeded() {
        guard let done = pendingPiPRestoreCompletion else { return }
        pendingPiPRestoreCompletion = nil
        done(true)
    }

    func attach(url: URL?, upstreamURL: URL? = nil, cacheKey: String? = nil) {
        attachGeneration &+= 1
        let gen = attachGeneration
        aspectTask?.cancel()
        aspectTask = nil
        preferredRate = 1.0

        guard let url else {
            if isPiPActive { return }
            player.replaceCurrentItem(with: nil)
            activeLoader?.cancelAll()
            activeLoader = nil
            setInlineAutoPiPEnabled(false)
            return
        }

        let headerTarget = upstreamURL ?? url
        let isHLS = HLSAdCleaner.isHLSURL(url) || HLSAdCleaner.isHLSURL(headerTarget)
        let isLocalNet = CloudMediaTypeSniffer.isLocalNetworkHost(url)
        let lowerScheme = url.scheme?.lowercased() ?? ""
        let isVaxScheme = lowerScheme == "vax" || lowerScheme == "meine"

        // Only engage the 2MB disk proxy for non-HLS remote MP4s when BOTH prefix AND valid total contentLength exist!
        // Skip Google Drive fast-start `videoplayback` URLs (already `moov`-at-byte-24 on Google's edge CDN with IP/TTL tokens).
        if !url.isFileURL,
           !isHLS,
           !isLocalNet,
           !isVaxScheme,
           !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url),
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
            player.automaticallyWaitsToMinimizeStalling = false
            player.replaceCurrentItem(with: item)
            inspectNaturalAspect(for: asset, generation: gen)
            return
        }

        if let asset = player.currentItem?.asset as? AVURLAsset, asset.url == url {
            return
        }
        activeLoader?.cancelAll()
        activeLoader = nil

        // Always keep stall-minimization ON for HLS/network streams (prevents black-frame stalls on plugin m3u8),
        // and OFF only for instant local file playback.
        player.automaticallyWaitsToMinimizeStalling = isHLS || !url.isFileURL

        let assetOptions = CloudHTTPAuthRegistry.shared.avAssetOptions(for: headerTarget)
        let asset = AVURLAsset(url: url, options: assetOptions.isEmpty ? nil : assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isHLS ? 6 : 4
        player.replaceCurrentItem(with: item)
        inspectNaturalAspect(for: asset, generation: gen)
    }

    private func inspectNaturalAspect(for asset: AVURLAsset, generation gen: UInt64) {
        aspectTask = Task { @MainActor [weak self] in
            guard let tracks = try? await asset.loadTracks(withMediaType: .video),
                  let track = tracks.first else { return }
            let rawSize = (try? await track.load(.naturalSize)) ?? .zero
            let transform = (try? await track.load(.preferredTransform)) ?? .identity
            guard let self, !Task.isCancelled, self.attachGeneration == gen else { return }
            let transformed = rawSize.applying(transform)
            let w = abs(transformed.width)
            let h = abs(transformed.height)
            guard w > 1, h > 1 else { return }
            let targetGravity: AVLayerVideoGravity = (w > h * 1.05) ? .resizeAspect : self.preferredGravity
            if self.playerLayer.videoGravity != targetGravity {
                self.playerLayer.videoGravity = targetGravity
            }
        }
    }

    func play() {
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
        player.play()
        if abs(preferredRate - 1.0) > 0.01 {
            player.rate = preferredRate
        }
        configurePiPIfNeeded(autoStartFromInline: true)
    }

    func pause() {
        preferredRate = 1.0
        player.pause()
        if !isPiPActive {
            setInlineAutoPiPEnabled(false)
        }
    }

    func setRate(_ rate: Float) {
        let clamped = min(max(rate, 0.5), 2.5)
        preferredRate = clamped
        if player.timeControlStatus == .playing || player.rate > 0 {
            player.rate = clamped
        }
    }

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
        let lowerScheme = url.scheme?.lowercased() ?? ""
        guard !url.isFileURL,
              !HLSAdCleaner.isHLSURL(url),
              !CloudMediaTypeSniffer.isLocalNetworkHost(url),
              !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url),
              lowerScheme != "vax",
              lowerScheme != "meine" else { return }
        let dest = cacheFileURL(for: key)
        if FileManager.default.fileExists(atPath: dest.path),
           FileManager.default.fileExists(atPath: metaFileURL(for: key).path) { return }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(byteBudget - 1)", forHTTPHeaderField: "Range")
        CloudHTTPAuthRegistry.shared.apply(to: &request)
        request.timeoutInterval = 20
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let clipped = data.prefix(byteBudget)
            guard !clipped.isEmpty else { return }

            var validTotalLength: Int64?
            if let http = response as? HTTPURLResponse {
                if http.statusCode == 206,
                   let rangeHeader = http.value(forHTTPHeaderField: "Content-Range"),
                   let slash = rangeHeader.split(separator: "/").last,
                   let parsedTotal = Int64(slash), parsedTotal > 0 {
                    validTotalLength = parsedTotal
                } else if http.statusCode == 200,
                          http.expectedContentLength > 0,
                          Int64(data.count) >= http.expectedContentLength,
                          Int64(clipped.count) == http.expectedContentLength {
                    // Only cache HTTP 200 if the entire short fits inside the 2 MB budget
                    validTotalLength = http.expectedContentLength
                }
            }
            guard let totalLength = validTotalLength, totalLength > 0 else { return }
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

    /// Computes overflow-safe requested byte end in Int64 even when `requestsAllDataToEndOfResource` passes `Int.max`.
    static func safeRequestedEnd(
        startOffset: Int64,
        requestedLength: Int,
        requestsAllToEnd: Bool,
        totalLength: Int64
    ) -> Int64 {
        let clampedStart = max(Int64(0), startOffset)
        guard totalLength > clampedStart else { return clampedStart }
        if requestsAllToEnd { return totalLength }
        let len64 = max(Int64(0), Int64(requestedLength))
        let (sum, overflow) = clampedStart.addingReportingOverflow(len64)
        return overflow ? totalLength : min(totalLength, sum)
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

        let start64 = max(Int64(0), dataReq.requestedOffset)
        let requestedEnd64 = Self.safeRequestedEnd(
            startOffset: start64,
            requestedLength: dataReq.requestedLength,
            requestsAllToEnd: dataReq.requestsAllDataToEndOfResource,
            totalLength: totalLength
        )
        guard requestedEnd64 > start64 else {
            loadingRequest.finishLoading()
            return true
        }

        // Serve immediately from the preloaded 2MB disk prefix!
        let prefixCount64 = Int64(cachedPrefix.count)
        if start64 < prefixCount64 {
            let prefixEnd64 = min(prefixCount64, requestedEnd64)
            let slice = cachedPrefix.subdata(in: Int(start64)..<Int(prefixEnd64))
            dataReq.respond(with: slice)
            if prefixEnd64 >= requestedEnd64 {
                loadingRequest.finishLoading()
                return true
            }
        }

        // Stream remaining bytes beyond the 2MB prefix incrementally in small network chunks
        let netStart64 = max(start64, prefixCount64)
        let netEnd64 = requestedEnd64 - 1
        var req = URLRequest(url: originalURL)
        req.setValue("bytes=\(netStart64)-\(netEnd64)", forHTTPHeaderField: "Range")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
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

struct ShortsPiPAnchorView: UIViewRepresentable {
    var pool: ShortsPlayerPool = .shared

    func makeUIView(context: Context) -> UIView {
        pool.pipAnchorView
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if pool.hasLoadedItem() {
            pool.configurePiPIfNeeded(autoStartFromInline: pool.isPlaying())
        }
    }
}

final class ShortsPlayerCanvas: UIView {
    weak var pool: ShortsPlayerPool?
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        backgroundColor = .black
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        clipsToBounds = true
        backgroundColor = .black
    }

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        if newWindow == nil, let pool,
           pool.playerLayer.superlayer === self.layer,
           (pool.isPiPActive || pool.pendingPiPStart) {
            pool.reparentPlayerLayerToAnchorIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let pool else { return }
        if pool.playerLayer.superlayer !== self.layer {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pool.playerLayer.removeFromSuperlayer()
            pool.playerLayer.frame = bounds
            self.layer.addSublayer(pool.playerLayer)
            CATransaction.commit()
        }
        pool.configurePiPIfNeeded(autoStartFromInline: pool.isPlaying())
        pool.completePendingPiPRestoreIfNeeded()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let pool, pool.playerLayer.superlayer === self.layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        pool.playerLayer.frame = bounds
        CATransaction.commit()
    }
}

// MARK: - TikTok-Style Continuous Shorts Feed & Series Playlist Builder

enum ShortsFeedBuilder {
    /// Builds a continuous vertical swipe feed across ALL `.shorts` items in the source
    /// (preserving order and guaranteeing `startingWith` is always present so users swipe continuously like TikTok).
    static func buildContinuousFeed(startingWith item: CatalogItem, in catalog: [CatalogItem]) -> [CatalogItem] {
        var seen: Set<String> = []
        var shorts: [CatalogItem] = []
        for entry in catalog where entry.kind == .shorts {
            if seen.insert(entry.id).inserted {
                shorts.append(entry)
            }
        }
        if !seen.contains(item.id) {
            shorts.insert(item, at: 0)
        }
        return shorts
    }

    /// Resolves all ordered episodes belonging to the same Shorts series (for the "Trọn bộ Series / Playlist" drawer).
    static func seriesEpisodes(for item: CatalogItem, in catalog: [CatalogItem]) -> [CatalogItem] {
        guard let sid = item.seriesID, !sid.isEmpty else {
            return [item]
        }
        var seen: Set<String> = []
        var rows: [CatalogItem] = []
        for entry in catalog where entry.seriesID == sid && entry.kind == .shorts {
            if seen.insert(entry.id).inserted {
                rows.append(entry)
            }
        }
        if !seen.contains(item.id) {
            rows.append(item)
        }
        return rows.sorted { lhs, rhs in
            let lEp = lhs.episode ?? Int.max
            let rEp = rhs.episode ?? Int.max
            if lEp != rEp { return lEp < rEp }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }
    }

    /// Produces a clean display title for a Shorts series playlist.
    static func seriesDisplayTitle(for item: CatalogItem, episodes: [CatalogItem]) -> String {
        let stripPattern = #"\s*(?:[-–—·:|]\s*)?(?:tập|tap|ep\.?|episode|chương|chap|#)\s*\d+.*$"#
        let cleaned = item.title
            .replacingOccurrences(of: stripPattern, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if episodes.count > 1, let sid = item.seriesID, !sid.isEmpty {
            // If episodes share a common stripped prefix, use it; otherwise derive a neat readable title from seriesID
            let firstStripped = episodes.first?.title
                .replacingOccurrences(of: stripPattern, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let secondStripped = episodes.dropFirst().first?.title
                .replacingOccurrences(of: stripPattern, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            if !firstStripped.isEmpty && firstStripped.caseInsensitiveCompare(secondStripped) == .orderedSame {
                return firstStripped
            }
            let readableID = sid
                .replacingOccurrences(of: "-", with: " ")
                .replacingOccurrences(of: "_", with: " ")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !readableID.isEmpty {
                return readableID.localizedCapitalized
            }
        }
        return cleaned.isEmpty ? item.title : cleaned
    }
}
