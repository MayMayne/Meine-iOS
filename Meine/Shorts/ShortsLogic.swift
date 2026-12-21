import AVFoundation
import AVKit
import CoreImage
import CryptoKit
import Foundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit

// MARK: - Thermal-Aware Shorts Prefetch Policy

struct ShortsPrefetchPolicy: Equatable, Sendable {
    var aheadCount: Int
    var behindCount: Int
    var maxConcurrentResolves: Int
    var maxConcurrentBytePrefetches: Int
    var standbySlots: Int
    var forwardBufferSeconds: TimeInterval

    nonisolated static func current(
        tier: ThermalGovernor.Tier = ThermalGovernor.currentTier,
        isLowPowerMode: Bool = ProcessInfo.processInfo.isLowPowerModeEnabled
    ) -> ShortsPrefetchPolicy {
        if tier == .critical {
            return ShortsPrefetchPolicy(
                aheadCount: 1,
                behindCount: 0,
                maxConcurrentResolves: 1,
                maxConcurrentBytePrefetches: 0,
                standbySlots: 0,
                forwardBufferSeconds: 2.0
            )
        }
        if tier == .throttled || isLowPowerMode {
            return ShortsPrefetchPolicy(
                aheadCount: 3,
                behindCount: 1,
                maxConcurrentResolves: 2,
                maxConcurrentBytePrefetches: 1,
                standbySlots: 2,
                forwardBufferSeconds: 2.5
            )
        }
        switch tier {
        case .moderate:
            return ShortsPrefetchPolicy(
                aheadCount: 4,
                behindCount: 1,
                maxConcurrentResolves: 2,
                maxConcurrentBytePrefetches: 2,
                standbySlots: 2,
                forwardBufferSeconds: 5.0
            )
        case .nominal:
            return ShortsPrefetchPolicy(
                aheadCount: 5,
                behindCount: 1,
                maxConcurrentResolves: 3,
                maxConcurrentBytePrefetches: 2,
                standbySlots: 2,
                forwardBufferSeconds: 6.0
            )
        case .throttled, .critical:
            return ShortsPrefetchPolicy(
                aheadCount: 1,
                behindCount: 0,
                maxConcurrentResolves: 1,
                maxConcurrentBytePrefetches: 0,
                standbySlots: 0,
                forwardBufferSeconds: 2.0
            )
        }
    }
}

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
        isOpaque = false
        backgroundColor = .clear
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.clear.cgColor
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isOpaque = false
        backgroundColor = .clear
        clipsToBounds = true
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.backgroundColor = UIColor.clear.cgColor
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

// MARK: - Multi-Slot Warm Prewarm Pool for Zero-Jank Vertical 9:16 Shorts + Out-of-App System PiP

/// Maintains ONE active playback slot (`count == 1`) backed by a 4-player prewarm pool
/// (`activePlayer` + up to 3 offscreen warm standby slots, `poolSlotCapacity == 4`) and a single persistent
/// `ShortsPlayerSurfaceView` (`layerClass == AVPlayerLayer.self`) that reparents cleanly between
/// the active vertical card and a full-opacity `90x160` PiP dock behind the app background.
@MainActor
@Observable
final class ShortsPlayerPool {
    static let shared = ShortsPlayerPool()
    private static let maxStandbySlots = 2

    @MainActor
    private final class WarmSlot {
        let player: AVPlayer
        var entryID: String?
        var url: URL?
        var loader: ShortsCachingResourceLoader?
        var isHLS: Bool = false
        var audioTapLockedOut: Bool = false
        var isPrerolled: Bool = false
        var prerollStarted: Bool = false
        var isDemotedResume: Bool = false
        var previewLayer: AVPlayerLayer?
        var buildTask: Task<Void, Never>?
        var statusObs: NSKeyValueObservation?
        var priority: Int = Int.max
        var lastTouched: Date = .distantPast

        init(player: AVPlayer) {
            self.player = player
        }

        func reset() {
            buildTask?.cancel()
            buildTask = nil
            statusObs?.invalidate()
            statusObs = nil
            previewLayer?.player = nil
            previewLayer = nil
            player.cancelPendingPrerolls()
            player.pause()
            player.isMuted = true
            player.replaceCurrentItem(with: nil)
            loader?.cancelAll()
            loader = nil
            entryID = nil
            url = nil
            isHLS = false
            audioTapLockedOut = false
            isPrerolled = false
            prerollStarted = false
            isDemotedResume = false
            priority = Int.max
            lastTouched = .distantPast
        }
    }

    @ObservationIgnored private var activePlayer: AVPlayer
    @ObservationIgnored private var warmSlots: [WarmSlot] = []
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
    var isActiveFrameReady: Bool = false
    var warmPreviewRevision: UInt64 = 0
    var activeSourceID: SourceID? = nil
    var activeFeedItems: [CatalogItem] = []
    var activeFeedEntries: [ShortFeedEntry] = []
    var activeItemID: String? = nil
    var activeLockedSeriesTitle: String? = nil

    @ObservationIgnored var activeNavigationToken: UUID? = nil
    @ObservationIgnored private(set) var lastAttachPreservedPosition: Bool = false
    @ObservationIgnored private var activeLoader: ShortsCachingResourceLoader?
    @ObservationIgnored private var activeEntryID: String?
    @ObservationIgnored private var activeURL: URL?
    @ObservationIgnored private var activeLoadedIsHLS: Bool = false
    @ObservationIgnored private var activeAudioTapLockedOut: Bool = false
    @ObservationIgnored private var audioSessionNeedsReapply: Bool = true
    @ObservationIgnored private var lockedOutAudioTapItemIDs: Set<ObjectIdentifier> = []
    @ObservationIgnored private var currentVolume: Float = 1.0
    @ObservationIgnored private var activeVolumeBoost: Double = 1.0
    @ObservationIgnored private var activePreampDB: Double = 0.0
    @ObservationIgnored private let loaderQueue = DispatchQueue(label: "app.meine.shorts.loader")
    @ObservationIgnored private var activeItemStatusObs: NSKeyValueObservation?
    @ObservationIgnored private var readyForDisplayObs: NSKeyValueObservation?
    @ObservationIgnored private nonisolated(unsafe) var endObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var failedEndObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var policyObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var resignObserver: NSObjectProtocol?
    @ObservationIgnored private nonisolated(unsafe) var backgroundObserver: NSObjectProtocol?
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
    @ObservationIgnored private var attachTask: Task<Void, Never>?
    @ObservationIgnored private var pendingAttachEntryID: String?
    @ObservationIgnored private var pendingResolveEntryID: String?
    @ObservationIgnored private var activeItemIsPrerolledOrResume: Bool = false
    @ObservationIgnored private var frameReadyGraceGeneration: UInt64 = 0
    @ObservationIgnored private var frameReadyGraceDeadline: Date = .distantPast
    @ObservationIgnored private var frameReadyGraceTask: Task<Void, Never>?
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
    /// Internal prewarm pool capacity (`activePlayer` + up to 2 warm standby slots = 3 max hardware decoders).
    var poolSlotCapacity: Int { 3 }
    /// Compatibility accessor returning the highest-priority warm standby entry ID, if any.
    var standbyEntryID: String? {
        warmSlots.min(by: { $0.priority < $1.priority })?.entryID
    }
    /// Live active `AVPlayer` for dynamic providers like `CinemaHardsubOCREngine.startLive(playerProvider:)`.
    var currentActivePlayer: AVPlayer { activePlayer }

    init() {
        let primary = AVPlayer()
        primary.actionAtItemEnd = .none
        primary.automaticallyWaitsToMinimizeStalling = true

        activePlayer = primary

        let surface = ShortsPlayerSurfaceView(frame: CGRect(x: 0, y: 0, width: 90, height: 160))
        surface.playerLayer.player = primary
        surfaceView = surface

        installTimeControlObserver(on: primary)
        readyForDisplayObs = surface.playerLayer.observe(\.isReadyForDisplay, options: [.new, .initial]) { [weak self] _, change in
            let ready = change.newValue ?? false
            Task { @MainActor [weak self] in
                guard let self else { return }
                let liveReady = ready
                    && self.activePlayer.currentItem != nil
                    && self.surfaceView.playerLayer.isReadyForDisplay
                if liveReady {
                    self.clearFrameReadyGrace()
                    if !self.isActiveFrameReady {
                        self.isActiveFrameReady = true
                    }
                } else {
                    let inGrace = self.activePlayer.currentItem != nil
                        && self.attachGeneration == self.frameReadyGraceGeneration
                        && Date() < self.frameReadyGraceDeadline
                    if !inGrace && self.isActiveFrameReady {
                        self.isActiveFrameReady = false
                    }
                }
            }
        }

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
                    self?.seek(target, force: true)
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
                    if finishedItem.isPlaybackLikelyToKeepUp {
                        self.activePlayer.playImmediately(atRate: self.preferredRate)
                    } else {
                        self.activePlayer.play()
                        if abs(self.preferredRate - 1.0) > 0.01 {
                            self.activePlayer.rate = self.preferredRate
                        }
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
                    self.audioSessionNeedsReapply = true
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
            // Keep warm standby slots & RAM cache intact on transient overlays (Control Center / Notification Center).
            MainActor.assumeIsolated {
                self?.audioSessionNeedsReapply = true
                self?.syncAutoPiPFlag()
            }
        }

        backgroundObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didEnterBackgroundNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            // Free offscreen standby decoders and RAM head cache once actually backgrounded (disk replay tier stays intact).
            ShortsPreloader.clearMemoryCache()
            MainActor.assumeIsolated {
                self?.evictAllWarmSlots()
                self?.teardownShortsScrubPlayer()
                self?.syncAutoPiPFlag()
            }
        }

        ThermalGovernor.registerReliefHandler { [weak self] tier, didEnterBackground in
            if tier == .critical || didEnterBackground {
                ShortsPreloader.clearMemoryCache()
            }
            Task { @MainActor [weak self] in
                guard let self else { return }
                if tier == .critical || didEnterBackground {
                    self.evictAllWarmSlots()
                } else if tier == .throttled {
                    let cap = ShortsPrefetchPolicy.current(tier: tier).standbySlots
                    self.trimWarmSlots(toMaxCount: cap)
                }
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
        if let backgroundObserver {
            NotificationCenter.default.removeObserver(backgroundObserver)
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
        canvas.isOpaque = false
        canvas.backgroundColor = .clear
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

    private func armFrameReadyGrace(generation: UInt64) {
        frameReadyGraceGeneration = generation
        frameReadyGraceDeadline = Date().addingTimeInterval(0.35)
        frameReadyGraceTask?.cancel()
        frameReadyGraceTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 360_000_000)
            guard !Task.isCancelled, let self, self.attachGeneration == generation else { return }
            let liveReady = self.activePlayer.currentItem != nil
                && self.surfaceView.playerLayer.isReadyForDisplay
            if self.isActiveFrameReady != liveReady {
                self.isActiveFrameReady = liveReady
            }
        }
    }

    private func clearFrameReadyGrace() {
        frameReadyGraceTask?.cancel()
        frameReadyGraceTask = nil
        frameReadyGraceDeadline = .distantPast
    }

    private func installTimeControlObserver(on target: AVPlayer) {
        timeControlObs?.invalidate()
        timeControlObs = target.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] player, _ in
            let isNowPlaying = (player.timeControlStatus == .playing)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if isNowPlaying, self.activePlayer === player, let item = player.currentItem {
                    let targetBuf = ShortsPrefetchPolicy.current().forwardBufferSeconds
                    if item.preferredForwardBufferDuration < targetBuf {
                        item.preferredForwardBufferDuration = targetBuf
                    }
                }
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
        ensureAudioSessionActive(force: true)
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

    // MARK: - Multi-Slot Warm Prewarm & Attach Engine

    nonisolated static func isBlockedUnresolvedScheme(_ url: URL) -> Bool {
        let lower = url.scheme?.lowercased() ?? ""
        return lower == "vax" || lower == "vbook" || lower == "hentaipark" || lower == "meine"
    }

    func ensureAudioSessionActive(force: Bool = false) {
        let coord = AudioSessionCoordinator.shared
        if !force, !audioSessionNeedsReapply, coord.activeOwner == .shorts, coord.policy == .videoExclusive {
            return
        }
        coord.applySynchronously(.videoExclusive, owner: .shorts)
        audioSessionNeedsReapply = false
    }

    /// Pauses the active player while keeping its item intact so a pending resolution can still demote it
    /// (or immediately resume if the user swipes back before the new card resolves).
    func pauseForPendingTransition(pendingEntryID: String? = nil) {
        attachGeneration &+= 1
        attachTask?.cancel()
        attachTask = nil
        pendingAttachEntryID = nil
        pendingResolveEntryID = pendingEntryID
        activeItemIsPrerolledOrResume = false
        clearFrameReadyGrace()
        teardownShortsScrubPlayer()
        aspectTask?.cancel()
        aspectTask = nil
        lastAttachPreservedPosition = false
        guard !isPiPActive else { return }
        activePlayer.pause()
        isActiveFrameReady = false
        setInlineAutoPiPEnabled(false)
        updateNowPlayingInfo()
    }

    func releaseStandbyPlayer() {
        evictAllWarmSlots()
    }

    func evictAllWarmSlots() {
        guard !warmSlots.isEmpty else { return }
        for slot in warmSlots {
            slot.reset()
        }
        warmSlots.removeAll()
        warmPreviewRevision &+= 1
    }

    private func protectedWarmEntryIDs(extra: String? = nil) -> Set<String> {
        var ids = Set<String>()
        if let id = pendingAttachEntryID { ids.insert(id) }
        if let id = pendingResolveEntryID { ids.insert(id) }
        if let id = activeEntryID { ids.insert(id) }
        if let extra { ids.insert(extra) }
        return ids
    }

    func reconcileWarmSlots(keepEntryIDs: Set<String>, protectedEntryID: String? = nil) {
        let protected = protectedWarmEntryIDs(extra: protectedEntryID)
        var changed = false
        warmSlots.removeAll { slot in
            guard let eid = slot.entryID else {
                slot.reset()
                changed = true
                return true
            }
            if protected.contains(eid) {
                return false
            }
            if !keepEntryIDs.contains(eid) {
                slot.reset()
                changed = true
                return true
            }
            return false
        }
        let extra = warmSlots.filter { slot in
            guard let eid = slot.entryID else { return false }
            return protected.contains(eid) && !keepEntryIDs.contains(eid)
        }.count
        let cap = min(ShortsPrefetchPolicy.current().standbySlots, Self.maxStandbySlots) + extra
        if trimWarmSlotsInternal(toMaxCount: cap, protected: protected) {
            changed = true
        }
        if changed {
            warmPreviewRevision &+= 1
        }
    }

    private func trimWarmSlots(toMaxCount maxCount: Int) {
        if trimWarmSlotsInternal(toMaxCount: maxCount, protected: protectedWarmEntryIDs()) {
            warmPreviewRevision &+= 1
        }
    }

    @discardableResult
    private func trimWarmSlotsInternal(toMaxCount maxCount: Int, protected: Set<String> = []) -> Bool {
        let cap = max(0, min(maxCount, Self.maxStandbySlots + max(1, protected.count)))
        var changed = false
        while warmSlots.count > cap {
            guard let victimIdx = farthestWarmSlotIndex(protected: protected) else { break }
            warmSlots[victimIdx].reset()
            warmSlots.remove(at: victimIdx)
            changed = true
        }
        return changed
    }

    private func farthestWarmSlotIndex(protected: Set<String>? = nil) -> Int? {
        let guardIDs = protected ?? protectedWarmEntryIDs()
        let candidates = warmSlots.indices.filter { idx in
            guard let eid = warmSlots[idx].entryID else { return true }
            return !guardIDs.contains(eid)
        }
        guard !candidates.isEmpty else { return nil }
        return candidates.max { lhs, rhs in
            let a = warmSlots[lhs]
            let b = warmSlots[rhs]
            if a.priority != b.priority { return a.priority < b.priority }
            return a.lastTouched > b.lastTouched
        }
    }

    private func removeWarmSlot(for entryID: String) {
        var changed = false
        warmSlots.removeAll { slot in
            if slot.entryID == entryID {
                slot.reset()
                changed = true
                return true
            }
            return false
        }
        if changed {
            warmPreviewRevision &+= 1
        }
    }

    private static func makeWarmPlayer(volume: Float) -> AVPlayer {
        let p = AVPlayer()
        p.actionAtItemEnd = .none
        p.automaticallyWaitsToMinimizeStalling = true
        p.isMuted = true
        p.volume = volume
        return p
    }

    private static func makeLightweightPreviewLayer(for player: AVPlayer) -> AVPlayerLayer {
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = CGRect(x: 0, y: 0, width: 2, height: 2)
        layer.backgroundColor = UIColor.clear.cgColor
        return layer
    }

    private func triggerPrerollIfReady(on slot: WarmSlot, expectedItem: AVPlayerItem) {
        guard !slot.prerollStarted,
              !slot.isPrerolled,
              slot.player.currentItem === expectedItem,
              expectedItem.status == .readyToPlay,
              slot.player.rate == 0 else { return }
        slot.prerollStarted = true
        slot.player.preroll(atRate: 1.0) { [weak self, weak slot] finished in
            Task { @MainActor [weak self, weak slot] in
                guard let self, let slot,
                      slot.player.currentItem === expectedItem else { return }
                slot.isPrerolled = finished
                if !finished {
                    slot.prerollStarted = false
                }
                self.warmPreviewRevision &+= 1
            }
        }
    }

    /// Returns a warm standby `AVPlayer` whose frame 0 is prerolled or ready for adjacent card preview rendering.
    func warmPreviewPlayer(for entryID: String) -> AVPlayer? {
        guard entryID != activeEntryID else { return nil }
        guard let slot = warmSlots.first(where: { $0.entryID == entryID }),
              slot.buildTask == nil,
              let item = slot.player.currentItem,
              item.status != .failed,
              (slot.isPrerolled || item.status == .readyToPlay) else {
            return nil
        }
        return slot.player
    }

    /// Releases all warm standby and active VideoToolbox decoders when all `ShortsFeedView` surfaces have unmounted and PiP is inactive.
    func suspendAndReleaseActiveMedia() {
        guard !isPiPActive && !pendingPiPStart && !isFullscreenRestorePresented else { return }
        evictAllWarmSlots()
        pause()
        attach(url: nil)
    }

    /// Prewarms a vertical short into an offscreen warm standby slot (muted, paused, lightweight 2x2 preview layer,
    /// prerolled once ready) so swiping transitions in 0 frames with zero black flash.
    func prewarmSlot(
        entryID: String,
        url: URL,
        upstreamURL: URL? = nil,
        cacheKey: String? = nil,
        mimeType: String? = nil,
        headers: [String: String]? = nil,
        priority: Int = 1
    ) {
        guard !isPiPActive,
              UIApplication.shared.applicationState == .active,
              entryID != activeEntryID,
              !Self.isBlockedUnresolvedScheme(url) else { return }

        let policy = ShortsPrefetchPolicy.current()
        let cap = min(policy.standbySlots, Self.maxStandbySlots)
        guard cap > 0 else { return }

        if let existing = warmSlots.first(where: { $0.entryID == entryID }) {
            if existing.buildTask != nil {
                existing.priority = min(existing.priority, priority)
                existing.lastTouched = Date()
                return
            }
            if let item = existing.player.currentItem, item.status != .failed {
                existing.priority = priority
                existing.lastTouched = Date()
                item.preferredForwardBufferDuration = policy.forwardBufferSeconds
                triggerPrerollIfReady(on: existing, expectedItem: item)
                return
            }
            existing.reset()
            warmSlots.removeAll { $0 === existing }
        }

        let slot: WarmSlot
        if let idle = warmSlots.first(where: { $0.entryID == nil && $0.buildTask == nil }) {
            slot = idle
        } else if warmSlots.count < cap {
            let created = WarmSlot(player: Self.makeWarmPlayer(volume: currentVolume))
            warmSlots.append(created)
            slot = created
        } else if let victimIdx = farthestWarmSlotIndex(), priority <= warmSlots[victimIdx].priority {
            let victim = warmSlots[victimIdx]
            victim.reset()
            slot = victim
        } else {
            return
        }

        slot.entryID = entryID
        slot.url = url
        slot.priority = priority
        slot.lastTouched = Date()
        let forwardBuffer = policy.forwardBufferSeconds

        slot.buildTask = Task { @MainActor [weak self, weak slot] in
            defer {
                if let slot, slot.entryID == entryID {
                    slot.buildTask = nil
                }
            }
            guard let self, let slot else { return }
            guard let built = await self.buildPlayerItem(
                url: url,
                upstreamURL: upstreamURL,
                cacheKey: cacheKey,
                mimeType: mimeType,
                headers: headers,
                forwardBufferSeconds: forwardBuffer,
                isPrewarm: true
            ) else {
                if slot.entryID == entryID {
                    slot.reset()
                    self.warmSlots.removeAll { $0 === slot }
                }
                return
            }
            guard !Task.isCancelled,
                  slot.entryID == entryID,
                  self.warmSlots.contains(where: { $0 === slot }),
                  !self.isPiPActive,
                  UIApplication.shared.applicationState == .active,
                  entryID != self.activeEntryID else {
                built.loader?.cancelAll()
                return
            }
            slot.statusObs?.invalidate()
            slot.statusObs = nil
            slot.loader?.cancelAll()
            slot.loader = built.loader
            slot.isHLS = built.isHLS
            slot.audioTapLockedOut = built.audioTapLockedOut
            slot.isPrerolled = false
            slot.prerollStarted = false
            slot.isDemotedResume = false
            if built.audioTapLockedOut {
                self.lockOutAudioTapPermanently(for: built.item)
            }
            built.item.preferredForwardBufferDuration = forwardBuffer
            slot.player.pause()
            slot.player.isMuted = true
            slot.player.volume = self.currentVolume
            slot.player.automaticallyWaitsToMinimizeStalling = true
            slot.player.replaceCurrentItem(with: built.item)
            slot.player.pause()
            if slot.previewLayer == nil {
                slot.previewLayer = Self.makeLightweightPreviewLayer(for: slot.player)
            }
            slot.lastTouched = Date()

            let observedItem = built.item
            slot.statusObs = observedItem.observe(\.status, options: [.initial, .new]) { [weak self, weak slot] item, _ in
                let status = item.status
                Task { @MainActor [weak self, weak slot] in
                    guard let self, let slot,
                          slot.player.currentItem === observedItem else { return }
                    if status == .readyToPlay {
                        self.warmPreviewRevision &+= 1
                        self.triggerPrerollIfReady(on: slot, expectedItem: observedItem)
                    } else if status == .failed {
                        self.warmPreviewRevision &+= 1
                    }
                }
            }
        }
    }

    /// Compatibility entry point forwarding to `prewarmSlot` at highest standby priority (`0`).
    func prewarmNext(
        entryID: String,
        url: URL,
        upstreamURL: URL? = nil,
        cacheKey: String? = nil,
        mimeType: String? = nil
    ) {
        prewarmSlot(
            entryID: entryID,
            url: url,
            upstreamURL: upstreamURL,
            cacheKey: cacheKey,
            mimeType: mimeType,
            priority: 0
        )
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
            try? await Task.sleep(nanoseconds: 3_000_000_000)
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

    private func demotePlayerIntoWarmSlot(
        player: AVPlayer,
        entryID: String?,
        url: URL?,
        loader: ShortsCachingResourceLoader?,
        isHLS: Bool,
        audioTapLockedOut: Bool,
        excludingEntryID: String?
    ) {
        let cap = min(ShortsPrefetchPolicy.current().standbySlots, Self.maxStandbySlots)
        guard !isPiPActive,
              cap > 0,
              let entryID,
              entryID != excludingEntryID,
              let item = player.currentItem,
              item.status != .failed else {
            player.pause()
            player.isMuted = true
            player.replaceCurrentItem(with: nil)
            loader?.cancelAll()
            return
        }
        removeWarmSlot(for: entryID)
        if warmSlots.count >= cap {
            if let victimIdx = farthestWarmSlotIndex(), 1 <= warmSlots[victimIdx].priority {
                warmSlots[victimIdx].reset()
                warmSlots.remove(at: victimIdx)
            } else {
                player.pause()
                player.isMuted = true
                player.replaceCurrentItem(with: nil)
                loader?.cancelAll()
                return
            }
        }
        player.pause()
        player.isMuted = true
        player.volume = currentVolume
        player.automaticallyWaitsToMinimizeStalling = true

        let demoted = WarmSlot(player: player)
        demoted.entryID = entryID
        demoted.url = url
        demoted.loader = loader
        demoted.isHLS = isHLS
        demoted.audioTapLockedOut = audioTapLockedOut
        demoted.isPrerolled = true
        let pos = player.currentTime().seconds
        demoted.isDemotedResume = pos.isFinite && pos > 0.2
        demoted.priority = 1
        demoted.lastTouched = Date()
        demoted.previewLayer = Self.makeLightweightPreviewLayer(for: player)
        warmSlots.append(demoted)
    }

    private func promoteWarmSlot(
        at slotIdx: Int,
        entryID: String,
        generation gen: UInt64,
        onReadyToPlay: (@MainActor () -> Void)?
    ) {
        let slot = warmSlots.remove(at: slotIdx)
        guard let prewarmedItem = slot.player.currentItem else {
            slot.reset()
            return
        }
        slot.statusObs?.invalidate()
        slot.statusObs = nil

        let oldActive = activePlayer
        let oldActiveLoader = activeLoader
        let oldActiveEntryID = activeEntryID
        let oldActiveURL = activeURL
        let oldIsHLS = activeLoadedIsHLS
        let oldTapLockedOut = activeAudioTapLockedOut

        oldActive.pause()
        oldActive.isMuted = true

        activePlayer = slot.player
        activeLoader = slot.loader
        activeEntryID = entryID
        activeURL = slot.url
        activeLoadedIsHLS = slot.isHLS
        activeAudioTapLockedOut = slot.audioTapLockedOut
        lastAttachPreservedPosition = slot.isDemotedResume
        activeItemIsPrerolledOrResume = slot.isPrerolled || slot.isDemotedResume

        let forwardBuffer = ShortsPrefetchPolicy.current().forwardBufferSeconds
        prewarmedItem.preferredForwardBufferDuration = forwardBuffer
        activePlayer.isMuted = false
        activePlayer.volume = effectivePlayerVolume()
        activePlayer.automaticallyWaitsToMinimizeStalling = true
        reattachAudioBoostIfNeeded()

        let alreadyReady = slot.isPrerolled || (slot.previewLayer?.isReadyForDisplay == true)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.player = activePlayer
        CATransaction.commit()

        isActiveFrameReady = alreadyReady
        if alreadyReady {
            armFrameReadyGrace(generation: gen)
        } else {
            clearFrameReadyGrace()
        }

        // Detach the warm slot's 2x2 decoder anchor AFTER attaching activePlayer to surfaceView.playerLayer.
        slot.previewLayer?.player = nil
        slot.previewLayer = nil
        slot.loader = nil
        slot.entryID = nil

        demotePlayerIntoWarmSlot(
            player: oldActive,
            entryID: oldActiveEntryID,
            url: oldActiveURL,
            loader: oldActiveLoader,
            isHLS: oldIsHLS,
            audioTapLockedOut: oldTapLockedOut,
            excludingEntryID: entryID
        )

        warmPreviewRevision &+= 1
        installTimeControlObserver(on: activePlayer)
        installActiveItemStatusObserver(on: prewarmedItem, entryID: entryID)
        resetPreviewGenerator(for: prewarmedItem.asset)

        if let asset = prewarmedItem.asset as? AVURLAsset {
            inspectNaturalAspect(for: asset, generation: gen)
        }
        onReadyToPlay?()
    }

    private static func canonicalPlayURL(_ url: URL) -> URL {
        MeineHLSResourceLoader.decodeOriginalURL(from: url)
            ?? LocalMediaHeaderProxy.decodeUpstreamURL(from: url)
            ?? ShortsCachingResourceLoader.decodeOriginalURL(from: url)
            ?? url
    }

    /// Returns `true` if `entryID` is already live on `activePlayer` or a ready warm standby slot (status != `.failed`),
    /// allowing instant swipe-back promotion even if `ShortsResolutionStore` TTL expired.
    func canInstantResume(entryID: String) -> Bool {
        if activeEntryID == entryID,
           let item = activePlayer.currentItem,
           item.status != .failed {
            return true
        }
        if !isPiPActive,
           warmSlots.contains(where: {
               $0.entryID == entryID
                   && $0.buildTask == nil
                   && $0.player.currentItem != nil
                   && $0.player.currentItem?.status != .failed
           }) {
            return true
        }
        return false
    }

    /// Promotes/resumes an already-live warm slot or active item for `entryID` without needing a fresh resolved URL.
    @discardableResult
    func instantResume(entryID: String, onReadyToPlay: (@MainActor () -> Void)? = nil) -> Bool {
        if activeEntryID == entryID,
           let item = activePlayer.currentItem,
           item.status != .failed {
            attachGeneration &+= 1
            let gen = attachGeneration
            attachTask?.cancel()
            attachTask = nil
            pendingAttachEntryID = nil
            pendingResolveEntryID = nil
            aspectTask?.cancel()
            aspectTask = nil
            preferredRate = 1.0
            let pos = activePlayer.currentTime().seconds
            lastAttachPreservedPosition = pos.isFinite && pos > 0.2
            activeItemIsPrerolledOrResume = (item.status == .readyToPlay) || lastAttachPreservedPosition
            let ready = surfaceView.playerLayer.isReadyForDisplay || item.status == .readyToPlay
            isActiveFrameReady = ready
            if ready {
                armFrameReadyGrace(generation: gen)
            } else {
                clearFrameReadyGrace()
            }
            installActiveItemStatusObserver(on: item, entryID: entryID)
            onReadyToPlay?()
            return true
        }
        if !isPiPActive,
           let slotIdx = warmSlots.firstIndex(where: {
               $0.entryID == entryID
                   && $0.buildTask == nil
                   && $0.player.currentItem != nil
                   && $0.player.currentItem?.status != .failed
           }) {
            attachGeneration &+= 1
            let gen = attachGeneration
            attachTask?.cancel()
            attachTask = nil
            pendingAttachEntryID = nil
            pendingResolveEntryID = nil
            aspectTask?.cancel()
            aspectTask = nil
            preferredRate = 1.0
            teardownShortsScrubPlayer()
            promoteWarmSlot(at: slotIdx, entryID: entryID, generation: gen, onReadyToPlay: onReadyToPlay)
            return true
        }
        return false
    }

    func attach(
        url: URL?,
        upstreamURL: URL? = nil,
        cacheKey: String? = nil,
        entryID: String? = nil,
        mimeType: String? = nil,
        headers: [String: String]? = nil,
        forceReload: Bool = false,
        onReadyToPlay: (@MainActor () -> Void)? = nil
    ) {
        attachGeneration &+= 1
        let gen = attachGeneration
        attachTask?.cancel()
        attachTask = nil
        pendingAttachEntryID = nil
        pendingResolveEntryID = nil
        aspectTask?.cancel()
        aspectTask = nil
        preferredRate = 1.0
        lastAttachPreservedPosition = false
        activeItemIsPrerolledOrResume = false
        if url == nil || entryID != activeEntryID || forceReload {
            teardownShortsScrubPlayer()
        }

        guard let url else {
            if isPiPActive { return }
            clearFrameReadyGrace()
            isActiveFrameReady = false
            activeItemStatusObs?.invalidate()
            activeItemStatusObs = nil
            resetPreviewGenerator(for: nil)
            activePlayer.replaceCurrentItem(with: nil)
            activeLoader?.cancelAll()
            activeLoader = nil
            activeEntryID = nil
            activeURL = nil
            activeLoadedIsHLS = false
            activeAudioTapLockedOut = false
            setInlineAutoPiPEnabled(false)
            return
        }

        guard !Self.isBlockedUnresolvedScheme(url) else {
            clearFrameReadyGrace()
            isActiveFrameReady = false
            onItemFailed?(entryID, "Luồng video ngắn chưa được giải mã.")
            return
        }

        // Fast Path A: Instant 0-frame swap from a ready warm standby slot (STRICTLY foreground / non-PiP!)
        if !forceReload,
           !isPiPActive,
           let entryID,
           let slotIdx = warmSlots.firstIndex(where: {
               $0.entryID == entryID
                   && $0.buildTask == nil
                   && $0.player.currentItem != nil
                   && $0.player.currentItem?.status != .failed
           }) {
            promoteWarmSlot(at: slotIdx, entryID: entryID, generation: gen, onReadyToPlay: onReadyToPlay)
            return
        }

        // Fast Path B: Same entryID or canonical URL (including `meine-short://`) already loaded on activePlayer
        let canonicalTarget = Self.canonicalPlayURL(url)
        if !forceReload,
           let existingItem = activePlayer.currentItem,
           existingItem.status != .failed {
            let sameActiveEntry = (entryID != nil && entryID == activeEntryID)
            let existingURLMatch: Bool = {
                guard let existingAsset = existingItem.asset as? AVURLAsset else { return false }
                let existingOrig = Self.canonicalPlayURL(existingAsset.url)
                return existingAsset.url == url || existingOrig == canonicalTarget
            }()
            if sameActiveEntry || existingURLMatch {
                activeEntryID = entryID ?? activeEntryID
                activeURL = url
                let pos = activePlayer.currentTime().seconds
                lastAttachPreservedPosition = sameActiveEntry && pos.isFinite && pos > 0.2
                activeItemIsPrerolledOrResume = (existingItem.status == .readyToPlay) || lastAttachPreservedPosition
                let ready = surfaceView.playerLayer.isReadyForDisplay || existingItem.status == .readyToPlay
                isActiveFrameReady = ready
                if ready {
                    armFrameReadyGrace(generation: gen)
                } else {
                    clearFrameReadyGrace()
                }
                installActiveItemStatusObserver(on: existingItem, entryID: activeEntryID)
                onReadyToPlay?()
                return
            }
        }

        // Fast Path A2: Join an in-flight warm slot buildTask for up to 350ms before falling back to a cold build.
        let pendingBuildTask: Task<Void, Never>? = (!forceReload && !isPiPActive && entryID != nil)
            ? warmSlots.first(where: { $0.entryID == entryID && $0.buildTask != nil })?.buildTask
            : nil
        if pendingBuildTask != nil {
            pendingAttachEntryID = entryID
        }

        // If a warm slot holds the same entryID while PiP is active (or without a pending task), release it first (never move AVPlayerItem across players!).
        if pendingBuildTask == nil, let entryID {
            removeWarmSlot(for: entryID)
        }

        clearFrameReadyGrace()
        isActiveFrameReady = false
        let forwardBuffer = ShortsPrefetchPolicy.current().forwardBufferSeconds

        // Standard Path: Await any in-flight warm build (bounded at 0.35s) or build AVPlayerItem off-main-thread, then attach to activePlayer
        attachTask = Task { @MainActor [weak self] in
            defer {
                if let self, self.attachGeneration == gen {
                    self.pendingAttachEntryID = nil
                }
            }
            guard let self else { return }
            if let pendingBuildTask, let entryID {
                let finishedInTime: Bool = await withTaskGroup(of: Bool.self) { group in
                    group.addTask {
                        await pendingBuildTask.value
                        return true
                    }
                    group.addTask {
                        try? await Task.sleep(nanoseconds: 350_000_000)
                        return false
                    }
                    let first = await group.next() ?? false
                    group.cancelAll()
                    return first
                }
                guard !Task.isCancelled, self.attachGeneration == gen else { return }
                if finishedInTime,
                   !self.isPiPActive,
                   let readyIdx = self.warmSlots.firstIndex(where: {
                       $0.entryID == entryID
                           && $0.buildTask == nil
                           && $0.player.currentItem != nil
                           && $0.player.currentItem?.status != .failed
                   }) {
                    self.promoteWarmSlot(at: readyIdx, entryID: entryID, generation: gen, onReadyToPlay: onReadyToPlay)
                    return
                }
                pendingBuildTask.cancel()
                self.removeWarmSlot(for: entryID)
            }

            guard let built = await self.buildPlayerItem(
                url: url,
                upstreamURL: upstreamURL,
                cacheKey: cacheKey,
                mimeType: mimeType,
                headers: headers,
                forwardBufferSeconds: forwardBuffer,
                isPrewarm: false
            ) else {
                guard !Task.isCancelled, self.attachGeneration == gen else { return }
                self.onItemFailed?(entryID, "Không thể khởi tạo luồng video ngắn.")
                return
            }
            guard !Task.isCancelled, self.attachGeneration == gen else {
                built.loader?.cancelAll()
                return
            }

            if let entryID {
                self.removeWarmSlot(for: entryID)
            }

            let canDemoteOld = !self.isPiPActive
                && self.activeEntryID != nil
                && self.activeEntryID != entryID
                && self.activePlayer.currentItem != nil
                && self.activePlayer.currentItem?.status != .failed
                && ShortsPrefetchPolicy.current().standbySlots > 0

            self.clearFrameReadyGrace()
            self.isActiveFrameReady = false
            let initialBuffer = built.isWarmCached ? forwardBuffer : min(forwardBuffer, 2.0)

            if canDemoteOld {
                let oldActive = self.activePlayer
                let oldLoader = self.activeLoader
                let oldEntryID = self.activeEntryID
                let oldURL = self.activeURL
                let oldIsHLS = self.activeLoadedIsHLS
                let oldTapLockedOut = self.activeAudioTapLockedOut

                oldActive.pause()
                oldActive.isMuted = true

                let fresh = Self.makeWarmPlayer(volume: self.currentVolume)
                fresh.isMuted = false
                self.activePlayer = fresh
                self.activeLoader = built.loader
                self.activeEntryID = entryID
                self.activeURL = url
                self.activeLoadedIsHLS = built.isHLS
                self.activeAudioTapLockedOut = built.audioTapLockedOut
                if built.audioTapLockedOut {
                    self.lockOutAudioTapPermanently(for: built.item)
                }
                built.item.preferredForwardBufferDuration = initialBuffer
                fresh.automaticallyWaitsToMinimizeStalling = true
                fresh.replaceCurrentItem(with: built.item)

                CATransaction.begin()
                CATransaction.setDisableActions(true)
                self.playerLayer.player = fresh
                CATransaction.commit()

                self.demotePlayerIntoWarmSlot(
                    player: oldActive,
                    entryID: oldEntryID,
                    url: oldURL,
                    loader: oldLoader,
                    isHLS: oldIsHLS,
                    audioTapLockedOut: oldTapLockedOut,
                    excludingEntryID: entryID
                )
                self.warmPreviewRevision &+= 1
                self.installTimeControlObserver(on: fresh)
            } else {
                self.activeLoader?.cancelAll()
                self.activeLoader = built.loader
                self.activeEntryID = entryID
                self.activeURL = url
                self.activeLoadedIsHLS = built.isHLS
                self.activeAudioTapLockedOut = built.audioTapLockedOut
                if built.audioTapLockedOut {
                    self.lockOutAudioTapPermanently(for: built.item)
                }
                built.item.preferredForwardBufferDuration = initialBuffer
                self.activePlayer.isMuted = false
                self.activePlayer.volume = self.currentVolume
                self.activePlayer.automaticallyWaitsToMinimizeStalling = true
                self.activePlayer.replaceCurrentItem(with: built.item)
            }

            self.installActiveItemStatusObserver(on: built.item, entryID: entryID)
            self.activePlayer.volume = self.effectivePlayerVolume()
            self.reattachAudioBoostIfNeeded()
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
        var isWarmCached: Bool = false
    }

    private func buildPlayerItem(
        url: URL,
        upstreamURL: URL?,
        cacheKey: String?,
        mimeType: String? = nil,
        headers: [String: String]? = nil,
        forwardBufferSeconds: TimeInterval? = nil,
        isPrewarm: Bool = false
    ) async -> BuiltShortItem? {
        if Self.isBlockedUnresolvedScheme(url) {
            return nil
        }
        let bufDur = forwardBufferSeconds ?? ShortsPrefetchPolicy.current().forwardBufferSeconds
        let coldBufDur = isPrewarm ? bufDur : min(bufDur, 2.0)
        let headerTarget = upstreamURL ?? MeineHLSResourceLoader.decodeOriginalURL(from: url) ?? url
        if AbyssHydraxStreamEngine.isAbyssScheme(url) {
            let abyssAsset = AbyssHydraxStreamEngine.makeAVURLAsset(for: url)
            let item = AVPlayerItem(asset: abyssAsset)
            item.preferredForwardBufferDuration = coldBufDur
            return BuiltShortItem(
                asset: abyssAsset,
                item: item,
                loader: nil,
                isHLS: false,
                audioTapLockedOut: true,
                waitsToMinimizeStalling: true,
                isWarmCached: false
            )
        }
        let isCustomHLS = MeineHLSResourceLoader.isCustomHLSScheme(url)
        let lowerMime = mimeType?.lowercased() ?? ""
        let isHLSByMime = lowerMime.contains("mpegurl") || lowerMime.contains("m3u8")
        let isHLS = isCustomHLS || isHLSByMime || HLSAdCleaner.isHLSURL(url) || HLSAdCleaner.isHLSURL(headerTarget)
        let baseTapLockout = isHLS || Self.shouldLockOutAudioTap(url: url, upstreamURL: headerTarget, mimeType: mimeType)
        let isLocalNet = CloudMediaTypeSniffer.isLocalNetworkHost(headerTarget)
        let lowerScheme = url.scheme?.lowercased() ?? ""
        let lowerHost = url.host?.lowercased() ?? ""
        let isLoopback = (lowerHost == "127.0.0.1" || lowerHost == "localhost")
        let isBlockedTarget = Self.isBlockedUnresolvedScheme(headerTarget) && !isCustomHLS
        if isBlockedTarget {
            return nil
        }
        let regHeaders = CloudHTTPAuthRegistry.shared.headers(for: headerTarget)
        let effectiveHeaders: [String: String] = {
            guard let headers, !headers.isEmpty else { return regHeaders }
            return regHeaders.merging(headers, uniquingKeysWith: { _, new in new })
        }()

        // Tier 1: Zero-socket in-process HLS resource loader with opt-in Shorts VOD disk replay caching
        if isHLS, !url.isFileURL, !isLocalNet {
            let hlsInputURL = (lowerScheme == "meine-hls-inline") ? url : headerTarget
            if let hlsAsset = MeineHLSResourceLoader.shared.makeAVURLAsset(
                for: hlsInputURL,
                headers: effectiveHeaders,
                cleanAds: true,
                assumeHLS: true,
                cacheSegmentsToDisk: true
            ) {
                let item = AVPlayerItem(asset: hlsAsset)
                item.preferredForwardBufferDuration = coldBufDur
                item.preferredPeakBitRate = 0
                return BuiltShortItem(
                    asset: hlsAsset,
                    item: item,
                    loader: nil,
                    isHLS: true,
                    audioTapLockedOut: true,
                    waitsToMinimizeStalling: true,
                    isWarmCached: false
                )
            }
        }

        let isCloudOrDrive = DrivePublicResolver.isGoogleDriveDownloadURL(headerTarget)
            || CloudMediaTypeSniffer.isCloudHost(headerTarget)

        // Tier 2: Non-HLS, non-cloud/Drive remote MP4 — route ALL (including cold card 0!) through
        // `ShortsCachingResourceLoader` so RAM/disk hits serve instantly and streamed bytes tee into `ShortsMP4DiskStore`.
        if !url.isFileURL,
           (lowerScheme == "http" || lowerScheme == "https"),
           !isLoopback,
           !isHLS,
           !baseTapLockout,
           !isLocalNet,
           !isCloudOrDrive,
           !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url),
           let cacheKey,
           let customURL = ShortsCachingResourceLoader.customSchemeURL(from: url) {
            var cached = await ShortsPreloader.loadCachedEntryAsync(key: cacheKey)
            if cached == nil, !Task.isCancelled {
                cached = await ShortsPreloader.joinInFlight(key: cacheKey, timeoutSeconds: isPrewarm ? 6.0 : 0.20)
            }
            let diskMeta: (totalLength: Int64, contentType: String)? = (cached == nil)
                ? await Task.detached(priority: .userInitiated) { ShortsMP4DiskStore.shared.metadata(forKey: cacheKey) }.value
                : nil
            let hasWarmBytes = (cached != nil && !(cached!.prefix.isEmpty))
            let asset = AVURLAsset(url: customURL)
            let loader = ShortsCachingResourceLoader(
                originalURL: url,
                cacheKey: cacheKey,
                cachedPrefix: cached?.prefix ?? Data(),
                totalLength: cached?.totalLength ?? diskMeta?.totalLength ?? 0,
                contentType: cached?.contentType ?? diskMeta?.contentType ?? mimeType,
                headers: effectiveHeaders.isEmpty ? nil : effectiveHeaders,
                isPrewarm: isPrewarm,
                callbackQueue: loaderQueue
            )
            asset.resourceLoader.setDelegate(loader, queue: loaderQueue)
            let item = AVPlayerItem(asset: asset)
            item.preferredForwardBufferDuration = hasWarmBytes ? bufDur : coldBufDur
            return BuiltShortItem(
                asset: asset,
                item: item,
                loader: loader,
                isHLS: false,
                audioTapLockedOut: false,
                waitsToMinimizeStalling: true,
                isWarmCached: hasWarmBytes
            )
        }

        // Tier 3: Relay progressive streams that carry Referer/Origin/Cookie/Auth or Cloud/Drive through LocalMediaHeaderProxy
        // so cross-origin 302 redirects NEVER drop headers and trigger HTTP 403!
        if !url.isFileURL,
           !isHLS,
           !isLocalNet,
           !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url) {
            if isCloudOrDrive || LocalMediaHeaderProxy.needsRelay(for: headerTarget, headers: effectiveHeaders, includeReferer: true) {
                if let headers, !headers.isEmpty, regHeaders.isEmpty {
                    CloudHTTPAuthRegistry.shared.register(
                        urlPrefix: headerTarget.absoluteString,
                        headers: headers
                    )
                }
                let relayed = await LocalMediaHeaderProxy.shared.relayedURL(
                    for: headerTarget,
                    useChunkBuffer: isCloudOrDrive
                )
                if relayed.host == "127.0.0.1" {
                    let asset = AVURLAsset(url: relayed)
                    let item = AVPlayerItem(asset: asset)
                    item.preferredForwardBufferDuration = coldBufDur
                    let lockTap = baseTapLockout || Self.shouldLockOutAudioTap(url: relayed, upstreamURL: headerTarget, assetURL: relayed, mimeType: mimeType)
                    return BuiltShortItem(
                        asset: asset,
                        item: item,
                        loader: nil,
                        isHLS: false,
                        audioTapLockedOut: lockTap,
                        waitsToMinimizeStalling: true,
                        isWarmCached: false
                    )
                }
            }
        }

        // Tier 4: Direct AVURLAsset (local file, Drive transcoded, LAN, or header-free progressive MP4)
        let assetOptions = CloudHTTPAuthRegistry.shared.avAssetOptions(for: headerTarget)
        let asset = AVURLAsset(url: url, options: assetOptions.isEmpty ? nil : assetOptions)
        let item = AVPlayerItem(asset: asset)
        item.preferredForwardBufferDuration = url.isFileURL ? bufDur : coldBufDur
        let lockTap = baseTapLockout || Self.shouldLockOutAudioTap(url: url, upstreamURL: headerTarget, assetURL: asset.url, mimeType: mimeType)
        return BuiltShortItem(
            asset: asset,
            item: item,
            loader: nil,
            isHLS: isHLS,
            audioTapLockedOut: lockTap,
            waitsToMinimizeStalling: true,
            isWarmCached: url.isFileURL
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

    private func effectivePlayerVolume() -> Float {
        let tapActive = activePlayer.currentItem?.audioMix != nil
        let attenuation: Float = (!tapActive && activePreampDB < -0.1)
            ? Float(pow(10.0, activePreampDB / 20.0))
            : 1.0
        return min(1.0, max(0.0, currentVolume * attenuation))
    }

    private func reattachAudioBoostIfNeeded() {
        let ampActive = activeVolumeBoost > 1.005 || abs(activePreampDB) > 0.1
        guard ampActive, !activeLoadedIsHLS, !activeAudioTapLockedOut else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let attached = await self.attachAudioDSPForLiveSTT()
            if attached {
                self.activePlayer.volume = self.effectivePlayerVolume()
            }
        }
    }

    func configureAudioBoost(volumeBoost: Double, preampDB: Double) {
        let clampedBoost = min(max(volumeBoost, 1.0), 3.0)
        let clampedPreamp = min(max(preampDB, -12.0), 12.0)
        activeVolumeBoost = clampedBoost
        activePreampDB = clampedPreamp
        audioDSP.update(mode: .standard, volumeBoost: clampedBoost, preampDB: clampedPreamp)
        activePlayer.volume = effectivePlayerVolume()
        reattachAudioBoostIfNeeded()
    }

    func setVolume(_ volume: Float) {
        let clamped = min(max(volume, 0.0), 1.0)
        currentVolume = clamped
        activePlayer.volume = effectivePlayerVolume()
        for slot in warmSlots {
            slot.player.volume = clamped
        }
    }

    // MARK: - Transport Controls & Now Playing

    func play() {
        if PiPCoordinator.shared.activeOwner != .shorts {
            PiPCoordinator.shared.claim(.shorts)
        }
        ensureAudioSessionActive(force: false)
        MediaRemoteCoordinator.shared.activate(.shorts)
        activePlayer.isMuted = false
        activePlayer.volume = currentVolume
        let item = activePlayer.currentItem
        let canPlayImmediately = activeItemIsPrerolledOrResume
            || (item?.status == .readyToPlay && item?.isPlaybackLikelyToKeepUp == true)
        activeItemIsPrerolledOrResume = false
        if canPlayImmediately {
            activePlayer.playImmediately(atRate: preferredRate)
        } else {
            activePlayer.automaticallyWaitsToMinimizeStalling = true
            activePlayer.play()
            if abs(preferredRate - 1.0) > 0.01 {
                activePlayer.rate = preferredRate
            }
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

    func seek(_ seconds: Double, force: Bool = false) {
        let safe = seconds.isFinite ? max(0, seconds) : 0
        if !force, activePlayer.currentItem != nil {
            let now = currentTime()
            if safe == 0, now <= 0.08 {
                updateNowPlayingInfo()
                return
            }
            if safe > 0, abs(now - safe) <= 0.25 {
                updateNowPlayingInfo()
                return
            }
        }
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

// MARK: - 400 MB Persistent Sparse-Range MP4 Disk Store (Keyed by Canonical Entry ID)

/// Thread-safe persistent sparse `.bin` + `.idx` JSON range store (`Library/Caches/MeineShortsMP4Cache/`, 400 MB LRU).
/// Keyed by canonical entry cache key (`shorts:<entry.id>`) so rotating signed MP4 URLs still replay from disk,
/// including both sequential head/body ranges and trailing `moov` atoms.
final class ShortsMP4DiskStore: @unchecked Sendable {
    static let shared = ShortsMP4DiskStore()
    static let maxDiskBytes: Int64 = 400 * 1024 * 1024
    static let maxPersistableLength: Int64 = 60_000_000
    static let maxNonRangePersistableLength: Int64 = 30_000_000

    struct ByteSpan: Codable, Equatable, Sendable {
        var start: Int64
        var end: Int64
    }

    private struct IndexRecord: Codable, Sendable {
        var totalLength: Int64
        var contentType: String
        var spans: [ByteSpan]
        var storedBytes: Int64
        var updatedAt: TimeInterval
    }

    private let ioQueue = DispatchQueue(label: "app.meine.shorts.mp4.disk", qos: .userInitiated)
    private let folderURL: URL
    private let capacityBytes: Int64
    private var indexCache: [String: IndexRecord] = [:]
    private var writesSincePrune: Int = 0

    init(folderURL: URL? = nil, maxDiskBytes: Int64 = ShortsMP4DiskStore.maxDiskBytes) {
        if let folderURL {
            self.folderURL = folderURL
        } else {
            let base = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
                ?? URL(fileURLWithPath: NSTemporaryDirectory())
            self.folderURL = base.appendingPathComponent("MeineShortsMP4Cache", isDirectory: true)
        }
        self.capacityBytes = max(1_048_576, maxDiskBytes)
        try? FileManager.default.createDirectory(at: self.folderURL, withIntermediateDirectories: true)
    }

    private static func stem(forKey key: String) -> String {
        let digest = SHA256.hash(data: Data(key.utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }

    private func binURL(forStem stem: String) -> URL {
        folderURL.appendingPathComponent("\(stem).bin")
    }

    private func idxURL(forStem stem: String) -> URL {
        folderURL.appendingPathComponent("\(stem).idx")
    }

    static func mergeSpans(_ spans: [ByteSpan]) -> [ByteSpan] {
        let valid = spans.filter { $0.end > $0.start }.sorted {
            if $0.start != $1.start { return $0.start < $1.start }
            return $0.end < $1.end
        }
        guard !valid.isEmpty else { return [] }
        var merged: [ByteSpan] = []
        merged.reserveCapacity(valid.count)
        for span in valid {
            if var last = merged.last, span.start <= last.end {
                if span.end > last.end {
                    last.end = span.end
                    merged[merged.count - 1] = last
                }
            } else {
                merged.append(span)
            }
        }
        return merged
    }

    private func loadIndexOnQueue(stem: String) -> IndexRecord? {
        if let cached = indexCache[stem] {
            return cached
        }
        let iURL = idxURL(forStem: stem)
        guard let data = try? Data(contentsOf: iURL),
              let rec = try? JSONDecoder().decode(IndexRecord.self, from: data),
              rec.totalLength > 0 else {
            return nil
        }
        if indexCache.count >= 128 {
            let keep = indexCache.sorted { $0.value.updatedAt > $1.value.updatedAt }.prefix(96)
            var pruned: [String: IndexRecord] = [:]
            for (k, v) in keep { pruned[k] = v }
            indexCache = pruned
        }
        indexCache[stem] = rec
        return rec
    }

    private func writeOnQueue(data: Data, at offset: Int64, forKey key: String, totalLength: Int64, contentType: String) {
        guard !data.isEmpty,
              offset >= 0,
              totalLength > 0,
              totalLength <= Self.maxPersistableLength,
              offset < totalLength else { return }

        let writeLen = min(Int64(data.count), totalLength - offset)
        guard writeLen > 0 else { return }
        let slice: Data = (writeLen == Int64(data.count)) ? data : data.prefix(Int(writeLen))
        let stem = Self.stem(forKey: key)
        let bURL = binURL(forStem: stem)
        let iURL = idxURL(forStem: stem)
        let fm = FileManager.default
        if !fm.fileExists(atPath: folderURL.path) {
            try? fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }

        let normalizedCT = contentType.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveCT = normalizedCT.isEmpty ? "video/mp4" : normalizedCT

        var record = loadIndexOnQueue(stem: stem)
        if let existing = record, existing.totalLength != totalLength {
            try? fm.removeItem(at: bURL)
            try? fm.removeItem(at: iURL)
            indexCache.removeValue(forKey: stem)
            record = nil
        }
        if !fm.fileExists(atPath: bURL.path) {
            fm.createFile(atPath: bURL.path, contents: nil, attributes: nil)
            record = nil
        }

        do {
            let fh = try FileHandle(forUpdating: bURL)
            defer { try? fh.close() }
            try fh.seek(toOffset: UInt64(offset))
            try fh.write(contentsOf: slice)
        } catch {
            return
        }

        var spans = record?.spans ?? []
        spans.append(ByteSpan(start: offset, end: offset + writeLen))
        let merged = Self.mergeSpans(spans)
        var totalStored: Int64 = 0
        for s in merged { totalStored += (s.end - s.start) }
        let updated = IndexRecord(
            totalLength: totalLength,
            contentType: effectiveCT,
            spans: merged,
            storedBytes: totalStored,
            updatedAt: Date().timeIntervalSince1970
        )
        indexCache[stem] = updated
        if let encoded = try? JSONEncoder().encode(updated) {
            try? encoded.write(to: iURL, options: .atomic)
        }

        writesSincePrune += 1
        if writesSincePrune >= 32 {
            writesSincePrune = 0
            pruneIfNeededOnQueue()
        }
    }

    func write(data: Data, at offset: Int64, forKey key: String, totalLength: Int64, contentType: String) {
        ioQueue.sync {
            writeOnQueue(data: data, at: offset, forKey: key, totalLength: totalLength, contentType: contentType)
        }
    }

    func writeAsync(data: Data, at offset: Int64, forKey key: String, totalLength: Int64, contentType: String) {
        guard !data.isEmpty,
              offset >= 0,
              totalLength > 0,
              totalLength <= Self.maxPersistableLength,
              offset < totalLength else { return }
        ioQueue.async { [weak self] in
            self?.writeOnQueue(data: data, at: offset, forKey: key, totalLength: totalLength, contentType: contentType)
        }
    }

    func readContiguous(from offset: Int64, maxLength: Int, forKey key: String) -> Data? {
        guard offset >= 0, maxLength > 0 else { return nil }
        return ioQueue.sync {
            let stem = Self.stem(forKey: key)
            guard var rec = loadIndexOnQueue(stem: stem) else { return nil }
            guard let span = rec.spans.first(where: { $0.start <= offset && offset < $0.end }) else {
                return nil
            }
            let avail = min(Int64(maxLength), span.end - offset)
            guard avail > 0 else { return nil }
            let bURL = binURL(forStem: stem)
            guard let fh = try? FileHandle(forReadingFrom: bURL) else {
                indexCache.removeValue(forKey: stem)
                return nil
            }
            defer { try? fh.close() }
            do {
                try fh.seek(toOffset: UInt64(offset))
                guard let chunk = try fh.read(upToCount: Int(avail)), !chunk.isEmpty else {
                    return nil
                }
                let nowEpoch = Date().timeIntervalSince1970
                if nowEpoch - rec.updatedAt > 60 {
                    rec.updatedAt = nowEpoch
                    indexCache[stem] = rec
                    if let encoded = try? JSONEncoder().encode(rec) {
                        try? encoded.write(to: idxURL(forStem: stem), options: .atomic)
                    }
                }
                return chunk
            } catch {
                return nil
            }
        }
    }

    func metadata(forKey key: String) -> (totalLength: Int64, contentType: String)? {
        ioQueue.sync {
            let stem = Self.stem(forKey: key)
            guard let rec = loadIndexOnQueue(stem: stem),
                  rec.totalLength > 0,
                  !rec.spans.isEmpty,
                  FileManager.default.fileExists(atPath: binURL(forStem: stem).path) else {
                return nil
            }
            return (totalLength: rec.totalLength, contentType: rec.contentType)
        }
    }

    func hasCompleteFile(forKey key: String) -> Bool {
        ioQueue.sync {
            let stem = Self.stem(forKey: key)
            guard let rec = loadIndexOnQueue(stem: stem),
                  rec.totalLength > 0,
                  rec.storedBytes >= rec.totalLength,
                  rec.spans.count == 1,
                  rec.spans[0].start == 0,
                  rec.spans[0].end >= rec.totalLength,
                  FileManager.default.fileExists(atPath: binURL(forStem: stem).path) else {
                return false
            }
            return true
        }
    }

    func remove(forKey key: String) {
        ioQueue.sync {
            let stem = Self.stem(forKey: key)
            indexCache.removeValue(forKey: stem)
            try? FileManager.default.removeItem(at: binURL(forStem: stem))
            try? FileManager.default.removeItem(at: idxURL(forStem: stem))
        }
    }

    func clear() {
        ioQueue.sync {
            indexCache.removeAll()
            writesSincePrune = 0
            try? FileManager.default.removeItem(at: folderURL)
            try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        }
    }

    private func pruneIfNeededOnQueue() {
        let fm = FileManager.default
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .totalFileAllocatedSizeKey, .isRegularFileKey]
        guard let urls = try? fm.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: keys) else { return }

        struct EntryRec {
            var stem: String
            var bin: URL?
            var idx: URL?
            var allocatedBytes: Int64 = 0
            var idxBytes: Int64 = 0
            var storedBytes: Int64 = 0
            var updatedAt: TimeInterval = 0
        }

        var map: [String: EntryRec] = [:]
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: Set(keys)), vals.isRegularFile == true else { continue }
            let ext = u.pathExtension
            let stem = u.deletingPathExtension().lastPathComponent
            var rec = map[stem] ?? EntryRec(stem: stem)
            if ext == "bin" {
                rec.bin = u
                rec.allocatedBytes = Int64(vals.totalFileAllocatedSize ?? vals.fileSize ?? 0)
                if let mod = vals.contentModificationDate {
                    rec.updatedAt = max(rec.updatedAt, mod.timeIntervalSince1970)
                }
            } else if ext == "idx" {
                rec.idx = u
                rec.idxBytes = Int64(vals.fileSize ?? 0)
                if let meta = indexCache[stem] ?? (try? Data(contentsOf: u)).flatMap({ try? JSONDecoder().decode(IndexRecord.self, from: $0) }) {
                    rec.storedBytes = meta.storedBytes
                    rec.updatedAt = max(rec.updatedAt, meta.updatedAt)
                } else if let mod = vals.contentModificationDate {
                    rec.updatedAt = max(rec.updatedAt, mod.timeIntervalSince1970)
                }
            }
            map[stem] = rec
        }

        var totalBytes: Int64 = 0
        var survivors: [(rec: EntryRec, accounted: Int64)] = []
        survivors.reserveCapacity(map.count)
        for rec in map.values {
            if rec.bin == nil || rec.idx == nil || rec.storedBytes <= 0 {
                if let b = rec.bin { try? fm.removeItem(at: b) }
                if let i = rec.idx { try? fm.removeItem(at: i) }
                indexCache.removeValue(forKey: rec.stem)
                continue
            }
            let accounted = max(rec.storedBytes, rec.allocatedBytes) + rec.idxBytes
            totalBytes += accounted
            survivors.append((rec, accounted))
        }

        guard totalBytes > capacityBytes else { return }
        let target = Int64(Double(capacityBytes) * 0.80)
        for item in survivors.sorted(by: { $0.rec.updatedAt < $1.rec.updatedAt }) {
            guard totalBytes > target else { break }
            if let b = item.rec.bin { try? fm.removeItem(at: b) }
            if let i = item.rec.idx { try? fm.removeItem(at: i) }
            indexCache.removeValue(forKey: item.rec.stem)
            totalBytes = max(0, totalBytes - item.accounted)
        }
    }
}

// MARK: - 2.5MB Head Prefix Preloader with RAM Cache & Persistent `ShortsMP4DiskStore` Backing

enum ShortsPreloader {
    /// Preserved for existing unit test compatibility; active prefetching requests `targetHeadBytes`.
    static let byteBudget = 2_000_000
    static let targetHeadBytes = 2_621_440
    static let maxDiskCacheBytes: Int64 = 75 * 1024 * 1024
    static let maxMemoryCacheBytes: Int = 24 * 1024 * 1024

    struct CachedEntry: Sendable {
        var prefix: Data
        var totalLength: Int64
        var contentType: String = "video/mp4"
    }

    private final class MemoryBox: NSObject {
        let data: Data
        let totalLength: Int64
        let contentType: String

        init(data: Data, totalLength: Int64, contentType: String) {
            self.data = data
            self.totalLength = totalLength
            self.contentType = contentType
        }
    }

    private final class CacheState: @unchecked Sendable {
        let lock = NSLock()
        let memory = NSCache<NSString, MemoryBox>()
        var inFlightTasks: [String: (token: UUID, task: Task<CachedEntry?, Never>)] = [:]

        init() {
            memory.totalCostLimit = ShortsPreloader.maxMemoryCacheBytes
            memory.countLimit = 48
            NotificationCenter.default.addObserver(
                forName: UIApplication.didReceiveMemoryWarningNotification,
                object: nil,
                queue: nil
            ) { [weak self] _ in
                self?.clearMemory()
            }
        }

        func clearMemory() {
            lock.withLock {
                memory.removeAllObjects()
            }
        }

        func loadMemory(key: String) -> CachedEntry? {
            lock.withLock {
                guard let box = memory.object(forKey: key as NSString),
                      box.totalLength > 0 else {
                    return nil
                }
                return CachedEntry(prefix: box.data, totalLength: box.totalLength, contentType: box.contentType)
            }
        }

        func storeMemory(_ entry: CachedEntry, for key: String) {
            guard !entry.prefix.isEmpty, entry.totalLength > 0, entry.prefix.count <= ShortsPreloader.maxMemoryCacheBytes else {
                return
            }
            lock.withLock {
                let box = MemoryBox(data: entry.prefix, totalLength: entry.totalLength, contentType: entry.contentType)
                memory.setObject(box, forKey: key as NSString, cost: entry.prefix.count)
            }
        }

        func removeInFlight(key: String, token: UUID) {
            lock.withLock {
                if inFlightTasks[key]?.token == token {
                    inFlightTasks.removeValue(forKey: key)
                }
            }
        }

        func cancelInFlight(key: String) -> Task<CachedEntry?, Never>? {
            lock.withLock {
                inFlightTasks.removeValue(forKey: key)?.task
            }
        }
    }

    private static let cacheState = CacheState()

    static func clearMemoryCache() {
        cacheState.clearMemory()
    }

    static func cancelPreload(forKey key: String) {
        cacheState.cancelInFlight(key: key)?.cancel()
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
        if safe.count > 120 {
            let digest = SHA256.hash(data: Data(key.utf8))
            let hex = digest.map { String(format: "%02x", $0) }.joined()
            return cacheFolderURL().appendingPathComponent("sha256_\(hex)")
        }
        return cacheFolderURL().appendingPathComponent(safe)
    }

    static func metaFileURL(for key: String) -> URL {
        cacheFileURL(for: key).appendingPathExtension("meta")
    }

    static func loadCachedEntry(key: String) -> CachedEntry? {
        if let hit = cacheState.loadMemory(key: key) {
            return hit
        }
        if let meta = ShortsMP4DiskStore.shared.metadata(forKey: key),
           let prefix = ShortsMP4DiskStore.shared.readContiguous(from: 0, maxLength: targetHeadBytes, forKey: key),
           !prefix.isEmpty {
            let entry = CachedEntry(prefix: prefix, totalLength: meta.totalLength, contentType: meta.contentType)
            cacheState.storeMemory(entry, for: key)
            return entry
        }
        var dataURL = cacheFileURL(for: key)
        var metaURL = metaFileURL(for: key)
        guard let prefix = try? Data(contentsOf: dataURL),
              let metaText = try? String(contentsOf: metaURL, encoding: .utf8),
              let total = Int64(metaText.trimmingCharacters(in: .whitespacesAndNewlines)),
              total > 0 else { return nil }
        var rv = URLResourceValues()
        rv.contentModificationDate = Date()
        try? dataURL.setResourceValues(rv)
        try? metaURL.setResourceValues(rv)
        let entry = CachedEntry(prefix: prefix, totalLength: total)
        cacheState.storeMemory(entry, for: key)
        return entry
    }

    /// Reads the cached prefix (RAM first, then disk off the main thread) to keep swipe transitions 120Hz silky.
    static func loadCachedEntryAsync(key: String) async -> CachedEntry? {
        if let hit = cacheState.loadMemory(key: key) {
            return hit
        }
        return await Task.detached(priority: .userInitiated) {
            loadCachedEntry(key: key)
        }.value
    }

    /// Joins an already-running head download for `key` (or returns a RAM hit immediately) without cancelling the shared task on timeout.
    static func joinInFlight(key: String, timeoutSeconds: Double? = nil) async -> CachedEntry? {
        if let hit = cacheState.loadMemory(key: key) {
            return hit
        }
        let existing: Task<CachedEntry?, Never>? = cacheState.lock.withLock {
            cacheState.inFlightTasks[key]?.task
        }
        guard let existing else { return nil }
        guard let timeoutSeconds, timeoutSeconds > 0 else {
            return await existing.value
        }
        let ns = UInt64(timeoutSeconds * 1_000_000_000)
        return await withTaskGroup(of: CachedEntry?.self) { group in
            group.addTask {
                await existing.value
            }
            group.addTask {
                try? await Task.sleep(nanoseconds: ns)
                return nil
            }
            let first = await group.next() ?? nil
            group.cancelAll()
            return first
        }
    }

    static func cancelPrefetch(exceptKeys: Set<String>) {
        let doomed: [Task<CachedEntry?, Never>] = cacheState.lock.withLock {
            var toCancel: [Task<CachedEntry?, Never>] = []
            for (k, entry) in cacheState.inFlightTasks where !exceptKeys.contains(k) {
                toCancel.append(entry.task)
                cacheState.inFlightTasks.removeValue(forKey: k)
            }
            return toCancel
        }
        for task in doomed {
            task.cancel()
        }
    }

    static func enforceDiskCacheCap(maxBytes: Int64 = maxDiskCacheBytes) {
        let fm = FileManager.default
        let folder = cacheFolderURL()
        let keys: [URLResourceKey] = [.contentModificationDateKey, .fileSizeKey, .isRegularFileKey]
        guard let urls = try? fm.contentsOfDirectory(at: folder, includingPropertiesForKeys: keys) else { return }

        struct PairRec {
            var dataURL: URL?
            var metaURL: URL?
            var size: Int64 = 0
            var modified: Date = .distantPast
        }

        var pairsByStem: [String: PairRec] = [:]
        var totalBytes: Int64 = 0
        for u in urls {
            guard let vals = try? u.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true else { continue }
            let sz = Int64(vals.fileSize ?? 0)
            let mod = vals.contentModificationDate ?? .distantPast
            totalBytes += sz
            let isMeta = u.pathExtension == "meta"
            let stem = isMeta ? u.deletingPathExtension().lastPathComponent : u.lastPathComponent
            var rec = pairsByStem[stem] ?? PairRec()
            if isMeta {
                rec.metaURL = u
            } else {
                rec.dataURL = u
            }
            rec.size += sz
            if mod > rec.modified {
                rec.modified = mod
            }
            pairsByStem[stem] = rec
        }
        guard totalBytes > maxBytes else { return }

        let target = Int64(Double(maxBytes) * 0.80)
        for rec in pairsByStem.values.sorted(by: { $0.modified < $1.modified }) {
            guard totalBytes > target else { break }
            if let dataURL = rec.dataURL {
                try? fm.removeItem(at: dataURL)
            }
            if let metaURL = rec.metaURL {
                try? fm.removeItem(at: metaURL)
            }
            totalBytes -= rec.size
        }
    }

    @discardableResult
    static func preload(
        url: URL,
        key: String,
        headers: [String: String]? = nil,
        maxBytes: Int = targetHeadBytes
    ) async -> CachedEntry? {
        let lowerScheme = url.scheme?.lowercased() ?? ""
        guard !url.isFileURL,
              (lowerScheme == "http" || lowerScheme == "https"),
              !ShortsPlayerPool.isBlockedUnresolvedScheme(url),
              !HLSAdCleaner.isHLSURL(url),
              !MeineHLSResourceLoader.isCustomHLSScheme(url),
              !AbyssHydraxStreamEngine.isAbyssScheme(url),
              !CloudMediaTypeSniffer.isLocalNetworkHost(url),
              !CloudMediaTypeSniffer.isDriveTranscodedVideoPlaybackURL(url) else { return nil }

        if let hit = cacheState.loadMemory(key: key) {
            return hit
        }

        let budget = max(1, maxBytes)
        let headerSnapshot = headers
        let task: Task<CachedEntry?, Never> = cacheState.lock.withLock {
            if let existing = cacheState.inFlightTasks[key] {
                return existing.task
            }
            let token = UUID()
            let created = Task<CachedEntry?, Never>(priority: .utility) {
                defer { cacheState.removeInFlight(key: key, token: token) }
                return await performPreload(url: url, key: key, headers: headerSnapshot, budget: budget)
            }
            cacheState.inFlightTasks[key] = (token, created)
            return created
        }
        return await task.value
    }

    private static func performPreload(
        url: URL,
        key: String,
        headers: [String: String]?,
        budget: Int
    ) async -> CachedEntry? {
        guard !Task.isCancelled else { return nil }
        if let existing = await loadCachedEntryAsync(key: key) {
            return existing
        }
        guard !Task.isCancelled else { return nil }

        var request = URLRequest(url: url)
        request.setValue("bytes=0-\(budget - 1)", forHTTPHeaderField: "Range")
        if let headers {
            for (k, v) in headers where !v.isEmpty {
                request.setValue(v, forHTTPHeaderField: k)
            }
        }
        CloudHTTPAuthRegistry.shared.apply(to: &request)
        MeineFastCDN.applyFastTransport(to: &request)
        request.timeoutInterval = 12

        typealias PrefixResult = (data: Data, totalLength: Int64, contentType: String)

        final class PrefixState: @unchecked Sendable {
            let lock = NSLock()
            var data = Data()
            var totalLength: Int64 = 0
            var contentType: String = "video/mp4"
            var statusCode: Int = 0
            var taskID: Int = 0
            var done = false
            var cancelled = false
            var continuation: CheckedContinuation<PrefixResult?, Never>?

            func finish(_ val: PrefixResult?) {
                let cont: CheckedContinuation<PrefixResult?, Never>? = lock.withLock {
                    if done { return nil }
                    done = true
                    let c = continuation
                    continuation = nil
                    return c
                }
                cont?.resume(returning: val)
            }
        }
        let state = PrefixState()
        state.data.reserveCapacity(min(budget, 524_288))

        let result: PrefixResult? = await withTaskCancellationHandler {
            await withCheckedContinuation { (cont: CheckedContinuation<PrefixResult?, Never>) in
                let alreadyCancelled: Bool = state.lock.withLock {
                    if state.cancelled || state.done {
                        state.done = true
                        return true
                    }
                    state.continuation = cont
                    return false
                }
                if alreadyCancelled {
                    cont.resume(returning: nil)
                    return
                }

                let tid = ShortsResourceLoaderSession.shared.start(
                    request: request,
                    onCreated: { id in
                        let cancelNow: Bool = state.lock.withLock {
                            state.taskID = id
                            return state.cancelled || state.done
                        }
                        if cancelNow {
                            ShortsResourceLoaderSession.shared.cancel(taskID: id)
                        }
                    },
                    onResponse: { http in
                        let rawCT = (http.value(forHTTPHeaderField: "Content-Type") ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
                        let ctype = rawCT.lowercased()
                        if ctype.contains("mpegurl") || ctype.contains("text/html") {
                            state.finish(nil)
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
                                  http.expectedContentLength <= Int64(budget) {
                            validTotalLength = http.expectedContentLength
                        }
                        guard let total = validTotalLength, total > 0 else {
                            state.finish(nil)
                            return false
                        }
                        let cleanCT = rawCT.split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
                        state.lock.withLock {
                            state.totalLength = total
                            state.statusCode = http.statusCode
                            state.contentType = cleanCT.isEmpty ? "video/mp4" : cleanCT
                        }
                        return true
                    },
                    onData: { id, chunk in
                        let reachedBudget: (Bool, Data, Int64, String) = state.lock.withLock {
                            guard !state.done else { return (false, Data(), 0, "video/mp4") }
                            let remaining = budget - state.data.count
                            if remaining > 0 {
                                if chunk.count <= remaining {
                                    state.data.append(chunk)
                                } else {
                                    state.data.append(chunk.prefix(remaining))
                                }
                            }
                            if state.data.count >= budget {
                                return (true, state.data, state.totalLength, state.contentType)
                            }
                            return (false, Data(), 0, "video/mp4")
                        }
                        if reachedBudget.0 {
                            ShortsResourceLoaderSession.shared.cancel(taskID: id)
                            state.finish((data: reachedBudget.1, totalLength: reachedBudget.2, contentType: reachedBudget.3))
                        }
                    },
                    onComplete: { _, err in
                        let snap: (Data, Int64, Int, String) = state.lock.withLock {
                            (state.data, state.totalLength, state.statusCode, state.contentType)
                        }
                        if err == nil, !snap.0.isEmpty, snap.1 > 0,
                           (snap.2 != 200 || Int64(snap.0.count) == snap.1) {
                            state.finish((data: snap.0, totalLength: snap.1, contentType: snap.3))
                        } else {
                            state.finish(nil)
                        }
                    }
                )
                let cancelAfterStart: Bool = state.lock.withLock {
                    if state.taskID == 0 { state.taskID = tid }
                    return state.cancelled || state.done
                }
                if cancelAfterStart && tid != 0 {
                    ShortsResourceLoaderSession.shared.cancel(taskID: tid)
                }
            }
        } onCancel: {
            let tid: Int = state.lock.withLock {
                state.cancelled = true
                return state.taskID
            }
            if tid != 0 {
                ShortsResourceLoaderSession.shared.cancel(taskID: tid)
            }
            state.finish(nil)
        }

        guard let result, !result.data.isEmpty, result.totalLength > 0 else { return nil }
        let entry = CachedEntry(prefix: result.data, totalLength: result.totalLength, contentType: result.contentType)
        cacheState.storeMemory(entry, for: key)
        if result.totalLength <= ShortsMP4DiskStore.maxPersistableLength {
            ShortsMP4DiskStore.shared.writeAsync(
                data: result.data,
                at: 0,
                forKey: key,
                totalLength: result.totalLength,
                contentType: result.contentType
            )
        }
        return entry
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
            if lower == "authorization",
               let dest = forwarded.url,
               MeineHLSResourceLoader.isPreSignedStorageURL(dest) {
                continue
            }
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

/// Serves cached MP4 ranges instantly from RAM / `ShortsMP4DiskStore` (including trailing `moov` atoms),
/// handles cold cache misses (e.g. card 0) and non-Range `200 OK` servers, and asynchronously tees
/// every received upstream chunk into `ShortsMP4DiskStore` via the shared `ShortsResourceLoaderSession`.
final class ShortsCachingResourceLoader: NSObject, AVAssetResourceLoaderDelegate, @unchecked Sendable {
    private static let diskReadSliceBytes = 524_288

    private final class ActiveRequest {
        let loadingRequest: AVAssetResourceLoadingRequest
        let reqID: ObjectIdentifier
        let startOffset: Int64
        let requestedLimitBytes: Int64?
        let isProbeOnly: Bool
        let hasDataRequest: Bool
        var nextTeeOffset: Int64
        var responseTotalLength: Int64 = 0
        var responseContentType: String = "video/mp4"
        var shouldTeeToDisk: Bool = false
        var bytesForwardedFromUpstream: Int64 = 0
        var completedEarly: Bool = false
        var httpError: Error? = nil

        init(
            loadingRequest: AVAssetResourceLoadingRequest,
            startOffset: Int64,
            requestedLimitBytes: Int64?,
            isProbeOnly: Bool,
            hasDataRequest: Bool
        ) {
            self.loadingRequest = loadingRequest
            self.reqID = ObjectIdentifier(loadingRequest)
            self.startOffset = startOffset
            self.requestedLimitBytes = requestedLimitBytes
            self.isProbeOnly = isProbeOnly
            self.hasDataRequest = hasDataRequest
            self.nextTeeOffset = startOffset
        }
    }

    let originalURL: URL
    private let cacheKey: String?
    private let cachedPrefix: Data
    private let headers: [String: String]?
    private let isPrewarm: Bool
    private let callbackQueue: DispatchQueue
    private let lock = NSLock()
    private var knownTotalLength: Int64
    private var knownContentType: String?
    private var supportsByteRanges: Bool = true
    private var isCancelled: Bool = false
    private var activeTasks: [Int: ActiveRequest] = [:]
    private var cancelledRequestIDs: Set<ObjectIdentifier> = []

    init(
        originalURL: URL,
        cacheKey: String? = nil,
        cachedPrefix: Data = Data(),
        totalLength: Int64 = 0,
        contentType: String? = nil,
        headers: [String: String]? = nil,
        isPrewarm: Bool = false,
        callbackQueue: DispatchQueue = DispatchQueue(label: "app.meine.shorts.loader")
    ) {
        self.originalURL = originalURL
        self.cacheKey = cacheKey
        self.cachedPrefix = cachedPrefix
        self.knownTotalLength = max(0, totalLength)
        self.knownContentType = contentType
        self.headers = headers
        self.isPrewarm = isPrewarm
        self.callbackQueue = callbackQueue
        super.init()
    }

    func cancelAll() {
        lock.lock()
        isCancelled = true
        let pairs = Array(activeTasks)
        activeTasks.removeAll()
        cancelledRequestIDs.removeAll()
        lock.unlock()
        for (taskID, active) in pairs {
            ShortsResourceLoaderSession.shared.cancel(taskID: taskID)
            let req = active.loadingRequest
            callbackQueue.async {
                if !req.isFinished && !req.isCancelled {
                    req.finishLoading()
                }
            }
        }
    }

    static func customSchemeURL(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              var comps = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return nil }
        comps.scheme = (scheme == "http") ? "meine-short-http" : "meine-short"
        return comps.url
    }

    static func decodeOriginalURL(from url: URL) -> URL? {
        guard let scheme = url.scheme?.lowercased() else { return nil }
        let target: String
        switch scheme {
        case "meine-short": target = "https"
        case "meine-short-http": target = "http"
        default: return nil
        }
        var comps = URLComponents(url: url, resolvingAgainstBaseURL: false)
        comps?.scheme = target
        return comps?.url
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

    private static func cleanMIMEType(_ raw: String?) -> String {
        let first = (raw ?? "").split(separator: ";").first.map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
        return first.isEmpty ? "video/mp4" : first
    }

    private func resolvedUTI(for serverContentType: String?) -> String {
        CloudMediaTypeSniffer.infer(
            serverContentType: serverContentType,
            filenameHint: nil,
            badgeHint: nil,
            upstreamURL: originalURL
        )?.uti ?? "public.mpeg-4"
    }

    private func isStopped(reqID: ObjectIdentifier) -> Bool {
        lock.withLock { isCancelled || cancelledRequestIDs.contains(reqID) }
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        shouldWaitForLoadingOfRequestedResource loadingRequest: AVAssetResourceLoadingRequest
    ) -> Bool {
        let reqID = ObjectIdentifier(loadingRequest)
        if isStopped(reqID: reqID) {
            return false
        }

        var (total, ct, supportsRange): (Int64, String?, Bool) = lock.withLock {
            (knownTotalLength, knownContentType, supportsByteRanges)
        }
        if total <= 0, let key = cacheKey, let meta = ShortsMP4DiskStore.shared.metadata(forKey: key) {
            lock.withLock {
                if knownTotalLength <= 0 {
                    knownTotalLength = meta.totalLength
                }
                if knownContentType == nil {
                    knownContentType = meta.contentType
                }
                total = knownTotalLength
                ct = knownContentType
                supportsRange = supportsByteRanges
            }
        }

        if total > 0 {
            if let infoReq = loadingRequest.contentInformationRequest {
                infoReq.isByteRangeAccessSupported = supportsRange
                infoReq.contentType = resolvedUTI(for: ct)
                infoReq.contentLength = total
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
                totalLength: total
            )
            guard requestedEnd64 > start64 else {
                loadingRequest.finishLoading()
                return true
            }
            if !supportsRange {
                let isCompleteCached = Int64(cachedPrefix.count) >= total
                    || (cacheKey.map { ShortsMP4DiskStore.shared.hasCompleteFile(forKey: $0) } ?? false)
                if isCompleteCached {
                    serveCachedThenUpstream(
                        loadingRequest: loadingRequest,
                        cursor: start64,
                        endExclusive: requestedEnd64,
                        sendRangeHeader: false
                    )
                    return true
                }
                if start64 == 0 {
                    let isProbe = !dataReq.requestsAllDataToEndOfResource && dataReq.requestedLength <= 4
                    startUpstreamFetch(
                        loadingRequest: loadingRequest,
                        startOffset: 0,
                        endExclusive: dataReq.requestsAllDataToEndOfResource ? total : requestedEnd64,
                        sendRangeHeader: false,
                        isProbeOnly: isProbe
                    )
                    return true
                }
                loadingRequest.finishLoading(with: URLError(.cannotLoadFromNetwork))
                return true
            }
            serveCachedThenUpstream(
                loadingRequest: loadingRequest,
                cursor: start64,
                endExclusive: requestedEnd64,
                sendRangeHeader: true
            )
            return true
        }

        // Cold cache miss (total length unknown, e.g. card 0): probe/fetch upstream and populate info + tee bytes to disk.
        let dataReq = loadingRequest.dataRequest
        let start64 = max(Int64(0), dataReq?.requestedOffset ?? 0)
        let isProbe = (dataReq == nil) || (!dataReq!.requestsAllDataToEndOfResource && dataReq!.requestedLength <= 4)
        let endExcl: Int64?
        if let dataReq, !dataReq.requestsAllDataToEndOfResource, dataReq.requestedLength > 0 {
            let (sum, overflow) = start64.addingReportingOverflow(Int64(dataReq.requestedLength))
            endExcl = overflow ? nil : sum
        } else if dataReq == nil {
            endExcl = 2
        } else {
            endExcl = nil
        }
        startUpstreamFetch(
            loadingRequest: loadingRequest,
            startOffset: start64,
            endExclusive: endExcl,
            sendRangeHeader: supportsRange,
            isProbeOnly: isProbe
        )
        return true
    }

    private func serveCachedThenUpstream(
        loadingRequest: AVAssetResourceLoadingRequest,
        cursor: Int64,
        endExclusive: Int64,
        sendRangeHeader: Bool
    ) {
        let reqID = ObjectIdentifier(loadingRequest)
        guard !isStopped(reqID: reqID), !loadingRequest.isCancelled, !loadingRequest.isFinished else { return }
        guard cursor < endExclusive else {
            loadingRequest.finishLoading()
            return
        }
        let maxSlice = min(Self.diskReadSliceBytes, Int(min(Int64(Int.max), endExclusive - cursor)))
        let slice: Data?
        let prefixCount64 = Int64(cachedPrefix.count)
        if cursor < prefixCount64 {
            let avail = min(maxSlice, Int(prefixCount64 - cursor))
            slice = cachedPrefix.subdata(in: Int(cursor)..<(Int(cursor) + avail))
        } else if let key = cacheKey {
            slice = ShortsMP4DiskStore.shared.readContiguous(from: cursor, maxLength: maxSlice, forKey: key)
        } else {
            slice = nil
        }

        if let slice, !slice.isEmpty {
            loadingRequest.dataRequest?.respond(with: slice)
            let nextCursor = cursor + Int64(slice.count)
            if nextCursor >= endExclusive {
                loadingRequest.finishLoading()
                return
            }
            callbackQueue.async { [weak self] in
                self?.serveCachedThenUpstream(
                    loadingRequest: loadingRequest,
                    cursor: nextCursor,
                    endExclusive: endExclusive,
                    sendRangeHeader: sendRangeHeader
                )
            }
            return
        }

        if !sendRangeHeader && cursor > 0 {
            loadingRequest.finishLoading(with: URLError(.cannotLoadFromNetwork))
            return
        }
        startUpstreamFetch(
            loadingRequest: loadingRequest,
            startOffset: cursor,
            endExclusive: endExclusive,
            sendRangeHeader: sendRangeHeader,
            isProbeOnly: false
        )
    }

    private func startUpstreamFetch(
        loadingRequest: AVAssetResourceLoadingRequest,
        startOffset: Int64,
        endExclusive: Int64?,
        sendRangeHeader: Bool,
        isProbeOnly: Bool
    ) {
        let reqID = ObjectIdentifier(loadingRequest)
        guard !isStopped(reqID: reqID), !loadingRequest.isCancelled, !loadingRequest.isFinished else { return }
        if !isPrewarm && startOffset == 0, let key = cacheKey {
            ShortsPreloader.cancelPreload(forKey: key)
        }

        let hasDataReq = (loadingRequest.dataRequest != nil)
        let requestedLimit: Int64? = {
            guard hasDataReq, let endExclusive, endExclusive > startOffset else { return nil }
            return endExclusive - startOffset
        }()
        let active = ActiveRequest(
            loadingRequest: loadingRequest,
            startOffset: startOffset,
            requestedLimitBytes: requestedLimit,
            isProbeOnly: isProbeOnly,
            hasDataRequest: hasDataReq
        )

        var req = URLRequest(url: originalURL)
        if let headers {
            for (k, v) in headers where !v.isEmpty {
                req.setValue(v, forHTTPHeaderField: k)
            }
        }
        CloudHTTPAuthRegistry.shared.apply(to: &req)
        MeineFastCDN.applyFastTransport(to: &req)
        req.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        if sendRangeHeader {
            if let endExclusive, endExclusive > startOffset {
                req.setValue("bytes=\(startOffset)-\(endExclusive - 1)", forHTTPHeaderField: "Range")
            } else {
                req.setValue("bytes=\(startOffset)-", forHTTPHeaderField: "Range")
            }
        }

        let diskKey = cacheKey
        ShortsResourceLoaderSession.shared.start(
            request: req,
            onCreated: { [weak self] taskID in
                guard let self else {
                    ShortsResourceLoaderSession.shared.cancel(taskID: taskID)
                    return
                }
                let cancelNow: Bool = self.lock.withLock {
                    if self.isCancelled || self.cancelledRequestIDs.contains(reqID) {
                        return true
                    }
                    self.activeTasks[taskID] = active
                    return false
                }
                if cancelNow {
                    ShortsResourceLoaderSession.shared.cancel(taskID: taskID)
                }
            },
            onResponse: { [weak self] http in
                guard let self else { return false }
                let status = http.statusCode
                guard status == 200 || status == 206 else {
                    let code: URLError.Code = (status == 401 || status == 403) ? .userAuthenticationRequired : .badServerResponse
                    self.lock.withLock { active.httpError = URLError(code) }
                    return false
                }
                let rawCT = http.value(forHTTPHeaderField: "Content-Type")
                let lowCT = (rawCT ?? "").lowercased()
                if lowCT.contains("text/html") || lowCT.contains("mpegurl") {
                    self.lock.withLock { active.httpError = URLError(.cannotDecodeContentData) }
                    return false
                }
                if status == 200 && active.startOffset > 0 {
                    self.lock.withLock {
                        self.supportsByteRanges = false
                        active.httpError = URLError(.cannotLoadFromNetwork)
                    }
                    return false
                }
                let cleanCT = Self.cleanMIMEType(rawCT)
                let respTotal: Int64
                let respSupportsRange: Bool
                let shouldTee: Bool
                if status == 206 {
                    if let cr = http.value(forHTTPHeaderField: "Content-Range"),
                       let slash = cr.split(separator: "/").last,
                       let parsed = Int64(slash.trimmingCharacters(in: .whitespaces)),
                       parsed > 0 {
                        respTotal = parsed
                    } else {
                        respTotal = self.lock.withLock { self.knownTotalLength }
                    }
                    respSupportsRange = true
                    shouldTee = (diskKey != nil && respTotal > 0 && respTotal <= ShortsMP4DiskStore.maxPersistableLength)
                } else {
                    let exp = http.expectedContentLength
                    respTotal = exp > 0 ? exp : 0
                    let acceptRangesBytes = (http.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased().contains("bytes") == true)
                    respSupportsRange = !sendRangeHeader && acceptRangesBytes
                    shouldTee = (diskKey != nil && !active.isProbeOnly && respTotal > 0 && respTotal <= ShortsMP4DiskStore.maxNonRangePersistableLength)
                }
                let uti = self.resolvedUTI(for: cleanCT)
                let pureProbe = !active.hasDataRequest
                self.lock.withLock {
                    if respTotal > 0 { self.knownTotalLength = respTotal }
                    self.knownContentType = cleanCT
                    if !respSupportsRange { self.supportsByteRanges = false }
                    active.responseTotalLength = respTotal
                    active.responseContentType = cleanCT
                    active.shouldTeeToDisk = shouldTee
                    if pureProbe { active.completedEarly = true }
                }
                self.callbackQueue.async {
                    guard !loadingRequest.isCancelled && !loadingRequest.isFinished else { return }
                    if let infoReq = loadingRequest.contentInformationRequest {
                        infoReq.isByteRangeAccessSupported = respSupportsRange
                        infoReq.contentType = uti
                        if respTotal > 0 {
                            infoReq.contentLength = respTotal
                        }
                    }
                    if pureProbe {
                        loadingRequest.finishLoading()
                    }
                }
                return !pureProbe
            },
            onData: { [weak self] taskID, data in
                guard let self, !data.isEmpty else { return }
                let step: (chunk: Data, teeOffset: Int64, teeTotal: Int64, teeCT: String, shouldTee: Bool, hitLimit: Bool)? = self.lock.withLock {
                    guard !self.isCancelled,
                          let current = self.activeTasks[taskID],
                          !current.completedEarly else { return nil }
                    let slice: Data
                    let hitLimit: Bool
                    if let limit = current.requestedLimitBytes {
                        let remaining = max(Int64(0), limit - current.bytesForwardedFromUpstream)
                        guard remaining > 0 else { return nil }
                        let take = min(Int64(data.count), remaining)
                        slice = (take == Int64(data.count)) ? data : data.prefix(Int(take))
                        current.bytesForwardedFromUpstream += Int64(slice.count)
                        hitLimit = current.bytesForwardedFromUpstream >= limit
                        if hitLimit {
                            current.completedEarly = true
                            self.activeTasks.removeValue(forKey: taskID)
                        }
                    } else {
                        slice = data
                        current.bytesForwardedFromUpstream += Int64(slice.count)
                        hitLimit = false
                    }
                    let offset = current.nextTeeOffset
                    current.nextTeeOffset += Int64(slice.count)
                    return (slice, offset, current.responseTotalLength, current.responseContentType, current.shouldTeeToDisk, hitLimit)
                }
                guard let step, !step.chunk.isEmpty else { return }
                if step.shouldTee, let key = diskKey, step.teeTotal > 0 {
                    ShortsMP4DiskStore.shared.writeAsync(
                        data: step.chunk,
                        at: step.teeOffset,
                        forKey: key,
                        totalLength: step.teeTotal,
                        contentType: step.teeCT
                    )
                }
                if step.hitLimit {
                    ShortsResourceLoaderSession.shared.cancel(taskID: taskID)
                }
                self.callbackQueue.async {
                    guard !loadingRequest.isFinished && !loadingRequest.isCancelled else { return }
                    loadingRequest.dataRequest?.respond(with: step.chunk)
                    if step.hitLimit {
                        loadingRequest.finishLoading()
                    }
                }
            },
            onComplete: { [weak self] taskID, error in
                guard let self else { return }
                let outcome: (completedEarly: Bool, finalError: Error?)? = self.lock.withLock {
                    self.cancelledRequestIDs.remove(reqID)
                    guard let finished = self.activeTasks.removeValue(forKey: taskID) else { return nil }
                    return (finished.completedEarly, finished.httpError ?? error)
                }
                guard let outcome, !outcome.completedEarly else { return }
                self.callbackQueue.async {
                    guard !loadingRequest.isFinished && !loadingRequest.isCancelled else { return }
                    if let err = outcome.finalError {
                        loadingRequest.finishLoading(with: err)
                    } else {
                        loadingRequest.finishLoading()
                    }
                }
            }
        )
    }

    func resourceLoader(
        _ resourceLoader: AVAssetResourceLoader,
        didCancel loadingRequest: AVAssetResourceLoadingRequest
    ) {
        let reqID = ObjectIdentifier(loadingRequest)
        lock.lock()
        cancelledRequestIDs.insert(reqID)
        if cancelledRequestIDs.count > 64 {
            cancelledRequestIDs.removeAll(keepingCapacity: true)
            cancelledRequestIDs.insert(reqID)
        }
        let matchID = activeTasks.first(where: { $0.value.reqID == reqID })?.key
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

final class WarmShortPreviewView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    private var readyObs: NSKeyValueObservation?

    override init(frame: CGRect) {
        super.init(frame: frame)
        configure()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configure()
    }

    private func configure() {
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        clipsToBounds = true
        playerLayer.backgroundColor = UIColor.clear.cgColor
        playerLayer.videoGravity = .resizeAspectFill
        playerLayer.opacity = 0
    }

    func setPlayer(_ player: AVPlayer?, videoGravity: AVLayerVideoGravity) {
        if playerLayer.videoGravity != videoGravity {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            playerLayer.videoGravity = videoGravity
            CATransaction.commit()
        }
        if playerLayer.player === player {
            if player == nil {
                setLayerOpacity(0)
            }
            return
        }
        readyObs?.invalidate()
        readyObs = nil
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.opacity = 0
        playerLayer.player = player
        if player != nil && playerLayer.isReadyForDisplay {
            playerLayer.opacity = 1
        }
        CATransaction.commit()
        guard player != nil else { return }
        readyObs = playerLayer.observe(\.isReadyForDisplay, options: [.new, .initial]) { [weak self] _, change in
            let ready = change.newValue ?? false
            Task { @MainActor [weak self] in
                guard let self, self.playerLayer.player === player else { return }
                self.setLayerOpacity((ready && self.playerLayer.isReadyForDisplay) ? 1 : 0)
            }
        }
    }

    private func setLayerOpacity(_ value: Float) {
        guard playerLayer.opacity != value else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.opacity = value
        CATransaction.commit()
    }
}

struct WarmShortPreviewSurface: UIViewRepresentable {
    var player: AVPlayer?
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    func makeUIView(context: Context) -> WarmShortPreviewView {
        let view = WarmShortPreviewView(frame: .zero)
        view.setPlayer(player, videoGravity: videoGravity)
        return view
    }

    func updateUIView(_ uiView: WarmShortPreviewView, context: Context) {
        uiView.setPlayer(player, videoGravity: videoGravity)
    }

    static func dismantleUIView(_ uiView: WarmShortPreviewView, coordinator: ()) {
        uiView.setPlayer(nil, videoGravity: .resizeAspectFill)
    }
}

final class ShortsPlayerCanvas: UIView {
    weak var pool: ShortsPlayerPool?
    var videoGravity: AVLayerVideoGravity = .resizeAspectFill

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        clipsToBounds = true
        backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        isOpaque = false
        clipsToBounds = true
        backgroundColor = .clear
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
