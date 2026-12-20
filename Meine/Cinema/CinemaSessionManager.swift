import AVFoundation
import AVKit
import Foundation
import MediaPlayer
import Observation
import SwiftUI
import UIKit
#if canImport(VLCKitSPM)
import VLCKitSPM
#endif

// MARK: - Single-Owner System PiP Coordinator (Cinema / Shorts / Music)

enum PiPOwner: String, Sendable, Hashable {
    case none
    case cinema
    case shorts
}

@MainActor
final class PiPCoordinator {
    static let shared = PiPCoordinator()
    private(set) var activeOwner: PiPOwner = .none
    private var yieldHandlers: [PiPOwner: @MainActor () -> Void] = [:]

    private init() {}

    func register(owner: PiPOwner, onYield: @escaping @MainActor () -> Void) {
        yieldHandlers[owner] = onYield
    }

    /// Claims exclusive System PiP & inline-auto-PiP ownership, synchronously yielding all other owners.
    func claim(_ owner: PiPOwner) {
        for (other, yieldFn) in yieldHandlers where other != owner {
            yieldFn()
        }
        activeOwner = owner
    }

    func release(_ owner: PiPOwner) {
        if activeOwner == owner {
            activeOwner = .none
        }
    }
}

// MARK: - Unified Media Remote Command Coordinator (Prevents AirPods / Control Center from Hijacking Video PiP)

enum MediaRemoteOwner: String, Sendable, Hashable {
    case none
    case music
    case cinema
    case shorts
}

@MainActor
final class MediaRemoteCoordinator {
    struct Handlers {
        var onPlay: @MainActor () -> Void
        var onPause: @MainActor () -> Void
        var onToggle: @MainActor () -> Void
        var onNext: (@MainActor () -> Void)?
        var onPrevious: (@MainActor () -> Void)?
        var onSeek: (@MainActor (Double) -> Void)?
        var onSkipBackward: (@MainActor (Double) -> Void)? = nil
        var onSkipForward: (@MainActor (Double) -> Void)? = nil
        var preferSkipIntervals: (@MainActor () -> Bool)? = nil
    }

    static let shared = MediaRemoteCoordinator()
    private(set) var activeOwner: MediaRemoteOwner = .none
    private var registered: [MediaRemoteOwner: Handlers] = [:]
    private var installed = false

    private init() {}

    func register(owner: MediaRemoteOwner, handlers: Handlers) {
        registered[owner] = handlers
        installCenterTargetsIfNeeded()
        if activeOwner == owner {
            syncEnabledState()
        }
    }

    func activate(_ owner: MediaRemoteOwner) {
        activeOwner = owner
        installCenterTargetsIfNeeded()
        syncEnabledState()
    }

    func deactivate(_ owner: MediaRemoteOwner, fallback: MediaRemoteOwner = .none) {
        guard activeOwner == owner else { return }
        activeOwner = (fallback != .none && registered[fallback] != nil) ? fallback : .none
        syncEnabledState()
    }

    func refreshCommands() {
        syncEnabledState()
    }

    private func currentHandlers() -> Handlers? {
        if activeOwner != .none, let h = registered[activeOwner] {
            return h
        }
        return registered[.music]
    }

    private func syncEnabledState() {
        let center = MPRemoteCommandCenter.shared()
        let h = currentHandlers()
        let useSkips = (h?.preferSkipIntervals?() == true)
        center.playCommand.isEnabled = (h != nil)
        center.pauseCommand.isEnabled = (h != nil)
        center.togglePlayPauseCommand.isEnabled = (h != nil)
        center.changePlaybackPositionCommand.isEnabled = (h?.onSeek != nil)
        if useSkips {
            center.skipBackwardCommand.preferredIntervals = [15]
            center.skipForwardCommand.preferredIntervals = [30]
            center.skipBackwardCommand.isEnabled = (h?.onSkipBackward != nil)
            center.skipForwardCommand.isEnabled = (h?.onSkipForward != nil)
            center.nextTrackCommand.isEnabled = (h?.onNext != nil)
            center.previousTrackCommand.isEnabled = (h?.onPrevious != nil)
        } else {
            center.skipBackwardCommand.isEnabled = false
            center.skipForwardCommand.isEnabled = false
            center.nextTrackCommand.isEnabled = (h?.onNext != nil)
            center.previousTrackCommand.isEnabled = (h?.onPrevious != nil)
        }
    }

    private func installCenterTargetsIfNeeded() {
        guard !installed else { return }
        installed = true
        let center = MPRemoteCommandCenter.shared()
        center.playCommand.removeTarget(nil)
        center.pauseCommand.removeTarget(nil)
        center.togglePlayPauseCommand.removeTarget(nil)
        center.nextTrackCommand.removeTarget(nil)
        center.previousTrackCommand.removeTarget(nil)
        center.changePlaybackPositionCommand.removeTarget(nil)
        center.skipBackwardCommand.removeTarget(nil)
        center.skipForwardCommand.removeTarget(nil)

        center.playCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onPlay()
            }
            return .success
        }
        center.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onPause()
            }
            return .success
        }
        center.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onToggle()
            }
            return .success
        }
        center.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onNext?()
            }
            return .success
        }
        center.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onPrevious?()
            }
            return .success
        }
        center.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            let target = posEvent.positionTime
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onSeek?(target)
            }
            return .success
        }
        center.skipBackwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 15.0
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onSkipBackward?(interval)
            }
            return .success
        }
        center.skipForwardCommand.addTarget { [weak self] event in
            let interval = (event as? MPSkipIntervalCommandEvent)?.interval ?? 30.0
            Task { @MainActor [weak self] in
                self?.currentHandlers()?.onSkipForward?(interval)
            }
            return .success
        }
    }
}

enum MiniPlayerCorner: String, CaseIterable, Sendable {
    case topLeading
    case topTrailing
    case bottomLeading
    case bottomTrailing
}

/// Dedicated `AVPlayerLayer`-backed `UIView` owned persistently by `CinemaSessionManager`
/// so AVKit's Picture-in-Picture session binds to a stable, hardware-composited player surface.
final class CinemaPlayerSurfaceView: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var playerLayer: AVPlayerLayer {
        layer as! AVPlayerLayer
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .black
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = UIColor.black.cgColor
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        backgroundColor = .black
        isUserInteractionEnabled = false
        playerLayer.videoGravity = .resizeAspect
        playerLayer.backgroundColor = UIColor.black.cgColor
    }
}

private final class CinemaPiPDelegateProxy: NSObject, AVPictureInPictureControllerDelegate {
    weak var manager: CinemaSessionManager?

    init(manager: CinemaSessionManager) {
        self.manager = manager
    }

    func pictureInPictureControllerWillStartPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            self.manager?.handlePiPWillStart()
        }
    }

    func pictureInPictureControllerDidStopPictureInPicture(_ pictureInPictureController: AVPictureInPictureController) {
        MainActor.assumeIsolated {
            self.manager?.handlePiPDidStop()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        failedToStartPictureInPictureWithError error: Error
    ) {
        MainActor.assumeIsolated {
            self.manager?.handlePiPFailedToStart()
        }
    }

    func pictureInPictureController(
        _ pictureInPictureController: AVPictureInPictureController,
        restoreUserInterfaceForPictureInPictureStopWithCompletionHandler completionHandler: @escaping (Bool) -> Void
    ) {
        MainActor.assumeIsolated {
            if let manager {
                manager.handlePiPRestoreUI(completion: completionHandler)
            } else {
                completionHandler(false)
            }
        }
    }
}

/// Lightweight overlay rendering external, dual, hardsub OCR, and Live AI subtitles cleanly inside System PiP.
/// Prefers attaching directly to iOS's hosted PiP `UIWindow` (`PGHostedWindow`) with an automatic `AVPlayerLayer` sublayer fallback.
@MainActor
private final class CinemaPiPCaptionWindowOverlay {
    private let containerView: UIView = {
        let v = UIView()
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        return v
    }()

    private let pillView: UIView = {
        let v = UIView()
        v.backgroundColor = UIColor.black.withAlphaComponent(0.74)
        v.layer.cornerRadius = 8
        v.layer.cornerCurve = .continuous
        v.layer.borderWidth = 0.5
        v.layer.borderColor = UIColor.white.withAlphaComponent(0.14).cgColor
        v.translatesAutoresizingMaskIntoConstraints = false
        v.isUserInteractionEnabled = false
        return v
    }()

    private let stackView: UIStackView = {
        let s = UIStackView()
        s.axis = .vertical
        s.alignment = .center
        s.spacing = 2
        s.translatesAutoresizingMaskIntoConstraints = false
        s.isUserInteractionEnabled = false
        return s
    }()

    private let primaryLabel: UILabel = {
        let l = UILabel()
        l.numberOfLines = 3
        l.textAlignment = .center
        l.textColor = .white
        l.font = .systemFont(ofSize: 13, weight: .semibold)
        l.lineBreakMode = .byTruncatingTail
        l.layer.shadowColor = UIColor.black.cgColor
        l.layer.shadowOpacity = 0.95
        l.layer.shadowRadius = 2.0
        l.layer.shadowOffset = CGSize(width: 0, height: 1)
        return l
    }()

    private let secondaryLabel: UILabel = {
        let l = UILabel()
        l.numberOfLines = 2
        l.textAlignment = .center
        l.textColor = UIColor(red: 0.99, green: 0.90, blue: 0.54, alpha: 0.95)
        l.font = .systemFont(ofSize: 11, weight: .medium)
        l.lineBreakMode = .byTruncatingTail
        l.layer.shadowColor = UIColor.black.cgColor
        l.layer.shadowOpacity = 0.95
        l.layer.shadowRadius = 2.0
        l.layer.shadowOffset = CGSize(width: 0, height: 1)
        return l
    }()

    private weak var attachedWindow: UIWindow?
    private weak var attachedFallbackLayer: CALayer?
    private var fallbackBackdropLayer: CALayer?
    private var fallbackTextLayer: CATextLayer?
    private var lastPrimary: String = ""
    private var lastSecondary: String? = nil
    private var lastHDR: Bool = false

    init() {
        stackView.addArrangedSubview(primaryLabel)
        stackView.addArrangedSubview(secondaryLabel)
        pillView.addSubview(stackView)
        containerView.addSubview(pillView)

        NSLayoutConstraint.activate([
            stackView.topAnchor.constraint(equalTo: pillView.topAnchor, constant: 4),
            stackView.bottomAnchor.constraint(equalTo: pillView.bottomAnchor, constant: -4),
            stackView.leadingAnchor.constraint(equalTo: pillView.leadingAnchor, constant: 8),
            stackView.trailingAnchor.constraint(equalTo: pillView.trailingAnchor, constant: -8),

            pillView.centerXAnchor.constraint(equalTo: containerView.centerXAnchor),
            pillView.leadingAnchor.constraint(greaterThanOrEqualTo: containerView.leadingAnchor, constant: 8),
            pillView.trailingAnchor.constraint(lessThanOrEqualTo: containerView.trailingAnchor, constant: -8),
            pillView.bottomAnchor.constraint(equalTo: containerView.safeAreaLayoutGuide.bottomAnchor, constant: -8)
        ])
        pillView.isHidden = true
    }

    private func findActivePiPWindow(excludingLayerWindow: UIWindow?) -> UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var fallbackCandidate: UIWindow? = nil
        for scene in scenes {
            for win in scene.windows where !win.isHidden && win.alpha > 0.01 {
                let winClass = NSStringFromClass(type(of: win))
                if winClass.contains("PGHostedWindow") || winClass.contains("PictureInPicture") || winClass.contains("PiP") {
                    return win
                }
                if let rootVC = win.rootViewController {
                    let vcClass = NSStringFromClass(type(of: rootVC))
                    if vcClass.contains("PGHosted") || vcClass.contains("AVPictureInPicture") || vcClass.contains("PGPictureInPicture") {
                        return win
                    }
                }
                if !win.isKeyWindow && win !== excludingLayerWindow && win.bounds.width > 60 && win.bounds.width < 520 && win.bounds.height > 40 && win.bounds.height < 420 {
                    fallbackCandidate = fallbackCandidate ?? win
                }
            }
        }
        return fallbackCandidate
    }

    func show(primary: String, secondary: String?, hdr: Bool, fallbackLayer: AVPlayerLayer) {
        let cleanPrimary = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSecondary = secondary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveSecondary = (cleanSecondary?.isEmpty == false && cleanSecondary != cleanPrimary) ? cleanSecondary : nil

        lastPrimary = cleanPrimary
        lastSecondary = effectiveSecondary
        lastHDR = hdr

        guard !cleanPrimary.isEmpty || effectiveSecondary != nil else {
            clear()
            return
        }

        if let pipWindow = findActivePiPWindow(excludingLayerWindow: fallbackLayer.delegate as? UIWindow ?? (fallbackLayer.delegate as? UIView)?.window) {
            removeFallbackLayers()
            if attachedWindow !== pipWindow || containerView.superview !== pipWindow {
                containerView.removeFromSuperview()
                containerView.frame = pipWindow.bounds
                pipWindow.addSubview(containerView)
                attachedWindow = pipWindow
            } else {
                containerView.frame = pipWindow.bounds
            }
            pipWindow.bringSubviewToFront(containerView)

            let dynamicSize = max(11.0, min(16.0, pipWindow.bounds.width * 0.052))
            primaryLabel.font = .systemFont(ofSize: dynamicSize, weight: hdr ? .bold : .semibold)
            secondaryLabel.font = .systemFont(ofSize: max(10.0, dynamicSize * 0.84), weight: .medium)
            primaryLabel.textColor = hdr ? UIColor(red: 1.0, green: 1.0, blue: 1.0, alpha: 1.0) : UIColor.white
            secondaryLabel.textColor = hdr
                ? UIColor(red: 1.0, green: 0.94, blue: 0.62, alpha: 1.0)
                : UIColor(red: 0.99, green: 0.90, blue: 0.54, alpha: 0.92)
            pillView.backgroundColor = UIColor.black.withAlphaComponent(hdr ? 0.82 : 0.72)
            pillView.layer.borderColor = UIColor.white.withAlphaComponent(hdr ? 0.28 : 0.14).cgColor

            if !cleanPrimary.isEmpty {
                primaryLabel.text = cleanPrimary
                primaryLabel.isHidden = false
            } else {
                primaryLabel.text = nil
                primaryLabel.isHidden = true
            }
            if let sec = effectiveSecondary {
                secondaryLabel.text = sec
                secondaryLabel.isHidden = false
            } else {
                secondaryLabel.text = nil
                secondaryLabel.isHidden = true
            }
            pillView.isHidden = false
        } else {
            // Fallback: render directly on AVPlayerLayer if PGHostedWindow has not appeared yet
            containerView.removeFromSuperview()
            attachedWindow = nil
            renderFallbackLayer(primary: cleanPrimary, secondary: effectiveSecondary, hdr: hdr, on: fallbackLayer)
        }
    }

    func reattachIfNeeded(fallbackLayer: AVPlayerLayer) {
        guard !lastPrimary.isEmpty || (lastSecondary?.isEmpty == false) else { return }
        show(primary: lastPrimary, secondary: lastSecondary, hdr: lastHDR, fallbackLayer: fallbackLayer)
    }

    func clear() {
        lastPrimary = ""
        lastSecondary = nil
        pillView.isHidden = true
        primaryLabel.text = nil
        secondaryLabel.text = nil
        fallbackBackdropLayer?.isHidden = true
    }

    func detach() {
        clear()
        containerView.removeFromSuperview()
        attachedWindow = nil
        removeFallbackLayers()
    }

    private func removeFallbackLayers() {
        fallbackBackdropLayer?.removeFromSuperlayer()
        fallbackBackdropLayer = nil
        fallbackTextLayer = nil
        attachedFallbackLayer = nil
    }

    private func renderFallbackLayer(primary: String, secondary: String?, hdr: Bool, on layer: AVPlayerLayer) {
        let combined: String
        if !primary.isEmpty, let sec = secondary, !sec.isEmpty {
            combined = "\(primary)\n\(sec)"
        } else if !primary.isEmpty {
            combined = primary
        } else if let sec = secondary {
            combined = sec
        } else {
            fallbackBackdropLayer?.isHidden = true
            return
        }

        let bounds = layer.bounds
        guard bounds.width > 20, bounds.height > 20 else { return }

        let backdrop: CALayer
        let textLayer: CATextLayer
        if let existingBackdrop = fallbackBackdropLayer,
           let existingText = fallbackTextLayer,
           attachedFallbackLayer === layer {
            backdrop = existingBackdrop
            textLayer = existingText
        } else {
            removeFallbackLayers()
            let bg = CALayer()
            bg.cornerRadius = 7
            bg.masksToBounds = false
            let tl = CATextLayer()
            let scale = (layer.delegate as? UIView)?.window?.windowScene?.screen.scale
                ?? UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first?.screen.scale
                ?? 2.0
            tl.contentsScale = scale
            tl.alignmentMode = .center
            tl.isWrapped = true
            tl.truncationMode = .end
            tl.shadowColor = UIColor.black.cgColor
            tl.shadowOpacity = 0.95
            tl.shadowRadius = 2
            tl.shadowOffset = CGSize(width: 0, height: 1)
            bg.addSublayer(tl)
            layer.addSublayer(bg)
            fallbackBackdropLayer = bg
            fallbackTextLayer = tl
            attachedFallbackLayer = layer
            backdrop = bg
            textLayer = tl
        }

        let fontSize = max(11.0, min(16.0, bounds.width * 0.048))
        let font = UIFont.systemFont(ofSize: fontSize, weight: hdr ? .bold : .semibold)
        let maxTextW = max(60, bounds.width - 28)
        let measured = (combined as NSString).boundingRect(
            with: CGSize(width: maxTextW, height: bounds.height * 0.42),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: font],
            context: nil
        )
        let boxW = min(bounds.width - 16, ceil(measured.width) + 16)
        let boxH = min(bounds.height * 0.45, ceil(measured.height) + 10)
        let boxX = (bounds.width - boxW) * 0.5
        let boxY = max(6, bounds.height - boxH - 10)

        CATransaction.begin()
        CATransaction.setDisableActions(true)
        backdrop.isHidden = false
        backdrop.backgroundColor = UIColor.black.withAlphaComponent(hdr ? 0.80 : 0.70).cgColor
        backdrop.borderWidth = hdr ? 0.7 : 0.4
        backdrop.borderColor = UIColor.white.withAlphaComponent(hdr ? 0.28 : 0.14).cgColor
        backdrop.frame = CGRect(x: boxX, y: boxY, width: boxW, height: boxH)
        textLayer.font = font
        textLayer.fontSize = fontSize
        textLayer.foregroundColor = UIColor.white.cgColor
        textLayer.string = combined
        textLayer.frame = CGRect(x: 8, y: 5, width: max(10, boxW - 16), height: max(10, boxH - 10))
        CATransaction.commit()
    }
}

@MainActor
@Observable
final class CinemaSessionManager {
    let host = CinemaPlaybackHost()
    let clock = CinemaPlaybackClock()

    /// Persistent `AVPlayerLayer`-backed UIView moved seamlessly between Fullscreen, MiniPlayer, and the PiP-only window dock.
    @ObservationIgnored let surfaceView = CinemaPlayerSurfaceView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))

    var playerLayer: AVPlayerLayer {
        surfaceView.playerLayer
    }

    /// Full-opacity (`alpha = 1.0`) PiP-only dock tucked behind `MetallicCanvasBackground` in the root UIWindow.
    /// Keeps `surfaceView` inside a live visible window ONLY when a host view leaves the window during active/pending PiP!
    @ObservationIgnored let pipAnchorView: UIView = {
        let v = UIView(frame: CGRect(x: 0, y: 0, width: 160, height: 90))
        v.backgroundColor = .clear
        v.isUserInteractionEnabled = false
        v.isHidden = false
        v.alpha = 1.0
        v.clipsToBounds = true
        return v
    }()

    let vlcDrawableView: UIView = {
        let view = UIView()
        view.clipsToBounds = true
        view.backgroundColor = .black
        return view
    }()

    var activeSourceID: SourceID? = nil
    var activeItem: CatalogItem? = nil
    var activeResolvedURL: URL? = nil
    var isFullscreenPresented: Bool = false
    var isMiniPlayerActive: Bool = false
    var isPiPActive: Bool = false
    var isPiPPossible: Bool = false
    var pendingPiPStart: Bool = false
    var usingWebPlayer: Bool = false
    var aspectMode: CinemaAspectMode = .fit
    var videoSize: CGSize = CGSize(width: 16, height: 9)
    var miniCorner: MiniPlayerCorner = .bottomTrailing
    var currentPiPCaptionPrimary: String = ""
    var currentPiPCaptionSecondary: String? = nil
    var isPiPHDRSubtitle: Bool = false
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
    /// Non-nil while a navigation-pushed `CinemaPlayerView` is live on screen so PiP restore never opens a duplicate `fullScreenCover`.
    @ObservationIgnored var activeNavigationPlayerToken: UUID? = nil

    /// Live caption resolver evaluated by `CinemaSessionManager`'s PiP loop so external/dual/AI captions keep updating even if `CinemaPlayerView` is dismissed during PiP.
    @ObservationIgnored var pipCaptionProvider: (@MainActor (Double) -> (primary: String, secondary: String?, hdr: Bool))? = nil
    @ObservationIgnored private let pipCaptionOverlay = CinemaPiPCaptionWindowOverlay()
    @ObservationIgnored private var pipCaptionLoopTask: Task<Void, Never>? = nil

    @ObservationIgnored private var prewarmedNextItemID: String? = nil
    @ObservationIgnored private var prewarmTask: Task<Void, Never>? = nil
    @ObservationIgnored private var pipController: AVPictureInPictureController? = nil
    @ObservationIgnored private var pipDelegateProxy: CinemaPiPDelegateProxy? = nil
    @ObservationIgnored private var pipPossibleObs: NSKeyValueObservation? = nil
    @ObservationIgnored private var pipActiveObs: NSKeyValueObservation? = nil
    @ObservationIgnored private var timeControlStatusObs: NSKeyValueObservation? = nil
    @ObservationIgnored private var currentItemObs: NSKeyValueObservation? = nil
    @ObservationIgnored private var pendingPiPStartDeadline: Date? = nil
    @ObservationIgnored private var pendingPiPRestoreCompletion: ((Bool) -> Void)? = nil
    @ObservationIgnored private nonisolated(unsafe) var audioPolicyObserver: NSObjectProtocol? = nil
    @ObservationIgnored private nonisolated(unsafe) var resignActiveObserver: NSObjectProtocol? = nil

    init() {
        playerLayer.player = host.player
        host.player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        host.bind(layer: playerLayer, createPiP: false)

        PiPCoordinator.shared.register(owner: .cinema) { [weak self] in
            self?.yieldPiPOwnership()
        }

        MediaRemoteCoordinator.shared.register(
            owner: .cinema,
            handlers: .init(
                onPlay: { [weak self] in
                    guard let self, self.activeItem != nil else { return }
                    AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
                    self.host.play()
                    self.refreshAutoPiPEligibility()
                },
                onPause: { [weak self] in
                    guard let self else { return }
                    self.host.pause()
                    self.refreshAutoPiPEligibility()
                },
                onToggle: { [weak self] in
                    guard let self, self.activeItem != nil else { return }
                    if self.host.isPlaying {
                        self.host.pause()
                    } else {
                        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
                        self.host.play()
                    }
                    self.refreshAutoPiPEligibility()
                },
                onNext: nil,
                onPrevious: nil,
                onSeek: { [weak self] seconds in
                    guard let self, !self.host.isLoadedURLLive else { return }
                    self.host.seek(to: seconds)
                }
            )
        )

        timeControlStatusObs = host.player.observe(\.timeControlStatus, options: [.initial, .new]) { [weak self] _, _ in
            Task { @MainActor [weak self] in
                self?.refreshAutoPiPEligibility()
            }
        }

        currentItemObs = host.player.observe(\.currentItem, options: [.new]) { [weak self] player, _ in
            let hasItem = (player.currentItem != nil)
            Task { @MainActor [weak self] in
                guard let self else { return }
                if hasItem && !self.host.usingVLC {
                    self.configurePiPIfNeeded(forceRebind: true)
                } else {
                    self.refreshAutoPiPEligibility()
                }
            }
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.willResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !self.host.usingVLC else { return }
                self.refreshAutoPiPEligibility()
            }
        }

        audioPolicyObserver = NotificationCenter.default.addObserver(
            forName: Notification.Name("meine.audio.policy"),
            object: nil,
            queue: .main
        ) { [weak self] note in
            let token = note.userInfo?["policy"] as? String
            let owner = note.userInfo?["owner"] as? String
            Task { @MainActor [weak self] in
                guard let self else { return }
                if owner != "cinema" {
                    if token == "videoExclusive" || token == "music" || token == "ttsSolo" {
                        self.stopPiPIfActive()
                        if self.isMiniPlayerActive && !self.isFullscreenPresented {
                            self.dismissCompletely()
                        } else if self.host.isPlaying && (token == "videoExclusive" || token == "music") {
                            self.host.pause()
                        }
                    }
                }
            }
        }
    }

    deinit {
        if let obs = audioPolicyObserver {
            NotificationCenter.default.removeObserver(obs)
        }
        if let obs = resignActiveObserver {
            NotificationCenter.default.removeObserver(obs)
        }
    }

    private func yieldPiPOwnership() {
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if isPiPActive || pendingPiPStart {
            stopPiPIfActive()
        }
    }

    func refreshAutoPiPEligibility() {
        if host.usingWebPlayer {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = false
            if host.isPlaying && activeItem != nil {
                publishCinemaNowPlayingInfo()
            }
            return
        }
        let isActivePlayback = (host.player.timeControlStatus == .playing)
            || (host.player.timeControlStatus == .waitingToPlayAtSpecifiedRate && host.isPlaying)
            || host.player.rate > 0
        let eligible = !host.usingVLC
            && activeItem != nil
            && host.player.currentItem != nil
            && isActivePlayback
            && PiPCoordinator.shared.activeOwner == .cinema
        pipController?.canStartPictureInPictureAutomaticallyFromInline = eligible
        if isActivePlayback && activeItem != nil {
            publishCinemaNowPlayingInfo()
        }
    }

    func publishCinemaNowPlayingInfo() {
        guard let item = activeItem else { return }
        let effectiveRate: Double = {
            guard host.isPlaying else { return 0.0 }
            if host.usingWebPlayer, let r = host.webBridge?.playbackRate, r > 0 {
                return Double(r)
            }
            return Double(host.player.rate > 0 ? host.player.rate : 1.0)
        }()
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: item.title,
            MPMediaItemPropertyArtist: item.subtitle.isEmpty ? "Meine Cinema" : item.subtitle,
            MPNowPlayingInfoPropertyElapsedPlaybackTime: host.currentSeconds(),
            MPNowPlayingInfoPropertyPlaybackRate: effectiveRate,
            MPNowPlayingInfoPropertyIsLiveStream: host.isLoadedURLLive
        ]
        let dur = host.durationSeconds()
        if dur > 0 && dur.isFinite && !host.isLoadedURLLive {
            info[MPMediaItemPropertyPlaybackDuration] = dur
        }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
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
            // Never leak a prior episode's seek lock or stale URL into a newly opened episode!
            pendingSeekTarget = nil
            pendingSeekDeadline = nil
            activeResolvedURL = nil
            pendingPiPStart = false
            pendingPiPStartDeadline = nil
            usingWebPlayer = false
        }
        activeSourceID = sourceID
        activeItem = item
        isMiniPlayerActive = false
        PiPCoordinator.shared.claim(.cinema)
        MediaRemoteCoordinator.shared.activate(.cinema)
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
        configurePiPIfNeeded()
        return alreadyActive
    }

    func presentFullscreen(sourceID: SourceID, item: CatalogItem) {
        activeSourceID = sourceID
        activeItem = item
        isMiniPlayerActive = false
        isFullscreenPresented = true
        PiPCoordinator.shared.claim(.cinema)
        MediaRemoteCoordinator.shared.activate(.cinema)
        configurePiPIfNeeded()
    }

    func minimizeToMiniPlayer() {
        guard activeItem != nil else { return }
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        configurePiPIfNeeded()
        isFullscreenPresented = false
        isMiniPlayerActive = true
    }

    func expandFromMiniPlayer() {
        guard activeItem != nil else { return }
        isMiniPlayerActive = false
        isFullscreenPresented = true
    }

    func updatePiPCaption(primary: String, secondary: String?, hdr: Bool = false) {
        let cleanPrimary = primary.trimmingCharacters(in: .whitespacesAndNewlines)
        let rawSec = secondary?.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanSec = (rawSec?.isEmpty == false && rawSec != cleanPrimary) ? rawSec : nil

        if currentPiPCaptionPrimary != cleanPrimary {
            currentPiPCaptionPrimary = cleanPrimary
        }
        if currentPiPCaptionSecondary != cleanSec {
            currentPiPCaptionSecondary = cleanSec
        }
        if isPiPHDRSubtitle != hdr {
            isPiPHDRSubtitle = hdr
        }

        guard isPiPActive else {
            pipCaptionOverlay.detach()
            return
        }

        if !cleanPrimary.isEmpty || cleanSec != nil {
            host.setAVLegibleSuppressesPlayerRendering(true)
            pipCaptionOverlay.show(primary: cleanPrimary, secondary: cleanSec, hdr: hdr, fallbackLayer: playerLayer)
        } else {
            pipCaptionOverlay.clear()
            if host.hasSelectedAVLegibleTrack {
                host.setAVLegibleSuppressesPlayerRendering(false)
            }
        }
    }

    private func startPiPCaptionLoopIfNeeded() {
        pipCaptionLoopTask?.cancel()
        pipCaptionLoopTask = Task { @MainActor [weak self] in
            var tickCount = 0
            while !Task.isCancelled {
                guard let self, self.isPiPActive else { break }
                if let provider = self.pipCaptionProvider {
                    let cap = provider(self.host.currentSeconds())
                    self.updatePiPCaption(primary: cap.primary, secondary: cap.secondary, hdr: cap.hdr)
                } else if !self.currentPiPCaptionPrimary.isEmpty || (self.currentPiPCaptionSecondary?.isEmpty == false) {
                    if tickCount < 10 {
                        self.pipCaptionOverlay.reattachIfNeeded(fallbackLayer: self.playerLayer)
                    }
                } else if self.host.hasSelectedAVLegibleTrack {
                    self.host.setAVLegibleSuppressesPlayerRendering(false)
                }
                tickCount += 1
                try? await Task.sleep(nanoseconds: 250_000_000)
            }
        }
    }

    private func stopPiPCaptionLoop() {
        pipCaptionLoopTask?.cancel()
        pipCaptionLoopTask = nil
    }

    func stopPiPIfActive() {
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        pipController?.canStartPictureInPictureAutomaticallyFromInline = false
        if let pip = pipController, pip.isPictureInPictureActive {
            pip.stopPictureInPicture()
        }
        isPiPActive = false
        stopPiPCaptionLoop()
        pipCaptionOverlay.detach()
        host.setAVLegibleSuppressesPlayerRendering(true)
    }

    private func tearDownPiPController() {
        stopPiPCaptionLoop()
        pipCaptionOverlay.detach()
        host.setAVLegibleSuppressesPlayerRendering(true)
        pipPossibleObs?.invalidate()
        pipPossibleObs = nil
        pipActiveObs?.invalidate()
        pipActiveObs = nil
        if let pip = pipController {
            pip.canStartPictureInPictureAutomaticallyFromInline = false
            if pip.isPictureInPictureActive {
                pip.stopPictureInPicture()
            }
            pip.delegate = nil
        }
        pipController = nil
        pipDelegateProxy = nil
        isPiPPossible = false
        isPiPActive = false
    }

    func dismissCompletely() {
        prewarmTask?.cancel()
        prewarmTask = nil
        prewarmedNextItemID = nil
        pendingSeekTarget = nil
        pendingSeekDeadline = nil
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        usingWebPlayer = false
        pipCaptionProvider = nil
        currentPiPCaptionPrimary = ""
        currentPiPCaptionSecondary = nil
        isPiPHDRSubtitle = false
        if let done = pendingPiPRestoreCompletion {
            pendingPiPRestoreCompletion = nil
            done(false)
        }
        tearDownPiPController()
        host.stopAll()
        PlaybackBandwidthGate.setActive(false)
        PiPCoordinator.shared.release(.cinema)
        MediaRemoteCoordinator.shared.deactivate(.cinema, fallback: .music)
        isPiPActive = false
        isMiniPlayerActive = false
        isFullscreenPresented = false
        activeItem = nil
        activeSourceID = nil
        activeResolvedURL = nil
    }

    func handlePiPWillStart() {
        isPiPActive = true
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        MediaRemoteCoordinator.shared.activate(.cinema)
        // Detach Metal CoreImage AVVideoComposition before backgrounding/PiP to prevent iOS background GPU crash!
        host.suspendVideoCompositionForBackground()
        publishCinemaNowPlayingInfo()

        if let provider = pipCaptionProvider {
            let cap = provider(host.currentSeconds())
            updatePiPCaption(primary: cap.primary, secondary: cap.secondary, hdr: cap.hdr)
        } else if !currentPiPCaptionPrimary.isEmpty || (currentPiPCaptionSecondary?.isEmpty == false) {
            updatePiPCaption(primary: currentPiPCaptionPrimary, secondary: currentPiPCaptionSecondary, hdr: isPiPHDRSubtitle)
        } else if host.hasSelectedAVLegibleTrack {
            // Allow Apple's native AVPlayer PiP caption renderer for embedded legible tracks when no external/AI cue is active.
            host.setAVLegibleSuppressesPlayerRendering(false)
        }
        startPiPCaptionLoopIfNeeded()
    }

    func handlePiPDidStop() {
        isPiPActive = false
        stopPiPCaptionLoop()
        pipCaptionOverlay.detach()
        host.setAVLegibleSuppressesPlayerRendering(true)
        if UIApplication.shared.applicationState == .active {
            host.restoreVideoCompositionIfNeeded(isPiPActive: false)
        }
        refreshAutoPiPEligibility()
    }

    func handlePiPFailedToStart() {
        pendingPiPStart = false
        pendingPiPStartDeadline = nil
        tearDownPiPController()
        // Rebind fresh controller if we still have a live onscreen item
        if !host.usingVLC && host.player.currentItem != nil && surfaceView.window != nil {
            configurePiPIfNeeded(forceRebind: true)
        }
    }

    func handlePiPRestoreUI(completion: @escaping (Bool) -> Void) {
        guard activeItem != nil else {
            completion(false)
            return
        }
        // If CinemaPlayerView is ALREADY visible on screen (navigation push OR fullScreenCover), complete immediately!
        if activeNavigationPlayerToken != nil || isFullscreenPresented {
            isMiniPlayerActive = false
            completion(true)
            return
        }
        if let stale = pendingPiPRestoreCompletion {
            pendingPiPRestoreCompletion = nil
            stale(false)
        }
        pendingPiPRestoreCompletion = completion
        isMiniPlayerActive = false
        isFullscreenPresented = true
        // One-shot 0.55s watchdog so AVKit never hangs if the view was already mounted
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

    /// Safely parks `surfaceView` inside the full-opacity PiP-only window dock ONLY when a host view leaves the UIWindow during active/pending PiP!
    func reparentSurfaceToPiPDockIfNeeded() {
        guard !host.usingVLC else { return }
        guard pipAnchorView.window != nil else { return }
        if surfaceView.superview !== pipAnchorView {
            surfaceView.removeFromSuperview()
            surfaceView.frame = pipAnchorView.bounds
            surfaceView.autoresizingMask = [.flexibleWidth, .flexibleHeight]
            pipAnchorView.addSubview(surfaceView)
        }
    }

    func configurePiPIfNeeded(forceRebind: Bool = false) {
        guard !host.usingVLC else {
            pipController?.canStartPictureInPictureAutomaticallyFromInline = false
            return
        }
        PiPCoordinator.shared.claim(.cinema)
        MediaRemoteCoordinator.shared.activate(.cinema)
        AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
        host.player.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible

        if playerLayer.player !== host.player {
            playerLayer.player = host.player
        }

        guard AVPictureInPictureController.isPictureInPictureSupported() else {
            isPiPPossible = false
            return
        }

        // Never bind prematurely before surfaceView is in a live onscreen UIWindow and an AVPlayerItem is attached!
        guard surfaceView.window != nil, host.player.currentItem != nil else {
            refreshAutoPiPEligibility()
            return
        }

        if let existing = pipController, forceRebind, !existing.isPictureInPictureActive, !existing.isPictureInPicturePossible {
            tearDownPiPController()
        }

        if pipController == nil {
            guard let pip = AVPictureInPictureController(playerLayer: playerLayer) else { return }
            let proxy = CinemaPiPDelegateProxy(manager: self)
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
                    self.refreshAutoPiPEligibility()
                    if possible && self.pendingPiPStart && !self.host.usingVLC {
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
        }
        refreshAutoPiPEligibility()
    }

    @discardableResult
    func togglePiP() -> Bool {
        guard !host.usingVLC else {
            pendingPiPStart = false
            pendingPiPStartDeadline = nil
            return false
        }
        PiPCoordinator.shared.claim(.cinema)
        configurePiPIfNeeded(forceRebind: true)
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
            // Queue auto-start as soon as KVO reports isPictureInPicturePossible == true (within 4s)
            pendingPiPStart = true
            pendingPiPStartDeadline = Date().addingTimeInterval(4.0)
            return false
        }
    }

    func handleScenePhase(_ phase: ScenePhase) {
        if phase == .background && !host.usingVLC && !usingWebPlayer {
            // Detach GPU CoreImage videoComposition on background to prevent iOS background Metal termination!
            host.suspendVideoCompositionForBackground()
        }
        if phase == .active, activeItem != nil {
            AudioSessionCoordinator.shared.applySynchronously(.videoExclusive, owner: .cinema)
            let session = AVAudioSession.sharedInstance()
            if usingWebPlayer || session.category != .playback || session.mode != .moviePlayback {
                try? session.setCategory(.playback, mode: .moviePlayback, options: [])
            }
            try? session.setActive(true)
        }
        if phase == .active, activeItem != nil, !usingWebPlayer, !host.usingVLC {
            host.restoreVideoCompositionIfNeeded(isPiPActive: isPiPActive)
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
                let useCB = loadedURL.query?.contains("cb=1") ?? (isDrive || CloudMediaTypeSniffer.isCloudHost(upstream))
                Task { @MainActor [weak self] in
                    guard let self, !self.host.usingVLC, self.activeItem != nil else { return }
                    let rebound = await LocalMediaHeaderProxy.shared.relayedURL(
                        for: upstream,
                        filenameHint: titleHint,
                        badgeHint: badgeHint,
                        useChunkBuffer: useCB
                    )
                    let effective: URL
                    if rebound.host == "127.0.0.1" {
                        effective = rebound
                    } else if useCB {
                        effective = CloudStreamResourceLoader.resourceLoaderURL(
                            for: upstream,
                            filenameHint: titleHint,
                            badgeHint: badgeHint
                        )
                    } else {
                        effective = upstream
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
                    if wasPlaying {
                        self.host.play()
                        self.configurePiPIfNeeded()
                    }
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
              !ProcessInfo.processInfo.isLowPowerModeEnabled else {
            return
        }
        let nextDetail = (nextItem.detailURL ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let isPluginEpisode = VaxUpstreamEngine.isVideoScheme(nextDetail)
            || nextDetail.hasPrefix("vbook://chap|")
            || nextDetail.hasPrefix("hentaipark://video|")
        if isPluginEpisode {
            prewarmedNextItemID = nextItem.id
            prewarmTask?.cancel()
            let itemCopy = nextItem
            prewarmTask = Task(priority: .utility) {
                await EpisodeStreamPrewarmCache.shared.prewarm(item: itemCopy, prewarmHLS: true)
            }
            return
        }
        guard let raw = nextItem.streamURL,
              let url = MediaLocator.url(for: raw),
              !url.isFileURL else {
            return
        }
        prewarmedNextItemID = nextItem.id
        prewarmTask?.cancel()
        let srcKey = sourceID.rawValue
        let titleHint = nextItem.title
        let badgeHint = nextItem.badge
        let itemHeaders = nextItem.httpHeaders ?? [:]
        prewarmTask = Task(priority: .utility) {
            var candidate = url
            if CloudDriveResolver.isDeferredCloudURL(candidate) {
                let deferred = await CloudDriveResolver.resolveDeferredPlayableURLIfNeeded(candidate, sourceIDKey: srcKey)
                guard !Task.isCancelled, deferred.errorMessage == nil else { return }
                candidate = deferred.url
            }
            guard !Task.isCancelled else { return }
            if HLSAdCleaner.isHLSURL(candidate) {
                await MeineHLSResourceLoader.shared.prewarmHLSStream(url: candidate, headers: itemHeaders)
            } else if DrivePublicResolver.isGoogleDriveDownloadURL(candidate) || CloudMediaTypeSniffer.isGoogleHTTPSHost(candidate) {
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

// MARK: - Persistent Surface Reparenting Host (Zero Frame Tear Fullscreen <-> MiniPlayer <-> PiP)

struct CinemaPiPAnchorView: UIViewRepresentable {
    var session: CinemaSessionManager

    func makeUIView(context: Context) -> UIView {
        session.pipAnchorView
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        // Lazy PiP binding: only bind when Cinema actually has an active AVPlayer item
        if session.activeItem != nil && !session.host.usingVLC && PiPCoordinator.shared.activeOwner == .cinema {
            session.configurePiPIfNeeded()
        }
    }
}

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

    override func willMove(toWindow newWindow: UIWindow?) {
        super.willMove(toWindow: newWindow)
        // Synchronous reparent BEFORE leaving UIWindow so iOS PiP never sees a detached AVPlayerLayer!
        if newWindow == nil, !useVLC, let session,
           session.surfaceView.superview === self,
           (session.isPiPActive || session.pendingPiPStart) {
            session.reparentSurfaceToPiPDockIfNeeded()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        guard window != nil, !useVLC, let session else { return }
        if session.surfaceView.superview !== self {
            session.surfaceView.removeFromSuperview()
            session.surfaceView.frame = bounds
            addSubview(session.surfaceView)
        }
        session.configurePiPIfNeeded(forceRebind: true)
        session.completePendingPiPRestoreIfNeeded()
        setNeedsLayout()
    }

    #if canImport(VLCKitSPM)
    static func applyVLCAspectMode(_ mode: CinemaAspectMode, to vlcPlayer: VLCMediaPlayer, containerSize: CGSize) {
        switch mode {
        case .fit:
            if vlcPlayer.videoAspectRatio != nil {
                vlcPlayer.videoAspectRatio = nil
            }
            if vlcPlayer.videoFitMode != .smaller {
                vlcPlayer.videoFitMode = .smaller
            }
        case .smartCrop:
            if vlcPlayer.videoAspectRatio != nil {
                vlcPlayer.videoAspectRatio = nil
            }
            if vlcPlayer.videoFitMode != .width {
                vlcPlayer.videoFitMode = .width
            }
        case .fill:
            if vlcPlayer.videoAspectRatio != nil {
                vlcPlayer.videoAspectRatio = nil
            }
            if vlcPlayer.videoFitMode != .larger {
                vlcPlayer.videoFitMode = .larger
            }
        case .stretch:
            let w = max(1, Int(containerSize.width.rounded()))
            let h = max(1, Int(containerSize.height.rounded()))
            let targetRatio: String? = (w > 1 && h > 1) ? "\(w):\(h)" : nil
            if vlcPlayer.videoAspectRatio != targetRatio {
                vlcPlayer.videoAspectRatio = targetRatio
            }
            if vlcPlayer.videoFitMode != .smaller {
                vlcPlayer.videoFitMode = .smaller
            }
        case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
            let targetRatio = mode.vlcAspectRatioString
            if vlcPlayer.videoAspectRatio != targetRatio {
                vlcPlayer.videoAspectRatio = targetRatio
            }
            if vlcPlayer.videoFitMode != .smaller {
                vlcPlayer.videoFitMode = .smaller
            }
        }
    }
    #endif

    override func layoutSubviews() {
        super.layoutSubviews()
        guard let session else { return }
        if !useVLC {
            let surf = session.surfaceView
            guard surf.superview === self else { return }
            let layer = surf.playerLayer
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            switch aspectMode {
            case .fit:
                layer.videoGravity = .resizeAspect
                surf.frame = bounds
            case .smartCrop:
                layer.videoGravity = .resizeAspectFill
                let vidW = max(videoSize.width, 1)
                let vidH = max(videoSize.height, 1)
                let viewW = max(bounds.width, 1)
                let viewH = max(bounds.height, 1)
                let vidRatio = vidW / vidH
                let viewRatio = viewW / viewH
                if abs(vidRatio - viewRatio) < 0.05 {
                    surf.frame = bounds
                } else {
                    surf.frame = AspectFitCalculator.smartCropRect(video: videoSize, container: bounds.size)
                }
            case .fill:
                layer.videoGravity = .resizeAspectFill
                surf.frame = bounds
            case .stretch:
                layer.videoGravity = .resize
                surf.frame = bounds
            case .ratio4x3, .ratio5x4, .ratio16x9, .ratio16x10, .ratio18x9, .ratio21x9, .ratio239x1:
                if let ratio = aspectMode.explicitAspectRatio {
                    layer.videoGravity = .resize
                    surf.frame = AspectFitCalculator.forcedAspectRect(ratio: ratio, container: bounds.size)
                } else {
                    layer.videoGravity = .resizeAspect
                    surf.frame = bounds
                }
            }
            CATransaction.commit()
        } else {
            let drawable = session.vlcDrawableView
            if drawable.superview === self {
                drawable.frame = bounds
            }
            #if canImport(VLCKitSPM)
            Self.applyVLCAspectMode(aspectMode, to: session.host.vlcPlayer, containerSize: bounds.size)
            #endif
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
            || (!useVLC && session.surfaceView.superview !== uiView)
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
            if session.surfaceView.superview !== view {
                session.surfaceView.removeFromSuperview()
                session.surfaceView.frame = view.bounds
                view.addSubview(session.surfaceView)
            }
            if view.window != nil {
                session.configurePiPIfNeeded(forceRebind: true)
            }
            if session.vlcDrawableView.superview === view {
                session.vlcDrawableView.removeFromSuperview()
            }
        } else {
            #if canImport(VLCKitSPM)
            if session.surfaceView.superview === view {
                session.surfaceView.removeFromSuperview()
            }
            let drawable = session.vlcDrawableView
            if drawable.superview !== view {
                drawable.removeFromSuperview()
                drawable.frame = view.bounds
                drawable.autoresizingMask = [.flexibleWidth, .flexibleHeight]
                view.addSubview(drawable)
            }
            session.host.attachVLCDrawable(drawable)
            PersistentVideoHostUIView.applyVLCAspectMode(aspectMode, to: session.host.vlcPlayer, containerSize: view.bounds.size)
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
