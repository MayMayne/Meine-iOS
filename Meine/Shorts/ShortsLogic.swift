import AVFoundation
import AVKit
import CoreImage
import Foundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit

// MARK: - Cross-Source Unique Short Feed Entry

/// Uniquely identifies a Short across multiple sources so cross-source random discovery
/// never collides when two plugins emit the same numeric item ID (e.g. `"1001"`).
struct ShortFeedEntry: Identifiable, Hashable, Sendable {
    let id: String
    let sourceID: SourceID
    var item: CatalogItem

    init(sourceID: SourceID, item: CatalogItem) {
        self.id = "\(sourceID.rawValue)|\(item.id)"
        self.sourceID = sourceID
        self.item = item
    }
}

// MARK: - Dedicated AVPlayerLayer-Backed Surface View (Hardware-Composited PiP Anchor)

final class ShortsPlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.black.cgColor
    }
}

// MARK: - Synchronous MainActor PiP Delegate Proxy

private final class ShortsPiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate {
    weak var pool: ShortsPlayerPool?

    init(pool: ShortsPlayerPool) {
        self.pool = pool
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            self.pool?.handlePiPWillStart()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            self.pool?.handlePiPDidStop()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        MainActor.assumeIsolated {
            self.pool?.handlePiPFailedToStart()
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

// MARK: - Two-Player Prewarm Pool for Zero-Jank Vertical 9:16 Shorts + Out-of-App System PiP

/// Maintains ONE active playback slot (`count == 1`) backed by a 2-player prewarm pool
/// (`activePlayer` + offscreen `standbyPlayer`, `poolSlotCapacity == 2`) and a single persistent
/// `ShortsPlayerSurfaceView` (`layerClass == AVPlayerLayer.self`) that reparents cleanly between
/// the active vertical card and a full-opacity `90x160` PiP dock behind the app background.
@MainActor
@Observable
final class ShortsPlayerPool {
    static let shared = ShortsPlayerPool()

    @ObservationIgnored private var activePlayer: AVPlayer
    @ObservationIgnored private var standbyPlayer: AVPlayer
    @ObservationIgnored let surfaceView: ShortsPlayerSurfaceView
    var playerLayer: AVPlayerLayer { surfaceView.playerLayer }
    @ObservationIgnored let pipAnchorView: UIView = {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 90, height: 160))
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.alpha = 1.0
        return v
    }()

    @ObservationIgnored let audioDSP = CinemaAudioDSPProcessor()

    var isPiPActive: Bool = false
    var isPiPPossible: Bool = false
    var pendingPiPStart: Bool = false
    var isFullscreenRestorePresented: Bool = false
    var activeSourceID: SourceID? = nil
    var activeFeedItems: [CatalogItem] = []
    var activeFeedEntries: [ShortFeedEntry] = []
    var activeItemID: String? = nil
    var activeLockedSeriesTitle: String? = nil

    @ObservationIgnored var activeNavigationToken: UUID? = nil
    @ObservationIgnored private var activeLoader: ShortsCachingResourceLoader?
    @ObservationIgnored private var standbyLoader: ShortsCachingResourceLoader?
    @ObservationIgnored private var activeEntryID: String?
    @ObservationIgnored private var standbyEntryID: String?
    @ObservationIgnored private var activeLoadedIsHLS: Bool = false
    @ObservationIgnored private var standbyLoadedIsHLS: Bool = false
    @ObservationIgnored private var activeAudioTapLockedOut: Bool = false
    @ObservationIgnored private var standbyAudioTapLockedOut: Bool = false
    @ObservationIgnored private var lockedOutAudioTapItemIDs: Set<ObjectIdentifier> = []
    @ObservationIgnored private var currentVolume: Float = 1.0
    @ObservationIgnored private let loaderQueue = DispatchQueue(label: "app.meine.shorts.loader")
    @ObservationIgnored private var activeItemStatusObs: NSKeyValueObservation?
    @ObservationIgnored private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var failedEndObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var resignObserver: NSObjectProtocol?
    @ObservationIgnored private var pipController: AVPictureInPictureController?
    @ObservationIgnored private var pipDelegateProxy: ShortsPiPDelegateProxy?
    @ObservationIgnored private var pipPossibleObs: NSKeyValueObservation?
    @ObservationIgnored private var pipActiveObs: NSKeyValueObservation?
    @ObservationIgnored private var timeControlObs: NSKeyValueObservation?
    @ObservationIgnored private var allowInlineAutoPiP: Bool = false
    @ObservationIgnored private var pendingPiPStartDeadline: Date?
    @ObservationIgnored private var pendingPiPRestoreCompletion: ((Bool) -> Void)?
    @ObservationIgnored private var preferredRate: Float = 1.0
    @ObservationIgnored private var attachGeneration: UInt64 = 0
    @ObservationIgnored private var prewarmGeneration: UInt64 = 0
    @ObservationIgnored private var attachTask: Task<Void, Never>?
    @ObservationIgnored private var prewarmTask: Task<Void, Never>?
    @ObservationIgnored private weak var boundCanvas: ShortsPlayerCanvas?
    @ObservationIgnored private var preferredGravity: AVLayerVideoGravity = .resizeAspectFill
    @ObservationIgnored private var aspectTask: Task<Void, Never>?
    @ObservationIgnored private var previewGenerator: AVAssetImageGenerator?
    @ObservationIgnored private var previewGeneratorAsset: AVAsset?
    @ObservationIgnored private var previewCache: [Int: UIImage] = [:]
    @ObservationIgnored private var previewCacheOrder: [Int] = []
    @ObservationIgnored private var shortsScrubPlayer: AVPlayer?
    @ObservationIgnored private var shortsScrubLayer: AVPlayerLayer?
    @ObservationIgnored private var shortsScrubOutput: AVPlayerItemVideoOutput?
    @ObservationIgnored private var shortsScrubAssetURL: URL?
    @ObservationIgnored private var shortsScrubIdleTask: Task<Void, Never>?
    @ObservationIgnored private static let shortsScrubCIContext = CIContext(options: [.useSoftwareRenderer: false, .cacheIntermediates: false])
    @ObservationIgnored var autoLoop: Bool = true
    @ObservationIgnored var onPlayToEnd: (@MainActor () -> Void)?
    @ObservationIgnored var onAutoLoopSeek: (@MainActor () -> Void)?
    @ObservationIgnored var onItemFailed: (@MainActor (_ entryID: String?, _ message: String) -> Void)?

    /// Active playback slot count (kept `1` for strict single-active-audio invariant & unit test compatibility).
    var count: Int { 1 }
    /// Internal prewarm pool capacity (`activePlayer` + `standbyPlayer`).
    var poolSlotCapacity: Int { 2 }
    /// Live active `AVPlayer` for dynamic providers like `CinemaHardsubOCREngine.startLive(playerProvider:)`.
    var currentActivePlayer: AVPlayer { activePlayer }

    init() {
        let primary = AVPlayer()
        primary.actionAtItemEnd = .none
        primary.automaticallyWaitsToMinimizeStalling = true

        let standby = AVPlayer()
        standby.actionAtItemEnd = .none
        standby.automaticallyWaitsToMinimizeStalling = true
        standby.isMuted = true

        activePlayer = primary
        standbyPlayer = standby

        let surface = ShortsPlayerSurfaceView(frame: CGRect(x: 0, y: 0, width: 90, height: 160))
        surface.playerLayer.player = primary
        surfaceView = surface

        installTimeControlObserver(on: primary)

        PiPCoordinator.shared.register(owner: .shorts) { [weak self] in
            guard let self else { return }
            self.stopPiPIfActive()
            self.pause()
        }

        MediaRemoteCoordinator.shared.register(
            owner: .shorts,
            handlers: MediaRemoteCoordinator.Handlers(
                onPlay: { [weak self] in self?.play() },
                onPause: { [weak self] in self?.pause() },
                onToggle: { [weak self] in
                    guard let self else { return }
                    if self.isPlaying() { self.pause() } else { self.play() }
                },
                onNext: { [weak self] in
                    self?.onPlayToEnd?()
                },
                onPrevious: nil,
                onSeek: { [weak self] target in
                    self?.seek(target)
                }
            )
        )

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let finishedItem = note.object as? AVPlayerItem
            MainActor.assumeIsolated {
                guard let self,
                      let finishedItem,
                      finishedItem === self.activePlayer.currentItem else { return }
                if self.autoLoop || self.isPiPActive {
                    self.activePlayer.seek(to: .zero, toleranceBefore: .zero, toleranceAfter: .zero)
                    self.onAutoLoopSeek?()
                    self.activePlayer.play()
                    if abs(self.preferredRate - 1.0) > 0.01 {
                        self.activePlayer.rate = self.preferredRate
                    }
                    self.updateNowPlayingInfo()
                } else {
                    self.onPlayToEnd?()
                }
            }
        }

        failedEndObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemFailedToPlayToEndTime,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let failedItem = note.object as? AVPlayerItem
            let errText = (note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? NSError)?.localizedDescription
                ?? "Luồng phát video ngắn bị gián đoạn."
            MainActor.assumeIsolated {
                guard let self,
                      let failedItem,
                      failedItem === self.activePlayer.currentItem else { return }
                self.onItemFailed?(self.activeEntryID, errText)
            }
        }

        policyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let owner = note.userInfo?["owner"] as? String
            let token = note.userInfo?["policy"] as? String
            MainActor.assumeIsolated {
                guard let self else { return }
                if owner != "shorts" && (token == "videoExclusive" || token == "music" || token == "ttsSolo") {
                    self.stopPiPIfActive()
                    self.pause()
                }
            }
        }

        resignObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Synchronously free offscreen standby decoder BEFORE app suspends or transitions to PiP!
            MainActor.assumeIsolated {
                self?.releaseStandbyPlayer()
                self?.syncAutoPiPFlag()
            }
        }
    }

    deinit {
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
        }
        if let failedEndObserver {
            NotificationCenter.default.removeObserver(failedEndObserver)
        }
        if let policyObserver {
            NotificationCenter.default.removeObserver(policyObserver)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }

    // MARK: - Playback State Queries

    func currentTime() -> Double {
        let value = activePlayer.currentTime().seconds
        return value.isFinite ? max(0, value) : 0
    }

    func knownDuration() -> Double {
        let value = activePlayer.currentItem?.duration.seconds ?? 0
        return value.isFinite && value > 0 ? value : 0
    }

    func isPlaying() -> Bool {
        activePlayer.timeControlStatus == .playing
    }

    func isBuffering() -> Bool {
        activePlayer.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    func hasLoadedItem() -> Bool {
        activePlayer.currentItem != nil
    }

    func isLoadedHLS() -> Bool {
        activeLoadedIsHLS
    }

    func recordFeedContext(
        sourceID: SourceID,
        items: [CatalogItem],
        activeID: String?,
        lockedSeriesTitle: String?,
        entries: [ShortFeedEntry]? = nil
    ) {
        activeSourceID = sourceID
        activeFeedItems = items
        if let entries {
            activeFeedEntries = entries
        } else {
            activeFeedEntries = items.map { ShortFeedEntry(sourceID: sourceID, item: $0) }
        }
        activeItemID = activeID
        activeLockedSeriesTitle = lockedSeriesTitle
        updateNowPlayingInfo()
    }

    // MARK: - Persistent Surface & PiP Dock Management

    func bind(_ canvas: ShortsPlayerCanvas, videoGravity: AVLayerVideoGravity = .resizeAspectFill) {
        boundCanvas = canvas
        preferredGravity = videoGravity
        canvas.pool = self
        canvas.videoGravity = videoGravity
        canvas.backgroundColor = .black
        if !isPiPActive && playerLayer.player !== activePlayer {
            playerLayer.player = activePlayer
        }
        if surfaceView.superview !== canvas {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surfaceView.removeFromSuperview()
            surfaceView.frame = canvas.bounds
            surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            canvas.insertSubview(surfaceView, at: 0)
            CATransaction.commit()
        } else if surfaceView.frame != canvas.bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surfaceView.frame = canvas.bounds
            CATransaction.commit()
        }
        if playerLayer.videoGravity != videoGravity {
            playerLayer.videoGravity = videoGravity
        }
        if canvas.window != nil {
            configurePiPIfNeeded(autoStartFromInline: allowInlineAutoPiP || isPlaying())
            completePendingPiPRestoreIfNeeded()
        }
    }

    func reparentPlayerLayerToAnchorIfNeeded() {
        guard pipAnchorView.window != nil else { return }
        if surfaceView.superview !== pipAnchorView {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            surfaceView.removeFromSuperview()
            surfaceView.frame = pipAnchorView.bounds
            surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            pipAnchorView.addSubview(surfaceView)
            CATransaction.commit()
        }
    }

    private func installTimeControlObserver(on target: AVPlayer) {
        timeControlObs?.invalidate()
        timeControlObs = target.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.syncAutoPiPFlag()
                self.updateNowPlayingInfo()
            }
        }
    }

    private func syncAutoPiPFlag() {
        let playingNow = activePlayer.timeControlStatus == .playing || activePlayer.rate > 0
        let shouldAuto = allowInlineAutoPiP
            && activePlayer.currentItem != nil
            && playingNow
            && PiPCoordinator.shared.activeOwner == .shorts
        if pipController?.canStartPictureInPictureAutomaticallyFromInline != shouldAuto {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = shouldAuto
        }
    }

    func configurePiPIfNeeded(autoStartFromInline: Bool) {
        allowInlineAutoPiP = autoStartFromInline
        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        if surfaceView.superview == nil && pipAnchorView.window != nil {
            reparentPlayerLayerToAnchorIfNeeded()
        }
        guard surfaceView.window != nil || pipAnchorView.window != nil else { return }

        if pipController == nil {
            guard let pip = AVPictureInPictureController(playerLayer: playerLayer) else { return }
            let proxy = ShortsPiPDelegateProxy(pool: self)
            pip.delegate = proxy
            pipDelegateProxy = proxy
            pipController = pip
            isPiPPossible = pip.isPictureInPicturePossible
            isPiPActive = pip.isPictureInPictureActive
            syncAutoPiPFlag()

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
                                PiPCoordinator.shared.claim(.shorts)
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
            syncAutoPiPFlag()
        }
    }

    @discardableResult
    func togglePiP() -> Bool {
        guard AVPictureInPictureController.isPictureInPictureSupported(), activePlayer.currentItem != nil else {
            return false
        }
        PiPCoordinator.shared.claim(.shorts)
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
        MediaRemoteCoordinator.shared.activate(.shorts)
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
        allowInlineAutoPiP = false
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if let pip = pipController, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        isPiPActive = false
        PiPCoordinator.shared.release(.shorts)
    }

    func setInlineAutoPiPEnabled(_ enabled: Bool) {
        allowInlineAutoPiP = enabled
        syncAutoPiPFlag()
    }

    fileprivate func handlePiPWillStart() {
        PiPCoordinator.shared.claim(.shorts)
        MediaRemoteCoordinator.shared.activate(.shorts)
        releaseStandbyPlayer()
        isPiPActive = true
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
    }

    fileprivate func handlePiPDidStop() {
        isPiPActive = false
        PiPCoordinator.shared.release(.shorts)
        if activeNavigationToken == nil && !isFullscreenRestorePresented {
            pause()
            MediaRemoteCoordinator.shared.deactivate(.shorts, fallback: .music)
        }
    }

    fileprivate func handlePiPFailedToStart() {
        isPiPActive = false
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        PiPCoordinator.shared.release(.shorts)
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

    // MARK: - 2-Player Prewarm & Attach Engine

    func releaseStandbyPlayer() {
        prewarmTask?.cancel()
        prewarmTask = nil
        standbyPlayer.pause()
        standbyPlayer.replaceCurrentItem(with: nil)
        standbyLoader?.cancelAll()
        standbyLoader = nil
        standbyEntryID = nil
        standbyLoadedIsHLS = false
        standbyAudioTapLockedOut = false
    }

    /// Releases both standby and active VideoToolbox decoders when all `ShortsFeedView` surfaces have unmounted and PiP is inactive.
    func suspendAndReleaseActiveMedia() {
        guard !isPiPActive && !pendingPiPStart && !isFullscreenRestorePresented else { return }
        releaseStandbyPlayer()
        pause()
        attach(url: nil)
    }

    /// Prewarms the next vertical short into the offscreen `standbyPlayer` (muted, paused)
    /// so swiping forward transitions in 0 frames when foregrounded.
    func prewarmNext(
        entryID: String,
        url: URL,
        upstreamURL: URL? = nil,
        cacheKey: String? = nil,
        mimeType: String? = nil
    ) {
        guard !isPiPActive,
              UIApplication.shared.applicationState == .active,
              entryID != activeEntryID,
              entryID != standbyEntryID else { return }

        prewarmGeneration &+= 1
        let gen = prewarmGeneration
        prewarmTask?.cancel()

        prewarmTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let built = await self.buildPlayerItem(
                url: url,
                upstreamURL: upstreamURL,
                cacheKey: cacheKey,
                mimeType: mimeType
            )
            guard !Task.isCancelled,
                  self.prewarmGeneration == gen,
                  !self.isPiPActive,
                  UIApplication.shared.applicationState == .active,
                  entryID != self.activeEntryID else {
                built.loader?.cancelAll()
                return
            }
            self.standbyPlayer.pause()
            self.standbyLoader?.cancelAll()
            self.standbyLoader = built.loader
            self.standbyEntryID = entryID
            self.standbyLoadedIsHLS = built.isHLS
            self.standbyAudioTapLockedOut = built.audioTapLockedOut
            if built.audioTapLockedOut {
                self.lockOutAudioTapPermanently(for: built.item)
            }
            self.standbyPlayer.isMuted = true
            self.standbyPlayer.volume = self.currentVolume
            self.standbyPlayer.automaticallyWaitsToMinimizeStalling = built.waitsToMinimizeStalling
            self.standbyPlayer.replaceCurrentItem(with: built.item)
            self.standbyPlayer.pause()
        }
    }

    private func installActiveItemStatusObserver(on item: AVPlayerItem?, entryID: String?) {
        activeItemStatusObs?.invalidate()
        activeItemStatusObs = nil
        guard let item else { return }
        if item.status == .failed {
            let msg = item.error?.localizedDescription ?? "Không thể phát luồng video ngắn."
            Task { @MainActor [weak self] in
                guard let self, self.activePlayer.currentItem === item else { return }
                self.onItemFailed?(entryID, msg)
            }
            return
        }
        activeItemStatusObs = item.observe(\.status, options: [.new]) { [weak self] observed, _ in
            guard observed.status == .failed else { return }
            let msg = observed.error?.localizedDescription ?? "Không thể phát luồng video ngắn."
            Task { @MainActor [weak self] in
                guard let self, self.activePlayer.currentItem === observed else { return }
                self.onItemFailed?(entryID, msg)
            }
        }
    }

    private func teardownShortsScrubPlayer() {
        shortsScrubIdleTask?.cancel()
        shortsScrubIdleTask = nil
        shortsScrubLayer?.player = nil
        shortsScrubLayer = nil
        shortsScrubPlayer?.pause()
        shortsScrubPlayer?.replaceCurrentItem(with: nil)
        shortsScrubPlayer = nil
        shortsScrubOutput = nil
        shortsScrubAssetURL = nil
    }

    private func armShortsScrubIdleTeardown() {
        shortsScrubIdleTask?.cancel()
        shortsScrubIdleTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 20_000_000_000)
            guard !Task.isCancelled else { return }
            self?.teardownShortsScrubPlayer()
        }
    }

    private func ensureShortsHLSScrubPlayer(for asset: AVURLAsset) -> (player: AVPlayer, item: AVPlayerItem, output: AVPlayerItemVideoOutput)? {
        let playURL = asset.url
        if let sp = shortsScrubPlayer,
           let item = sp.currentItem,
           item.status != .failed,
           let out = shortsScrubOutput,
           shortsScrubAssetURL == playURL {
            return (sp, item, out)
        }
        teardownShortsScrubPlayer()
        let rawScheme = (playURL.scheme ?? "").lowercased()
        let lookupURL = (rawScheme == "meine-hls-inline")
            ? playURL
            : (MeineHLSResourceLoader.decodeOriginalURL(from: playURL)
                ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: playURL)
                ?? playURL)
        let hdrs = CloudHTTPAuthRegistry.shared.headers(for: lookupURL)
        let scrubAsset: AVURLAsset
        if let hlsAsset = MeineHLSResourceLoader.shared.makeAVURLAsset(
            for: lookupURL,
            headers: hdrs,
            cleanAds: true,
            assumeHLS: true,
            isScrub: true
        ) {
            scrubAsset = hlsAsset
        } else {
            let opts = CloudHTTPAuthRegistry.shared.avAssetOptions(for: lookupURL)
            scrubAsset = AVURLAsset(url: playURL, options: opts.isEmpty ? nil : opts)
        }
        let scrubItem = AVPlayerItem(asset: scrubAsset)
        scrubItem.preferredPeakBitRate = 650_000
        scrubItem.preferredMaximumResolution = CGSize(width: 480, height: 640)
        scrubItem.preferredForwardBufferDuration = 1.0
        let output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: Int(kCVPixelFormatType_420YpCbCr8BiPlanarFullRange)
        ])
        output.suppressesPlayerRendering = false
        scrubItem.add(output)

        let sp = AVPlayer(playerItem: scrubItem)
        sp.isMuted = true
        sp.volume = 0
        sp.allowsExternalPlayback = false
        sp.usesExternalPlaybackWhileExternalScreenIsActive = false
        sp.preventsDisplaySleepDuringVideoPlayback = false
        sp.automaticallyWaitsToMinimizeStalling = false
        sp.pause()

        let layer = AVPlayerLayer(player: sp)
        layer.frame = CGRect(x: 0, y: 0, width: 1, height: 1)

        shortsScrubPlayer = sp
        shortsScrubLayer = layer
        shortsScrubOutput = output
        shortsScrubAssetURL = playURL
        return (sp, scrubItem, output)
    }

    private func generateHLSShortsPreviewFrame(at seconds: Double, expectedAsset: AVURLAsset) async -> UIImage? {
        guard let (sp, scrubItem, output) = ensureShortsHLSScrubPlayer(for: expectedAsset) else { return nil }
        let expectedURL = shortsScrubAssetURL
        if scrubItem.status == .unknown {
            for _ in 0..<100 {
                if Task.isCancelled || previewGeneratorAsset !== expectedAsset || shortsScrubAssetURL != expectedURL { return nil }
                if scrubItem.status != .unknown { break }
                try? await Task.sleep(nanoseconds: 30_000_000)
            }
        }
        guard !Task.isCancelled,
              previewGeneratorAsset === expectedAsset,
              shortsScrubAssetURL == expectedURL,
              scrubItem.status == .readyToPlay else {
            return nil
        }
        for track in scrubItem.tracks where track.assetTrack?.mediaType == .audio && track.isEnabled {
            track.isEnabled = false
        }

        let targetTime = CMTime(seconds: max(0.05, seconds), preferredTimescale: 600)
        let tolerance = CMTime(seconds: 2.0, preferredTimescale: 600)
        let seekOK: Bool = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
                final class OnceFlag: @unchecked Sendable {
                    private let l = NSLock()
                    private var done = false
                    func claim() -> Bool {
                        l.lock()
                        defer { l.unlock() }
                        if done { return false }
                        done = true
                        return true
                    }
                }
                let once = OnceFlag()
                let watchdog = Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 2_400_000_000)
                    if once.claim() {
                        sp.currentItem?.cancelPendingSeeks()
                        cont.resume(returning: false)
                    }
                }
                sp.seek(to: targetTime, toleranceBefore: tolerance, toleranceAfter: tolerance) { finished in
                    watchdog.cancel()
                    if once.claim() {
                        cont.resume(returning: finished)
                    }
                }
            }
        } onCancel: {
            Task { @MainActor in
                sp.currentItem?.cancelPendingSeeks()
            }
        }
        guard seekOK, !Task.isCancelled, previewGeneratorAsset === expectedAsset, shortsScrubAssetURL == expectedURL else {
            return nil
        }

        var captured: CVPixelBuffer? = nil
        for attempt in 0..<14 {
            if Task.isCancelled || previewGeneratorAsset !== expectedAsset || shortsScrubAssetURL != expectedURL { return nil }
            let t = scrubItem.currentTime()
            if t.isValid && !t.isIndefinite {
                if output.hasNewPixelBuffer(forItemTime: t) || attempt >= 2 {
                    if let pb = output.copyPixelBuffer(forItemTime: t, itemTimeForDisplay: nil) {
                        captured = pb
                        break
                    }
                }
            }
            try? await Task.sleep(nanoseconds: 25_000_000)
        }
        guard let pixelBuffer = captured else { return nil }
        let ciCtx = Self.shortsScrubCIContext
        return await Task.detached(priority: .userInitiated) { () -> UIImage? in
            let ci = CIImage(cvPixelBuffer: pixelBuffer)
            let ext = ci.extent
            guard ext.width > 2, ext.height > 2 else { return nil }
            let scale = min(1.0, min(288.0 / ext.width, 288.0 / ext.height))
            let scaled = scale < 0.99 ? ci.transformed(by: CGAffineTransform(scaleX: scale, y: scale)) : ci
            guard let cg = ciCtx.createCGImage(scaled, from: scaled.extent) else { return nil }
            let raw = UIImage(cgImage: cg)
            return raw.preparingForDisplay() ?? raw
        }.value
    }

    private func resetPreviewGenerator(for asset: AVAsset?) {
        previewGenerator?.cancelAllCGImageGeneration()
        previewGenerator = nil
        teardownShortsScrubPlayer()
        previewGeneratorAsset = asset
        previewCache.removeAll()
        previewCacheOrder.removeAll()
        previewDecodeInFlight = false
        // Skip doomed `AVAssetImageGenerator` on HLS assets — HLS Shorts use `ensureShortsHLSScrubPlayer`!
        guard let asset, !activeLoadedIsHLS else { return }
        let gen = AVAssetImageGenerator(asset: asset)
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 216, height: 288)
        gen.requestedTimeToleranceBefore = CMTime(seconds: 2.0, preferredTimescale: 600)
        gen.requestedTimeToleranceAfter = CMTime(seconds: 2.0, preferredTimescale: 600)
        previewGenerator = gen
    }

    private var previewDecodeInFlight = false

    /// 0ms synchronous cache lookup (exact bucket or nearest warm keyframe within ±4.5s) for 120Hz scrub glide.
    func cachedPreviewFrame(near seconds: Double) -> UIImage? {
        guard seconds.isFinite, seconds >= 0, !previewCache.isEmpty else { return nil }
        let bucket = max(0, Int((seconds / 1.5).rounded()))
        if let exact = previewCache[bucket] { return exact }
        for delta in 1...3 {
            if let lo = previewCache[bucket - delta] { return lo }
            if let hi = previewCache[bucket + delta] { return hi }
        }
        return nil
    }

    /// Generates and pre-decodes (`preparingForDisplay()`) a quantized scrub-preview thumbnail off-MainActor
    /// supporting BOTH progressive MP4 (`AVAssetImageGenerator`) and HLS Shorts (scrub-isolated `AVPlayer` + NV12).
    func generatePreviewFrame(at seconds: Double) async -> UIImage? {
        guard seconds.isFinite, seconds >= 0, let asset = activePlayer.currentItem?.asset else { return nil }
        if previewGeneratorAsset !== asset {
            resetPreviewGenerator(for: asset)
        }
        let bucket = max(0, Int((seconds / 1.5).rounded()))
        if let hit = previewCache[bucket] {
            return hit
        }
        guard !previewDecodeInFlight else {
            return cachedPreviewFrame(near: seconds)
        }
        previewDecodeInFlight = true
        defer { previewDecodeInFlight = false }

        let decoded: UIImage?
        if activeLoadedIsHLS, let urlAsset = asset as? AVURLAsset {
            armShortsScrubIdleTeardown()
            decoded = await generateHLSShortsPreviewFrame(at: seconds, expectedAsset: urlAsset)
        } else if let gen = previewGenerator {
            let targetTime = CMTime(seconds: max(0.05, seconds), preferredTimescale: 600)
            decoded = await withTaskCancellationHandler {
                await Task.detached(priority: .userInitiated) { () -> UIImage? in
                    let cgImage: CGImage? = await withCheckedContinuation { continuation in
                        final class OnceFlag: @unchecked Sendable {
                            private let l = NSLock()
                            private var done = false
                            func claim() -> Bool {
                                l.lock()
                                defer { l.unlock() }
                                if done { return false }
                                done = true
                                return true
                            }
                        }
                        let once = OnceFlag()
                        let watchdog = Task.detached {
                            try? await Task.sleep(nanoseconds: 2_200_000_000)
                            if once.claim() {
                                gen.cancelAllCGImageGeneration()
                                continuation.resume(returning: nil)
                            }
                        }
                        gen.generateCGImageAsynchronously(for: targetTime) { cg, _, _ in
                            watchdog.cancel()
                            if once.claim() {
                                continuation.resume(returning: cg)
                            }
                        }
                    }
                    guard let cgImage else { return nil }
                    let raw = UIImage(cgImage: cgImage)
                    return raw.preparingForDisplay() ?? raw
                }.value
            } onCancel: {
                gen.cancelAllCGImageGeneration()
            }
        } else {
            decoded = nil
        }

        guard let decoded, previewGeneratorAsset === asset else { return nil }
        previewCache[bucket] = decoded
        previewCacheOrder.append(bucket)
        if previewCacheOrder.count > 72 {
            let oldest = previewCacheOrder.removeFirst()
            previewCache.removeValue(forKey: oldest)
        }
        return decoded
    }

    func attach(
        url: URL?,
        upstreamURL: URL? = nil,
        cacheKey: String? = nil,
        entryID: String? = nil,
        mimeType: String? = nil,
        onReadyToPlay: (@MainActor () -> Void)? = nil
    ) {
        attachGeneration &+= 1
        let gen = attachGeneration
        attachTask?.cancel()
        attachTask = nil
        aspectTask?.cancel()
        aspectTask = nil
        preferredRate = 1.0

        guard let url else {
            if isPiPActive { return }
            activeItemStatusObs?.invalidate()
            activeItemStatusObs = nil
            resetPreviewGenerator(for: nil)
            activePlayer.replaceCurrentItem(with: nil)
            activeLoader?.cancelAll()
            activeLoader = nil
            activeEntryID = nil
            activeLoadedIsHLS = false
            activeAudioTapLockedOut = false
            setInlineAutoPiPEnabled(false)
            return
        }

        // Fast Path A: Instant 0-frame swap from prewarmed standbyPlayer (STRICTLY foreground / non-PiP!)
        if !isPiPActive,
           let entryID,
           standbyEntryID == entryID,
           let prewarmedItem = standbyPlayer.currentItem {
            let oldActive = activePlayer
            let oldActiveLoader = activeLoader
            let newActive = standbyPlayer
            let newActiveLoader = standbyLoader
            let newIsHLS = standbyLoadedIsHLS
            let newTapLockedOut = standbyAudioTapLockedOut

            oldActive.pause()
            oldActive.isMuted = true

            activePlayer = newActive
            standbyPlayer = oldActive
            activeLoader = newActiveLoader
            standbyLoader = nil
            activeEntryID = entryID
            standbyEntryID = nil
            activeLoadedIsHLS = newIsHLS
            standbyLoadedIsHLS = false
            activeAudioTapLockedOut = newTapLockedOut
            standbyAudioTapLockedOut = false

            activePlayer.isMuted = false
            activePlayer.volume = currentVolume
            standbyPlayer.volume = currentVolume

            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.player = activePlayer
            CATransaction.commit()

            installTimeControlObserver(on: activePlayer)
            installActiveItemStatusObserver(on: prewarmedItem, entryID: entryID)
            resetPreviewGenerator(for: prewarmedItem.asset)

            oldActive.replaceCurrentItem(with: nil)
            oldActiveLoader?.cancelAll()

            if let asset = prewarmedItem.asset as? AVURLAsset {
                inspectNaturalAspect(for: asset, generation: gen)
            }
            onReadyToPlay?()
            return
        }

        // Fast Path B: Same URL already loaded on activePlayer
        let canonicalTarget = MeineHLSResourceLoader.decodeOriginalURL(from: url)
            ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: url)
            ?? url
        if let existingAsset = activePlayer.currentItem?.asset as? AVURLAsset {
            let existingOrig = MeineHLSResourceLoader.decodeOriginalURL(from: existingAsset.url)
                ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: existingAsset.url)
                ?? existingAsset.url
            if (existingAsset.url == url || existingOrig == canonicalTarget),
               activePlayer.currentItem?.status != .failed {
                activeEntryID = entryID ?? activeEntryID
                installActiveItemStatusObserver(on: activePlayer.currentItem, entryID: activeEntryID)
                onReadyToPlay?()
                return
            }
        }

        // If standby holds the same item while PiP is active, release standby first (never move AVPlayerItem across players!)
        if let entryID, standbyEntryID == entryID {
            releaseStandbyPlayer()
        }

        // Standard Path: Build AVPlayerItem off-main-thread for disk prefix lookup, then replaceCurrentItem on activePlayer
        attachTask = Task { @MainActor [weak self] in
            guard let self else { return }
            let built = await self.buildPlayerItem(
                url: url,
                upstreamURL: upstreamURL,
                cacheKey: cacheKey,
                mimeType: mimeType
            )
            guard !Task.isCancelled, self.attachGeneration == gen else {
                built.loader?.cancelAll()
                return
            }
            self.activeLoader?.cancelAll()
            self.activeLoader = built.loader
            self.activeEntryID = entryID
            self.activeLoadedIsHLS = built.isHLS
            self.activeAudioTapLockedOut = built.audioTapLockedOut
            if built.audioTapLockedOut {
                self.lockOutAudioTapPermanently(for: built.item)
            }
            self.activePlayer.isMuted = false
            self.activePlayer.volume = self.currentVolume
            self.activePlayer.automaticallyWaitsToMinimizeStalling = built.waitsToMinimizeStalling
            self.activePlayer.replaceCurrentItem(with: built.item)
            self.installActiveItemStatusObserver(on: built.item, entryID: entryID)
            self.resetPreviewGenerator(for: built.asset)
            self.inspectNaturalAspect(for: built.asset, generation: gen)
            onReadyToPlay?()
        }
    }

    private func lockOutAudioTapPermanently(for item: AVPlayerItem) {
        if lockedOutAudioTapItemIDs.count > 48 {
            lockedOutAudioTapItemIDs.removeAll(keepingCapacity: true)
        }
        lockedOutAudioTapItemIDs.insert(ObjectIdentifier(item))
    }

    static func shouldLockOutAudioTap(
        url: URL,
        upstreamURL: URL? = nil,
        assetURL: URL? = nil,
        mimeType: String? = nil
    ) -> Bool {
        if let mime = mimeType?.lowercased(), (mime.contains("m3u8") || mime.contains("mpegurl")) {
            return true
        }
        let candidates: [URL] = [url, upstreamURL, assetURL].compactMap { $0 }
        for u in candidates {
            let scheme = (u.scheme ?? "").lowercased()
            if scheme.hasPrefix("meine-hls") || scheme == "meine-abyss" || scheme == CloudStreamResourceLoader.customScheme || scheme == "meine-cloud" {
                return true
            }
            if HLSAdCleaner.isHLSURL(u) {
                return true
            }
            if let q = u.query?.lowercased(), q.contains("m3u8") {
                return true
            }
            let host = (u.host ?? "").lowercased()
            if host == "127.0.0.1" || host == "localhost" {
                let p = u.path.lowercased()
                if p.contains("/hls/") || p.contains("proxy.m3u8") || p.contains("inline.m3u8") || p.contains("relay.m3u8") {
                    return true
                }
            }
        }
        return false
    }

    private struct BuiltShortItem {
        var asset: AVURLAsset
        var item: AVPlayerItem
        var loader: ShortsCachingResourceLoader?
        var isHLS: Bool
        var audioTapLockedOut: Bool
        var waitsToMinimizeStalling: Bool
    }

    private func buildPlayerItem(
        url: URL,
        upstreamURL: URL?,
        cacheKey: String?,
        mimeType: String? = nil
    ) async -> BuiltShortItem {
        let headerTarget = upstreamURL ?? MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        if AbyssHydraxStreamEngine.isAbyssScheme(url) {
            let abyssAsset = AbyssHydraxStreamEngine.makeAVURLAsset(for: url)
            let item = AVPlayerItem(asset: abyssAsset)
            item.preferredForwardBufferDuration = 6
            return BuiltShortItem(
                asset: abyssAsset,
                item: item,
                loader: nil,
                isHLS: false,
                audioTapLockedOut: true,
                waitsToMinimizeStalling: true
            )
        }
        let isCustomHLS = MeineHLSResourceLoader.isCustomHLSScheme(url)
        let lowerMime = mimeType?.lowercased() ?? ""
        let isHLSByMime = lowerMime.contains("mpegurl") || lowerMime.contains("m3u8")
        let isHLS = isCustomHLS || isHLSByMime || HLSAdCleaner.isHLSURL(url) || HLSAdCleaner.isHLSURL(headerTarget)
        let baseTapLockout = isHLS || Self.shouldLockOutAudioTap(url: url, upstreamURL: headerTarget, mimeType: mimeType)
        let isLocalNet = CloudMediaTypeSniffer.isLocalNetworkHost(headerTarget)
        let lowerScheme = url.scheme?.lowercased() ?? ""
        let isVaxScheme = lowerScheme == "vax" || lowerScheme == "meine"

        // Tier 1: Zero-socket in-process HLS resource loader (background-PiP-proof + ad-cleaned + extensionless HLS!)
        if isHLS, !url.isFileURL, !isLocalNet, !isVaxScheme {
            let hlsInputURL = (lowerScheme == "meine-hls-inline") ? url : headerTarget
            let hlsHeaders = CloudHTTPAuthRegistry.shared.headers(for: headerTarget)
            if let hlsAsset = MeineHLSResourceLoader.shared.makeAVURLAsset(for: hlsInputURL, headers: hlsHeaders, cleanAds: true, assumeHLS: true) {
                let item = AVPlayerItem(asset: hlsAsset)
                item.preferredForwardBufferDuration = 2.0
                item.preferredPeakBitRate = 0
                return BuiltShortItem(
                    asset: hlsAsset,
                    item: item,
                    loader: nil,
                    isHLS: true,
                    audioTapLockedOut: true,
                    waitsToMinimizeStalling: true
                )
            }
        }

        // Tier 2: Non-HLS remote MP4 with preloaded 2MB prefix read asynchronously off the main thread
        if !url.isFileURL,
           !isHLS,
           !baseTapLockout,
           !isLocalNet,
           !isVaxScheme,
           !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url),
           let cacheKey,
           let cached = await ShortsPreloader.loadCachedEntryAsync(key: cacheKey),
           cached.totalLength > 0,
           !cached.prefix.isEmpty,
           let customURL = ShortsCachingResourceLoader.customSchemeURL(from: url) {
            let asset = AVURLAsset(url: customURL)
            let loader = ShortsCachingResourceLoader(
                originalURL: url,
                cachedPrefix: cached.prefix,
                totalLength: cached.totalLength,
                callbackQueue: loaderQueue
            )
            asset.resourceLoader.setDelegate(loader, queue: loaderQueue)
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = 2.0
            return BuiltShortItem(
                asset: asset,
                item: item,
                loader: loader,
                isHLS: false,
                audioTapLockedOut: false,
                waitsToMinimizeStalling: false
            )
        }

        // Tier 3: Relay progressive streams that carry Referer/Origin/Cookie/Auth through LocalMediaHeaderProxy
        // so cross-origin 302 redirects NEVER drop headers and trigger HTTP 403!
        if !url.isFileURL,
           !isHLS,
           !isLocalNet,
           !isVaxScheme,
           !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url) {
            let hdrs = CloudHTTPAuthRegistry.shared.headers(for: headerTarget)
            let isCloudOrDrive = DrivePublicResolver.isGoogleDriveDownloadURL(headerTarget)
                || CloudMediaTypeSniffer.isCloudHost(headerTarget)
            if isCloudOrDrive || LocalMediaHeaderProxy.needsRelay(for: headerTarget, headers: hdrs, includeReferer: true) {
                let relayed = await LocalMediaHeaderProxy.shared.relayedURL(
                    for: headerTarget,
                    useChunkBuffer: isCloudOrDrive
                )
                if relayed.host == "127.0.0.1" {
                    let asset = AVURLAsset(url: relayed)
                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = 2.0
                    let lockTap = baseTapLockout || Self.shouldLockOutAudioTap(url: relayed, upstreamURL: headerTarget, assetURL: relayed, mimeType: mimeType)
                    return BuiltShortItem(
                        asset: asset,
                        item: item,
                        loader: nil,
                        isHLS: false,
                        audioTapLockedOut: lockTap,
                        waitsToMinimizeStalling: true
                    )
                }
            }
        }

        // Tier 4: Direct AVURLAsset (local file, Drive transcoded, LAN, or header-free progressive MP4)
        let assetOptions = CloudHTTPAuthRegistry.shared.avAssetOptions(for: headerTarget)
        let asset = AVURLAsset(url: url, options: assetOptions.isEmpty ? nil : assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = isHLS ? 2.5 : 2.0
        let lockTap = baseTapLockout || Self.shouldLockOutAudioTap(url: url, upstreamURL: headerTarget, assetURL: asset.url, mimeType: mimeType)
        return BuiltShortItem(
            asset: asset,
            item: item,
            loader: nil,
            isHLS: isHLS,
            audioTapLockedOut: lockTap,
            waitsToMinimizeStalling: isHLS || !url.isFileURL
        )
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

    // MARK: - Live STT Audio DSP Attachment & Volume Ducking

    /// Attaches `CinemaAudioDSPProcessor` onto the active progressive `AVPlayerItem` for zero-mic Live STT.
    /// Permanently locks out `MTAudioProcessingTap` for the lifetime of any HLS, `meine-hls*`, `meine-abyss`, `meine-cloud`,
    /// `/hls/` localhost proxy, `m3u8` query/MIME, or multi-variant `AVAsset` so CoreMedia never drops audio!
    func attachAudioDSPForLiveSTT() async -> Bool {
        guard !activeLoadedIsHLS, !activeAudioTapLockedOut, let currentItem = activePlayer.currentItem else { return false }
        let itemID = ObjectIdentifier(currentItem)
        guard !lockedOutAudioTapItemIDs.contains(itemID) else { return false }
        if let urlAsset = currentItem.asset as? AVURLAsset,
           Self.shouldLockOutAudioTap(url: urlAsset.url, assetURL: urlAsset.url) {
            lockOutAudioTapPermanently(for: currentItem)
            activeAudioTapLockedOut = true
            if currentItem.audioMix != nil { currentItem.audioMix = nil }
            return false
        }
        if currentItem.audioMix != nil { return true }
        let variants = (try? await (currentItem.asset as? AVURLAsset)?.load(.variants)) ?? []
        if !variants.isEmpty {
            lockOutAudioTapPermanently(for: currentItem)
            activeAudioTapLockedOut = true
            if currentItem.audioMix != nil { currentItem.audioMix = nil }
            return false
        }
        guard activePlayer.currentItem === currentItem,
              !activeLoadedIsHLS,
              !activeAudioTapLockedOut,
              !lockedOutAudioTapItemIDs.contains(itemID) else {
            return false
        }
        let tracks = try? await currentItem.asset.loadTracks(withMediaType: .audio)
        guard let track = tracks?.first,
              activePlayer.currentItem === currentItem,
              !activeLoadedIsHLS,
              !activeAudioTapLockedOut,
              !lockedOutAudioTapItemIDs.contains(itemID) else {
            return false
        }
        if let mix = audioDSP.makeAudioMix(for: track) {
            currentItem.audioMix = mix
            return true
        }
        return false
    }

    func setVolume(_ volume: Float) {
        let clamped = min(max(volume, 0.0), 1.0)
        currentVolume = clamped
        activePlayer.volume = clamped
        standbyPlayer.volume = clamped
    }

    // MARK: - Transport Controls & Now Playing

    func play() {
        PiPCoordinator.shared.claim(.shorts)
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .shorts)
        MediaRemoteCoordinator.shared.activate(.shorts)
        activePlayer.isMuted = false
        activePlayer.volume = currentVolume
        activePlayer.play()
        if abs(preferredRate - 1.0) > 0.01 {
            activePlayer.rate = preferredRate
        }
        configurePiPIfNeeded(autoStartFromInline: true)
        updateNowPlayingInfo()
    }

    func pause() {
        preferredRate = 1.0
        activePlayer.pause()
        if !isPiPActive {
            setInlineAutoPiPEnabled(false)
        }
        updateNowPlayingInfo()
    }

    func setRate(_ rate: Float) {
        let clamped = min(max(rate, 0.5), 2.5)
        preferredRate = clamped
        if activePlayer.timeControlStatus == .playing || activePlayer.rate > 0 {
            activePlayer.rate = clamped
        }
        updateNowPlayingInfo()
    }

    func seek(_ seconds: Double) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        let isLocal = (activePlayer.currentItem?.asset as? AVURLAsset)?.url.isFileURL == true
        let tol: CMTime = isLocal ? .zero : CMTime(seconds: 0.45, preferredTimescale: 600)
        activePlayer.seek(to: CMTime(seconds: safe, preferredTimescale: 600), toleranceBefore: tol, toleranceAfter: tol)
        updateNowPlayingInfo()
    }

    private func updateNowPlayingInfo() {
        guard MediaRemoteCoordinator.shared.activeOwner == .shorts else { return }
        let activeEntry = activeFeedEntries.first(where: { $0.id == activeItemID || $0.item.id == activeItemID })
        let title = activeEntry?.item.title
            ?? activeFeedItems.first(where: { $0.id == activeItemID })?.title
            ?? activeLockedSeriesTitle
            ?? "Meine Shorts"
        let artist = activeEntry?.item.artist ?? "Meine Shorts"
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: title,
            MPMediaItemPropertyArtist: artist,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: currentTime(),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying() ? Double(preferredRate) : 0.0
        ]
        let dur = knownDuration()
        if dur > 0 {
            info[MPMediaItemPropertyPlaybackDuration] = dur
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    var seconds: Double { currentTime() }
}

// MARK: - 2MB Prefix Preloader with Async Disk Read & 100MB LRU Cache Cap

enum ShortsPreloader {
    static let byteBudget = 2_000_000
    static let maxDiskCacheBytes: Int64 = 100 * 1024 * 1024

    struct CachedEntry: Sendable {
        var prefix: Data
        var totalLength: Int64
    }

    static func cacheKey(_ id: String) -> String {
        "shorts:\(id)"
    }

    static func cacheFolderURL() -> URL {
        let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? URL(fileURLWithPath: NSTemporaryDirectory())
        let folder = base.appendingPathComponent("MeineShorts", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder
    }

    static func cacheFileURL(for key: String) -> URL {
        let safe = key.replacingOccurrences(of: ":", with: "_").replacingOccurrences(of: "/", with: "_")
        return cacheFolderURL().appendingPathComponent(safe)
    }

    static func metaFileURL(for key: String) -> URL {
        cacheFileURL(for: key).appendingPathExtension("meta")
    }

    static func loadCachedEntry(key: String) -> CachedEntry? {
        let dataURL = cacheFileURL(for: key)
        let metaURL = metaFileURL(for: key)
        guard let prefix = try? Data(contentsOf: dataURL),
              let metaText = try? String(contentsOf: metaURL, encoding: .utf8),
              let total = Int64(metaText.trimmingCharacters(in: .whitespacesAndNewlines)),
              total > 0 else { return nil }
        return CachedEntry(prefix: prefix, totalLength: total)
    }

    /// Reads the 2MB cached prefix off the main thread to keep swipe transitions 120Hz silky.
    static func loadCachedEntryAsync(key: String) async -> CachedEntry? {
        await Task.detached(priority: .userInitiated) {
            loadCachedEntry(key: key)
        }.value
    }

    static func enforceDiskCacheCap(maxBytes: Int64 = maxDiskCacheBytes) {
        let fm = FileManager.default
        let folder = cacheFolderURL()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }

        struct FileRec {
            var url: URL
            var size: Int64
            var modified: Date
        }

        var files: [FileRec] = []
        var totalBytes: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            totalBytes += sz
            files.append(FileRec(url: u, size: sz, modified: vals.contentModificationDate ?? .distantPast))
        }
        guard totalBytes > maxBytes else { return }

        let target = Int64(Double(maxBytes) * 0.80)
        for rec in files.sorted(by: { $0.modified < $1.modified }) {
            guard totalBytes > target else { break }
            try? fm.removeItem(at: rec.url)
            totalBytes -= rec.size
        }
    }

    static func preload(url: URL, key: String) async {
        let lowerScheme = url.scheme?.lowercased() ?? ""
        guard !url.isFileURL,
              !HLSAdCleaner.isHLSURL(url),
              !MeineHLSResourceLoader.isCustomHLSScheme(url),
              !AbyssHydraxStreamEngine.isAbyssScheme(url),
              !CloudMediaTypeSniffer.isLocalNetworkHost(url),
              !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url),
              lowerScheme != "vax",
              lowerScheme != "meine" else { return }

        let dest = cacheFileURL(for: key)
        let meta = metaFileURL(for: key)
        let alreadyExists: Bool = await Task.detached(priority: .utility) {
            FileManager.default.fileExists(atPath: dest.path) && FileManager.default.fileExists(atPath: meta.path)
        }.value
        if alreadyExists { return }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(byteBudget - 1)", forHTTPHeaderField: "Range")
        CloudHTTPAuthRegistry.shared.apply(to: &request)
        MeineFastCDN.applyFastTransport(to: &request)
        request.timeoutInterval = 12

        final class PrefixState: @unchecked Sendable {
            let lock = NSLock()
            var data = Data()
            var totalLength: Int64 = 0
            var statusCode: Int = 0
            var taskID: Int = 0
            var done = false
        }
        let state = PrefixState()
        state.data.reserveCapacity(min(byteBudget, 524_288))

        let result: (data: Data, totalLength: Int64)? = await withTaskCancellationHandler {
            await withCheckedContinuation { cont in
                func finishOnce(_ val: (Data, Int64)?) {
                    let shouldResume: Bool = state.lock.withLock {
                        if state.done { return false }
                        state.done = true
                        return true
                    }
                    if shouldResume { cont.resume(returning: val) }
                }

                let tid = ShortsResourceLoaderSession.shared.start(
                    request: request,
                    onCreated: { id in
                        state.lock.withLock { state.taskID = id }
                    },
                    onResponse: { http in
                        let ctype = (http.value(forHTTPHeaderField: "Content-Type") ?? "").lowercased()
                        if ctype.contains("mpegurl") || ctype.contains("text/html") {
                            finishOnce(nil)
                            return false
                        }
                        var validTotalLength: Int64?
                        if http.statusCode == 206,
                           let rangeHeader = http.value(forHTTPHeaderField: "Content-Range"),
                           let slash = rangeHeader.split(separator: "/").last,
                           let parsedTotal = Int64(slash), parsedTotal > 0 {
                            validTotalLength = parsedTotal
                        } else if http.statusCode == 200,
                                  http.expectedContentLength > 0,
                                  http.expectedContentLength <= Int64(byteBudget) {
                            validTotalLength = http.expectedContentLength
                        }
                        guard let total = validTotalLength, total > 0 else {
                            finishOnce(nil)
                            return false
                        }
                        state.lock.withLock {
                            state.totalLength = total
                            state.statusCode = http.statusCode
                        }
                        return true
                    },
                    onData: { id, chunk in
                        let reachedBudget: (Bool, Data, Int64) = state.lock.withLock {
                            guard !state.done else { return (false, Data(), 0) }
                            let remaining = byteBudget - state.data.count
                            if remaining > 0 {
                                if chunk.count <= remaining {
                                    state.data.append(chunk)
                                } else {
                                    state.data.append(chunk.prefix(remaining))
                                }
                            }
                            if state.data.count >= byteBudget {
                                return (true, state.data, state.totalLength)
                            }
                            return (false, Data(), 0)
                        }
                        if reachedBudget.0 {
                            ShortsResourceLoaderSession.shared.cancel(taskID: id)
                            finishOnce((reachedBudget.1, reachedBudget.2))
                        }
                    },
                    onComplete: { _, err in
                        let snap: (Data, Int64, Int) = state.lock.withLock {
                            (state.data, state.totalLength, state.statusCode)
                        }
                        if err == nil, !snap.0.isEmpty, snap.1 > 0,
                           (snap.2 != 200 || Int64(snap.0.count) == snap.1) {
                            finishOnce((snap.0, snap.1))
                        } else {
                            finishOnce(nil)
                        }
                    }
                )
                state.lock.withLock { state.taskID = tid }
            }
        } onCancel: {
            let tid = state.lock.withLock { state.taskID }
            if tid != 0 {
                ShortsResourceLoaderSession.shared.cancel(taskID: tid)
            }
        }

        guard let result, !result.data.isEmpty, result.totalLength > 0 else { return }
        let clipped = result.data
        let totalLength = result.totalLength
        await Task.detached(priority: .utility) {
            try? clipped.write(to: dest, options: .atomic)
            try? "\(totalLength)".write(to: meta, atomically: true, encoding: .utf8)
            enforceDiskCacheCap()
        }.value
    }
}

// MARK: - Process-Wide Shared URLSession for ShortsCachingResourceLoader (Zero Socket Leaks)

private final class ShortsResourceLoaderSession: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    static let shared = ShortsResourceLoaderSession()

    private let lock = NSLock()
    private var handlers: [Int: (onResponse: ((HTTPURLResponse) -> Bool)?, onData: (Int, Data) -> Void, onComplete: (Int, Error?) -> Void)] = [:]
    private var tasks: [Int: URLSessionDataTask] = [:]
    private var preservedHeaders: [Int: [String: String]] = [:]
    private var session: URLSession!

    private override init() {
        super.init()
        let cfg = URLSessionConfiguration.default
        cfg.networkServiceType = .avStreaming
        cfg.httpMaximumConnectionsPerHost = 12
        cfg.httpShouldUsePipelining = true
        cfg.waitsForConnectivity = false
        cfg.timeoutIntervalForRequest = 20
        cfg.timeoutIntervalForResource = 120
        self.session = URLSession(configuration: cfg, delegate: self, delegateQueue: nil)
    }

    @discardableResult
    func start(
        request: URLRequest,
        onCreated: (Int) -> Void,
        onResponse: ((HTTPURLResponse) -> Bool)? = nil,
        onData: @escaping (Int, Data) -> Void,
        onComplete: @escaping (Int, Error?) -> Void
    ) -> Int {
        let task = session.dataTask(with: request)
        let id = task.taskIdentifier
        let hdrs = request.allHTTPHeaderFields ?? [:]
        lock.lock()
        handlers[id] = (onResponse, onData, onComplete)
        tasks[id] = task
        preservedHeaders[id] = hdrs
        lock.unlock()
        // Register caller mapping BEFORE task.resume() so fast responses never race activeTasks!
        onCreated(id)
        task.resume()
        return id
    }

    func cancel(taskID: Int) {
        lock.lock()
        handlers.removeValue(forKey: taskID)
        preservedHeaders.removeValue(forKey: taskID)
        let task = tasks.removeValue(forKey: taskID)
        lock.unlock()
        task?.cancel()
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        let id = task.taskIdentifier
        lock.lock()
        let orig = preservedHeaders[id] ?? [:]
        lock.unlock()
        var forwarded = request
        for (k, v) in orig {
            let lower = k.lowercased()
            if lower == "referer" || lower == "origin" || lower == "user-agent"
                || lower == "cookie" || lower == "authorization" || lower == "range" {
                if forwarded.value(forHTTPHeaderField: k) == nil {
                    forwarded.setValue(v, forHTTPHeaderField: k)
                }
            }
        }
        CloudHTTPAuthRegistry.shared.apply(to: &forwarded)
        completionHandler(forwarded)
    }

    func urlSession(
        _ session: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping (URLSession.ResponseDisposition) -> Void
    ) {
        let id = dataTask.taskIdentifier
        let (reqRange, respCb): (String?, ((HTTPURLResponse) -> Bool)?) = lock.withLock {
            (preservedHeaders[id]?["Range"], handlers[id]?.onResponse)
        }
        if let http = response as? HTTPURLResponse {
            if let respCb {
                completionHandler(respCb(http) ? .allow : .cancel)
                return
            }
            if let reqRange, !reqRange.hasPrefix("bytes=0-"), http.statusCode == 200 {
                completionHandler(.cancel)
                return
            }
            if !(200..<300).contains(http.statusCode) {
                completionHandler(.cancel)
                return
            }
        }
        completionHandler(.allow)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let id = dataTask.taskIdentifier
        lock.lock()
        let cb = handlers[id]?.onData
        lock.unlock()
        cb?(id, data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        let id = task.taskIdentifier
        lock.lock()
        let cb = handlers.removeValue(forKey: id)?.onComplete
        tasks.removeValue(forKey: id)
        preservedHeaders.removeValue(forKey: id)
        lock.unlock()
        cb?(id, error)
    }
}

/// Streams the first 2 MB instantly from local disk and streams remaining ranges incrementally
/// via a process-wide shared URLSession (zero per-card session leaks!).
final class ShortsCachingResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    private let originalURL: URL
    private let cachedPrefix: Data
    private let totalLength: Int64
    private let callbackQueue: DispatchQueue
    private var activeTasks: [Int: AVAssetResourceLoadingRequest] = [:]
    private let lock = NSLock()

    init(
        originalURL: URL,
        cachedPrefix: Data,
        totalLength: Int64,
        callbackQueue: DispatchQueue = DispatchQueue(label: "app.meine.shorts.loader")
    ) {
        self.originalURL = originalURL
        self.cachedPrefix = cachedPrefix
        self.totalLength = totalLength
        self.callbackQueue = callbackQueue
        super.init()
    }

    func cancelAll() {
        lock.lock()
        let pairs = Array(activeTasks)
        activeTasks.removeAll()
        lock.unlock()
        for (taskID, req) in pairs {
            ShortsResourceLoaderSession.shared.cancel(taskID: taskID)
            callbackQueue.async {
                if !req.isFinished && !req.isCancelled {
                    req.finishLoading()
                }
            }
        }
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
            infoReq.contentType = CloudMediaTypeSniffer.infer(
                filenameHint: nil,
                badgeHint: nil,
                upstreamURL: originalURL
            )?.uti ?? "public.mpeg-4"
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

        let netStart64 = max(start64, prefixCount64)
        let netEnd64 = requestedEnd64 - 1
        var req = URLRequest(url: originalURL)
        req.setValue("bytes=\(netStart64)-\(netEnd64)", forHTTPHeaderField: "Range")
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        MeineFastCDN.applyFastTransport(to: &req)

        ShortsResourceLoaderSession.shared.start(
            request: req,
            onCreated: { [weak self] taskID in
                guard let self else { return }
                self.lock.lock()
                self.activeTasks[taskID] = loadingRequest
                self.lock.unlock()
            },
            onData: { [weak self] taskID, data in
                guard let self else { return }
                self.callbackQueue.async { [weak self] in
                    guard let self else { return }
                    self.lock.lock()
                    let active = self.activeTasks[taskID]
                    self.lock.unlock()
                    guard let active, !active.isFinished && !active.isCancelled else { return }
                    active.dataRequest?.respond(with: data)
                }
            },
            onComplete: { [weak self] taskID, error in
                guard let self else { return }
                self.callbackQueue.async { [weak self] in
                    guard let self else { return }
                    self.lock.lock()
                    let active = self.activeTasks.removeValue(forKey: taskID)
                    self.lock.unlock()
                    guard let active, !active.isFinished && !active.isCancelled else { return }
                    if let error {
                        active.finishLoading(with: error)
                    } else {
                        active.finishLoading()
                    }
                }
            }
        )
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
            ShortsResourceLoaderSession.shared.cancel(taskID: matchID)
        }
    }
}

// MARK: - PiP Anchor & Reparenting Canvas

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
           pool.surfaceView.superview === self,
           (pool.isPiPActive || pool.pendingPiPStart) {
            pool.reparentPlayerLayerToAnchorIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, let pool else { return }
        if pool.surfaceView.superview !== self {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pool.surfaceView.removeFromSuperview()
            pool.surfaceView.frame = bounds
            pool.surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            insertSubview(pool.surfaceView, at: 0)
            CATransaction.commit()
        }
        pool.configurePiPIfNeeded(autoStartFromInline: pool.isPlaying())
        pool.completePendingPiPRestoreIfNeeded()
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let pool, pool.surfaceView.superview === self else { return }
        if pool.surfaceView.frame != bounds {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            pool.surfaceView.frame = bounds
            CATransaction.commit()
        }
    }
}

// MARK: - Deep Random Source Discovery Crawler (Across ALL Pages, Genres & Search Seeds)

/// Discovers Shorts randomly across ALL pages, categories/home sections, and search keywords
/// of installed `.shorts` sources — not limited to homepage Page 1 — while respecting
/// `VaxJSRuntime`'s pooled context budget (<= 6 active plugins per epoch) and `PlaybackBandwidthGate`.
actor ShortsDiscoveryCrawler {
    static let maxActivePluginsPerEpoch = 6
    static let maxSeenLRU = 2_000

    static let curatedSearchSeeds: [String] = [
        "tổng tài", "xuyên không", "trọng sinh", "ngôn tình", "cổ trang",
        "báo thù", "hào môn", "tình yêu", "chủ tịch", "nữ cường",
        "ceo", "love", "revenge", "billionaire", "secret",
        "bride", "heir", "drama", "boss", "destiny"
    ]

    struct TargetPlugin: Sendable {
        var sourceID: SourceID
        var upstream: UpstreamDescriptor
    }

    private struct PluginFrontier {
        var target: TargetPlugin
        var nextBrowsePage: Int = 2
        var browseExhausted: Bool = false
        var genresLoaded: Bool = false
        var remainingGenres: [SourceGenre] = []
        var activeGenre: SourceGenre? = nil
        var activeGenrePage: Int = 1
        var remainingSearchSeeds: [String] = []
        var stepCounter: Int = 0
    }

    private var allTargets: [TargetPlugin] = []
    private var sourcesByID: [SourceID: SourceManifest] = [:]
    private var activeFrontiers: [PluginFrontier] = []
    private var roundRobinCursor: Int = 0
    private var seenSet: Set<String> = []
    private var seenOrder: [String] = []
    private var isConfigured = false
    private var crawlerIncludeNSFW = false

    func configure(sources: [SourceManifest], primarySourceID: SourceID, initialEntries: [ShortFeedEntry], includeNSFW: Bool = false) {
        crawlerIncludeNSFW = includeNSFW
        for src in sources {
            sourcesByID[src.id] = src
        }
        for entry in initialEntries {
            recordSeen(entry.id)
        }
        guard !isConfigured else { return }
        isConfigured = true

        var targets: [TargetPlugin] = []
        for src in sources {
            let browsable = src.browsableUpstreams(includeNSFW: includeNSFW)
            let isShortSource = src.id == primarySourceID
                || src.catalog.contains(where: { $0.kind == .shorts })
                || src.id.rawValue.lowercased().contains("short")
            for up in browsable {
                let upIsShort: Bool = {
                    if up.kind == .vaxJS {
                        let cat = up.config["category"]?.string?.lowercased() ?? ""
                        let mk = up.config["mediaKind"]?.string?.lowercased() ?? ""
                        return cat == "short" || mk == "shorts" || isShortSource
                    }
                    return isShortSource && up.kind != .local && up.kind != .directMedia
                }()
                if upIsShort {
                    targets.append(TargetPlugin(sourceID: src.id, upstream: up))
                }
            }
        }
        allTargets = targets
        rotateEpoch(preferring: primarySourceID)
    }

    func resetEpochAndShuffle(preferring primarySourceID: SourceID) {
        rotateEpoch(preferring: primarySourceID)
    }

    private func rotateEpoch(preferring primarySourceID: SourceID) {
        guard !allTargets.isEmpty else {
            activeFrontiers = []
            return
        }
        let primaryPool = allTargets.filter { $0.sourceID == primarySourceID }.shuffled()
        let otherPool = allTargets.filter { $0.sourceID != primarySourceID }.shuffled()
        let chosen = Array((primaryPool + otherPool).prefix(Self.maxActivePluginsPerEpoch))
        activeFrontiers = chosen.map { target in
            var f = PluginFrontier(target: target)
            f.remainingSearchSeeds = Self.curatedSearchSeeds.shuffled()
            return f
        }
        roundRobinCursor = 0
    }

    /// Discovers a randomized batch of unseen `ShortFeedEntry` items across categories, deeper pages,
    /// and search seeds without duplicating previously seen entries.
    func discoverNextBatch(desiredCount: Int = 10) async -> [ShortFeedEntry] {
        guard !activeFrontiers.isEmpty else { return [] }
        var buckets: [[ShortFeedEntry]] = []
        let probesThisBatch = min(4, max(2, activeFrontiers.count))

        for _ in 0..<probesThisBatch {
            if Task.isCancelled { break }
            // Politely yield network bandwidth while active Short is still opening/buffering
            while PlaybackBandwidthGate.isActive && !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(350))
            }
            if Task.isCancelled { break }

            let idx = roundRobinCursor % activeFrontiers.count
            roundRobinCursor &+= 1

            let fetched = await probeFrontier(at: idx)
            var unseen: [ShortFeedEntry] = []
            for raw in fetched {
                var normalized = raw
                normalized.kind = .shorts
                let entry = ShortFeedEntry(sourceID: activeFrontiers[idx].target.sourceID, item: normalized)
                if recordSeen(entry.id) {
                    unseen.append(entry)
                }
            }
            if !unseen.isEmpty {
                buckets.append(unseen.shuffled())
            }
            if buckets.reduce(0, { $0 + $1.count }) >= desiredCount * 2 {
                break
            }
        }

        let interleaved = Self.interleaveAndShuffle(buckets: buckets, limit: max(desiredCount, 12))
        return interleaved
    }

    private func probeFrontier(at idx: Int) async -> [CatalogItem] {
        guard activeFrontiers.indices.contains(idx) else { return [] }
        let target = activeFrontiers[idx].target
        let step = activeFrontiers[idx].stepCounter
        activeFrontiers[idx].stepCounter += 1

        // Cycle discovery strategies:
        //   step % 3 == 0 -> Genre / HomeSection deep browse (discovers non-homepage categories!)
        //   step % 3 == 1 -> Search seed discovery (discovers deep library titles!)
        //   step % 3 == 2 -> Sequential deeper page browse (cursor-safe for cursor-based APIs!)
        let strategy = step % 3

        if target.upstream.kind == .vaxJS {
            if strategy == 0 {
                if !activeFrontiers[idx].genresLoaded {
                    activeFrontiers[idx].genresLoaded = true
                    let genres = await VaxUpstreamEngine.fetchGenres(config: target.upstream.config)
                    activeFrontiers[idx].remainingGenres = genres.shuffled()
                }
                if activeFrontiers[idx].activeGenre == nil, !activeFrontiers[idx].remainingGenres.isEmpty {
                    activeFrontiers[idx].activeGenre = activeFrontiers[idx].remainingGenres.removeFirst()
                    activeFrontiers[idx].activeGenrePage = 1
                }
                if let genre = activeFrontiers[idx].activeGenre {
                    let page = activeFrontiers[idx].activeGenrePage
                    let res = await VaxUpstreamEngine.fetchCatalogPage(
                        upstreamID: target.upstream.id,
                        config: target.upstream.config,
                        sort: .popular,
                        page: page,
                        genre: genre
                    )
                    if res.hasNextPage && page < 5 {
                        activeFrontiers[idx].activeGenrePage = page + 1
                    } else {
                        activeFrontiers[idx].activeGenre = nil
                        activeFrontiers[idx].activeGenrePage = 1
                    }
                    if !res.items.isEmpty {
                        return res.items
                    }
                }
            }

            if strategy == 1 || activeFrontiers[idx].browseExhausted {
                if activeFrontiers[idx].remainingSearchSeeds.isEmpty {
                    activeFrontiers[idx].remainingSearchSeeds = Self.curatedSearchSeeds.shuffled()
                }
                let seed = activeFrontiers[idx].remainingSearchSeeds.removeFirst()
                let found = await VaxUpstreamEngine.search(
                    upstreamID: target.upstream.id,
                    config: target.upstream.config,
                    query: seed,
                    page: 1
                )
                if !found.items.isEmpty {
                    return found.items
                }
            }

            // Cursor-safe sequential page advancement (never jumps blindly into invalid cursor tokens)
            let page = activeFrontiers[idx].nextBrowsePage
            let res = await VaxUpstreamEngine.fetchCatalogPage(
                upstreamID: target.upstream.id,
                config: target.upstream.config,
                sort: step % 2 == 0 ? .latest : .popular,
                page: page,
                genre: nil
            )
            if res.hasNextPage && page < 12 {
                activeFrontiers[idx].nextBrowsePage = page + 1
            } else {
                activeFrontiers[idx].browseExhausted = true
                activeFrontiers[idx].nextBrowsePage = 1
            }
            return res.items
        } else {
            guard let manifest = sourcesByID[target.sourceID] else { return [] }
            let page = activeFrontiers[idx].nextBrowsePage
            let res = await UpstreamRunner.fetchCatalogPage(
                source: manifest,
                sort: .latest,
                page: page,
                genre: nil,
                includeNSFW: crawlerIncludeNSFW,
                upstreamID: target.upstream.id
            )
            if res.hasNextPage && page < 10 {
                activeFrontiers[idx].nextBrowsePage = page + 1
            } else {
                activeFrontiers[idx].nextBrowsePage = 1
            }
            return res.items
        }
    }

    @discardableResult
    private func recordSeen(_ id: String) -> Bool {
        if seenSet.contains(id) { return false }
        seenSet.insert(id)
        seenOrder.append(id)
        if seenOrder.count > Self.maxSeenLRU {
            let overflow = seenOrder.count - Self.maxSeenLRU
            for old in seenOrder.prefix(overflow) {
                seenSet.remove(old)
            }
            seenOrder.removeFirst(overflow)
        }
        return true
    }

    /// Pure, deterministic-testable round-robin bucket interleaver with cap so no single plugin dominates the feed.
    nonisolated static func interleaveAndShuffle(buckets: [[ShortFeedEntry]], limit: Int) -> [ShortFeedEntry] {
        guard !buckets.isEmpty, limit > 0 else { return [] }
        var out: [ShortFeedEntry] = []
        var indices = Array(repeating: 0, count: buckets.count)
        var progressed = true
        while progressed && out.count < limit {
            progressed = false
            for b in 0..<buckets.count where out.count < limit {
                if indices[b] < buckets[b].count {
                    out.append(buckets[b][indices[b]])
                    indices[b] += 1
                    progressed = true
                }
            }
        }
        return out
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
