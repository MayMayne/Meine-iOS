import AVFoundation
import AVKit
import Foundation
import Observation
import SwiftUI
import UIKit
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

enum MiniPlayerCorner: String, CaseIterable, Sendable {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing
}

private final class CinemaPiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate {
    weak var manager: CinemaSessionManager?

    init(manager: CinemaSessionManager) {
        self.manager = manager
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            manager?.isPiPActive = true
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            manager?.isPiPActive = false
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        MainActor.assumeIsolated {
            manager?.isPiPActive = false
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            manager?.handlePiPRestoreUI()
            completionHandler(true)
        }
    }
}

@MainActor
@Observable
final class CinemaSessionManager {
    let host = CinemaPlaybackHost()
    let clock = CinemaPlaybackClock()

    let playerLayer: AVPlayerLayer = {
        let layer = AVPlayerLayer()
        layer.videoGravity = .resizeAspect
        layer.backgroundColor = UIColor.black.cgColor
        return layer
    }()

    let vlcDrawableView: UIView = {
        let view = UIView()
        view.clipsToBounds = true
        view.backgroundColor = .black
        return view
    }()

    var activeSourceID: SourceID? = nil
    var activeItem: CatalogItem? = nil
    var isFullscreenPresented: Bool = false
    var isMiniPlayerActive: Bool = false
    var isPiPActive: Bool = false
    var isPiPPossible: Bool = false
    var aspectMode: CinemaAspectMode = .fit
    var videoSize: CGSize = CGSize(width: 16, height: 9)
    var miniCorner: MiniPlayerCorner = .bottomTrailing
    /// Fast-start transcoded Google Drive progressive streams (`*.c.drive.google.com/videoplayback`) cached per item so MiniPlayer & quality menu persist seamlessly.
    var driveFastPlaybackByItemID: [String: DrivePlaybackResult] = [:]
    /// Per-item user Drive quality override: `nil` = Smart Auto, `-1` = Raw Original file, `> 0` = explicit Drive `itag` (37/22/59/18/999).
    var selectedDriveQualityTagByItemID: [String: Int] = [:]
    /// Series-scoped Drive quality preference (e.g. if user picks Raw MKV once on Episode 1 for softsubs, Episodes 2-24 inherit `-1` automatically!).
    var selectedDriveQualityTagBySeriesKey: [String: Int] = [:]
    /// Tracks series keys that already received the one-time Drive Fast Stream MKV softsub hint.
    @ObservationIgnored var shownDriveMKVHintSeriesKeys: Set<String> = []
    @ObservationIgnored private var vlcWasPlayingBeforeBackground: Bool = false

    @ObservationIgnored var pendingSeekTarget: Double? = nil
    @ObservationIgnored var pendingSeekDeadline: Date? = nil

    @ObservationIgnored private var prewarmedNextItemID: String? = nil
    @ObservationIgnored private var prewarmTask: Task<Void, Never>? = nil
    @ObservationIgnored private var pipController: AVPictureInPictureController? = nil
    @ObservationIgnored private var pipDelegateProxy: CinemaPiPDelegateProxy? = nil
    @ObservationIgnored private var pipPossibleObs: NSKeyValueObservation? = nil
    @ObservationIgnored private var pipActiveObs: NSKeyValueObservation? = nil
    @ObservationIgnored private nonisolated(unsafe) var audioPolicyObserver: NSObjectProtocol? = nil

    init() {
        playerLayer.player = host.player
        host.bind(layer: playerLayer, createPiP: false)
        audioPolicyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let token = note.userInfo?["policy"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                if (token == "music" || token == "ttsSolo") && self.isMiniPlayerActive && !self.isFullscreenPresented {
                    self.dismissCompletely()
                }
            }
        }
    }

    deinit {
        if let obs = audioPolicyObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    func beginOrResumeSession(sourceID: SourceID, item: CatalogItem) -> Bool {
        let sameItem = (activeItem?.id == item.id && activeSourceID == sourceID)
        let isHealthyActive: Bool = {
            if host.usingVLC {
                return !host.vlcErrorOccurred && host.hasVLCMediaLoaded
            }
            if let cur = host.player.currentItem {
                return cur.status != .failed && cur.error == nil
            }
            return false
        }()
        let alreadyActive = sameItem && isHealthyActive
        if !alreadyActive {
            // Never leak a prior episode's seek lock into a newly opened episode!
            pendingSeekTarget = nil
            pendingSeekDeadline = nil
        }
        activeSourceID = sourceID
        activeItem = item
        isMiniPlayerActive = false
        configurePiPIfNeeded()
        return alreadyActive
    }

    func presentFullscreen(sourceID: SourceID, item: CatalogItem) {
        activeSourceID = sourceID
        activeItem = item
        isMiniPlayerActive = false
        isFullscreenPresented = true
        configurePiPIfNeeded()
    }

    func minimizeToMiniPlayer() {
        guard activeItem != nil else { return }
        configurePiPIfNeeded()
        isFullscreenPresented = false
        isMiniPlayerActive = true
    }

    func expandFromMiniPlayer() {
        guard activeItem != nil else { return }
        isMiniPlayerActive = false
        isFullscreenPresented = true
    }

    func dismissCompletely() {
        prewarmTask?.cancel()
        prewarmTask = nil
        prewarmedNextItemID = nil
        pendingSeekTarget = nil
        pendingSeekDeadline = nil
        pipController?.stopPictureInPicture()
        host.stopAll()
        PlaybackBandwidthGate.setActive(false)
        isPiPActive = false
        isMiniPlayerActive = false
        isFullscreenPresented = false
        activeItem = nil
        activeSourceID = nil
    }

    func handlePiPRestoreUI() {
        if activeItem != nil {
            isMiniPlayerActive = false
            isFullscreenPresented = true
        }
    }

    func configurePiPIfNeeded() {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        try? session.setActive(true)

        if playerLayer.player !== host.player {
            playerLayer.player = host.player
        }

        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }
        if pipController == nil {
            guard let pip = AVPictureInPictureController(playerLayer: playerLayer) else { return }
            pip.canStartPictureInPictureAutomaticallyFromInline = true
            let proxy = CinemaPiPDelegateProxy(manager: self)
            pip.delegate = proxy
            pipDelegateProxy = proxy
            pipController = pip
            isPiPPossible = pip.isPictureInPicturePossible
            isPiPActive = pip.isPictureInPictureActive

            pipPossibleObs = pip.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] _, change in
                let possible = change.newValue ?? false
                Task { @MainActor [weak self] in
                    self?.isPiPPossible = possible
                }
            }
            pipActiveObs = pip.observe(\.isPictureInPictureActive, options: [.new]) { [weak self] _, change in
                let active = change.newValue ?? false
                Task { @MainActor [weak self] in
                    self?.isPiPActive = active
                }
            }
        }
    }

    @discardableResult
    func togglePiP() -> Bool {
        guard !host.usingVLC else { return false }
        configurePiPIfNeeded()
        guard let pip = pipController else { return false }
        if pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
            return false
        } else if pip.isPictureInPicturePossible {
            pip.startPictureInPicture()
            return true
        }
        return false
    }

    func handleScenePhase(_ phase: ScenePhase) {
        if phase == .active, activeItem != nil, !host.usingVLC {
            // If iOS suspended LocalMediaHeaderProxy's NWListener while paused in background,
            // transparently rebind AVPlayerItem to the fresh loopback port at the current timestamp (<30ms from NVMe cache)!
            if let asset = host.player.currentItem?.asset as? AVURLAsset,
               let loadedURL = Optional(asset.url),
               (loadedURL.host == "127.0.0.1" || loadedURL.host == "localhost"),
               loadedURL.path.hasPrefix("/relay"),
               let oldPort = loadedURL.port,
               oldPort != Int(LocalMediaHeaderProxy.shared.currentListeningPort()),
               let upstream = LocalMediaHeaderProxy.decodeUpstreamURL(from: loadedURL) {
                let resumeSec = host.currentSeconds()
                let wasPlaying = host.isPlaying
                let titleHint = activeItem?.title
                let badgeHint = activeItem?.badge
                let isDrive = host.isLoadedURLDriveStream
                Task { @MainActor [weak self] in
                    guard let self, !self.host.usingVLC, self.activeItem != nil else { return }
                    let rebound = await LocalMediaHeaderProxy.shared.relayedURL(
                        for: upstream,
                        filenameHint: titleHint,
                        badgeHint: badgeHint,
                        useChunkBuffer: true
                    )
                    let effective: URL
                    if rebound.host == "127.0.0.1" {
                        effective = rebound
                    } else {
                        effective = CloudStreamResourceLoader.resourceLoaderURL(
                            for: upstream,
                            filenameHint: titleHint,
                            badgeHint: badgeHint
                        )
                    }
                    self.host.load(
                        url: effective,
                        preferVLC: false,
                        isLive: false,
                        badge: badgeHint,
                        isDriveStream: isDrive
                    )
                    if resumeSec > 0.5 {
                        self.pendingSeekTarget = resumeSec
                        self.pendingSeekDeadline = Date().addingTimeInterval(3.5)
                        self.host.seek(to: resumeSec, tolerance: CMTime(seconds: 1.0, preferredTimescale: 600))
                    }
                    if wasPlaying { self.host.play() }
                }
            }
        }
        #if canImport(VLCKitSPM)
        guard host.usingVLC else { return }
        if phase == .background {
            vlcWasPlayingBeforeBackground = host.isPlaying
            // Detach VLC drawable cleanly (resets `vlcDrawableAttached = false`) before iOS suspends GPU queues
            host.detachVLCDrawable()
            if host.isPlaying && !isPiPActive {
                host.pause()
            }
        } else if phase == .active, activeItem != nil {
            host.attachVLCDrawable(vlcDrawableView)
            // If iOS suspended LocalMediaHeaderProxy's NWListener while in background, rebind VLC's 127.0.0.1 relay cleanly
            if let vlcURL = host.vlcPlayer.media?.url,
               (vlcURL.host == "127.0.0.1" || vlcURL.host == "localhost"),
               vlcURL.path.hasPrefix("/relay"),
               let oldPort = vlcURL.port,
               oldPort != Int(LocalMediaHeaderProxy.shared.currentListeningPort()),
               let upstream = LocalMediaHeaderProxy.decodeUpstreamURL(from: vlcURL) {
                let expectedItemID = activeItem?.id
                let wasLive = host.isLoadedURLLive
                let resumeSec = max(host.currentSeconds(), clock.seconds)
                let shouldResumePlay = vlcWasPlayingBeforeBackground
                let titleHint = activeItem?.title
                let badgeHint = activeItem?.badge
                let isDrive = host.isLoadedURLDriveStream
                let useCB = vlcURL.query?.contains("cb=1") ?? false
                Task { @MainActor [weak self] in
                    guard let self, self.host.usingVLC, self.activeItem?.id == expectedItemID else { return }
                    let rebound = await LocalMediaHeaderProxy.shared.relayedURL(
                        for: upstream,
                        filenameHint: titleHint,
                        badgeHint: badgeHint,
                        useChunkBuffer: useCB
                    )
                    guard self.host.usingVLC, self.activeItem?.id == expectedItemID else { return }
                    self.host.load(
                        url: rebound,
                        preferVLC: true,
                        isLive: wasLive,
                        badge: badgeHint,
                        isDriveStream: isDrive,
                        startTime: (!wasLive && resumeSec > 0.5) ? resumeSec : nil
                    )
                    self.host.attachVLCDrawable(self.vlcDrawableView)
                    if shouldResumePlay {
                        self.host.play()
                    }
                }
            }
        }
        #endif
    }

    func prewarmNextEpisodeIfNeeded(
        currentSeconds: Double,
        duration: Double,
        nextItem: CatalogItem?,
        sourceID: SourceID,
        outroStart: Double? = nil,
        currentBufferedAhead: Double = 15.0
    ) {
        let isDriveNext: Bool = {
            guard let nextItem, let raw = nextItem.streamURL, let u = MediaLocator.url(for: raw) else { return false }
            return DrivePublicResolver.isGoogleDriveDownloadURL(u) || CloudMediaTypeSniffer.isGoogleHTTPSHost(u)
        }()
        let reachedThreshold: Bool = {
            if duration > 30 && currentSeconds / duration >= (isDriveNext ? 0.92 : 0.80) { return true }
            if let outroStart, outroStart > 20, currentSeconds >= outroStart - (isDriveNext ? 10.0 : 15.0) { return true }
            return false
        }()
        guard reachedThreshold,
              currentBufferedAhead >= 12.0,
              let nextItem,
              prewarmedNextItemID != nextItem.id,
              !ProcessInfo.processInfo.isLowPowerModeEnabled,
              let raw = nextItem.streamURL,
              let url = MediaLocator.url(for: raw),
              !url.isFileURL else {
            return
        }
        prewarmedNextItemID = nextItem.id
        prewarmTask?.cancel()
        let srcKey = sourceID.rawValue
        let titleHint = nextItem.title
        let badgeHint = nextItem.badge
        prewarmTask = Task(priority: .utility) {
            var candidate = url
            if CloudDriveResolver.isDeferredCloudURL(candidate) {
                let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: srcKey)
                guard !Task.isCancelled, deferred.errorMessage == nil else { return }
                candidate = deferred.url
            }
            guard !Task.isCancelled else { return }
            if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) || CloudMediaTypeSniffer.isGoogleHTTPSHost(candidate) {
                await CloudMediaChunkBuffer.shared.prewarm(
                    url: candidate,
                    filenameHint: titleHint,
                    badgeHint: badgeHint
                )
            } else if CloudMediaTypeSniffer.isCloudHost(candidate) {
                await CloudMediaChunkBuffer.shared.prewarmHead(
                    url: candidate,
                    targetBytes: 1_572_864,
                    filenameHint: titleHint,
                    badgeHint: badgeHint,
                    profile: .video
                )
            }
        }
    }
}

// MARK: - Persistent Layer Reparenting Surface (Zero Frame Tear Fullscreen <-> MiniPlayer <-> PiP)

final class PersistentVideoHostUIView: UIView {
    weak var session: CinemaSessionManager?
    var useVLC: Bool = false
    var aspectMode: CinemaAspectMode = .fit
    var videoSize: CGSize = CGSize(width: 16, height: 9)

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

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let session else { return }
        if !useVLC {
            let layer = session.playerLayer
            guard layer.superlayer === self.layer else { return }
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            switch aspectMode {
            case .fit:
                layer.videoGravity = .resizeAspect
                layer.frame = bounds
            case .smartCrop:
                layer.videoGravity = .resizeAspectFill
                let vidW = max(videoSize.width, 1)
                let vidH = max(videoSize.height, 1)
                let viewW = max(bounds.width, 1)
                let viewH = max(bounds.height, 1)
                let vidRatio = vidW / vidH
                let viewRatio = viewW / viewH
                if abs(vidRatio - viewRatio) < 0.05 {
                    layer.frame = bounds
                } else {
                    let scale = min(max(viewW / vidW, viewH / vidH), min(viewW / vidW, viewH / vidH) * 1.18)
                    let targetW = vidW * scale
                    let targetH = vidH * scale
                    layer.frame = CGRect(
                        x: (viewW - targetW) * 0.5,
                        y: (viewH - targetH) * 0.5,
                        width: targetW,
                        height: targetH
                    )
                }
            case .fill:
                layer.videoGravity = .resizeAspectFill
                layer.frame = bounds
            }
            CATransaction.commit()
        } else {
            let drawable = session.vlcDrawableView
            if drawable.superview === self {
                drawable.frame = bounds
            }
        }
    }
}

struct PersistentVideoSurfaceView: UIViewRepresentable {
    var session: CinemaSessionManager
    var useVLC: Bool
    var aspectMode: CinemaAspectMode
    var videoSize: CGSize

    func makeUIView(context: Context) -> PersistentVideoHostUIView {
        let view = PersistentVideoHostUIView()
        view.session = session
        view.useVLC = useVLC
        view.aspectMode = aspectMode
        view.videoSize = videoSize
        attachSurface(to: view)
        return view
    }

    func updateUIView(_ uiView: PersistentVideoHostUIView, context: Context) {
        let vlcDrawableDetached: Bool = {
            #if canImport(VLCKitSPM)
            return useVLC && ((session.vlcDrawableView.superview !== uiView) || ((session.host.vlcPlayer.drawable as? UIView) !== session.vlcDrawableView))
            #else
            return false
            #endif
        }()
        let surfaceChanged = (uiView.session !== session)
            || (uiView.useVLC != useVLC)
            || (uiView.aspectMode != aspectMode)
            || (abs(uiView.videoSize.width - videoSize.width) > 0.5)
            || (abs(uiView.videoSize.height - videoSize.height) > 0.5)
            || (!useVLC && session.playerLayer.superlayer !== uiView.layer)
            || vlcDrawableDetached
        guard surfaceChanged else { return }
        uiView.session = session
        uiView.useVLC = useVLC
        uiView.aspectMode = aspectMode
        uiView.videoSize = videoSize
        attachSurface(to: uiView)
        uiView.setNeedsLayout()
    }

    private func attachSurface(to view: PersistentVideoHostUIView) {
        if !useVLC {
            if session.playerLayer.player !== session.host.player {
                session.playerLayer.player = session.host.player
            }
            if session.playerLayer.superlayer !== view.layer {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                session.playerLayer.removeFromSuperlayer()
                view.layer.addSublayer(session.playerLayer)
                session.playerLayer.frame = view.bounds
                CATransaction.commit()
            }
            if session.vlcDrawableView.superview === view {
                session.vlcDrawableView.removeFromSuperview()
            }
        } else {
            #if canImport(VLCKitSPM)
            if session.playerLayer.superlayer === view.layer {
                CATransaction.begin()
                CATransaction.setDisableActions(true)
                session.playerLayer.removeFromSuperlayer()
                CATransaction.commit()
            }
            let drawable = session.vlcDrawableView
            if drawable.superview !== view {
                drawable.removeFromSuperview()
                drawable.frame = view.bounds
                drawable.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                view.addSubview(drawable)
            }
            session.host.attachVLCDrawable(drawable)
            let targetFit: VLCMediaPlayer.VideoFitMode
            switch aspectMode {
            case .fit: targetFit = .smaller
            case .smartCrop: targetFit = .width
            case .fill: targetFit = .larger
            }
            if session.host.vlcPlayer.videoFitMode != targetFit {
                session.host.vlcPlayer.videoFitMode = targetFit
            }
            #endif
        }
    }
}

// MARK: - Draggable Corner-Snapping Video Mini-Player Overlay

struct VideoMiniPlayerOverlay: View {
    @Environment(AppModel.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @GestureState private var dragOffset: CGSize = .zero

    private let miniWidth: CGFloat = 196
    private let miniHeight: CGFloat = 112

    var body: some View {
        let session = app.cinemaSession
        if session.isMiniPlayerActive && !session.isFullscreenPresented && !app.isInMediaPlayer,
           let item = session.activeItem {
            GeometryReader { geo in
                let insets = MeineSafeArea.resolved(geo.safeAreaInsets, size: geo.size)
                let basePoint = anchorCenter(for: session.miniCorner, in: geo.size, insets: insets)
                let clampedX = min(max(basePoint.x + dragOffset.width, insets.leading + miniWidth * 0.5 + 12), geo.size.width - insets.trailing - miniWidth * 0.5 - 12)
                let clampedY = min(max(basePoint.y + dragOffset.height, insets.top + miniHeight * 0.5 + 12), geo.size.height - insets.bottom - miniHeight * 0.5 - 78)

                ZStack(alignment: .topTrailing) {
                    PersistentVideoSurfaceView(
                        session: session,
                        useVLC: session.host.usingVLC,
                        aspectMode: .smartCrop,
                        videoSize: session.videoSize
                    )
                    .frame(width: miniWidth, height: miniHeight)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .onTapGesture {
                        HapticTap.light()
                        session.expandFromMiniPlayer()
                    }

                    // Minimal Optical Glass Play/Pause & Close Controls
                    MeineGlassContainer(spacing: 6) {
                        HStack(spacing: 6) {
                            Button {
                                HapticTap.light()
                                session.host.togglePlayPause()
                            } label: {
                                Image(systemName: session.host.isPlaying ? "pause.fill" : "play.fill")
                                    .font(.caption.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .meinePlayerGlassCircle(tone: .orb, interactive: true)
                                    .frame(minWidth: 36, minHeight: 36)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(session.host.isPlaying ? "Tạm dừng" : "Phát tiếp")

                            Button {
                                HapticTap.light()
                                session.dismissCompletely()
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.white)
                                    .frame(width: 28, height: 28)
                                    .meinePlayerGlassCircle(tone: .orb, interactive: true)
                                    .frame(minWidth: 36, minHeight: 36)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Đóng trình phát thu nhỏ")
                        }
                    }
                    .padding(6)

                    // Subtle Bottom Title Bar
                    VStack {
                        Spacer()
                        HStack {
                            Text(item.title)
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.white)
                                .lineLimit(1)
                            Spacer()
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            LinearGradient(
                                colors: [.clear, .black.opacity(0.76)],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .allowsHitTesting(false)
                    }
                    .frame(width: miniWidth, height: miniHeight)
                }
                .overlay(
                    MeineLiquidGlassRimOverlay(cornerRadius: 16, isDark: true, intensity: 1.0, pressGlow: 0.0)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                )
                .shadow(color: .black.opacity(0.45), radius: 14, y: 6)
                .position(x: clampedX, y: clampedY)
                .gesture(
                    DragGesture(minimumDistance: 6)
                        .updating($dragOffset) { value, state, _ in
                            state = value.translation
                        }
                        .onEnded { value in
                            let endX = basePoint.x + value.predictedEndTranslation.width
                            let endY = basePoint.y + value.predictedEndTranslation.height
                            let left = endX < geo.size.width * 0.5
                            let top = endY < geo.size.height * 0.45
                            let targetCorner: MiniPlayerCorner
                            switch (top, left) {
                            case (true, true): targetCorner = .topLeading
                            case (true, false): targetCorner = .topTrailing
                            case (false, true): targetCorner = .bottomLeading
                            case (false, false): targetCorner = .bottomTrailing
                            }
                            withAnimation(reduceMotion ? MeineMotion.reducedFade : MeineMotion.drawerSpring) {
                                session.miniCorner = targetCorner
                            }
                            HapticTap.light()
                        }
                )
            }
            .ignoresSafeArea(.keyboard)
        }
    }

    private func anchorCenter(for corner: MiniPlayerCorner, in size: CGSize, insets: EdgeInsets) -> CGPoint {
        let hMargin: CGFloat = 14
        let topOffset = insets.top + 12 + miniHeight * 0.5
        let bottomOffset = size.height - insets.bottom - 86 - miniHeight * 0.5
        let leftX = insets.leading + hMargin + miniWidth * 0.5
        let rightX = size.width - insets.trailing - hMargin - miniWidth * 0.5
        switch corner {
        case .topLeading: return CGPoint(x: leftX, y: topOffset)
        case .topTrailing: return CGPoint(x: rightX, y: topOffset)
        case .bottomLeading: return CGPoint(x: leftX, y: bottomOffset)
        case .bottomTrailing: return CGPoint(x: rightX, y: bottomOffset)
        }
    }
}
